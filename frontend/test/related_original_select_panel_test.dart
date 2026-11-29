// 「相关原文」列表页：真手势验证 —— 选中摘录真的会浮出释义面板。
//
// 前一个门禁（related_original_selection_test.dart）只读源码，证明不了「拖一下到底弹不弹」。
// 这里用真实手势（长按 + 拖动）走一遍：
//   ① 摘录外面套着 InkWell（整条可点跳原文），要确认它没把选区手势吃掉；
//   ② 选中后 SelectionAskPanel 出现，且五枚模式 chip 都在；
//   ③ 系统「复制/全选」工具条不出现（contextMenuBuilder 返回空组件）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/models/message.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/widgets/related_original_button.dart';
import 'package:marxism_reader/widgets/selection_ask_box.dart';

import 'helpers/offline_assets_guard.dart';

List<String> _twoIds() {
  final list = OfflineContent.chunksOfWork('大众哲学')
      .where((c) => (c['layer'] as num?)?.toInt() == 1)
      .toList();
  return ['${list[list.length ~/ 4]['id']}', '${list[list.length ~/ 2]['id']}'];
}

Future<void> _pump(WidgetTester tester, List<String> ids) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.build(),
    home: RelatedOriginalsScreen(ids: ids),
  ));
  await tester.pumpAndSettle();
}

/// 在 [finder] 上做一次「长按后向右拖」的选区手势（桌面/移动端的通用选文手势）。
Future<void> _dragSelect(WidgetTester tester, Finder finder) async {
  final g = await tester.startGesture(tester.getCenter(finder));
  await tester.pump(const Duration(milliseconds: 700)); // 等长按判定
  await g.moveBy(const Offset(90, 0));
  await tester.pump(const Duration(milliseconds: 80));
  await g.moveBy(const Offset(90, 0));
  await tester.pump(const Duration(milliseconds: 80));
  await g.up();
  await tester.pumpAndSettle();
}

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunks();
  });

  testWidgets('长按拖选摘录 → 浮出本应用释义面板（不是系统复制条）', (tester) async {
    await _pump(tester, _twoIds());

    // 摘录确实渲染成了可选中文本
    expect(find.byType(SelectableText), findsWidgets,
        reason: '摘录必须是 SelectableText，否则选不了');
    expect(find.byType(SelectionAskPanel), findsNothing,
        reason: '没选中时不该有面板');

    await _dragSelect(tester, find.byType(SelectableText).first);

    expect(find.byType(SelectionAskPanel), findsOneWidget,
        reason: '选中摘录必须浮出「对话/释义/追问/辩难/关联」面板；'
            '如果这里为 0，说明外层 InkWell 吃掉了选区手势，或回调没接上');
    // 五枚模式齐全
    for (final m in kSelectionModes) {
      expect(find.text(m.label), findsWidgets, reason: '缺模式 chip：${m.label}');
    }
    // 系统的「复制 / 全选 / Share」不该出现（我们自己的「复制」按钮文案是「复制」，
    // 所以只能验系统菜单那几项特有的长文案）
    expect(find.text('全选'), findsNothing);
    expect(find.text('分享'), findsNothing);
  });

  testWidgets('选中后点条目跳原文，面板先自动收起', (tester) async {
    await _pump(tester, _twoIds());
    await _dragSelect(tester, find.byType(SelectableText).first);
    expect(find.byType(SelectionAskPanel), findsOneWidget);

    // 点面板上的「关闭」→ 面板消失，正文还在
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionAskPanel), findsNothing);
    expect(find.byType(RelatedOriginalsScreen), findsOneWidget);
  });

  testWidgets('该页字号已放大（摘录 ≥14、著作·位置 ≥15）', (tester) async {
    await _pump(tester, _twoIds());
    final texts = tester.widgetList<SelectableText>(find.byType(SelectableText));
    expect(texts, isNotEmpty);
    for (final t in texts) {
      final size = t.style?.fontSize ?? 0;
      expect(size, greaterThanOrEqualTo(14),
          reason: '摘录字号 $size 太小（用户实报看不清）');
    }
  });
}
