// D290 门禁：全站日/夜模式。
//
// 用户要求：首页删掉「API 配置」「学习分析」两个入口，加一个「日/夜模式」按钮，
// 点一下**所有页面**都要跟着切换，并且下次打开还记得。
//
// 锁住这几件事：
//  ① 颜色 token 在夜间整套换值（页面底、卡片、文字、语义色都不同）；
//  ② AppThemeMode 持久化到新键 off_ui_mode，优先级：新键 > 旧键 reader_night；
//  ③ data_compat 把老机器的 reader_night 迁成 off_ui_mode（幂等、不删旧键）；
//  ④ 每个页面 build 都订阅 AppThemeMode.watch(context)，切换时会重建取新色；
//  ⑤ 真实页面（功能中心）在切换后能取到夜间卡片色。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/screens/tools_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppThemeMode.instance.resetForTest(dark: false);
  });
  tearDown(() => AppThemeMode.instance.resetForTest(dark: false));

  group('① 配色 token 日/夜两套', () {
    test('切到夜间，页面/卡片/文字/语义色全部换成夜间值', () {
      expect(AppColors.isDark, isFalse);
      expect(AppColors.surface, const Color(0xFFFBF7F5));
      expect(AppColors.card, const Color(0xFFFFFFFF));
      expect(AppColors.ink900, const Color(0xFF1C1412));
      expect(AppColors.line, const Color(0xFFEADCD7));
      expect(AppColors.gold, const Color(0xFFD4A017));

      AppThemeMode.instance.setDark(true, persist: false);

      expect(AppColors.isDark, isTrue);
      expect(AppColors.surface, const Color(0xFF14100F));
      expect(AppColors.card, const Color(0xFF1F1917));
      expect(AppColors.ink900, const Color(0xFFEFE7E3));
      expect(AppColors.line, const Color(0xFF3A2F2C));
      expect(AppColors.gold, const Color(0xFFE3B341));
      expect(AppColors.gold, isNot(const Color(0xFFD4A017)));
      expect(AppColors.brandGradient.colors,
          isNot(const [Color(0xFFC8161D), Color(0xFF9E1520)]));
      // 夜间页面底必须比卡片更暗，层次才分得开
      expect(AppColors.card.computeLuminance(),
          greaterThan(AppColors.surface.computeLuminance()));
    });
  });

  group('② 持久化优先级', () {
    test('读 off_ui_mode=true → 夜间，并通知监听者', () async {
      SharedPreferences.setMockInitialValues({LocalStoreKeys.uiMode: true});
      AppThemeMode.instance.resetForTest(dark: false);
      var notified = 0;
      void on() => notified++;
      AppThemeMode.instance.addListener(on);
      addTearDown(() => AppThemeMode.instance.removeListener(on));
      await AppThemeMode.instance.load();
      expect(AppThemeMode.instance.isDark, isTrue);
      expect(notified, greaterThan(0));
    });

    test('只有旧键 reader_night=true → 回退夜间', () async {
      SharedPreferences.setMockInitialValues({LocalStoreKeys.readerNight: true});
      await AppThemeMode.instance.load();
      expect(AppThemeMode.instance.isDark, isTrue);
    });

    test('新键=false 优先于旧键=true（不能把用户拽回夜间）', () async {
      SharedPreferences.setMockInitialValues({
        LocalStoreKeys.uiMode: false,
        LocalStoreKeys.readerNight: true,
      });
      await AppThemeMode.instance.load();
      expect(AppThemeMode.instance.isDark, isFalse);
    });

    test('toggle 写回 off_ui_mode，重启后还能读到', () async {
      AppThemeMode.instance.toggle();
      expect(AppThemeMode.instance.isDark, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool(LocalStoreKeys.uiMode), isTrue);
      AppThemeMode.instance.resetForTest(dark: false);
      await AppThemeMode.instance.load();
      expect(AppThemeMode.instance.isDark, isTrue);
    });
  });

  group('③ 老键迁移', () {
    test('reader_night=true → 补 off_ui_mode=true，幂等且不删旧键', () async {
      SharedPreferences.setMockInitialValues({LocalStoreKeys.readerNight: true});
      await LocalDb.resetAll();
      await LocalDb.ensure();
      await DataCompat.run();
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool(LocalStoreKeys.uiMode), isTrue);
      expect(sp.getBool(LocalStoreKeys.readerNight), isTrue,
          reason: '只做加法：旧键保留，回退旧版不丢失偏好');
      // 再跑一遍不改变结果
      await DataCompat.run();
      expect(sp.getBool(LocalStoreKeys.uiMode), isTrue);
    });

    test('已经有新键时迁移不覆盖', () async {
      SharedPreferences.setMockInitialValues({
        LocalStoreKeys.uiMode: false,
        LocalStoreKeys.readerNight: true,
      });
      await LocalDb.resetAll();
      await LocalDb.ensure();
      await DataCompat.run();
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool(LocalStoreKeys.uiMode), isFalse);
    });
  });

  group('④ 所有页面订阅模式切换', () {
    test('lib/screens 每个 build 方法都调用 AppThemeMode.watch', () {
      final files = Directory('lib/screens')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      var checked = 0;
      for (final f in files) {
        final src = f.readAsStringSync();
        final builds =
            RegExp(r'Widget build\(BuildContext context\)\s*\{').allMatches(src).length;
        final watches = 'AppThemeMode.watch(context)'.allMatches(src).length;
        expect(watches, builds,
            reason: '${f.path} 有 $builds 个 build，但只有 $watches 个订阅；'
                '漏掉的页面在切换日/夜时不会刷新配色');
        checked += builds;
      }
      expect(checked, greaterThan(50));
    });

    test('main.dart 根部挂 ThemeModeScope + ListenableBuilder 重建整棵树', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('ThemeModeScope('));
      expect(src, contains('ListenableBuilder('));
      expect(src, contains('listenable: mode'));
      expect(src, contains('AppThemeMode.instance.load()'));
    });
  });

  group('⑤ 页面随模式切换取新色', () {
    testWidgets('功能中心：切夜间后卡片底色跟着变', (tester) async {
      tester.view.physicalSize = const Size(400 * 2, 2400 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      Widget app() => ThemeModeScope(
            mode: AppThemeMode.instance,
            child: ListenableBuilder(
              listenable: AppThemeMode.instance,
              builder: (context, _) => MaterialApp(
                theme: AppTheme.build(),
                home: const ToolsScreen(),
              ),
            ),
          );
      await tester.pumpWidget(app());
      await tester.pump(const Duration(milliseconds: 200));
      expect(
          find.byWidgetPredicate((w) =>
              w is Material && w.color == const Color(0xFFFFFFFF)),
          findsWidgets,
          reason: '白天卡片是纯白');

      AppThemeMode.instance.setDark(true, persist: false);
      // MaterialApp 的主题切换有 200ms 过渡动画：先起一帧再等它走完。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.byWidgetPredicate((w) =>
              w is Material && w.color == const Color(0xFF1F1917)),
          findsWidgets,
          reason: '夜间卡片应换成深色卡面');
      expect(
          find.byWidgetPredicate((w) =>
              w is Material && w.color == const Color(0xFFFFFFFF)),
          findsNothing,
          reason: '夜间不应还留着纯白卡片');
    });
  });
}
