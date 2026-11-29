// 原文页「页码跳转」回归测试。
//
// 用户实报两个问题：
//   1. 点击底栏页码进入跳转，很卡；
//   2. 输入指定页面，不能跳转到指定页面。
//
// 这里锁住：点页码 → 弹输入框 → 输入目标页 → 点「跳转」后，
// PageView 必须真正翻到目标页（页码文本与控制器 page 同步更新），
// 且正文确实变化（不是只改页码数字）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'helpers/offline_assets_guard.dart';

const String _work = '大众哲学';

Future<void> _pumpReader(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(1.0),
      ),
      child: MaterialApp(
        theme: AppTheme.build(),
        home: const WorkReaderScreen(work: _work, title: _work),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 底栏页码文本，如 "1 / 42"。
Finder _pageLabel() => find.byWidgetPredicate(
  (w) => w is Text && RegExp(r'^\d+ / \d+$').hasMatch(w.data ?? ''),
);

String _labelText(WidgetTester tester) =>
    (tester.firstWidget(_pageLabel()) as Text).data ?? '';

int _totalFromLabel(String label) =>
    int.tryParse(label.split(' / ').last) ?? -1;

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunks();
  });

  testWidgets('点页码→输入目标页→跳转：页码与控制器都到目标页', (tester) async {
    await _pumpReader(tester);
    await tester.pumpAndSettle();

    expect(_pageLabel(), findsOneWidget, reason: '底栏应显示页码');
    final initText = _labelText(tester);
    final total = _totalFromLabel(initText);
    expect(total, greaterThan(10), reason: '《大众哲学》应有足够页数');

    final target = total ~/ 2; // 跳到中间页（1-based）
    final targetZero = target - 1;

    // 1) 点页码，弹出跳转对话框
    await tester.tap(_pageLabel());
    await tester.pumpAndSettle();
    expect(find.text('跳转到页面'), findsOneWidget, reason: '应弹出跳转对话框');

    // 2) 输入目标页
    await tester.enterText(find.byType(TextField), '$target');
    await tester.pump();

    // 3) 点「跳转」
    await tester.tap(find.text('跳转'));
    await tester.pump(const Duration(milliseconds: 300)); // 250ms 动画
    await tester.pumpAndSettle();

    // 4) 页码文本应更新为目标页
    expect(_labelText(tester), '$target / $total',
        reason: '跳转后页码应显示目标页');

    // 5) PageView 控制器确实停在目标页（0-based）
    final pv = tester.firstWidget(find.byType(PageView)) as PageView;
    final ctrl = pv.controller!;
    expect(ctrl.page?.round(), targetZero,
        reason: 'PageView 控制器应停在目标页（0-based），实际 ${ctrl.page}');
  });

  testWidgets('跳转后当前页正文确实变化（非只改页码）', (tester) async {
    await _pumpReader(tester);
    await tester.pumpAndSettle();

    final initText = _labelText(tester);
    final total = _totalFromLabel(initText);
    final target = total ~/ 2;

    // 第一页正文首段：在 PageView 内找正文 Text，避免命中 AppBar 标题等其它 Text。
    final firstPageHead =
        (tester.firstWidget(find.descendant(
              of: find.byType(PageView), matching: find.byType(Text))
            .first) as Text).data ?? '';
    expect(firstPageHead.isNotEmpty, isTrue);

    await tester.tap(_pageLabel());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '$target');
    await tester.pump();
    await tester.tap(find.text('跳转'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final nowHead =
        (tester.firstWidget(find.descendant(
              of: find.byType(PageView), matching: find.byType(Text))
            .first) as Text).data ?? '';
    expect(nowHead.isNotEmpty, isTrue);
    expect(nowHead, isNot(firstPageHead),
        reason: '跳转后正文应变化，不应还停留在第一页内容');
  });

  testWidgets('翻页不重建 PageView，只重建底栏（卡顿根因修复）', (tester) async {
    await _pumpReader(tester);
    await tester.pumpAndSettle();

    final initText = _labelText(tester);
    final total = _totalFromLabel(initText);
    final target = total ~/ 2;

    // 跳转前记录 PageView widget 与底栏页码 widget 的身份
    final pageViewBefore = tester.firstWidget(find.byType(PageView));
    final labelBefore = tester.firstWidget(_pageLabel());

    await tester.tap(_pageLabel());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '$target');
    await tester.pump();
    await tester.tap(find.text('跳转'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final pageViewAfter = tester.firstWidget(find.byType(PageView));
    final labelAfter = tester.firstWidget(_pageLabel());

    // PageView 不应重建：翻页只更新页码展示态，不应重建含缓存页
    // SelectionArea 的整页树（这正是「很卡」和跳转动画被阻塞的根因）。
    expect(identical(pageViewBefore, pageViewAfter), isTrue,
        reason: '翻页不应重建 PageView（避免重建缓存页的 SelectionArea 造成卡顿）');

    // 底栏应重建并显示新页码（ValueListenableBuilder 生效）
    expect(identical(labelBefore, labelAfter), isFalse,
        reason: '底栏页码应随翻页重建');
    expect((labelAfter as Text).data, '$target / $total');
  });
}
