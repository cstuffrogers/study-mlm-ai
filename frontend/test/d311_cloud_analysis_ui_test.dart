// D311 云端分析界面与结果合并测试（MockClient，不发真实网络请求）。
//
// 关注点：
//   1. 结果合并只升不降：服务端建议值高于本机 dialogue 才更新；重复合并幂等；
//   2. 证据写回 LocalDb.signals 且保留 node/dialogue/message_seq/quote，同一段
//      对话不会因云端再次返回而重复记；
//   3. 界面流程：同意开关 → 分析 → 展示证据/根因/下一步 →
//      点「合并到本机」后本机 signals 与 mastery 才变化；
//   4. 云端地址内置，界面不展示地址、不提供手填输入框。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_mastery.dart';
import 'package:marxism_reader/screens/cloud_analysis_screen.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/services/cloud/cloud_analysis.dart';
import 'package:marxism_reader/services/cloud/cloud_analysis_apply.dart';
import 'package:marxism_reader/services/cloud/cloud_identity.dart';
import 'package:marxism_reader/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _blank() async {
  SharedPreferences.setMockInitialValues({});
  LocalDb.reloadForTest();
  ImportedBooks.resetForTest();
  await LocalDb.ensure();
}

http.Response _json(Map<String, dynamic> body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

const _result = <String, dynamic>{
  'route_id': 'route_A',
  'generated_at': '2026-01-01T00:00:00Z',
  'summary': {
    'dialogues': 1,
    'user_messages': 1,
    'tagged_messages': 1,
    'evidence_count': 1,
    'concept_count': 0,
    'node_count': 1,
    'updated_nodes': 1,
    'confidence': 0.2,
  },
  'concepts': <Map<String, dynamic>>[],
  'dialogues': <Map<String, dynamic>>[],
  'evidence': [
    {
      'node_id': 'kn_practice',
      'node_name': '实践',
      'signal_type': 'dialogue',
      'level': 'recognition',
      'intensity': 0.35,
      'direction': 'positive',
      'source': 'dialogue',
      'dialogue_id': 'd1',
      'message_seq': 1,
      'quote': '我的理解是实践就是改造世界的活动',
      'created_at': '2026-01-01T00:00:00Z',
    },
  ],
  'updates': [
    {
      'node_id': 'kn_practice',
      'node_name': '实践',
      'dialogue': 0.26,
      'score_before': 0.0,
      'score_after': 0.0371,
      'level_before': 'unseen',
      'level_after': 'unseen',
      'dialogues': 2,
      'quotes': [
        {
          'dialogue_id': 'd1',
          'message_seq': 1,
          'quote': '我的理解是实践就是改造世界的活动',
        }
      ],
    },
  ],
  'mastery': <String, dynamic>{},
  'root_cause': {
    'node_id': 'kn_practice',
    'name': '实践',
    'section_id': 'sec_A_02',
    'score': 0.0371,
    'level': 'unseen',
    'kind': 'weak',
  },
  'next_step': {
    'node_id': 'kn_practice',
    'name': '实践',
    'section_id': 'sec_A_02',
    'kind': 'weak',
    'reason': '建议先补强这个前置知识点',
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('学情档案页提供云端对话分析入口', () {
    final src = File('lib/screens/profile_dashboard.dart').readAsStringSync();
    expect(src, contains("tooltip: '云端对话分析'"));
    expect(src, contains('CloudAnalysisScreen(routeId: widget.routeId)'));
  });

  test('合并只升不降且幂等；证据按对话/消息/节点去重', () async {
    await _blank();
    final r1 = await CloudAnalysisApply.apply('route_A', _result);
    expect(r1.signalsAdded, 1);
    expect(r1.masteryUpdated, 1);
    expect(LocalDb.signals.length, 1);
    final sig = LocalDb.signals.first as Map;
    expect(sig['node_id'], 'kn_practice');
    expect(sig['dialogue_id'], 'd1');
    expect(sig['message_seq'], 1);
    expect(sig['quote'], contains('实践就是改造世界'));

    final rec = LocalDb.masteryFor('route_A')['kn_practice'] as Map;
    expect((rec['basis'] as Map)['dialogue'], closeTo(0.26, 1e-9));
    final scoreAfterFirst = (rec['score'] as num).toDouble();
    expect(scoreAfterFirst, greaterThan(0));

    // 重复合并：证据不重复，掌握度不变
    final r2 = await CloudAnalysisApply.apply('route_A', _result);
    expect(r2.signalsAdded, 0);
    expect(r2.signalsSkipped, 1);
    expect(r2.masteryUpdated, 0);
    expect(LocalDb.signals.length, 1);
    expect((LocalDb.masteryFor('route_A')['kn_practice'] as Map)['score'],
        closeTo(scoreAfterFirst, 1e-9));

    // 本机已有更高分时，云端更低建议不覆盖
    await LocalMastery.upsert('route_A', 'kn_practice', {'dialogue': 0.4}, 'dialogue');
    final r3 = await CloudAnalysisApply.apply('route_A', _result);
    expect(r3.masteryUpdated, 0);
    expect(
      ((LocalDb.masteryFor('route_A')['kn_practice'] as Map)['basis'] as Map)['dialogue'],
      closeTo(0.4, 1e-9),
    );
  });

  testWidgets('云端地址内置：界面不显示地址、不能手填', (tester) async {
    await _blank();
    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const CloudAnalysisScreen(routeId: 'route_A'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('云端分析地址'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('env-00jy780njub5'), findsNothing);
    expect(find.textContaining('cloudbasefunction'), findsNothing);
    expect(find.textContaining('填写自己部署的服务地址'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未勾选同意时不能开始分析', (tester) async {
    await _blank();
    await CloudAnalysisConfigStore.save(
      baseUrl: 'https://cloud.example.com',
      consent: false,
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: const CloudAnalysisScreen(routeId: 'route_A'),
    ));
    await tester.pumpAndSettle();
    final btn = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始分析'),
    );
    expect(btn.onPressed, isNull);
    expect(find.text('勾选同意后才能开始分析。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('界面：保存配置 → 分析 → 展示 → 合并到本机', (tester) async {
    await _blank();
    LocalDb.dialogues['d1'] = {
      'id': 'd1',
      'title': '练习对话',
      'messages': [
        {'role': 'user', 'content': '我的理解是实践就是改造世界的活动', 'mode': 'chat'},
        {'role': 'ai', 'content': 'AI 回答'},
      ],
    };
    await LocalDb.flushKey('dialogues');
    await CloudIdentityStore.applyRegistration(
      userId: 'u' * 32,
      token: 'v1.test.sig',
      tokenExpiresAt: '2099-01-01T00:00:00Z',
    );
    await CloudAnalysisConfigStore.save(
      baseUrl: 'https://cloud.example.com',
      consent: true,
    );

    tester.view.physicalSize = const Size(1200, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var posts = 0;
    Map<String, dynamic>? sent;
    final api = CloudAnalysisApi(
      baseUrl: Uri.parse('https://cloud.example.com'),
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/analyze/dialogue')) {
          posts++;
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          expect(req.headers['authorization'], 'Bearer v1.test.sig');
          return _json(_result);
        }
        return _json({'detail': 'not found'}, 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(),
      home: CloudAnalysisScreen(routeId: 'route_A', api: api),
    ));
    await tester.pumpAndSettle();

    expect(find.text('云端对话分析'), findsOneWidget);
    expect(find.textContaining('1 条用户消息'), findsOneWidget);
    // 已同意才可点开始分析
    final startBtn = find.widgetWithText(FilledButton, '开始分析');
    expect(startBtn, findsOneWidget);
    await tester.tap(startBtn);
    await tester.pumpAndSettle();

    expect(posts, 1);
    expect(sent!['consent'], isTrue);
    // 只上传用户消息，不含 AI 回答
    final uploaded = ((sent!['dialogues'] as List).first as Map)['messages'] as List;
    expect(uploaded.length, 1);
    expect((uploaded.first as Map)['content'], contains('实践就是改造世界'));
    // 结果尚未合并前本机不变
    expect(LocalDb.signals, isEmpty);
    expect(find.text('分析概览'), findsOneWidget);
    expect(find.textContaining('最基础的未掌握缺口：实践'), findsOneWidget);
    expect(find.textContaining('实践就是改造世界'), findsWidgets);

    final mergeBtn = find.text('合并到本机（只升不降）');
    await tester.ensureVisible(mergeBtn);
    await tester.tap(mergeBtn);
    await tester.pump();
    // LocalDb 落盘走 SharedPreferences 平台通道，widget 测试假时钟需借 runAsync 跑完。
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();

    expect(LocalDb.signals.length, 1);
    final rec = LocalDb.masteryFor('route_A')['kn_practice'] as Map;
    expect((rec['basis'] as Map)['dialogue'], closeTo(0.26, 1e-9));
    expect(find.text('已合并到本机'), findsOneWidget);
    expect(find.textContaining('已写入本机'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
