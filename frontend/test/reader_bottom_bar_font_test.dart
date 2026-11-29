// 原文页底栏「页码」字号回归测试。
//
// 用户反复实报（v1.5.1~v1.5.5）：「左下角页码字体还是没调大」。
// 真因不是字号没改，而是底栏宽度不够：5 个 IconButton（Material 3 强制 48 点击区）
// 吃掉 240，剩下的宽度被 Flexible 平分，页码只分到 ~21px，
// FittedBox.scaleDown 把 18 号字压成 0.17 倍（实测约 3px）——
// 看起来就是「小得看不清、怎么改都一样」。
//
// 这里锁住三条：
//   1. 360dp（最常见的安卓宽度）下页码不被缩小（比例 ≥ 0.9）；
//   2. 390dp 下完全不被缩小；
//   3. 系统字号放大 1.3 倍时，页码也不被压回小字（封顶 1.2 倍缩放）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'helpers/offline_assets_guard.dart';

const String _work = '大众哲学';

Future<void> _pumpReader(WidgetTester tester, Size size, {double scale = 1.0}) async {
  tester.view.physicalSize = size * 3.0;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    LocalStoreKeys.reader(_work, LocalStoreKeys.readerFontSize): 18.0,
  });
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(scale),
      ),
      child: MaterialApp(
        theme: AppTheme.build(),
        home: const WorkReaderScreen(work: _work, title: _work),
      ),
    ),
  );
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// 底栏页码实际被 FittedBox 缩放了多少（1.0 = 没缩）。
double _pageNumScale(WidgetTester tester) {
  final label = find.textContaining(RegExp(r'^\d+/\d+$'));
  expect(label, findsOneWidget, reason: '底栏应有一个形如「12/148」的页码');
  final textSize = tester.getSize(label);
  final box = find.ancestor(of: label, matching: find.byType(FittedBox));
  expect(box, findsOneWidget, reason: '页码外面应有 FittedBox 兜底');
  return tester.getSize(box.first).width / textSize.width;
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

  testWidgets('360dp：页码不被压缩（旧的 IconButton 方案会压到 0.17 倍）', (tester) async {
    await _pumpReader(tester, const Size(360, 740));
    final scale = _pageNumScale(tester);
    expect(scale, greaterThanOrEqualTo(0.9),
        reason: '360dp 下页码被压到 ${scale.toStringAsFixed(2)} 倍，用户看到的是 3~10 号小字');
  });

  testWidgets('390dp：页码完全不被压缩', (tester) async {
    await _pumpReader(tester, const Size(390, 844));
    expect(_pageNumScale(tester), greaterThanOrEqualTo(0.99));
  });

  testWidgets('412dp：页码完全不被压缩', (tester) async {
    await _pumpReader(tester, const Size(412, 915));
    expect(_pageNumScale(tester), greaterThanOrEqualTo(0.99));
  });

  testWidgets('系统字号 1.3 倍 + 360dp：页码仍然清晰可读', (tester) async {
    await _pumpReader(tester, const Size(360, 740), scale: 1.3);
    final scale = _pageNumScale(tester);
    // ignore: avoid_print
    print('MEASURE 360x1.3 -> ${scale.toStringAsFixed(3)}');
    expect(scale, greaterThanOrEqualTo(0.85),
        reason: '系统字号放大后页码被压到 ${scale.toStringAsFixed(2)} 倍');
  });

  test('底栏不再用 IconButton（M3 的 48 点击区会把页码挤扁）', () {
    final src = _read('lib/screens/work_reader_screen.dart');
    expect(src, contains('Widget _barIcon('));
    expect(src, contains('flex: 8'), reason: '页码要比 Spacer 抢到更多宽度');
    expect(src, contains('MediaQuery.withClampedTextScaling('),
        reason: '页码的字号缩放要封顶，否则系统大字号会把它压回小字');
  });
}

String _read(String rel) {
  final f = File(rel);
  return f.readAsStringSync();
}
