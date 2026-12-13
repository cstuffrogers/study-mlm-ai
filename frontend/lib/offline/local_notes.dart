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
//   3. Markdown 导出：按著作分节，把标签、笔记、原文段落拼成可带走的文本；
//   4. D235：带文字的标色（`reader_*_hl`）也算标注一起汇总（只挑了颜色、
//      没写字的纯标色不算）；本页支持搜索与删除，删除时连配对的另一半一起删。
//
// 迁移原则：**只补字段，不清空**。旧笔记没有 `ci` 就照旧按段落定位；
// 索引缺失时按需扫描重建（而不是显示「0 条」）。
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/book_import/imported_books.dart';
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
  /// 笔记键后缀（`reader_<著作>_nt`）。
  static String get _noteSuffix => '_${LocalStoreKeys.readerNotes}';

  /// 标色键后缀（`reader_<著作>_hl`）。
  static String get _hlSuffix => '_${LocalStoreKeys.readerHighlights}';

  /// 一条标注的指纹：同著作、同段落、同标签、同文字即视为同一条。
  ///
  /// 阅读器点「保存」时其实写了两处：`_nt` 里一条笔记、`_hl` 里一条标色，
  /// 两份的标签与备注文字一模一样（标色负责在正文里着色，笔记负责在标注
  /// 列表里有个条目）。汇总时必须按指纹去重，否则同一条标注出现两遍。
  static String _signatureOf(Map<String, dynamic> r) =>
      '${r['work']}\u0001${r['para']}\u0001${r['tag']}\u0001${r['note']}';

  /// 读一个键里的标注行（保留原始下标：删除时要按它定位）。
  ///
  /// `kind` 为 `note` / `highlight`，界面据此区分这一条是「笔记」还是「标色」。
  static List<Map<String, dynamic>> _rowsOf(
    SharedPreferences sp,
    String key,
    String kind,
  ) {
    final raw = sp.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    List<dynamic> list;
    try {
      list = jsonDecode(raw) as List;
    } catch (_) {
      return const [];
    }
    final work = LocalStoreKeys.readerWorkOf(key) ?? '';
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < list.length; i++) {
      final e = list[i];
      if (e is! Map) continue;
      final note = '${e['n'] ?? ''}'.trim();
      // 笔记的标签存在 `g`，标色（`_hl`）的标签存在 `l`：字段名不一样，
      // 统一读成 `tag`，否则同一对笔记与标色会因为标签读空而配不上对。
      final tag =
          '${kind == 'highlight' ? (e['l'] ?? '') : (e['g'] ?? '')}'.trim();
      // 只挑了颜色、没写字的标色不算「笔记」：它在正文里看得见，
      // 塞进笔记列表只会把真正写过字的那几条淹掉。
      if (note.isEmpty && tag.isEmpty) continue;
      out.add({
        'work': work,
        'para': (e['i'] as num?)?.toInt(),
        'chunk_id': '${e['ci'] ?? ''}',
        'tag': tag,
        'note': note,
        'color': (e['c'] as num?)?.toInt() ?? 0,
        'created_at': (e['t'] as num?)?.toInt() ?? 0,
        'kind': kind,
        // 删除要回写原来那份列表：键名 + 在列表里的下标。
        'storage_key': key,
        'storage_index': i,
      });
    }
    return out;
  }

  /// 全部标注（跨著作），按著作名、段落升序。
  ///
  /// 直接扫 SharedPreferences 的键而不是遍历离线著作清单：范围视图
  /// (`reader_<著作>@<范围>_nt`) 与整本视图的标注都要算进来，而著作清单里
  /// 没有「范围」这一层。
  ///
  /// D235：以前只收 `_nt`（笔记）。用户实报「新增的笔记看不到」—— 在原文
  /// 里选了颜色、只写了标签（或者只标色）时，阅读器写的是 `_hl`（标色），
  /// 这一页却一条都不收。现在两者都收，同一段上的「笔记 + 标色」成对去重。
  static Future<List<Map<String, dynamic>>> allNotes() async {
    SharedPreferences sp;
    try {
      sp = await SharedPreferences.getInstance();
    } catch (_) {
      return const [];
    }
    final rows = <Map<String, dynamic>>[];
    for (final key in sp.getKeys()) {
      if (!key.startsWith(LocalStoreKeys.readerPrefix)) continue;
      if (key.endsWith(_noteSuffix)) {
        rows.addAll(_rowsOf(sp, key, 'note'));
      } else if (key.endsWith(_hlSuffix)) {
        rows.addAll(_rowsOf(sp, key, 'highlight'));
      }
    }
    // 去重：同一对里留下「笔记」那条（它带着分片 id，能跳到原文那一段）。
    final bySig = <String, Map<String, dynamic>>{};
    final order = <String>[];
    for (final r in rows) {
      final sig = _signatureOf(r);
      final prev = bySig[sig];
      if (prev == null) {
        bySig[sig] = r;
        order.add(sig);
      } else if (prev['kind'] != 'note' && r['kind'] == 'note') {
        bySig[sig] = r;
      }
    }
    final out = [for (final sig in order) bySig[sig]!];
    out.sort((a, b) {
      final c = '${a['work']}'.compareTo('${b['work']}');
      if (c != 0) return c;
      return ((a['para'] as int?) ?? 0).compareTo((b['para'] as int?) ?? 0);
    });
    await _backfillChunkIds(out);
    return out;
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
    // 导入书籍的分片不在离线资产里，正文要单独取（否则笔记导出只剩标签没有原文）
    if (chunkId.startsWith(LocalStoreKeys.importedWorkPrefix)) {
      final c = await ImportedBooks.chunk(chunkId);
      return '${c?['text'] ?? ''}'.trim();
    }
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

  // ------------------------------------------------------------ 删除
  /// 删除若干条标注。参数就是 [allNotes] 返回的行。
  ///
  /// **配对删除**：一条「标签 / 笔记」在阅读器里同时写成了笔记与标色两条
  /// （同著作、同段落、同文字）。只删一条的话，另一半会带着同样的文字留在
  /// 列表里，用户会觉得「删了还在」，所以删一条就连它的配对一起删。
  ///
  /// 返回实际删掉的条数；0 表示一条也没动（数据已经不在了）。
  static Future<int> deleteRows(List<Map<String, dynamic>> picked) async {
    if (picked.isEmpty) return 0;
    SharedPreferences sp;
    try {
      sp = await SharedPreferences.getInstance();
    } catch (_) {
      return 0;
    }
    final sigs = picked.map(_signatureOf).toSet();
    // 键 → 要删的下标集合（Set 去重：同一条不会被删两次）
    final drop = <String, Set<int>>{};
    void mark(Map<String, dynamic> r) {
      final key = '${r['storage_key']}';
      final idx = r['storage_index'];
      if (key.isEmpty || idx is! int) return;
      (drop[key] ??= <int>{}).add(idx);
    }

    for (final r in picked) {
      mark(r);
      final key = '${r['storage_key']}';
      String other = '';
      if (key.endsWith(_noteSuffix)) {
        other =
            '${key.substring(0, key.length - _noteSuffix.length)}$_hlSuffix';
      } else if (key.endsWith(_hlSuffix)) {
        other =
            '${key.substring(0, key.length - _hlSuffix.length)}$_noteSuffix';
      }
      if (other.isEmpty) continue;
      final otherKind = other.endsWith(_noteSuffix) ? 'note' : 'highlight';
      for (final twin in _rowsOf(sp, other, otherKind)) {
        if (sigs.contains(_signatureOf(twin))) mark(twin);
      }
    }

    var removed = 0;
    for (final e in drop.entries) {
      final raw = sp.getString(e.key);
      if (raw == null || raw.isEmpty) continue;
      List<dynamic> list;
      try {
        list = jsonDecode(raw) as List;
      } catch (_) {
        continue;
      }
      final keep = <dynamic>[];
      for (var i = 0; i < list.length; i++) {
        if (e.value.contains(i)) {
          removed++;
        } else {
          keep.add(list[i]);
        }
      }
      if (keep.length == list.length) continue;
      try {
        await sp.setString(e.key, jsonEncode(keep));
      } catch (_) {
        // 写不进去就当没删（不做部分删除的半成品状态）
        removed -= list.length - keep.length;
      }
    }
    // 索引条数跟着变：列表页顶部「共 N 条」与「本机数据」页都以索引为准。
    if (removed > 0) await rebuildIndex();
    return removed;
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

  /// 导出成 Anki 能直接导入的 CSV（P3-13）。
  ///
  /// 为什么单独一个格式：Markdown 只能自己回看，导进 Anki 才能按记忆曲线复习。
  /// 版面约定：**正面 = 原文句子**（没有原文时退到「著作·段落」），**背面 = 我写
  /// 的笔记 + 出处**，标签 = 著作名 + 笔记标签。这样卡片是「看原文想自己的理解」，
  /// 而不是「看笔记背笔记」。
  ///
  /// 转义按 RFC 4180：整字段加双引号、内部双引号翻倍、换行改 `<br>`
  /// （Anki 的字段是 HTML，留真换行会被拆成多行，导入时列会错位）。
  static Future<String> exportAnkiCsv({
    String work = '',
    List<Map<String, dynamic>>? rows,
  }) async {
    final picked = (rows ?? await allNotes())
        .where((r) => work.isEmpty || '${r['work']}' == work)
        .take(maxExportNotes)
        .toList();
    String field(String s) {
      final flat = s.replaceAll(RegExp(r"\s+"), " ").trim();
      return '"${flat.replaceAll('"', '""')}"';
    }
    final buf = StringBuffer('#separator:Comma\n#html:true\n');
    buf.writeln('正面,背面,标签');
    for (final r in picked) {
      final w = '${r['work']}'.trim();
      final tag = '${r['tag']}'.trim();
      final note = '${r['note']}'.trim();
      final quote =
          (await paragraphText('${r['chunk_id']}', r['para'] as int?)).trim();
      final front = quote.isNotEmpty ? quote : (w.isEmpty ? '读书笔记' : w);
      final para = r['para'] as int?;
      final where = w.isEmpty
          ? ''
          : '出处：$w${para == null ? '' : ' · 第${para + 1}段'}';
      final back = [
        if (note.isNotEmpty) note,
        if (where.isNotEmpty) where,
      ].join('<br><br>');
      final tags = [
        if (w.isNotEmpty) w.replaceAll(' ', ''),
        if (tag.isNotEmpty) tag.replaceAll(' ', ''),
      ].join(' ');
      buf.writeln('${field(front)},${field(back)},${field(tags)}');
    }
    return buf.toString();
  }

  /// Anki CSV 的文件名：`读书笔记-Anki-YYYYMMDD-HHMM.csv`。
  static String ankiFileName([DateTime? now]) {
    final t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '读书笔记-Anki-${t.year}${two(t.month)}${two(t.day)}'
        '-${two(t.hour)}${two(t.minute)}.csv';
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

  /// 新建一条笔记（A4「错题转笔记」用）。
  ///
  /// 为什么不让界面直接拼 JSON：笔记是「按著作分键」存的，还带汇总索引，
  /// 拼错了就是「写了但列表里没有」。统一走这里，索引一起更新。
  ///
  /// 锚点必须是**真实分片**（`chunkId`）；`para` 是这段文字在分片里的段落下标。
  static Future<Map<String, dynamic>> addNote({
    String work = '',
    required String chunkId,
    int para = 0,
    required String note,
    String tag = '',
  }) async {
    final text = note.trim();
    final cid = chunkId.trim();
    if (text.isEmpty) return const {'error': 'empty_note', 'saved': false};
    if (cid.isEmpty) return const {'error': 'no_chunk', 'saved': false};
    var w = work.trim();
    if (w.isEmpty) {
      await OfflineContent.ensureChunkForId(cid);
      w = '${OfflineContent.chunk(cid)?['source'] ?? ''}'.trim();
    }
    if (w.isEmpty) return const {'error': 'no_work', 'saved': false};
    SharedPreferences sp;
    try {
      sp = await SharedPreferences.getInstance();
    } catch (_) {
      return const {'error': 'no_storage', 'saved': false};
    }
    final key = LocalStoreKeys.reader(w, LocalStoreKeys.readerNotes);
    List<dynamic> list;
    final raw = sp.getString(key);
    if (raw == null || raw.isEmpty) {
      list = <dynamic>[];
    } else {
      try {
        list = jsonDecode(raw) as List;
      } catch (_) {
        // 旧文档读坏了不整篇覆盖：新开一页写，坏数据留在原处可人工找回。
        list = <dynamic>[];
      }
    }
    list.add({
      'p': para < 0 ? 0 : para,
      'n': text,
      'g': tag.trim(),
      'c': 0,
      't': DateTime.now().millisecondsSinceEpoch,
      'ci': cid,
    });
    await sp.setString(key, jsonEncode(list));
    await setWorkCount(w, list.length);
    return {
      'saved': true,
      'work': w,
      'chunk_id': cid,
      'para': para < 0 ? 0 : para,
      'note': text,
      'tag': tag.trim(),
    };
  }

  /// 在分片里找提到 [term] 的那一段的下标（找不到返回 0）。
  ///
  /// 用来给「错题转笔记」挑锚点：笔记要贴在**讲这个知识点的那段**旁边，
  /// 贴在整段正文的第一行等于没贴。
  static Future<int> paraIndexFor(String chunkId, String term) async {
    final t = term.trim();
    if (chunkId.isEmpty || t.isEmpty) return 0;
    await OfflineContent.ensureChunkForId(chunkId);
    final c = OfflineContent.chunk(chunkId);
    if (c == null) return 0;
    final parts = '${c['text'] ?? ''}'
        .replaceAll('\r', '')
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].contains(t)) return i;
    }
    return 0;
  }

  /// 清掉所有笔记索引（笔记本体不动）。「本机数据」页重置时用。
  static Future<void> clearIndex() async {
    LocalDb.notesIndex = {};
    await LocalDb.flushKey('notesIndex');
  }
}
