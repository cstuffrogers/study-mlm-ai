// P3-10：原文阅读器的夜间配色。
//
// 夜间读原文是高频场景，但全库统一改成深色主题会牵动几十页的配色口径，
// 所以这一轮只做阅读器一页：底色与正文字色跟着「夜间阅读」开关走，
// 偏好存在本机（键只许新增：`reader_night`），下次进来还记得。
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
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Future<void> pumpReader(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 800) * 3;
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
          home: const WorkReaderScreen(work: work, title: work),
        ),
      ),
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
    expect(sp!.getBool(LocalStoreKeys.readerNight), isTrue);
  });

  testWidgets('已经选过夜间的机器，进来就是夜间配色', (tester) async {
    SharedPreferences.setMockInitialValues({LocalStoreKeys.readerNight: true});
    await pumpReader(tester);
    expect(pageColor(tester), const Color(0xFF14100F));
    expect(find.byTooltip('白天模式'), findsOneWidget);
  });
}
