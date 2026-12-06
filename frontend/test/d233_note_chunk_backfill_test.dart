// D233：旧笔记（没存分片 id）也要能看原文。
//
// 用户实报：点开读书笔记里的某条笔记，面板说「这条笔记没有记下原文出处」。
// 根因是 v1.6.1 之前存笔记只写了段落下标 `i`、没写分片 id `ci`（离线资产
// 还没加载完时 `_chunkIds` 是空表，也可能存出空 `ci`）。
//
// 修法：`LocalNotes.allNotes()` 汇总时按「整本分片表 + 段落下标」把分片 id
// 补回来（原文段落仍是离线包里的真文本，不编造），并给出行 `chunk_id_inferred`
// 标记，弹层据此明说是「按段落下标推算」的位置。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:marxism_reader/widgets/note_quote_sheet.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';
  late String secondChunkId;
  late String secondChunkFirstPara;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunksForWork(work);
    final chunks = OfflineContent.chunksOfWorkView(work);
    expect(chunks.length, greaterThan(1));
    final c = chunks[1];
    secondChunkId = '${c['id']}';
    final parts = '${c['text'] ?? ''}'
        .replaceAll('\r', '')
        .trim()
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    expect(parts, isNotEmpty);
    secondChunkFirstPara = parts.first;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  /// 写一条「旧版本格式」的笔记：只有段落下标，没有分片 id。
  Future<void> seedLegacyNote() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes),
      '[{"i":1,"n":"旧版本记的想法","g":"实践","c":1,"t":1}]',
    );
  }

  test('汇总旧笔记时按著作 + 段落下标补回分片 id，并标记为推算', () async {
    await seedLegacyNote();
    final rows = await LocalNotes.allNotes();
    expect(rows, hasLength(1));
    final r = rows.single;
    expect('${r['chunk_id']}', secondChunkId,
        reason: '段落下标 1 对应整本第 2 个分片');
    expect(r['chunk_id_inferred'], isTrue);
    // 补回来的分片确实能取到原文（不是随便填一个 id）
    expect(await LocalNotes.paragraphText('${r['chunk_id']}', r['para'] as int?),
        secondChunkFirstPara);
  });

  test('本来就有分片 id 的笔记不被改写成推算', () async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes),
      '[{"ci":"$secondChunkId","i":0,"n":"新版本记的想法","g":"","c":1,"t":1}]',
    );
    final rows = await LocalNotes.allNotes();
    expect(rows.single['chunk_id'], secondChunkId);
    expect(rows.single['chunk_id_inferred'], isNull);
  });

  testWidgets('点旧笔记：面板里显示原文那一段，并说明位置是推算的', (tester) async {
    await seedLegacyNote();
    tester.view.physicalSize = const Size(390, 780) * 3;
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

    await tester.tap(find.text('旧版本记的想法'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(NoteQuoteSheet), findsOneWidget);
    // 关键：不再说「没有记下原文出处」，而是真的把原文那一段显示出来
    expect(find.text('这条笔记没有记下原文出处，只能看自己的想法。'), findsNothing);
    expect(find.text(secondChunkFirstPara), findsOneWidget);
    // 位置是按段落下标推算的，界面上明说
    expect(find.textContaining('按当时的段落下标推算'), findsOneWidget);
    // 推算出来的出处仍然可以跳去原文阅读
    expect(find.text('去原文阅读'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
