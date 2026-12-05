// D228：对话历史能接着聊（用户实报：历史只能回看，不能续聊）。
//
// 关键口径：
//   · 续聊必须接在**同一段会话**上（同一个 dialogueId），不能另起一段；
//   · 历史消息读回来时要带回分片 id，否则旧气泡上的「相关原文」会全部消失；
//   · 页面要有输入条，发出去的回答同样落进这段会话。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/screens/dialogue_history_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Map<String, dynamic> doc(String id, {String title = '老会话'}) => {
        'id': id,
        'title': title,
        'current_mode': 'chat',
        'created_at': '2026-01-01T00:00:00.000',
        'updated_at': '2026-01-01T00:00:00.000',
        'messages': <dynamic>[
          {
            'role': 'user',
            'content': '第一问',
            'mode': 'chat',
            'created_at': '2026-01-01T00:00:00.000',
          },
          {
            'role': 'ai',
            'content': '第一答',
            'mode': 'chat',
            'engine': 'local',
            'source_chunks': ['chunk-1'],
            'created_at': '2026-01-01T00:00:01.000',
          },
        ],
      };

  test('connect 读回的历史消息带着分片 id', () async {
    LocalDb.dialogues['d-a'] = doc('d-a');
    await LocalDb.flushKey('dialogues');

    final chat = ChatService(dialogueId: 'd-a')..connect();
    expect(chat.turns.length, 2);
    expect(chat.turns.first.role, 'user');
    expect(chat.turns.last.role, 'ai');
    // 「相关原文」取数靠它；丢了等于历史气泡上的入口全没了
    expect(chat.turns.last.sourceChunks, ['chunk-1']);
    chat.dispose();
  });

  test('续聊接在同一段会话上，不另起一段', () async {
    LocalDb.dialogues['d-b'] = doc('d-b');
    await LocalDb.flushKey('dialogues');

    final chat = ChatService(dialogueId: 'd-b')..connect();
    chat.send(content: '接着问一句');
    for (var i = 0; i < 600 && chat.pending; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(chat.pending, isFalse);
    expect(chat.lastError, isNull);
    // 用户提问立刻进 turns，回答随后
    expect(chat.turns.length, greaterThanOrEqualTo(3));
    expect(chat.turns[2].role, 'user');

    final saved = LocalDb.dialogue('d-b');
    expect(saved, isNotNull);
    final msgs = (saved!['messages'] as List);
    expect(msgs.length, greaterThan(2));
    expect('${(msgs[2] as Map)['content']}', contains('接着问一句'));
    // 原来的历史一条没丢
    expect('${(msgs[0] as Map)['content']}', '第一问');
    expect('${(msgs[1] as Map)['content']}', '第一答');
    // 没有多出一段会话
    expect(LocalDb.dialogues.length, 1);
    chat.dispose();
  });

  testWidgets('对话历史页有续聊输入条，历史气泡照旧展示', (tester) async {
    LocalDb.dialogues['d-c'] = doc('d-c', title: '要续聊的会话');
    await LocalDb.flushKey('dialogues');

    tester.view.physicalSize = const Size(360, 640) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: const DialogueHistoryScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // 窄屏先看列表，点进去才是消息页
    expect(find.text('要续聊的会话'), findsOneWidget);
    await tester.tap(find.text('要续聊的会话'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('第一问'), findsOneWidget);
    expect(find.text('第一答'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('继续这段对话…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
