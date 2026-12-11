// D278：原文阅读页顶部的「查找 / 定位」（Word 式搜索）。
//
// 用户需求原话：「在原文页面顶上增加一个搜索定位功能，跟 word 中的搜索功能类似。」
// 与 D256 下线的「全书 22,374 段离线检索」不是一回事：那套要先导出 16.9 MB 语料 +
// 1.1 MB 定位表、跨著作扫命中列表；这里是「当前这本书、已加载进内存的段落」里查，零资产。
//
// 这个门禁负责挡四类回归：
//   1. 纯函数口径：大小写、段内多处命中、跨段顺序、命中上限；
//   2. 打开查找条**不能**改变排版（AppBar 不许变高 → 页码不许变）；
//   3. 命中要真的染底（只染底、不占行高），关掉后全部消失；
//   4. 窄屏 + 系统字号放大时不溢出（AppBar 只剩三个图标位 + 计数）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

/// 与 [ReaderFindHit] 同口径的期望值：段落 + 段内区间。
List<String> _fmt(List<ReaderFindHit> hits) =>
    hits.map((h) => '${h.para}:${h.start}-${h.end}').toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('readerFindHits（纯函数）', () {
    test('空关键词 / 空正文：没有命中', () {
      expect(readerFindHits(const ['哲学并不神秘'], ''), isEmpty);
      expect(readerFindHits(const ['哲学并不神秘'], '   '), isEmpty);
      expect(readerFindHits(const [], '哲学'), isEmpty);
    });

    test('同一段里多处命中：按段内偏移升序，区间互不重叠', () {
      final hits = readerFindHits(const ['哲学啊哲学'], '哲学');
      expect(_fmt(hits), ['0:0-2', '0:3-5']);
    });

    test('多段命中：段落升序在前、偏移升序在后', () {
      final hits = readerFindHits(const ['甲哲学', '乙', '丙哲学丁哲学'], '哲学');
      expect(_fmt(hits), ['0:1-3', '2:1-3', '2:4-6']);
    });

    test('拉丁文不区分大小写，命中的区间仍按原文下标', () {
      final hits = readerFindHits(const ['Capital 与 capital'], 'CAPITAL');
      expect(hits.length, 2);
      expect(hits.first.start, 0);
      expect(hits.first.end, 7);
      expect(hits.last.start, 10);
    });

    test('关键词带首尾空白时按去空白后的词找', () {
      final hits = readerFindHits(const ['哲学的贫困'], '  哲学  ');
      expect(hits.length, 1);
      expect(hits.first.start, 0);
    });

    test('命中上限：够上限就停，不会把整本书扫完', () {
      final hits = readerFindHits(['哲' * 40], '哲', max: 7);
      expect(hits.length, 7);
      expect(hits.last.start, 6);
    });

    test('max <= 0 时直接不找（避免除以零式的空转）', () {
      expect(readerFindHits(const ['哲学'], '哲学', max: 0), isEmpty);
    });
  });

  group('阅读器里的查找', () {
    if (skipWithoutOfflineAssets()) return;

    const work = '大众哲学';
    late String midPara;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await LocalDb.ensure();
      await OfflineContent.ensureMeta();
      await OfflineContent.ensureChunksForWork(work);
      final chunks = OfflineContent.chunksOfWorkView(work);
      expect(chunks, isNotEmpty);
      // 取中段的第一行前 8 字：既验证「跳过去」，又不是一进页面就看到的文字。
      final text = '${chunks[chunks.length ~/ 2]['text'] ?? ''}'
          .replaceAll('\r', '')
          .split('\n')
          .first
          .trim();
      expect(text.length, greaterThan(8));
      midPara = text.substring(0, 8);
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await LocalDb.resetAll();
      await LocalDb.ensure();
    });

    Future<void> pumpReader(WidgetTester tester,
        {Size screen = const Size(360, 640), double textScale = 1.0}) async {
      tester.view.physicalSize = screen * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChatService()),
            ChangeNotifierProvider(create: (_) => SyncController()),
          ],
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: MaterialApp(
              theme: AppTheme.build(),
              home: const WorkReaderScreen(work: work, title: work),
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    /// 底栏页码（fontSize 18 / w800 那一个 Text）：用来断言「排版没变」。
    String? pageLabel(WidgetTester tester) {
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        final st = t.style;
        if (st != null &&
            st.fontSize == 18 &&
            st.fontWeight == FontWeight.w800) {
          return t.data;
        }
      }
      return null;
    }

    /// 页面里所有「查找染底」的片段数：底色只许是这两种（见 _AnnotatedPage）。
    int highlightedSpans(WidgetTester tester) {
      const wantHit = Color(0x3DFFC940);
      const wantActive = Color(0xA6FFB300);
      var n = 0;
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        var found = 0;
        void walk(InlineSpan span) {
          if (span is TextSpan) {
            final c = span.style?.backgroundColor;
            if (c == wantHit || c == wantActive) found++;
            for (final child in span.children ?? const <InlineSpan>[]) {
              walk(child);
            }
          }
        }

        walk(rich.text);
        n += found;
      }
      return n;
    }

    /// 查找条上的「当前/总数」计数（fontSize 11.5 的那个 Text）。
    String? findLabel(WidgetTester tester) {
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        final d = t.data;
        // 未定位时是「共 N 处」，定位后是「k/N」（D282）
        if (d != null &&
            (RegExp(r'^\d+/\d+$').hasMatch(d) ||
                RegExp(r'^共 \d+ 处$').hasMatch(d)) &&
            t.style?.fontSize == 11.5) {
          return d;
        }
      }
      return null;
    }

    Future<void> openFind(WidgetTester tester) async {
      await tester.tap(find.byTooltip('在本书中查找'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byTooltip('关闭查找'), findsOneWidget);
      expect(find.text('在本书中查找'), findsOneWidget);
    }

    Future<void> typeFind(WidgetTester tester, String q) async {
      await tester.enterText(find.byType(TextField), q);
      // 防抖 180ms + 跳页动画
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pump(const Duration(milliseconds: 320));
    }

    testWidgets('打开查找条不改变排版（页码与底栏文案一个不差）', (tester) async {
      await pumpReader(tester);
      final before = pageLabel(tester);
      expect(before, isNotNull);

      await openFind(tester);

      expect(tester.takeException(), isNull);
      expect(pageLabel(tester), before, reason: '查找条不许把 body 挤小（AppBar 高度必须不变）');
    });

    testWidgets('输入关键词：只报总数、不跳页，关掉后底色全部消失', (tester) async {
      await pumpReader(tester);
      final before = pageLabel(tester);
      await openFind(tester);

      await typeFind(tester, '哲学');
      expect(tester.takeException(), isNull);

      // D282：搜完停在原地（不再被拽回本书第一处），只显示总数。
      expect(findLabel(tester), matches(RegExp(r'^共 \d+ 处$')),
          reason: '没定位时只报总数');
      expect(pageLabel(tester), before, reason: '搜索本身不许跳页');

      // 按「下一处」才走动；落到的那一页要真有底色。
      await tester.tap(find.byTooltip('下一处（回车）'));
      await tester.pump(const Duration(milliseconds: 320));
      expect(findLabel(tester), matches(RegExp(r'^\d+/\d+$')));
      expect(highlightedSpans(tester), greaterThan(0), reason: '命中处要染底');

      await tester.tap(find.byTooltip('关闭查找'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(TextField), findsNothing);
      expect(highlightedSpans(tester), 0, reason: '关掉查找后不许留底色');
      expect(tester.takeException(), isNull);
    });

    testWidgets('下一处 / 上一处：相对走动，计数跟着走', (tester) async {
      await pumpReader(tester);
      await openFind(tester);
      await typeFind(tester, '哲学');

      // 第一次按箭头：从当前页往后找第一处（不是固定第 1 处）。
      await tester.tap(find.byTooltip('下一处（回车）'));
      await tester.pump(const Duration(milliseconds: 320));
      final a = findLabel(tester);
      expect(a, isNotNull, reason: '定位后要显示 k/N');
      expect(a, matches(RegExp(r'^\d+/\d+$')));
      final total = int.parse(a!.split('/').last);
      expect(total, greaterThan(1));

      await tester.tap(find.byTooltip('下一处（回车）'));
      await tester.pump(const Duration(milliseconds: 320));
      final b = findLabel(tester);
      expect(b, isNot(a), reason: '再按下一处要前进一处');

      await tester.tap(find.byTooltip('上一处（Shift+回车）'));
      await tester.pump(const Duration(milliseconds: 320));
      expect(findLabel(tester), a, reason: '上一处要回到刚才那一处');
      expect(tester.takeException(), isNull);
    });

    testWidgets('扫不到的词：明确说「无匹配」，不跳页不报错', (tester) async {
      await pumpReader(tester);
      final before = pageLabel(tester);
      await openFind(tester);
      await typeFind(tester, '这句话在书里绝对找不到的钉钉钉');

      expect(find.text('无匹配'), findsOneWidget);
      expect(pageLabel(tester), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('命中在书的中段：搜索不跳页，按箭头才把页码带过去', (tester) async {
      await pumpReader(tester);
      final before = pageLabel(tester);
      expect(before, startsWith('1/'));

      await openFind(tester);
      await typeFind(tester, midPara);

      expect(findLabel(tester), startsWith('共 '), reason: '只报总数');
      expect(pageLabel(tester), before, reason: '搜索本身不许跳页');

      await tester.tap(find.byTooltip('下一处（回车）'));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump(const Duration(milliseconds: 320));
      expect(pageLabel(tester), isNot(startsWith('1/')),
          reason: '中段的命中必须把页码带到后面去');
      expect(highlightedSpans(tester), greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏 320dp + 字号 1.5 倍：查找条与动作位都不溢出', (tester) async {
      await pumpReader(tester, screen: const Size(320, 568), textScale: 1.5);
      await openFind(tester);
      await typeFind(tester, '哲学');

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('关闭查找'), findsOneWidget);
    });
  });
}
