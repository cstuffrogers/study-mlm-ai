// 导入的书要进备份：本机是唯一副本，备份不带等于丢书。
//
// 两条线：
//  ① 导出带 `imported`（元数据 + 每本正文），换机能恢复出新书再读；
//  ② 旧备份（没有 `imported` 这一节）恢复时**不许**把本机已有的书冲掉。
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';

import 'helpers/book_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ImportedBook> seedOne({String name = '测试书.txt'}) =>
      ImportedBooks.importBytes(
          bytes: Uint8List.fromList(plainBookBytes()), fileName: name);

  Future<void> blankDevice() async {
    SharedPreferences.setMockInitialValues({});
    LocalDb.reloadForTest();
    await LocalDb.resetAll();
    await LocalDb.ensure();
    ImportedBooks.resetForTest();
  }

  setUp(() async {
    await blankDevice();
  });

  test('导出的备份带上了书的元数据与正文', () async {
    final book = await seedOne();
    final json = jsonDecode(await DataCompat.exportJson()) as Map<String, dynamic>;

    final imported = json['imported'] as Map<String, dynamic>;
    final meta = (imported['meta'] as List).cast<Map>();
    expect(meta.length, 1);
    expect('${meta.first['id']}', book.id);
    expect('${meta.first['title']}', '测试书');
    final bodies = imported['bodies'] as Map;
    expect(bodies.containsKey(book.id), isTrue);
    expect('${bodies[book.id]}'.contains('第一章'), isTrue);
  });

  test('换机恢复：新设备能读到同一本书、同样的章', () async {
    final book = await seedOne();
    final raw = await DataCompat.exportJson();

    await blankDevice();
    expect(await ImportedBooks.list(), isEmpty);

    final counts = await DataCompat.importJson(raw);
    expect(counts['imported_books'], 1);

    final restored = await ImportedBooks.list();
    expect(restored.length, 1);
    expect(restored.first.id, book.id);
    expect(restored.first.title, '测试书');
    expect(restored.first.chapterCount, 3);
    final chapters = await ImportedBooks.chapters(restored.first.id);
    expect(chapters.map((c) => c.title),
        ['第一章 起头', '第二章 中间', '第三章 收尾']);
    // 恢复出来的书照样能进阅读器（分片 id 与原来一致）
    final chunks = await ImportedBooks.chunksOf(restored.first.work);
    expect(chunks.first['id'], '${book.work}:0-0');
  });

  test('旧备份（没有 imported 节）恢复时保住本机已有的书', () async {
    final book = await seedOne();
    final old = jsonEncode({
      'app': 'xxmz',
      'format': DataCompat.backupFormat,
      'data_schema': 2,
      'docs': <String, dynamic>{},
    });

    await DataCompat.importJson(old);

    final still = await ImportedBooks.find(book.id);
    expect(still, isNotNull, reason: '旧备份不该把本机导入的书清掉');
    expect((await ImportedBooks.chapters(book.id)).length, 3);
  });
}
