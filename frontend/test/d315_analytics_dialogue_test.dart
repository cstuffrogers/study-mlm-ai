// D315：学习周报等级键对齐 + 学习分析页展示「从对话看你的理解」。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_evidence.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/offline/local_report.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/analytics_dashboard.dart';
import 'package:marxism_reader/services/api_client.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

Map<String, dynamic> _rec(String nodeId, String level, double score) => {
      'node_id': nodeId,
      'score': score,
      'level': level,
      'basis': <String, dynamic>{},
      'source_flags': <String, dynamic>{},
      'review_count': 0,
      'last_reviewed_at': null,
      'next_review_at': null,
      'updated_at': '2026-12-06T00:00:00Z',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    LocalDb.routeId = 'route_A';
    ApiClient.invalidatePrefix();
  });

  test('学习周报的五档等级键与掌握度模型一致，分布不再漏掉初学/熟悉', () async {
    expect(LocalReport.levelLabels.keys.toList(), kLevels);
    expect(LocalReport.levelLabels['beginner'], '初学');
    expect(LocalReport.levelLabels['familiar'], '熟悉');

    final nodes =  conceptNodes(routeId: 'route_A');
    expect(nodes.length, greaterThanOrEqualTo(2));
    final id1 = '${nodes[0]['id']}';
    final id2 = '${nodes[1]['id']}';
    LocalDb.putMastery('route_A', id1, _rec(id1, 'beginner', 0.3));
    LocalDb.putMastery('route_A', id2, _rec(id2, 'familiar', 0.6));

    final r = await LocalReport.weekly('route_A', now: DateTime(2026, 5, 20));
    final text = '${r['mastery_text']}';
    expect(text, contains('未学'));
    expect(text, contains('初学 1'));
    expect(text, contains('熟悉 1'));
    expect(text, contains('熟练'));
    expect(text, contains('掌握'));
    expect(text, isNot(contains('introduced')));
  });

  testWidgets('学习分析看板展示「从对话看你的理解」，点原话回到对话历史', (tester) async {
    final now = DateTime.now().toIso8601String();
    LocalDb.dialogues['d-dash'] = {
      'id': 'd-dash',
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
      ],
    };
    LocalDb.signals.add({
      'node_id': 'kn_practice',
      'node_name': '实践',
      'signal_type': 'dialogue',
      'source': 'dialogue',
      'level': LocalEvidence.levelApplication,
      'direction': 'positive',
      'intensity': LocalEvidence.levelIntensity[LocalEvidence.levelApplication],
      'quote': '比如用实践来说，实践是改造世界的物质活动。',
      'dialogue_id': 'd-dash',
      'message_seq': 0,
      'created_at': now,
    });

    tester.view.physicalSize = const Size(390, 1200) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChatService()),
        ChangeNotifierProvider(create: (_) => SyncController()),
      ],
      child: MaterialApp(
        theme: AppTheme.build(),
        home: const AnalyticsDashboardScreen(routeId: 'route_A'),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    await tester.pump();

    await tester.scrollUntilVisible(find.text('从对话看你的理解'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('从对话看你的理解'), findsOneWidget);
    expect(find.text('能举例说明'), findsOneWidget);
    expect(find.textContaining('比如用实践来说'), findsOneWidget);
    expect(find.textContaining('kn_'), findsNothing);

    await tester.tap(find.textContaining('比如用实践来说'));
    await tester.pumpAndSettle();
    expect(find.text('你在这说过这句话'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
