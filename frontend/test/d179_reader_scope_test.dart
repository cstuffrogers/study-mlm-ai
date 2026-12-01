// D179：同一部著作被学习路线拆成两章时，原文视图只读本章那几章
//
// 用户实报：「可以全文放入，学习路径上不是分开两部分来学吗？每个部分对应的原文
// 也要分开来。」《大众哲学》整本入库（380 片），但 sec_A_00 只该读第一章、
// sec_A_01 只该读第二～四章。
//
// 这里测三件事：
//   ① `scopeReaderChunks()` 的裁剪口径（按章标题前缀匹配分片出处）；
//   ② 裁不出来时退回整本 —— 宁可多给，不能给读者一页空白；
//   ③ 阅读记录键按范围分开存，且备份/体检仍能认回同一部著作。
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';

Map<String, dynamic> _c(String id, String loc, {int? layer = 1}) => {
      'id': id,
      'text': '$id 的正文',
      'source_location': loc,
      'layer': ?layer,
    };

void main() {
  group('scopeReaderChunks', () {
    final book = [
      _c('CH-DZ-001', '第一章 绪论 第1段'),
      _c('CH-DZ-002', '第一章 绪论 第2段'),
      _c('CH-DZ-023', '第一章 绪论 第23段'),
      _c('CH-DZ-024', '第二章 唯物论 第1段'),
      _c('CH-DZ-246', '第四章 认识论 第90段'),
      _c('CH-DZ-247', '第五章 思想和范畴 第1段'),
    ];

    test('第一章范围只留第一章', () {
      final out = scopeReaderChunks(book, ['第一章']);
      expect(out.map((e) => e['id']),
          ['CH-DZ-001', 'CH-DZ-002', 'CH-DZ-023']);
    });

    test('第二～四章范围留三章，剔除第一章与第五章', () {
      final out = scopeReaderChunks(book, ['第二章', '第三章', '第四章']);
      expect(out.map((e) => e['id']), ['CH-DZ-024', 'CH-DZ-246']);
    });

    test('保持全书顺序，不重排', () {
      final out = scopeReaderChunks(
          [book[4], book[3], book[0]], ['第一章', '第四章']);
      expect(out.map((e) => e['id']), ['CH-DZ-246', 'CH-DZ-001']);
    });

    test('没给范围 = 整本（原著浏览、溯源跳转都走这条）', () {
      expect(scopeReaderChunks(book, const []), book);
    });

    test('一个都没对上就退回整本，不给空白页', () {
      expect(scopeReaderChunks(book, ['第九章']), book);
    });

    test('分片没有出处时不进范围（无法确认属于本章）', () {
      final chunks = [
        _c('CH-DZ-001', '第一章 绪论 第1段'),
        {'id': 'CH-DZ-X', 'text': '无出处', 'layer': 1},
      ];
      expect(scopeReaderChunks(chunks, ['第一章']).map((e) => e['id']),
          ['CH-DZ-001']);
    });

    test('和 readerChunksFrom 串起来用：先按 layer/隐藏筛，再裁范围', () {
      final raw = <dynamic>[
        _c('CH-ME-TH-01-1', '第一章 绪论 第1段', layer: 1),
        {'id': 'CH-ME-TH-01-2', 'text': '副本', 'layer': 1, 'reading_hidden': true},
        _c('CH-DZ-024', '第二章 唯物论 第1段', layer: 1),
      ];
      final out = scopeReaderChunks(readerChunksFrom(raw), ['第一章']);
      expect(out.map((e) => e['id']), ['CH-ME-TH-01-1']);
    });
  });

  group('阅读记录键', () {
    test('整本仍用老键（老用户的进度/笔记不能失联）', () {
      expect(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerLastPage),
          'reader_大众哲学_last');
    });

    test('范围视图用带范围的键，与整本互不覆盖', () {
      final scoped = LocalStoreKeys.readerScoped(
          '大众哲学', 'sec_A_00', LocalStoreKeys.readerLastPage);
      expect(scoped, 'reader_大众哲学@sec_A_00_last');
      expect(scoped,
          isNot(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerLastPage)));
    });

    test('两章各有自己的键', () {
      expect(
          LocalStoreKeys.readerScoped(
              '大众哲学', 'sec_A_00', LocalStoreKeys.readerNotes),
          isNot(LocalStoreKeys.readerScoped(
              '大众哲学', 'sec_A_01', LocalStoreKeys.readerNotes)));
    });

    test('备份/体检认回同一部著作（@ 之后是范围，不是书名）', () {
      expect(
          LocalStoreKeys.readerWorkOf(
              'reader_大众哲学@sec_A_00_last'),
          '大众哲学');
      expect(LocalStoreKeys.readerWorkOf('reader_大众哲学_nt'), '大众哲学');
      expect(LocalStoreKeys.readerWorkOf('off_mastery'), isNull);
    });

    test('所有后缀都能被 readerWorkOf 还原（范围键也不例外）', () {
      for (final s in LocalStoreKeys.readerSuffixes) {
        expect(
            LocalStoreKeys.readerWorkOf(
                LocalStoreKeys.readerScoped('大众哲学', 'sec_A_01', s)),
            '大众哲学',
            reason: '后缀 $s 的范围键还原失败');
      }
    });
  });
}
