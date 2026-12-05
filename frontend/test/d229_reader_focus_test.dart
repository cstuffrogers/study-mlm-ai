// D229：从读书笔记点回原文时，要「翻到那一段」并且「看得出是哪一段」。
//
// 用户实报：点笔记能跳到原文，但翻过去也找不到那条笔记在哪。
// 现在的链路是 NotesScreen 传 focusChunkId → 阅读器算出 focusPara →
//   · 分页定位翻到这一段所在的页；
//   · 这一段加一层底色（只用底色，不改内框尺寸，免得把分页算歪）；
//   · 弹一句「已定位到这条笔记所在的段落」，让用户知道确实定位到了。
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';
  late String chunkId;
  late String lastChunkId;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunksForWork(work);
    final chunks = OfflineContent.chunksOfWorkView(work);
    expect(chunks, isNotEmpty);
    // 取中间那段：既能验证分页定位，又不是一进页面就默认在第一页
    chunkId = '${chunks[chunks.length ~/ 2]['id']}';
    lastChunkId = '${chunks.last['id']}';
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Future<void> pumpReader(WidgetTester tester, {String? focus}) async {
    tester.view.physicalSize = const Size(360, 640) * 3;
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
          home: WorkReaderScreen(work: work, title: work, focusChunkId: focus),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  /// 焦点段落那层底色（gold @ 0.16）
  int focusParagraphs(WidgetTester tester) {
    final want = AppColors.gold.withValues(alpha: 0.16);
    var n = 0;
    for (final c in tester.widgetList<Container>(find.byType(Container))) {
      final d = c.decoration;
      if (d is BoxDecoration && d.color == want) n++;
    }
    return n;
  }

  testWidgets('带 focusChunkId 进阅读器：标出那一段并提示已定位', (tester) async {
    await pumpReader(tester, focus: chunkId);

    expect(tester.takeException(), isNull);
    expect(find.text('已定位到这条笔记所在的段落'), findsOneWidget);
    expect(focusParagraphs(tester), 1);
  });

  testWidgets('不带 focusChunkId 时没有任何段落被标成焦点', (tester) async {
    await pumpReader(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('已定位到这条笔记所在的段落'), findsNothing);
    expect(focusParagraphs(tester), 0);
  });

  testWidgets('定位到全书最后一段也照样能标出来', (tester) async {
    await pumpReader(tester, focus: lastChunkId);

    expect(tester.takeException(), isNull);
    expect(find.text('已定位到这条笔记所在的段落'), findsOneWidget);
    expect(focusParagraphs(tester), 1);
  });
}
