// 导入的书**进得去阅读器**：路由形状对得上，路线入口自动消失。
//
// 阅读器（WorkReaderScreen）只认 `/api/chunks/by_work/{work}` 这一套形状，
// 导入书的正文存在本机、不在离线资产里，所以「导入的书能不能读」的关键
// 不是界面，而是路由有没有把 `imp:<id>` 接上同一套形状。
//
// 另外一条用户口径：导入的书**没有**路线（其余功能保留）。阅读器是按
// `OfflineContent.sectionsOfWork(work)` 有没有内容来决定显示路线入口的，
// 所以这里直接盯那个函数的返回值。
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_router.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';

import 'helpers/book_fixtures.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    ImportedBooks.resetForTest();
    await OfflineContent.ensureMeta();
  });

  Future<ImportedBook> importBook() => ImportedBooks.importBytes(
      bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt');

  test('按著作取分片：形状与内置原著一致，章标题进 section', () async {
    final book = await importBook();
    final res = await LocalRouter.get('/api/chunks/by_work/${book.work}', const {});

    final items = (res['items'] as List).cast<Map>();
    expect(items, isNotEmpty);
    expect(res['work'], book.work);
    expect(res['work_name'], '测试书'); // 阅读器标题栏直接显示这个
    expect(res['total'], items.length);
    expect(items.first['id'], '${book.work}:0-0');
    expect(items.first['is_imported'], true);
    expect(items.first['section'], '第一章 起头');
    expect('${items.first['text']}'.trim(), isNotEmpty);
  });

  test('按分片 id 取单段（跳转、检索用）', () async {
    final book = await importBook();
    final c = await LocalRouter.get('/api/chunks/${book.work}:1-0', const {});
    expect('${c['text']}'.trim(), isNotEmpty);
    expect(c['work'], book.work);
  });

  test('书删了以后：按著作取 404，单段取回 not_found 形状', () async {
    final book = await importBook();
    await ImportedBooks.remove(book.id);

    expect(
      () => LocalRouter.get('/api/chunks/by_work/${book.work}', const {}),
      throwsA(predicate((e) =>
          e is LocalApiException && e.status == 404 && e.detail.contains('删除'))),
    );
    final missing =
        await LocalRouter.get('/api/chunks/${book.work}:0-0', const {});
    // 与后端一致的 not_found 形状（阅读器据此显示「未找到该分片」）
    expect(missing['error'], 'not_found');
  });

  test('导入的书没有路线：路线面板数据为空 → 阅读器隐藏路线入口', () async {
    final book = await importBook();
    expect(OfflineContent.sectionsOfWork(book.work), isEmpty);
    // 对照：内置原著确实有路线数据（证明「空」不是这里根本没加载）。
    // 路线索引按「书名」（local_work）建键，section 里的 work 是「读《书名》」。
    final works = OfflineContent.allSections
        .map((s) => '${s['local_work'] ?? ''}')
        .where((w) => w.isNotEmpty)
        .toSet();
    expect(works, isNotEmpty);
    expect(
        works.any((w) => OfflineContent.sectionsOfWork(w).isNotEmpty), isTrue);
  });

  test('笔记导出能拿到导入书的原文（不然只剩标签没有引文）', () async {
    final book = await importBook();
    final text = await LocalNotes.paragraphText('${book.work}:0-1', 0);
    expect(text, isNotEmpty);
    // 删书后取不到，也不应当崩
    await ImportedBooks.remove(book.id);
    expect(await LocalNotes.paragraphText('${book.work}:0-1', 0), '');
  });
}
