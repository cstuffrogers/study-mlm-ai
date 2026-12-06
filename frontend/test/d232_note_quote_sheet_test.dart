// D232：读书笔记页点一条笔记，从屏幕下方弹出面板，就地显示原文那一段。
//
// 用户实报：点了笔记直接跳进原文阅读器，还得自己找是哪一段。改成自下往上
// 弹出一个面板，先看清当初标记的那句话；想接着读原文时，面板里仍有
// 「去原文阅读」可以跳过去（并定位到那一段）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/widgets/note_quote_sheet.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';
  late String chunkId;
  late String paraText;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunksForWork(work);
    final chunks = OfflineContent.chunksOfWorkView(work);
    expect(chunks, isNotEmpty);
    final c = chunks.first;
    chunkId = '${c['id']}';
    // 与 LocalNotes.paragraphText 同口径：按空行切段、去空白，取第一段。
    final parts = '${c['text'] ?? ''}'
        .replaceAll('\r', '')
        .trim()
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    expect(parts, isNotEmpty);
    paraText = parts.first;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Future<void> seed(String key, List<Map<String, dynamic>> notes) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, _jsonArray(notes));
  }

  Future<void> pumpNotes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 780) * 3;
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
          home: const NotesScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('点笔记：自下往上弹出面板，显示原文那一段', (tester) async {
    await seed(LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes), [
      {'ci': chunkId, 'i': 0, 'n': '这就是我当时写的想法', 'g': '实践', 'c': 1,
        't': 1},
    ]);
    await pumpNotes(tester);

    // 进页面时还没有任何弹层面板
    expect(find.byType(NoteQuoteSheet), findsNothing);

    await tester.tap(find.text('这就是我当时写的想法'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(NoteQuoteSheet), findsOneWidget);
    expect(find.text('这条笔记的原文'), findsOneWidget);
    // 原文那一段（标记的文字）真的显示出来了
    expect(find.text(paraText), findsOneWidget);
    // 著作名与自己的想法也在面板里（列表中同样有，故限定在面板内查找）
    final inSheet = find.descendant(
      of: find.byType(NoteQuoteSheet),
      matching: find.text(work),
    );
    expect(inSheet, findsOneWidget);
    expect(find.text('这就是我当时写的想法'), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(NoteQuoteSheet),
        matching: find.text('实践'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('面板里点「去原文阅读」：进阅读器并定位到那一段', (tester) async {
    await seed(LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes), [
      {'ci': chunkId, 'i': 0, 'n': '想去原文接着读', 'g': '', 'c': 1, 't': 1},
    ]);
    await pumpNotes(tester);

    await tester.tap(find.text('想去原文接着读'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NoteQuoteSheet), findsOneWidget);

    await tester.tap(find.text('去原文阅读'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(WorkReaderScreen), findsOneWidget);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    // 阅读器照旧把这一段标出来并提示已定位
    expect(find.text('已定位到这条笔记所在的段落'), findsOneWidget);
  });

  testWidgets('连段落下标都没有的笔记：面板只提示看自己的笔记，不给跳转', (tester) async {
    // D233 起：只缺 `ci`（有段落下标）的旧笔记会按著作 + 段落下标补回分片，
    // 真的取不到原文的只剩「连段落下标也没存」的那种。
    await seed(LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes), [
      {'ci': '', 'n': '早期版本记的笔记', 'g': '', 'c': 1, 't': 1},
    ]);
    await pumpNotes(tester);

    await tester.tap(find.text('早期版本记的笔记'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(NoteQuoteSheet), findsOneWidget);
    expect(find.text('这条笔记没有记下原文出处，只能看自己的想法。'), findsOneWidget);
    expect(find.text('去原文阅读'), findsNothing);
    expect(find.text('知道了'), findsOneWidget);
  });

  testWidgets('多选状态下点笔记仍是勾选，不弹面板', (tester) async {
    await seed(LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes), [
      {'ci': chunkId, 'i': 0, 'n': '多选时的那条', 'g': '', 'c': 1, 't': 1},
    ]);
    await pumpNotes(tester);

    await tester.tap(find.byTooltip('多选导出'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('多选时的那条'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NoteQuoteSheet), findsNothing);
    expect(find.textContaining('已选 1 条'), findsOneWidget);
  });
}

String _jsonArray(List<Map<String, dynamic>> rows) {
  final parts = rows.map((m) {
    final kv = m.entries.map((e) {
      final v = e.value;
      if (v is num) return '"${e.key}":$v';
      return '"${e.key}":"${'$v'.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
    }).join(',');
    return '{$kv}';
  }).join(',');
  return '[$parts]';
}
