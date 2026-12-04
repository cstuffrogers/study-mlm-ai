// D218 门禁：摸底测的「下一题 / 提交」按钮在低分辨率 + 长题面下必须还在屏幕里、还点得动。
//
// 症状（2026-12-03 实测）：答题页是「Column + 题卡 + Spacer + 按钮行」，整页没有任何
// ScrollView。题卡高度随题干/选项字数自然增长，一旦超出可用高度就整块溢出：Spacer 先
// 被压成 0，再超就把按钮行顶到屏幕外。此时按钮既看不见、hit test 也落不到，点「下一题」
// 不翻页——用户卡死在同一题上，只能点右上角「跳过」退出。
//
// 实测数据（修复前）：320×568 三条线第 1 题就溢出 75–147dp，按钮 bottom 607–679 全在屏外；
// 360×640 route_B 第 3 题卡住（bottom 680）；360×700 route_A 第 13 题卡住（bottom 743）。
// 题库最长题干 143 字、单题选项合计最长 221 字。
//
// 本门禁锁三件事（全部是行为断言，不认源码字符串）：
//   1. 320×568 / 360×640 下，三条路线的每一题都不许有溢出异常；
//   2. 每一题的「下一题 / 提交」按钮整块落在视口内（看得见）；
//   3. 点了按钮真的翻页；滚动区停在底部时翻页要回到题首（题干不能留在屏幕外）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_router.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/diagnostic_test.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
  final r = await LocalRouter.post(path, {'user_id': 'demo_user', ...body});
  return (r as Map).cast<String, dynamic>();
}

/// 把这一帧攒下的异常全取出来，只保留溢出类（其余异常同样算失败）。
List<String> _drain(WidgetTester tester) {
  final out = <String>[];
  var ex = tester.takeException();
  while (ex != null) {
    out.add('$ex');
    ex = tester.takeException();
  }
  return out;
}

String _overflowOnly(List<String> errs) => errs
    .where((e) =>
        e.contains('overflowed by') ||
        e.contains('RenderFlex') ||
        e.contains('A RenderFlex overflowed'))
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
  });

  final sizes = <String, Size>{
    '320x568（最小的安卓屏）': const Size(320, 568),
    '360x640（常见低端机）': const Size(360, 640),
  };

  for (final rid in ['route_A', 'route_B', 'route_C']) {
    for (final entry in sizes.entries) {
      testWidgets('$rid @ ${entry.key}：逐题的「下一题/提交」都在屏内、点得动', (tester) async {
        tester.view.physicalSize = entry.value * 3;
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.build(),
          home: DiagnosticTestScreen(routeId: rid, routeName: '路线 $rid'),
        ));
        await tester.pumpAndSettle();
        expect(_overflowOnly(_drain(tester)), isEmpty,
            reason: '进页面就溢出，题卡没有滚动区');

        final j = await _post('/api/routes/$rid/diagnostic', const {});
        final n = ((j['items'] as List?) ?? const []).length;
        expect(n, greaterThan(1));

        for (var i = 0; i < n; i++) {
          final label = i == n - 1 ? '提交' : '下一题';
          final btn = find.text(label);
          expect(btn, findsOneWidget, reason: '$rid 第 ${i + 1} 题没有「$label」');

          final rect = tester.getRect(btn);
          final vh = entry.value.height;
          expect(rect.top, greaterThanOrEqualTo(0.0),
              reason: '$rid 第 ${i + 1} 题「$label」被顶到屏幕上方（top=${rect.top}）');
          expect(rect.bottom, lessThanOrEqualTo(vh),
              reason: '$rid 第 ${i + 1} 题「$label」被挤出屏幕底部'
                  '（bottom=${rect.bottom} > $vh），看不见也点不到');

          await tester.tap(find.byType(RadioListTile<String>).first,
              warnIfMissed: false);
          await tester.tap(btn, warnIfMissed: false);
          await tester.pumpAndSettle();

          final next = i + 1 < n ? '第 ${i + 2} / $n 题' : '建议起点';
          expect(find.text(next), findsOneWidget,
              reason: '$rid 第 ${i + 1} 题点了「$label」没翻到「$next」——按钮点不到/被遮挡');
          expect(_overflowOnly(_drain(tester)), isEmpty,
              reason: '$rid 第 ${i + 1} 题翻页后溢出');
        }
      });
    }
  }

  testWidgets('360x640 + 系统字号 1.3 倍：按钮仍在屏内、题卡可滚', (tester) async {
    tester.view.physicalSize = const Size(360, 640) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.3)),
        child: w!,
      ),
      home: const DiagnosticTestScreen(routeId: 'route_A', routeName: '路线 A'),
    ));
    await tester.pumpAndSettle();
    expect(_overflowOnly(_drain(tester)), isEmpty,
        reason: '字号放大后进页面就溢出，题卡没有滚动区');

    final j = await _post('/api/routes/route_A/diagnostic', const {});
    final n = ((j['items'] as List?) ?? const []).length;
    final btn = find.text('下一题');
    expect(btn, findsOneWidget);
    final r = tester.getRect(btn);
    expect(r.bottom, lessThanOrEqualTo(640.0),
        reason: '字号放大后「下一题」被挤出屏幕底部（bottom=${r.bottom}）');
    expect(r.right, lessThanOrEqualTo(360.0),
        reason: '字号放大后「下一题」横向出界（right=${r.right}）');

    await tester.tap(find.byType(RadioListTile<String>).first,
        warnIfMissed: false);
    await tester.tap(btn, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('第 2 / $n 题'), findsOneWidget,
        reason: '字号放大后点了「下一题」没翻页');
    expect(_overflowOnly(_drain(tester)), isEmpty);
  });

  testWidgets('320x568：滚动区停在底部时翻页，新题的题号要回到屏幕里', (tester) async {
    tester.view.physicalSize = const Size(320, 568) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const DiagnosticTestScreen(routeId: 'route_A', routeName: '路线 A'),
    ));
    await tester.pumpAndSettle();
    final j = await _post('/api/routes/route_A/diagnostic', const {});
    final n = ((j['items'] as List?) ?? const []).length;

    final scroller = find.byType(SingleChildScrollView);
    expect(scroller, findsOneWidget, reason: '题卡必须在可滚动容器里');
    // 往下滚一段：模拟用户为了看选项把题卡滑上去
    await tester.drag(scroller, const Offset(0, -120));
    await tester.pumpAndSettle();

    await tester.tap(find.text('下一题'), warnIfMissed: false);
    await tester.pumpAndSettle();

    // 翻页后题号必须回到视口里（否则新题只剩半截，用户以为点错了）
    final progress = find.text('第 2 / $n 题');
    expect(progress, findsOneWidget);
    final r = tester.getRect(progress);
    expect(r.top, greaterThanOrEqualTo(0.0),
        reason: '翻页没回题首：题号 top=${r.top}（停在上一题的滚动偏移）');
    expect(r.bottom, lessThanOrEqualTo(568.0),
        reason: '翻页没回题首：题号 bottom=${r.bottom} 在屏外');
    expect(_overflowOnly(_drain(tester)), isEmpty);
  });
}
