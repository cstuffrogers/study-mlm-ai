// D184 —— 「条目标明读第几章，点开却是整本书」的前端一侧。
//
// 后端把标题里的章号解析成真实分片区间（`extensions[].scope`）下发；前端要做两件事：
//   1. 阅读器按区间只渲染那几章（序言段没有章标题，所以按首尾 id 切，不按前缀）；
//   2. 卡片上直说「只取第 X 章（N 段）」，别再让人自己找。
//
// 这里同时守住入口：延伸阅读的「阅读原文」必须把 scope 传下去，不然数据修了也没用
// （D183 的教训：数据 — 传输 — 入口 — 渲染，四段缺一不可）。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/utils/extension_hint.dart';

Map<String, dynamic> _chunk(String id, String loc, [String text = '正文']) =>
    <String, dynamic>{'id': id, 'source_location': loc, 'text': text};

void main() {
  group('按首尾 id 裁范围（序言段也能算进来）', () {
    final chunks = <Map<String, dynamic>>[
      _chunk('CH-001', '第1段'),
      _chunk('CH-002', '第2段'),
      _chunk('CH-003', '第一章 阶级社会和国家'),
      _chunk('CH-004', '第一章 阶级社会和国家'),
      _chunk('CH-005', '第二章 国家与革命'),
      _chunk('CH-006', '第五章 国家消亡的经济基础'),
    ];

    test('给了首尾 id 就按区间切，包含没有章标题的序言段', () {
      final got = scopeReaderChunks(chunks, const <String>[],
          firstId: 'CH-001', lastId: 'CH-004');
      expect(got.map((c) => c['id']).toList(),
          <String>['CH-001', 'CH-002', 'CH-003', 'CH-004']);
    });

    test('只切一章时区间就是那几段', () {
      final got = scopeReaderChunks(chunks, const <String>[],
          firstId: 'CH-006', lastId: 'CH-006');
      expect(got.length, 1);
      expect(got.single['id'], 'CH-006');
    });

    test('id 在清单里找不到 → 退回章标题前缀', () {
      final got = scopeReaderChunks(chunks, const <String>['第二章'],
          firstId: 'CH-999', lastId: 'CH-999');
      expect(got.single['id'], 'CH-005');
    });

    test('都没给 = 整本（原有行为不能变）', () {
      expect(scopeReaderChunks(chunks, const <String>[]).length, chunks.length);
    });
  });

  group('卡片文案', () {
    test('定位到章节时说清「只取哪几章、多少段」', () {
      final s = extensionScopeHint(446, 76, '第五章 国家消亡的经济基础');
      expect(s, contains('446 段'));
      expect(s, contains('第五章 国家消亡的经济基础'));
      expect(s, contains('76 段'));
      expect(s, contains('打开即从那里开始'));
    });

    test('没有范围时仍走原来的规模提示', () {
      final s = extensionSizeHint(1221, 359237);
      expect(s, contains('1221 段'));
      expect(s, contains('按小标题往后翻'));
    });

    test('原文没章标题可依时退成「只读哪一章」的定位提示', () {
      final s = extensionLocateHint(105, '第二章');
      expect(s, contains('105 段'));
      expect(s, contains('只读第二章'));
      // D185：阅读器没有全文搜索，提示不许承诺一个不存在的按钮。
      expect(s, contains('逐段往后翻'));
      expect(s, isNot(contains('搜索')));
    });
  });

  group('离线包里的范围字段', () {
    test('sec_C_01《国家与革命》第五章 = 78 段，且首尾 id 都在该书分片里', () {
      final dir = Directory('assets/offline/sections');
      final sec = jsonDecode(
              File('${dir.path}/sec_C_01.json').readAsStringSync())
          .cast<String, dynamic>();
      final exts = (sec['extensions'] as List).cast<Map>();
      final hit = exts
          .map((e) => e.cast<String, dynamic>())
          .firstWhere((e) => '${e['title']}'.contains('国家与革命》第五章'));
      final scope = (hit['scope'] as Map).cast<String, dynamic>();
      expect(scope['chunk_count'], 78);
      expect(scope['first_chunk_id'], 'CH-GJGM-302');
      expect(scope['last_chunk_id'], 'CH-GJGM-379');
      expect((scope['chapters'] as List), <String>['第五章']);
      expect('${scope['label']}', contains('第五章'));
    });

    test('《资本论》第十一至十三章只取 394 段（全书 1332 段）', () {
      final sec = jsonDecode(
              File('assets/offline/sections/sec_A_08.json').readAsStringSync())
          .cast<String, dynamic>();
      final exts = (sec['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>());
      final hit = exts.firstWhere((e) => '${e['title']}'.contains('第十一至十三章'));
      final scope = (hit['scope'] as Map).cast<String, dynamic>();
      expect(scope['chunk_count'], 394);
      expect(hit['local_work_chunks'], greaterThan(394));
    });

    test('《哲学笔记》两张摘要卡只各取一段节选，不再打开整本 300 段', () {
      final sec = jsonDecode(
              File('assets/offline/sections/sec_A_15.json').readAsStringSync())
          .cast<String, dynamic>();
      final exts = (sec['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .where((e) => '${e['title']}'.contains('哲学笔记'))
          .toList();
      expect(exts.length, 2);
      final got = exts.map((e) {
        final s = (e['scope'] as Map).cast<String, dynamic>();
        return '${s['first_chunk_id']}-${s['last_chunk_id']}:${s['chunk_count']}';
      }).toList();
      expect(got, <String>[
        'CH-ZXBJ-097-CH-ZXBJ-104:8',
        'CH-ZXBJ-053-CH-ZXBJ-063:11',
      ]);
      for (final e in exts) {
        expect(e['local_work'], '哲学笔记');
        expect((e['scope'] as Map)['chunk_count'] as int,
            lessThan(e['local_work_chunks'] as int));
      }
    });

    test('艾思奇教科书按相关章取范围：sec_A_15 只取第八、九章，sec_A_10 只取第七章', () {
      final sec15 = jsonDecode(
              File('assets/offline/sections/sec_A_15.json').readAsStringSync())
          .cast<String, dynamic>();
      final e15 = (sec15['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .firstWhere((e) => '${e['title']}'.contains('辩证唯物主义历史唯物主义'));
      expect(e15['local_work'], '辩证唯物主义历史唯物主义（艾思奇）');
      expect(e15['local_work_chunks'], greaterThan(62));
      final s15 = (e15['scope'] as Map).cast<String, dynamic>();
      expect(s15['chunk_count'], 62);
      expect(s15['first_chunk_id'], 'CH-DZJX-196');
      expect(s15['last_chunk_id'], 'CH-DZJX-257');
      expect(s15['chapters'], <String>['第八章', '第九章']);
      expect('${s15['label']}', contains('第八章'));

      final sec10 = jsonDecode(
              File('assets/offline/sections/sec_A_10.json').readAsStringSync())
          .cast<String, dynamic>();
      final e10 = (sec10['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .firstWhere((e) => '${e['title']}'.contains('辩证唯物主义历史唯物主义'));
      expect(e10['local_work'], '辩证唯物主义历史唯物主义（艾思奇）');
      expect(e10['local_work_chunks'], greaterThan(27));
      final s10 = (e10['scope'] as Map).cast<String, dynamic>();
      expect(s10['chunk_count'], 27);
      expect(s10['first_chunk_id'], 'CH-DZJX-169');
      expect(s10['last_chunk_id'], 'CH-DZJX-195');
      expect(s10['chapters'], <String>['第七章']);
    });

    test('没有章标题可解析的节选本，后台用显式分片区间给出范围', () {
      // D300：费尔巴哈论分片 source_location 全是「第 N 段」，标题写第二章
      // 解析不出章边界；改由 EXTENSION_EXCERPTS 显式给 CH-FEBH-025..048。
      final sec = jsonDecode(
              File('assets/offline/sections/sec_A_00.json').readAsStringSync())
          .cast<String, dynamic>();
      final exts = (sec['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>());
      final hit = exts.firstWhere(
          (e) => '${e['title']}'.contains('费尔巴哈和德国古典哲学的终结'));
      final scope = (hit['scope'] as Map).cast<String, dynamic>();
      expect(scope['chunk_count'], 24);
      expect(scope['first_chunk_id'], 'CH-FEBH-025');
      expect(scope['last_chunk_id'], 'CH-FEBH-048');
      expect('${scope['label']}', contains('第二章'));
      expect(hit['locate_hint'], isNull);
    });

    test('第 1 批大体量条目按篇/章取区间，李达节选本标明实际收录范围', () {
      final sec8 = jsonDecode(
              File('assets/offline/sections/sec_A_08.json').readAsStringSync())
          .cast<String, dynamic>();
      final exts8 = (sec8['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      final cap2 = exts8.firstWhere((e) => '${e['title']}'.contains('资本论》第二卷'));
      final s2 = (cap2['scope'] as Map).cast<String, dynamic>();
      expect(s2['chunk_count'], 498);
      expect(s2['first_chunk_id'], 'CH-ZBL2-090');
      expect(s2['last_chunk_id'], 'CH-ZBL2-587');
      final cap3 = exts8.firstWhere((e) => '${e['title']}'.contains('资本论》第三卷'));
      final s3 = (cap3['scope'] as Map).cast<String, dynamic>();
      expect(s3['chunk_count'], 179);
      expect(s3['first_chunk_id'], 'CH-ZBL3-063');
      expect(s3['last_chunk_id'], 'CH-ZBL3-241');
      final sv = exts8.firstWhere((e) => '${e['title']}'.contains('剩余价值理论'));
      final svScope = (sv['scope'] as Map).cast<String, dynamic>();
      expect(svScope['chunk_count'], 598);
      expect(svScope['first_chunk_id'], 'CH-SYZ-181');
      expect(svScope['last_chunk_id'], 'CH-SYZ-778');

      final sec14 = jsonDecode(
              File('assets/offline/sections/sec_A_14.json').readAsStringSync())
          .cast<String, dynamic>();
      final yyl = (sec14['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .firstWhere((e) => '${e['title']}'.contains('论一元论历史观的发展'));
      final yylScope = (yyl['scope'] as Map).cast<String, dynamic>();
      expect(yylScope['chunk_count'], 347);
      expect(yylScope['first_chunk_id'], 'CH-YYL-151');
      expect(yylScope['last_chunk_id'], 'CH-YYL-497');

      final sec13 = jsonDecode(
              File('assets/offline/sections/sec_A_13.json').readAsStringSync())
          .cast<String, dynamic>();
      final lida = (sec13['extensions'] as List)
          .map((e) => (e as Map).cast<String, dynamic>())
          .firstWhere((e) => '${e['title']}'.contains('唯物辩证法大纲'));
      expect(lida['title'], '《唯物辩证法大纲》（节选）');
      expect('${lida['caution']}', contains('仅收第四篇'));
      expect(lida['scope'], isNull);
    });
  });

  group('入口不许退回整本（源码防回退）', () {
    test('延伸阅读「阅读原文」把 scope 的三个字段都传下去', () {
      final src = File('lib/screens/chapter_guide_screen.dart').readAsStringSync();
      expect(src, contains("m['scope']"));
      expect(src, contains('scopeFirstId: extFirst'));
      expect(src, contains('scopeLastId: extLast'));
      expect(src, contains("scopeKey: extScopeChunks > 0"));
      // 折叠区要明说是备选，不能让人读成必读清单
      expect(src, contains('备选阅读，按需再看'));
    });

    test('阅读器支持 id 区间（否则序言段会被章标题切掉）', () {
      final src = File('lib/screens/work_reader_screen.dart').readAsStringSync();
      expect(src, contains('this.scopeFirstId'));
      expect(src, contains('this.scopeLastId'));
      expect(src, contains('firstId: widget.scopeFirstId'));
    });

    test('卡片三种提示有优先级：范围 > 定位词 > 规模', () {
      final src = File('lib/screens/chapter_guide_screen.dart').readAsStringSync();
      final iScope = src.indexOf('extensionScopeHint(');
      final iLocate = src.indexOf('extensionLocateHint(');
      final iSize = src.indexOf('extensionSizeHint(');
      expect(iScope, greaterThan(0));
      expect(iLocate, greaterThan(iScope));
      expect(iSize, greaterThan(iLocate));
    });
  });
}
