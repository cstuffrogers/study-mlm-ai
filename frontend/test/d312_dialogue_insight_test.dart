// D312：学情档案「从对话看你的理解」。
//
// 口径：
//   · 只展示用户自己说过的对话证据（source=dialogue），按知识点归并；
//   · 正向复述/举例优先展示，误解单独标记；
//   · 原话可点回对话历史并高亮那条消息；
//   · 界面不显示内部节点 id，窄屏/大字号不溢出。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_dialogue_insight.dart';
import 'package:marxism_reader/offline/local_evidence.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/concept_dictionary_screen.dart';
import 'package:marxism_reader/screens/profile_dashboard.dart';
import 'package:marxism_reader/services/api_client.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

Map<String, dynamic> _signal({
  required String nodeId,
  required String nodeName,
  required String level,
  required String direction,
  required String quote,
  required String dialogueId,
  required int seq,
  String createdAt = '2026-12-01T10:00:00.000',
}) =>
    {
      'node_id': nodeId,
      'node_name': nodeName,
      'signal_type': 'dialogue',
      'source': 'dialogue',
      'level': level,
      'direction': direction,
      'intensity': LocalEvidence.levelIntensity[level] ?? 0.15,
      'quote': quote,
      'dialogue_id': dialogueId,
      'message_seq': seq,
      'created_at': createdAt,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await OfflineContent.ensureMeta();
    await LocalDb.resetAll();
    LocalDb.routeId = 'route_A';
    ApiClient.invalidatePrefix();
  });

  test('按知识点归并对话证据：只收 dialogue、按路线过滤、正向优先并去重', () async {
    LocalDb.dialogues['d1'] = {
      'id': 'd1',
      'title': '实践初问',
      'current_mode': 'chat',
      'created_at': '2026-12-01T10:00:00.000',
      'updated_at': '2026-12-01T10:00:00.000',
      'messages': <dynamic>[],
    };
    LocalDb.dialogues['d2'] = {
      'id': 'd2',
      'title': '实践应用',
      'current_mode': 'chat',
      'created_at': '2026-12-02T10:00:00.000',
      'updated_at': '2026-12-02T10:00:00.000',
      'messages': <dynamic>[],
    };
    LocalDb.signals.addAll([
      _signal(
        nodeId: 'kn_practice',
        nodeName: '实践',
        level: LocalEvidence.levelRecognition,
        direction: 'positive',
        quote: '实践就是改造世界的物质活动。',
        dialogueId: 'd1',
        seq: 0,
      ),
      _signal(
        nodeId: 'kn_practice',
        nodeName: '实践',
        level: LocalEvidence.levelApplication,
        direction: 'positive',
        quote: '比如用实践来说，实践是检验真理的标准。',
        dialogueId: 'd2',
        seq: 2,
        createdAt: '2026-12-02T10:00:00.000',
      ),
      _signal(
        nodeId: 'kn_practice',
        nodeName: '实践',
        level: LocalEvidence.levelExposure,
        direction: 'neutral',
        quote: '实践是什么？',
        dialogueId: 'd1',
        seq: 4,
      ),
      // 重复信号（同对话/同消息/同级别）只算一次原话
      _signal(
        nodeId: 'kn_practice',
        nodeName: '实践',
        level: LocalEvidence.levelRecognition,
        direction: 'positive',
        quote: '实践就是改造世界的物质活动。',
        dialogueId: 'd1',
        seq: 0,
      ),
      _signal(
        nodeId: 'kn_humannature',
        nodeName: '人的本质',
        level: LocalEvidence.levelMisconception,
        direction: 'negative',
        quote: '我认为人的本质就是抽象人性。',
        dialogueId: 'd1',
        seq: 2,
      ),
      // 其它路线与非对话来源不进入 route_A
      _signal(
        nodeId: 'kn_b00_practice',
        nodeName: '实践观点',
        level: LocalEvidence.levelApplication,
        direction: 'positive',
        quote: '比如实践观点……',
        dialogueId: 'd3',
        seq: 0,
      ),
      {
        ..._signal(
          nodeId: 'kn_practice',
          nodeName: '实践',
          level: LocalEvidence.levelApplication,
          direction: 'positive',
          quote: '费曼自述不算对话',
          dialogueId: 'd4',
          seq: 0,
        ),
        'source': 'feynman',
        'signal_type': 'feynman',
      },
    ]);

    final rows = LocalDialogueInsight.byNode('route_A');
    expect(rows.length, 2);
    final first = rows.first;
    expect(first['node_name'], '实践');
    expect(first['status'], LocalDialogueInsight.statusApplication);
    expect(first['status_label'], '能举例说明');
    expect(first['dialogues'], 2);
    expect(first['total'], 3, reason: '重复信号不算新记录');
    expect('${first['section_title']}'.isNotEmpty, isTrue);
    final quotes = (first['quotes'] as List).cast<Map>();
    expect(quotes.length, 2);
    expect(quotes.first['quote'], contains('比如用实践来说'));
    expect(quotes.first['level_label'], '举例说明');
    expect(quotes.first['dialogue_id'], 'd2');
    expect(quotes.first['message_seq'], 2);
    expect(quotes.first['dialogue_title'], '实践应用');
    expect(quotes.last['quote'], contains('改造世界'));
    expect(quotes.last['level_label'], '复述理解');

    final second = rows.last;
    expect(second['node_name'], '人的本质');
    expect(second['status'], LocalDialogueInsight.statusMisconception);
    expect(second['status_label'], '出现过误解');
    final mcQuote = ((second['quotes'] as List).cast<Map>()).first;
    expect(mcQuote['level_label'], '出现误解');
    expect(LocalDialogueInsight.byNode('route_A', maxNodes: 1).length, 1);
  });

  testWidgets('学情档案展示「从对话看你的理解」，点原话回到对话历史并高亮', (tester) async {
    final now = DateTime.now().toIso8601String();
    LocalDb.dialogues['d-ui'] = {
      'id': 'd-ui',
      'title': '实践问答',
      'current_mode': 'chat',
      'created_at': now,
      'updated_at': now,
      'messages': [
        {
          'role': 'user',
          'content': '比如用实践来说，实践是改造世界的物质活动。',
          'mode': 'chat',
          'created_at': now,
        },
        {
          'role': 'ai',
          'content': '原文里说：实践是检验真理的唯一标准。',
          'mode': 'chat',
          'engine': 'local',
          'created_at': now,
        },
      ],
    };
    LocalDb.signals.add(_signal(
      nodeId: 'kn_practice',
      nodeName: '实践',
      level: LocalEvidence.levelApplication,
      direction: 'positive',
      quote: '比如用实践来说，实践是改造世界的物质活动。',
      dialogueId: 'd-ui',
      seq: 0,
      createdAt: now,
    ));
    await LocalMastery.upsert(
      'route_A',
      'kn_practice',
      {'accuracy': 0.9},
      'quiz',
    );

    tester.view.physicalSize = const Size(390, 1100) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const ProfileDashboardScreen(routeId: 'route_A'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('从对话看你的理解'), findsOneWidget);
    expect(find.text('能举例说明'), findsOneWidget);
    expect(find.textContaining('比如用实践来说'), findsOneWidget);
    expect(find.textContaining('1 段对话'), findsOneWidget);
    expect(find.textContaining('kn_'), findsNothing, reason: '不显示内部节点 id');

    await tester.tap(find.textContaining('比如用实践来说'));
    await tester.pumpAndSettle();
    expect(find.text('你在这说过这句话'), findsOneWidget);
    expect(find.textContaining('比如用实践来说'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('概念详情展示「你在这说过什么」，点原话回到对话历史', (tester) async {
    final now = DateTime.now().toIso8601String();
    LocalDb.dialogues['d-c'] = {
      'id': 'd-c',
      'title': '实践问答',
      'current_mode': 'chat',
      'created_at': now,
      'updated_at': now,
      'messages': [
        {
          'role': 'user',
          'content': '实践就是改造世界的物质活动。',
          'mode': 'chat',
          'created_at': now,
        },
      ],
    };
    LocalDb.signals.add(_signal(
      nodeId: 'kn_practice',
      nodeName: '实践',
      level: LocalEvidence.levelRecognition,
      direction: 'positive',
      quote: '实践就是改造世界的物质活动。',
      dialogueId: 'd-c',
      seq: 0,
      createdAt: now,
    ));

    tester.view.physicalSize = const Size(390, 1400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await LocalConcepts.ensure();
    });
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const ConceptDictionaryScreen(),
    ));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(find.byType(TextField), '实践');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byType(ListTile).first);
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('你在这说过什么'),
      220,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('你在这说过什么'), findsOneWidget);
    expect(find.text('“实践就是改造世界的物质活动。”'), findsOneWidget);
    expect(find.text('复述理解'), findsOneWidget);

    await tester.tap(find.text('“实践就是改造世界的物质活动。”'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('你在这说过这句话'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏 + 大字号下对话理解卡片不溢出', (tester) async {
    LocalDb.dialogues['d-n'] = {
      'id': 'd-n',
      'title': '一段很长的会话标题用来测试窄屏省略号不会把布局撑破',
      'current_mode': 'chat',
      'created_at': '2026-12-01T10:00:00.000',
      'updated_at': '2026-12-01T10:00:00.000',
      'messages': <dynamic>[],
    };
    LocalDb.signals.add(_signal(
      nodeId: 'kn_practice',
      nodeName: '实践',
      level: LocalEvidence.levelRecognition,
      direction: 'positive',
      quote: '这是一段比较长的用户原话，用来看窄屏下最多三行省略号是否会把卡片横向撑破，不应该出现任何布局溢出异常。',
      dialogueId: 'd-n',
      seq: 0,
    ));
    const size = Size(320, 568);
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          padding: EdgeInsets.only(top: 24),
          textScaler: TextScaler.linear(1.5),
        ),
        child: const ProfileDashboardScreen(routeId: 'route_A'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  });
}
