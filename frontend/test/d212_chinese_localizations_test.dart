// D212：Material / Cupertino 自带文案必须是中文
//
// 问题（D212 真机走查发现）：应用一个 `localizationsDelegates` 都没挂，
// 于是 Material 内置文案回落到英文默认值：
//   · AppBar 自动生成的返回键提示 = "Back"（长按 / 悬停 / 读屏都会念出来）
//   · 长按原文选中弹出的文本选择菜单 = "Cut / Copy / Paste / Select all"
//   · 下拉菜单提示 "Show menu"、对话框 "OK / Cancel"、刷新提示 "Refresh"
// 原文阅读器整页是 SelectionArea，长按选中是高频操作，英文菜单是读者直接看得见的。
//
// 这里钉住三件事：
//   ① main.dart 里 MaterialApp 真的挂了三个 delegate + zh_CN；
//   ② 用 app 的真实 widget 树取值，MaterialLocalizations 给出的是中文；
//   ③ pubspec 里有 flutter_localizations（删了它编译就过不了，这条是双保险）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:marxism_reader/main.dart';
import 'package:marxism_reader/services/chat_service.dart';

void main() {
  test('main.dart 的 MaterialApp 挂了中文本地化 delegate 与 zh_CN', () {
    final src = File('lib/main.dart').readAsStringSync();
    expect(src.contains('flutter_localizations/flutter_localizations.dart'), isTrue,
        reason: 'main.dart 没有 import flutter_localizations');
    for (final d in [
      'GlobalMaterialLocalizations.delegate',
      'GlobalWidgetsLocalizations.delegate',
      'GlobalCupertinoLocalizations.delegate',
    ]) {
      expect(src.contains(d), isTrue, reason: '缺少 $d');
    }
    expect(src.contains("Locale('zh', 'CN')"), isTrue,
        reason: 'supportedLocales / locale 必须含 zh_CN');
  });

  test('pubspec 依赖 flutter_localizations', () {
    final src = File('pubspec.yaml').readAsStringSync();
    expect(src.contains('flutter_localizations:'), isTrue);
  });

  testWidgets('真实 app 树里 MaterialLocalizations 是中文', (tester) async {
    late BuildContext appContext;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ChatService(),
        child: const MarxismReaderApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    appContext = tester.element(find.byType(Scaffold).first);
    final l10n = MaterialLocalizations.of(appContext);
    // 返回键：AppBar 自动生成的 leading 用的就是这条
    expect(l10n.backButtonTooltip, '返回');
    // 文本选择菜单（原文阅读器 SelectionArea 长按弹出）
    expect(l10n.copyButtonLabel, '复制');
    expect(l10n.selectAllButtonLabel, '全选');
    // 语言确实是 zh
    expect(Localizations.localeOf(appContext).languageCode, 'zh');
  });
}
