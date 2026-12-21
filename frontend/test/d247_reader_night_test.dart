// P3-10 / D290：原文阅读器的夜间配色现在是全局日/夜模式的一部分。
//
// 阅读器里的开关直接切 AppThemeMode（所有页面跟着变），并存两个键：
//   · `off_ui_mode`：新的全局模式键，所有页面都读它；
//   · `reader_night`：旧阅读器键，只做老机器兼容回退（不再删改）。
// 默认白天；点夜间 → 全页深色并记住；只有老键 reader_night=true 的机器
// 首次进来也回退成夜间并把新键补上（data_compat 的迁移同理）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';

  setUpAll(() async {
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunksForWork(work);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppThemeMode.instance.resetForTest(dark: false);
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  tearDown(() => AppThemeMode.instance.resetForTest(dark: false));

  Future<void> pumpReader(WidgetTester tester, {bool watchScope = false}) async {
    tester.view.physicalSize = const Size(390, 800) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final app = MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChatService()),
        ChangeNotifierProvider(create: (_) => SyncController()),
      ],
      child: ListenableBuilder(
        listenable: AppThemeMode.instance,
        builder: (context, _) => MaterialApp(
          theme: AppTheme.build(),
          home: const WorkReaderScreen(work: work, title: work),
        ),
      ),
    );
    await tester.pumpWidget(
      watchScope
          ? ThemeModeScope(mode: AppThemeMode.instance, child: app)
          : app,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    await tester.pump();
  }

  Color pageColor(WidgetTester tester) {
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    return scaffold.backgroundColor ?? Colors.transparent;
  }

  testWidgets('默认是白天配色，点一下切到夜间并记在本机', (tester) async {
    await pumpReader(tester);
    expect(find.byTooltip('夜间阅读'), findsOneWidget);
    final dayBg = pageColor(tester);
    expect(dayBg, const Color(0xFFFBF7F5));

    await tester.tap(find.byTooltip('夜间阅读'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();

    expect(pageColor(tester), const Color(0xFF14100F));
    expect(find.byTooltip('白天模式'), findsOneWidget);
    final sp = await tester.runAsync(() => SharedPreferences.getInstance());
    expect(sp!.getBool(LocalStoreKeys.uiMode), isTrue,
        reason: 'D290：全局日/夜模式存进新键 off_ui_mode');
    expect(sp.getBool(LocalStoreKeys.readerNight), isTrue,
        reason: '旧键继续回写，回退旧版时不丢夜间偏好');
  });

  testWidgets('只有旧键 reader_night=true 的老机器：进来回退成夜间并补上新键',
      (tester) async {
    SharedPreferences.setMockInitialValues({LocalStoreKeys.readerNight: true});
    await pumpReader(tester);
    expect(pageColor(tester), const Color(0xFF14100F));
    expect(find.byTooltip('白天模式'), findsOneWidget);
    final sp = await tester.runAsync(() => SharedPreferences.getInstance());
    expect(sp!.getBool(LocalStoreKeys.uiMode), isTrue,
        reason: '回退后要把新键补上，之后所有页面才能一起变');
  });

  testWidgets('新键优先：off_ui_mode=false 时即使旧键 true 也按白天', (tester) async {
    SharedPreferences.setMockInitialValues({
      LocalStoreKeys.uiMode: false,
      LocalStoreKeys.readerNight: true,
    });
    await pumpReader(tester);
    expect(pageColor(tester), const Color(0xFFFBF7F5),
        reason: '新键已存在时以新键为准，不能在用户切回白天后被旧键拽回夜间');
    expect(find.byTooltip('夜间阅读'), findsOneWidget);
  });
}
