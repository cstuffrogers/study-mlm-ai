// 导入书籍的本机存储门禁：增 / 删 / 查 / 改，以及「喂给阅读器」的分片视图。
//
// 几条用户会踩到的线：
//   · 同一本书导第二遍 → 要挡住（正文指纹），否则列表里两本一模一样的书；
//   · 删书 → 正文、元数据、挂在 `imp:<id>` 上的阅读记录一起清掉，
//     否则笔记汇总页会出现点不进去的死条目；
//   · 分片 id 稳定（`imp:<id>:<章>-<段>`）→ 改书名不影响笔记/书签；
//   · 坏文件 → 给用户看得懂的话，不是一串异常栈。
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/services/book_import/book_toc.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';

import 'helpers/book_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    ImportedBooks.resetForTest();
  });

  Future<ImportedBook> importPlain({String name = '测试书.txt'}) =>
      ImportedBooks.importBytes(bytes: plainBookBytes(), fileName: name);

  group('导入', () {
    test('导入后能查到：书名、章数、字数、著作键', () async {
      final book = await importPlain();
      expect(book.title, '测试书');
      expect(book.chapterCount, 3);
      expect(book.charCount, greaterThan(20));
      expect(book.format, 'txt');
      expect(book.work, '${LocalStoreKeys.importedWorkPrefix}${book.id}');

      final all = await ImportedBooks.list();
      expect(all.map((b) => b.id), [book.id]);
      expect((await ImportedBooks.find(book.id))!.title, '测试书');
      expect((await ImportedBooks.findByWork(book.work))!.id, book.id);
    });

    test('书名从文件名里猜（去扩展名和常见后缀）', () {
      expect(ImportedBooks.titleFromFileName('论持久战.docx'), '论持久战');
      expect(ImportedBooks.titleFromFileName('资本论（第一卷）.EPUB'), '资本论（第一卷）');
    });

    test('同一本书导第二遍被挡住，并说清是重复', () async {
      await importPlain();
      expect(
        () => importPlain(name: '测试书-副本.txt'),
        throwsA(predicate((e) =>
            e is BookImportException && e.message.contains('已经'))),
      );
      expect((await ImportedBooks.list()).length, 1);
    });

    test('不支持的格式给出可导入清单', () async {
      expect(
        () => ImportedBooks.importBytes(
            bytes: plainBookBytes(), fileName: '某书.rtf'),
        throwsA(predicate((e) =>
            e is BookImportException && e.message.contains('.epub'))),
      );
    });

    test('没有扩展名 → 「认不出格式」而不是崩', () async {
      expect(
        () => ImportedBooks.importBytes(
            bytes: plainBookBytes(), fileName: '没有点点'),
        throwsA(isA<BookImportException>()),
      );
    });

    test('PDF 抽不出文字时，提示改成「能复制文字的那种」', () async {
      final scanned = <int>[...'%PDF-1.4\n'.codeUnits, 10];
      expect(
        () => ImportedBooks.importBytes(
            bytes: Uint8List.fromList(scanned), fileName: '扫描版.pdf'),
        throwsA(predicate((e) =>
            e is BookImportException && e.message.contains('复制'))),
      );
    });
  });

  group('查 / 改', () {
    test('改书名与作者只动元数据，章数不变', () async {
      final book = await importPlain();
      final updated = await ImportedBooks.update(book.id,
          title: '新书名', author: '某作者');
      expect(updated.title, '新书名');
      expect(updated.author, '某作者');
      expect(updated.chapterCount, book.chapterCount);
      // 正文还在
      expect((await ImportedBooks.chapters(book.id)).length, 3);
    });

    test('空书名不覆盖原标题', () async {
      final book = await importPlain();
      final updated = await ImportedBooks.update(book.id, title: '   ');
      expect(updated.title, '测试书');
    });

    test('改一本不存在的书 → 提示已不在', () async {
      expect(
        () => ImportedBooks.update('不存在的id', title: 'x'),
        throwsA(isA<BookImportException>()),
      );
    });
  });

  group('删', () {
    test('删书连带清正文、元数据、阅读记录', () async {
      final book = await importPlain();
      final prefs = await SharedPreferences.getInstance();
      // 模拟读过：进度 + 一条笔记
      await prefs.setString(
          '${LocalStoreKeys.readerPrefix}${book.work}_fs', '{"chunk":0}');
      await prefs.setString(
          '${LocalStoreKeys.readerPrefix}${book.work}_nt', '[]');

      await ImportedBooks.remove(book.id);

      expect(await ImportedBooks.list(), isEmpty);
      expect(await ImportedBooks.chapters(book.id), isEmpty);
      expect(prefs.getString('${LocalStoreKeys.importedBodyPrefix}${book.id}'),
          isNull);
      expect(prefs.getKeys().where((k) => k.contains(book.id)), isEmpty);
    });

    test('删不存在的书不抛错（幂等）', () async {
      await ImportedBooks.remove('没有这个');
    });
  });

  group('阅读器视图', () {
    test('每章逐段一个分片，id 稳定、字段够阅读器用', () async {
      final book = await importPlain();
      final chunks = await ImportedBooks.chunksOf(book.work);
      expect(chunks, isNotEmpty);
      expect(chunks.first['id'], '${book.work}:0-0');
      expect(chunks.first['work'], book.work);
      expect(chunks.first['work_name'], '测试书');
      expect(chunks.first['is_imported'], true);
      expect(chunks.first['reading_hidden'], false);
      expect(chunks.first['section'], '第一章 起头');
      expect(chunks.first['text'], isNotEmpty);
      // 章节顺序与章标题都在
      final sections = chunks.map((c) => c['section']).toSet().toList();
      expect(sections, ['第一章 起头', '第二章 中间', '第三章 收尾']);
    });

    test('单段能按 id 取回；坏 id 返回 null', () async {
      final book = await importPlain();
      final chunk = await ImportedBooks.chunk('${book.work}:1-0');
      expect(chunk, isNotNull);
      expect(chunk!['text'], isNotEmpty);
      expect(await ImportedBooks.chunk('${book.work}:9-9'), isNull);
      expect(await ImportedBooks.chunk('乱写的'), isNull);
    });

    test('书被删后按著作键取分片 → 空（路由层据此回 404）', () async {
      final book = await importPlain();
      await ImportedBooks.remove(book.id);
      expect(await ImportedBooks.chunksOf(book.work), isEmpty);
    });

    test('段落总数等于各章段落之和', () async {
      final book = await importPlain();
      final chapters = await ImportedBooks.chapters(book.id);
      final total =
          chapters.fold<int>(0, (s, c) => s + BookToc.paragraphs(c.text).length);
      expect(await ImportedBooks.paragraphCount(book.id), total);
    });
  });
}


