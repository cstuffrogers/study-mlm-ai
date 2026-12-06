// D221：读书笔记汇总与导出（spec 002 US1）
//
// 验的是「散在各书里的笔记能被找回来、能被带走、旧数据不丢」：
//   · 汇总索引按著作记条数，读不到时按需重建（不显示 0 条误导）；
//   · 范围视图（`reader_<著作>@<范围>_nt`）的笔记也进汇总；
//   · 旧笔记没有 `ci`（chunkId）字段照样能读、能导出；
//   · 导出文件名不带路径分隔符与冒号（安卓/iOS 都能存）。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Future<void> seed(String key, List<Map<String, dynamic>> notes) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, _jsonArray(notes));
  }

  test('索引缺失时先为空，rebuildIndex 才据实重建', () async {
    await seed(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': '哲学是世界观', 'g': '定义', 'c': 1, 't': 1, 'i': 0},
      {'p': 1, 'n': '方法论', 'g': '', 'c': 1, 't': 2, 'i': 1},
    ]);
    // 索引故意留空：模拟老版本升级上来
    LocalDb.notesIndex = {};

    // index() 是同步读，读不到就返回空 —— 不在渲染路径上做 IO
    expect(LocalNotes.index()['total'], 0);

    final idx = await LocalNotes.rebuildIndex();
    expect((idx['works'] as Map)['大众哲学'], 2);
    expect(idx['total'], 2);
  });

  test('范围视图的笔记也计入汇总', () async {
    await seed(
      LocalStoreKeys.readerScoped('大众哲学', 'sec_A_00', LocalStoreKeys.readerNotes),
      [
        {'p': 0, 'n': '范围里的一条', 'g': '', 'c': 1, 't': 1, 'i': 0},
      ],
    );
    await LocalNotes.rebuildIndex();

    final rows = await LocalNotes.allNotes();
    expect(rows.length, 1);
    // 范围后缀要被剥掉，只剩著作名
    expect('${rows.first['work']}', '大众哲学');
    expect((LocalDb.notesIndex['works'] as Map)['大众哲学'], 1);
  });

  test('旧笔记没有 chunkId 也能读能导出（按段落下标补回出处，并标成推算）', () async {
    await seed(LocalStoreKeys.reader('共产党宣言', LocalStoreKeys.readerNotes), [
      {'p': 3, 'n': '这句要背下来', 'g': '金句', 'c': 1, 't': 9, 'i': 2},
    ]);

    final rows = await LocalNotes.allNotes();
    expect(rows.length, 1);
    // D233：旧笔记没记 chunkId 时，按当时的段落下标从整本分片表补回，
    // 并明确标成「推算的」——不冒充精确出处，也不叫用户重记一遍。
    expect('${rows.first['chunk_id']}', isNotEmpty);
    expect(rows.first['chunk_id_inferred'], true);
    expect('${rows.first['note']}', '这句要背下来');

    final md = await LocalNotes.exportMarkdown();
    expect(md, contains('## 共产党宣言'));
    expect(md, contains('这句要背下来'));
    expect(md, contains('金句'));
  });

  test('导出大纲：按著作分节、只导指定著作', () async {
    await seed(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': 'A', 'g': '', 'c': 1, 't': 1, 'i': 0},
    ]);
    await seed(LocalStoreKeys.reader('反杜林论', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': 'B', 'g': '', 'c': 1, 't': 1, 'i': 0},
    ]);

    final all = await LocalNotes.exportMarkdown();
    expect(all, contains('## 大众哲学'));
    expect(all, contains('## 反杜林论'));

    final one = await LocalNotes.exportMarkdown(work: '大众哲学');
    expect(one, contains('## 大众哲学'));
    expect(one, isNot(contains('反杜林论')));
  });

  test('空笔记导出给出明确空态，不是空文件', () async {
    final md = await LocalNotes.exportMarkdown();
    expect(md, contains('还没有写下任何笔记'));
  });

  test('导出文件名不含路径分隔符与冒号', () async {
    final name = LocalNotes.exportFileName(DateTime(2026, 3, 7, 9, 5));
    expect(name, '读书笔记-20260307-0905.md');
    expect(name.contains('/'), isFalse);
    expect(name.contains('\\'), isFalse);
    expect(name.contains(':'), isFalse);
  });

  test('paragraphText 从真实分片取该段原文，取不到返回空串', () async {
    await OfflineContent.ensureChunks();
    final chunk = OfflineContent.allChunksView.first;
    final cid = '${chunk['id']}';
    final text = await LocalNotes.paragraphText(cid, 0);
    expect(text, isNotEmpty);
    expect(await LocalNotes.paragraphText('not-a-chunk', 0), '');
    expect(await LocalNotes.paragraphText('', 0), '');
  });

  test('setWorkCount 归零时删掉该著作的条目', () async {
    await LocalNotes.setWorkCount('大众哲学', 2);
    expect((LocalDb.notesIndex['works'] as Map)['大众哲学'], 2);
    await LocalNotes.setWorkCount('大众哲学', 0);
    expect((LocalDb.notesIndex['works'] as Map).containsKey('大众哲学'), isFalse);
  });
}

String _jsonArray(List<Map<String, dynamic>> rows) {
  final parts = rows.map((r) {
    final kv = r.entries.map((e) => '"${e.key}":${_lit(e.value)}').join(',');
    return '{$kv}';
  }).join(',');
  return '[$parts]';
}

String _lit(Object? v) {
  if (v is num) return '$v';
  if (v is bool) return '$v';
  return '"${'$v'.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
}
