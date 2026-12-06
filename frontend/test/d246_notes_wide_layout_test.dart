// P3-11：平板 / 横屏双栏——读书笔记页左边列表、右边原文。
//
// 窄屏（手机竖屏）行为不变：点一条笔记仍从下方弹层。宽屏时列表与详情并排，
// 不必来回开关弹层。这里只验「宽屏出现并排 + 点一条能就地看到原文」，
// 以及窄屏没有并排（不误伤小屏）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await OfflineContent.ensureChunks();
    final chunkId = '${OfflineContent.chunksOfWork(work).first['id']}';
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes),
      '[{"ci":"$chunkId","i":0,"n":"想了点事","g":"实践","c":1,"t":1}]',
    );
  });

  Future<void> pumpNotes(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatService()),
          ChangeNotifierProvider(create: (_) => SyncController()),
        ],
        child: MaterialApp(theme: AppTheme.build(), home: const NotesScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('宽屏并排：点左边的笔记，右边就地显示它对应的原文', (tester) async {
    await pumpNotes(tester, const Size(1180, 820));

    // 还没点时右侧是引导，不是空白
    expect(find.text('点左边的笔记看详情'), findsOneWidget);

    await tester.tap(find.text('想了点事'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // 就地看到「原文那一段」，且没有弹出底部面板（弹层的标题是「原文」）
    expect(find.text('原文那一段'), findsOneWidget);
    expect(find.text('去原文阅读'), findsOneWidget);
    expect(find.text('点左边的笔记看详情'), findsNothing);
  });

  testWidgets('窄屏仍是单栏：不出现并排的详情面板', (tester) async {
    await pumpNotes(tester, const Size(390, 800));
    expect(find.text('点左边的笔记看详情'), findsNothing);
    expect(find.text('想了点事'), findsOneWidget);
  });
}
