// 笔记汇总与导出（spec 002 US1）
//
// 阅读器的笔记一直是「按著作各存一份」(`reader_<著作>_nt`)，好处是打开一本书
// 只读那一份，坏处是**用户看不到自己写过什么**：换本书就找不回来，也没法带走。
// 这里补三件事（不做重做，D2/D3/D4）：
//
//   1. `chunkId` 锚点：笔记除了段落下标，还记下它来自哪个分片，这样笔记能
//      反查到概念图谱 / 全文检索里的同一段原文；
//   2. 汇总索引 `LocalDb.notesIndex`：{works:{著作:条数}, total, last_updated}，
//      列表页不用把每本书的笔记全读一遍；
//   3. Markdown 导出：按著作分节，把标签、笔记、原文段落拼成可带走的文本。
//
// 迁移原则：**只补字段，不清空**。旧笔记没有 `ci` 就照旧按段落定位；
// 索引缺失时按需扫描重建（而不是显示「0 条」）。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_db.dart';
import 'local_store_keys.dart';
import 'offline_content.dart';

class LocalNotes {
  LocalNotes._();

  static const int indexVersion = 1;

  /// 单次导出的上限：防止极端数据（几千条笔记）拼出一个几十 MB 的字符串
  /// 卡住主线程。超出部分在导出尾部注明。
  static const int maxExportNotes = 2000;

  // ------------------------------------------------------------ 索引
  static Map<String, dynamic> _indexMap() {
    final raw = LocalDb.notesIndex;
    if (raw['works'] is! Map) return {'works': <String, dynamic>{}, 'total': 0};
    return raw;
  }

  /// 索引（读不到就按需重建）。`works` 是 {著作: 笔记条数}。
  static Map<String, dynamic> index() {
    final m = _indexMap();
    final works = (m['works'] as Map).cast<String, dynamic>();
    return {
      'version': (m['version'] as num?)?.toInt() ?? indexVersion,
      'last_updated': (m['last_updated'] as num?)?.toInt() ?? 0,
      'works': works,
      'total': works.values.fold<int>(
        0,
        (acc, v) => acc + ((v as num?)?.toInt() ?? 0),
      ),
    };
  }

  /// 阅读器保存笔记后回写本条著作的条数（其它著作的数字原样保留）。
  static Future<void> setWorkCount(String work, int count) async {
    await LocalDb.ensure();
    final works = {
      for (final e in (_indexMap()['works'] as Map).entries)
        '${e.key}': (e.value as num?)?.toInt() ?? 0,
    };
    if (count <= 0) {
      works.remove(work);
    } else {
      works[work] = count;
    }
    LocalDb.notesIndex = {
      'version': indexVersion,
      'last_updated': DateTime.now().millisecondsSinceEpoch,
      'works': works,
      'total': works.values.fold<int>(0, (a, b) => a + b),
    };
    await LocalDb.flushKey('notesIndex');
  }

  /// 扫描本机所有 `reader_*_nt` 键，重建索引。用于：
  /// 索引为空但笔记确实存在（老版本升级上来），或用户手动「刷新」。
  static Future<Map<String, dynamic>> rebuildIndex() async {
    final all = await allNotes();
    final works = <String, int>{};
    for (final n in all) {
      final w = '${n['work']}';
      if (w.isEmpty) continue;
      works[w] = (works[w] ?? 0) + 1;
    }
    LocalDb.notesIndex = {
      'version': indexVersion,
      'last_updated': DateTime.now().millisecondsSinceEpoch,
      'works': works,
      'total': works.values.fold<int>(0, (a, b) => a + b),
    };
    await LocalDb.flushKey('notesIndex');
    return index();
  }

  // ------------------------------------------------------------ 读取
  static String _keySuffix() => '_${LocalStoreKeys.readerNotes}';

  /// 全部笔记（跨著作），按著作名、段落升序。
  ///
  /// 直接扫 SharedPreferences 的键而不是遍历离线著作清单：范围视图
  /// (`reader_<著作>@<范围>_nt`) 与整本视图的笔记都要算进来，而著作清单里
  /// 没有「范围」这一层。
  static Future<List<Map<String, dynamic>>> allNotes() async {
    SharedPreferences sp;
    try {
      sp = await SharedPreferences.getInstance();
    } catch (_) {
      return const [];
    }
    final suffix = _keySuffix();
    final rows = <Map<String, dynamic>>[];
    for (final key in sp.getKeys()) {
      if (!key.startsWith(LocalStoreKeys.readerPrefix)) continue;
      if (!key.endsWith(suffix)) continue;
      final raw = sp.getString(key);
      if (raw == null || raw.isEmpty) continue;
      final work = LocalStoreKeys.readerWorkOf(key) ?? '';
      List<dynamic> list;
      try {
        list = jsonDecode(raw) as List;
      } catch (_) {
        continue;
      }
      for (final e in list) {
        if (e is! Map) continue;
        final note = '${e['n'] ?? ''}'.trim();
        final tag = '${e['g'] ?? ''}'.trim();
        if (note.isEmpty && tag.isEmpty) continue;
        rows.add({
          'work': work,
          'para': (e['i'] as num?)?.toInt(),
          'chunk_id': '${e['ci'] ?? ''}',
          'tag': tag,
          'note': note,
          'color': (e['c'] as num?)?.toInt() ?? 0,
          'created_at': (e['t'] as num?)?.toInt() ?? 0,
        });
      }
    }
    rows.sort((a, b) {
      final c = '${a['work']}'.compareTo('${b['work']}');
      if (c != 0) return c;
      return ((a['para'] as int?) ?? 0).compareTo((b['para'] as int?) ?? 0);
    });
    await _backfillChunkIds(rows);
    return rows;
  }

  /// 补回旧笔记的「原文出处」。
  ///
  /// v1.6.1 之前记的笔记只存了段落下标 `i`，没存分片 id `ci`，笔记页点开
  /// 只能显示「这条笔记没有记下原文出处」。这里按「整本分片表 + 段落下标」
  /// 把分片 id 补上：原文段落仍然是从离线包里按段落下标取出来的真文本，
  /// 不编造内容；下标是按整本的段落序号算的，界面上会明确提示是「推算」的。
  static Future<void> _backfillChunkIds(List<Map<String, dynamic>> rows) async {
    var need = false;
    for (final r in rows) {
      if ('${r['chunk_id']}'.isEmpty && r['para'] != null) {
        need = true;
        break;
      }
    }
    if (!need) return;
    try {
      await OfflineContent.ensureChunks();
    } catch (_) {
      return; // 离线资产缺失：保持原样，界面仍会提示没有出处
    }
    final cache = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      if ('${r['chunk_id']}'.isNotEmpty) continue;
      final p = r['para'] as int?;
      if (p == null || p < 0) continue;
      final work = '${r['work']}';
      final chunks = cache[work] ??= OfflineContent.chunksOfWork(work);
      if (p >= chunks.length) continue;
      final id = '${chunks[p]['id'] ?? ''}';
      if (id.isEmpty) continue;
      r['chunk_id'] = id;
      // 界面上要说明这是按段落下标推算的位置，不是笔记里记下的。
      r['chunk_id_inferred'] = true;
    }
  }

  /// 笔记所在段落的原文（导出时带上，否则「标签 + 想法」脱离上下文没法看）。
  static Future<String> paragraphText(String chunkId, int? para) async {
    if (chunkId.isEmpty) return '';
    await OfflineContent.ensureChunkForId(chunkId);
    final c = OfflineContent.chunk(chunkId);
    if (c == null) return '';
    final text = '${c['text'] ?? ''}'.replaceAll('\r', '').trim();
    if (text.isEmpty) return '';
    final parts = text
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '';
    final i = para ?? 0;
    return parts[i >= 0 && i < parts.length ? i : 0];
  }

  // ------------------------------------------------------------ 导出
  /// 导出 Markdown。`work` 非空时只导这一部著作。
  ///
  /// `rows` 非空时只导这几条（笔记页的「导出选中」）：传的是 [allNotes()]
  /// 里的原始行，形状与本方法内部一致；此时不再全量扫描本机笔记。
  static Future<String> exportMarkdown({
    String work = '',
    List<Map<String, dynamic>>? rows,
  }) async {
    final picked = (rows ?? await allNotes())
        .where((r) => work.isEmpty || '${r['work']}' == work)
        .toList();
    final buf = StringBuffer();
    final stamp = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    buf.writeln('# 读书笔记');
    buf.writeln();
    buf.writeln(
      '导出时间：${stamp.year}-${two(stamp.month)}-${two(stamp.day)} '
      '${two(stamp.hour)}:${two(stamp.minute)}',
    );
    buf.writeln();
    if (picked.isEmpty) {
      buf.writeln('_还没有写下任何笔记。_');
      return buf.toString();
    }
    final shown = picked.take(maxExportNotes).toList();
    var lastWork = '';
    for (final r in shown) {
      final w = '${r['work']}';
      if (w != lastWork) {
        lastWork = w;
        buf.writeln('## ${w.isEmpty ? '未标注著作' : w}');
        buf.writeln();
      }
      final tag = '${r['tag']}';
      final note = '${r['note']}';
      if (tag.isNotEmpty) buf.writeln('- **$tag**');
      if (note.isNotEmpty) {
        for (final line in note.split('\n')) {
          buf.writeln('- $line');
        }
      }
      final quote = await paragraphText('${r['chunk_id']}', r['para'] as int?);
      if (quote.isNotEmpty) {
        buf.writeln();
        buf.writeln('> ${quote.replaceAll('\n', ' ')}');
        buf.writeln();
      }
    }
    if (picked.length > shown.length) {
      buf.writeln();
      buf.writeln('_（还有 ${picked.length - shown.length} 条笔记未包含在本文件里。）_');
    }
    return buf.toString();
  }

  /// 文件名：`读书笔记-YYYYMMDD-HHMM.md`（不带路径分隔符与冒号，安卓/iOS 都能存）。
  static String exportFileName([DateTime? now]) => _fileName('读书笔记', now);

  /// 「导出选中」用的文件名：`读书笔记-选中12条-YYYYMMDD-HHMM.md`。
  ///
  /// 单独开一个方法而不是给 [exportFileName] 加参数：Dart 不允许「可选位置参数 +
  /// 命名参数」共存，而 `exportFileName(DateTime(...))` 已有测试在用。
  static String exportSelectedFileName(int count, [DateTime? now]) =>
      _fileName('读书笔记-选中$count条', now);

  static String _fileName(String prefix, DateTime? now) {
    final t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '$prefix-${t.year}${two(t.month)}${two(t.day)}'
        '-${two(t.hour)}${two(t.minute)}.md';
  }

  /// 清掉所有笔记索引（笔记本体不动）。「本机数据」页重置时用。
  static Future<void> clearIndex() async {
    LocalDb.notesIndex = {};
    await LocalDb.flushKey('notesIndex');
  }
}
