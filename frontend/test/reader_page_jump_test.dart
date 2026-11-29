// 原文页「页码跳转」回归测试。
//
// 用户实报两个问题：
//   1. 点击底栏页码进入跳转，很卡；
//   2. 输入指定页面，不能跳转到指定页面。
//
// 这里锁住：点页码 → 弹输入框 → 输入目标页 → 点「跳转」后，
// PageView 必须真正翻到目标页（页码文本与控制器 page 同步更新），
// 且正文确实变化（不是只改页码数字）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'helpers/offline_assets_guard.dart';

const String _work = '大众哲学';

String readFile(String p) => File(p).readAsStringSync();

/// 从 [from] 截到 [to] 的源码片段（[to] 不存在时截到文件尾）。
String slice(String src, String from, String to) {
  final i = src.indexOf(from);
  expect(i, greaterThan(-1), reason: '找不到锚点：$from');
  final j = src.indexOf(to, i);
  return j < 0 ? src.substring(i) : src.substring(i, j);
}

Future<void> _pumpReader(
  WidgetTester tester, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 24),
        viewInsets: viewInsets,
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
  // 页码格式：无空格（1/624）。带空格会宽 36px，360dp 手机上被 FittedBox 压小。
  (w) => w is Text && RegExp(r'^\d+/\d+$').hasMatch(w.data ?? ''),
);

String _labelText(WidgetTester tester) =>
    (tester.firstWidget(_pageLabel()) as Text).data ?? '';

int _totalFromLabel(String label) =>
    int.tryParse(label.split('/').last) ?? -1;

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
    expect(_labelText(tester), '$target/$total',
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
    expect((labelAfter as Text).data, '$target/$total');
  });

  testWidgets('键盘弹收不改变分页总数，输 200 页能跳到 200 页', (tester) async {
    // 用户实报：输 200 只跳到 163。根因是 Scaffold 设了
    // resizeToAvoidBottomInset: false 后，分页尺寸却又把键盘高度加回去，
    // 键盘一弹 → 分页高度凭空变大 → 整本重新分页 → 总页数骤减。
    await _pumpReader(tester);
    final total = _totalFromLabel(_labelText(tester));
    expect(total, greaterThan(250), reason: '《大众哲学》应有足够页数用于本用例');

    // 模拟键盘弹出
    await _pumpReader(tester, viewInsets: const EdgeInsets.only(bottom: 320));
    await tester.pumpAndSettle();
    expect(_totalFromLabel(_labelText(tester)), total,
        reason: '键盘弹出不应触发重新分页（总页数变化会让已输入的页码被截断）');

    // 模拟键盘收起
    await _pumpReader(tester);
    await tester.pumpAndSettle();
    expect(_totalFromLabel(_labelText(tester)), total, reason: '键盘收起也不应重新分页');

    // 键盘弹收之后，跳 200 页仍然能到 200
    await tester.tap(_pageLabel());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '200');
    await tester.pump();
    await tester.tap(find.text('跳转'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(_labelText(tester), '200/$total',
        reason: '输入 200 就必须到 200，不能被截断');
  });

  testWidgets('跨页跳转不沿途构建中间页（jumpToPage 而非 animateToPage）', (tester) async {
    // 用户实报：点页码跳页很卡。animateToPage 跳 100 页会沿途构建 100 页
    // （每页 RepaintBoundary + SelectionArea）。这里钉住「远距离跳转走
    // jumpToPage」。
    final src = readFile('lib/screens/work_reader_screen.dart');
    final body = slice(src, 'Future<void> _goto(int page)', 'void _setFont');
    expect(body, contains('jumpToPage'),
        reason: '跨页跳转必须直接 jumpToPage，不能逐页动画构建');
    expect(body, contains('animateToPage'), reason: '小幅翻页仍保留动画');
  });

  test('选区浮窗展示态必须写入 _selN（否则浮窗永远不出现）', () {
    // 用户实报：原文页面释义副框没了。根因是重构时 _onSelectionChanged
    // 只 setState 了 _selected，没有写 _selN，监听 _selN 的浮窗永远读到空串。
    final src = readFile('lib/screens/work_reader_screen.dart');
    final body = slice(src, 'void _onSelectionChanged(SelectedContent? sel)', '@override');
    expect(body, contains('_selN.value = t'),
        reason: '选区变化必须同步到 _selN，否则浮窗不显示');
    expect(body, contains("_selN.value = ''"),
        reason: '选区清空也必须同步到 _selN，否则浮窗不收起');
    expect(body, isNot(contains('setState(() => _selected')),
        reason: '选区变化不得用 setState 重建整页（连带 PageView 重绘 = 卡顿）');
  });

  test('底栏在正文未就绪时也占位（高度恒定，避免重新分页）', () {
    // 「无底栏 → 有底栏」会让 body 高度变矮，触发整本重新分页、页码全变。
    final src = readFile('lib/screens/work_reader_screen.dart');
    expect(src, contains('_BottomBarPlaceholder()'),
        reason: '底栏必须始终占位，不能因为 _doc == null 就返回 null');
    final nav = slice(src, 'bottomNavigationBar:', '/// 连续朗读进行中的状态位');
    expect(nav, isNot(contains('? null')),
        reason: 'bottomNavigationBar 不得返回 null（会改变 body 高度）');
  });
}
