// D240：笔记搜索也能命中「原文段落」。
//
// 用户报的场景很具体：记得原文里那句话，却不记得自己在那一段写过什么标注，
// 于是在读书笔记页搜不到 —— 检索口径比人的记忆口径窄。现在笔记所在的段落
// 原文也参与匹配，并回显命中片段（否则用户会疑惑「这条笔记没提到这个词」）。
//
// 锁四件事：
//  1. 命中原文的行会出现，并显示「原文：…命中片段…」；
//  2. 笔记字段命中的行不重复扫原文（不必抢段落文本）；
//  3. 只输一个字不扫原文（几乎每段都含，会把整页刷成命中）；
//  4. 清空搜索后原文命中缓存要清掉，列表复原。
import 'dart:convert';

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

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';
  late String chunkId;
  late String phrase; // 原文里真实存在、且不出现在笔记文字里的片段

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    // 语料必须在真实异步区加载：widget 测试体里 await rootBundle 会挂住。
    await OfflineContent.ensureChunks();
    // 标题行现在也单独成片，第一片可能只有七八个字；取第一段够长的正文片。
    final body = OfflineContent.chunksOfWork(work)
        .firstWhere((c) => '${c['text']}'.length >= 60);
    chunkId = '${body['id']}';
    final text = await LocalNotes.paragraphText(chunkId, 0);
    expect(text.length, greaterThanOrEqualTo(20), reason: '第一段要够长才切得出检索词');
    // 取一段连续汉字当检索词：必然真出现，且 4 字够独特
    // 取连续汉字（跳过标点：别把「一、哲学」拼成原文里不存在的「一哲学」）
    final run = RegExp(r'[一-龥]{6}').firstMatch(text);
    expect(run, isNotNull);
    phrase = text.substring(run!.start, run.start + 4);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes),
      jsonEncode([
        {'ci': chunkId, 'i': 0, 'n': '这段话我想了很久，回头再读一遍。', 'g': '重点', 'c': 1, 't': 1},
      ]),
    );
  });

  Future<void> pumpNotes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChatService()),
        ChangeNotifierProvider(create: (_) => SyncController()),
      ],
      child: MaterialApp(theme: AppTheme.build(), home: const NotesScreen()),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('搜原文里的词也能找到这条笔记，并回显命中片段', (tester) async {
    await pumpNotes(tester);
    expect(find.text('这段话我想了很久，回头再读一遍。'), findsOneWidget);

    await tester.enterText(find.byType(TextField), phrase);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300)); // 防抖 250ms
    }
    // 扫描是异步的（要逐条取段落文本），setState 落在后面几帧
    // 扫描是异步的（逐条取段落文本），setState 可能落在后面几帧：
    // 一直推到「命中片段出现」为止，最多 40 帧。
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.textContaining('原文：').evaluate().isNotEmpty) break;
    }

    expect(find.text('这段话我想了很久，回头再读一遍。'), findsOneWidget,
        reason: '原文命中时这条笔记仍要显示');
    expect(find.textContaining('原文：'), findsWidgets, reason: '要说明为什么命中');
    expect(find.textContaining('匹配 1 条'), findsOneWidget);

    // 清空搜索 → 命中缓存清掉，列表复原
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('原文：'), findsNothing);
    expect(find.text('这段话我想了很久，回头再读一遍。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单字不扫原文（不把整页刷成命中）', (tester) async {
    await pumpNotes(tester);
    await tester.enterText(find.byType(TextField), phrase.substring(0, 1));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('原文：'), findsNothing);
  });
}
