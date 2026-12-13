// D267：《大众哲学》补节标题——阅读页要真的看得见节名。
//
// 后端只把节名写进出处（`source_location` + `section`），正文一字不改、分片
// id 不动；所以「看得见」这件事必须由前端做：
//   · `ReaderPaginator` 分页时先给标题行留出高度（留了不留高 → 每页溢出）；
//   · 阅读页在「这一节第一段」上方把节名画出来（样式与测量必须同一份）。
//
// 本文件钉四件事：
//   ① 分页器：传 headings 时标题落在对应页的 headingParas 里，且不丢一个字；
//   ② 分页器：不传 headings 时行为与以前完全一致（老测试/老调用零变化）；
//   ③ 阅读页：定位到「二十 七十二变」那一节，节标题真的画出来了、页面不溢出；
//   ④ 不重复：正文首行本来就是节名的分片，不再在段上加一遍标题。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/reader_paginator.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

const _work = '大众哲学';
const _sec20Id = 'CH-DZ-306'; // 节二十「七十二变」正文第一片（节标题 CH-DZ-305 单独成片）
const _sec20Head = '二十 七十二变 ——现象和本质';
const _sec18Head = '十八 再谈一次卖樱桃的事 ——思想的秘密'; // 正文首行自带节名

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('分页器', () {
    const style = TextStyle(fontSize: 17, height: 1.7);
    const headStyle = TextStyle(fontSize: 19, height: 1.4, fontWeight: FontWeight.w700);
    final paras = List<String>.generate(
        40, (i) => '第$i段${'这是正文内容，用来把段落撑到两三行以上。' * 3}');

    test('传 headings：标题记在段落开始的页上，正文一字不丢', () {
      final doc = ReaderPaginator.paginate(
        paragraphs: paras,
        width: 340,
        height: 560,
        style: style,
        headings: const {0: '一 开篇', 12: '二 中段'},
        headingStyle: headStyle,
      );
      final flat = doc.pages.map((p) => p.text).join().replaceAll('\n', '');
      expect(flat.replaceAll('\n', ''), paras.join().replaceAll('\n', ''));
      final withHead = doc.pages.where((p) => p.headingParas.isNotEmpty).toList();
      expect(withHead.length, 2);
      // 标题必须落在「那一段第一次出现的那一页」（页首可能是上一段的续行）
      for (final i in const [0, 12]) {
        final firstPage = doc.pages.indexWhere((p) => p.paraIndexes.contains(i));
        expect(firstPage, isNot(-1));
        expect(doc.pages[firstPage].headingParas, contains(i));
      }
      expect(withHead.map((p) => p.headingParas.single).toSet(), {0, 12});
    });

    test('不传 headings：行为与旧版一致（不占标题高度、无标题页）', () {
      final doc = ReaderPaginator.paginate(
          paragraphs: paras, width: 340, height: 560, style: style);
      expect(doc.pages.every((p) => p.headingParas.isEmpty), isTrue);
    });

    test('标题占了高度：同一份文本，带标题时分页数不少于不带', () {
      final plain = ReaderPaginator.paginate(
          paragraphs: paras, width: 340, height: 560, style: style);
      final headed = ReaderPaginator.paginate(
        paragraphs: paras,
        width: 340,
        height: 560,
        style: style,
        // 每段都当新一节：40 个标题，一定撑出更多页
        headings: {for (var i = 0; i < paras.length; i++) i: '节 $i'},
        headingStyle: headStyle,
      );
      expect(headed.pages.length, greaterThan(plain.pages.length));
    });
  });

  group('阅读页', () {
    if (skipWithoutOfflineAssets()) return;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await LocalDb.ensure();
      await OfflineContent.ensureMeta();
      await OfflineContent.ensureChunksForWork(_work);
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await LocalDb.resetAll();
      await LocalDb.ensure();
    });

    Future<void> pump(WidgetTester tester, {String? focus}) async {
      tester.view.physicalSize = const Size(360, 640) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(),
            home: WorkReaderScreen(work: _work, title: _work, focusChunkId: focus),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    testWidgets('跳到「二十 七十二变」：节标题画出来，页面不溢出', (tester) async {
      await pump(tester, focus: _sec20Id);
      expect(tester.takeException(), isNull, reason: '节标题留了高度，页面不该溢出');
      expect(find.text(_sec20Head), findsOneWidget);
    });

    testWidgets('标题独立成片：跳到它只画一次标题，不与正文重复', (tester) async {
      await pump(tester, focus: 'CH-DZ-268');
      expect(tester.takeException(), isNull);
      expect(find.text(_sec18Head), findsOneWidget);
    });
  });
}
