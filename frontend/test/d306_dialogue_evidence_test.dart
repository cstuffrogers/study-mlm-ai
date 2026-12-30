// D306：对话证据层。
//
// 把用户自己说的话转成可审计的学情证据：
//   · 消息落库时带上命中的概念/知识点（只认名字/术语逐字出现）；
//   · 证据写进 LocalDb.signals（带原话 quote / dialogue_id / message_seq）；
//   · 分级：exposure < recognition < application；misconception 只在
//     陈述句且非引号/否定语境下成立；
//   · 本级不改掌握度；被拦截的消息不产生证据。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_dialogue.dart';
import 'package:marxism_reader/offline/local_evidence.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/dialogue_history_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

List<String> _nodeIds(Map<String, dynamic> a) =>
    ((a['nodes'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => '${e['id']}')
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalDb.dialogues.clear();
    await LocalDb.ensure();
    LocalDb.dialogues.clear();
    LocalDb.signals.clear();
    LocalDb.mastery.clear();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureChunks();
    await OfflineContent.ensureConceptGraph();
    await LocalConcepts.ensure();
  });

  test('提问只记曝光：命中概念与知识点，但 level=exposure', () {
    final a = LocalEvidence.analyze('实践是什么？', mode: 'chat');
    expect((a['concepts'] as List).map((e) => e['name']), contains('实践'));
    expect(_nodeIds(a), contains('kn_practice'));
    expect(a['level'], LocalEvidence.levelExposure);
    final m = (a['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_practice');
    expect(m['level'], LocalEvidence.levelExposure);
    expect(m['direction'], 'neutral');
  });

  test('能复述：陈述句里用「就是/我认为」串起知识点 → recognition（正向）', () {
    final a = LocalEvidence.analyze('我的理解是人的本质就是社会关系的总和。',
        mode: 'chat');
    expect(_nodeIds(a), contains('kn_humannature'));
    expect(a['level'], LocalEvidence.levelRecognition);
    final m = (a['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_humannature');
    expect(m['direction'], 'positive');
    expect((m['intensity'] as num) > (LocalEvidence.levelIntensity['exposure'] as num),
        isTrue);
  });

  test('能举例：带「比如」的迁移表述 → application', () {
    final a = LocalEvidence.analyze('比如用「实践」来说，实践就是改造世界的物质活动。',
        mode: 'chat');
    expect(_nodeIds(a), contains('kn_practice'));
    expect(a['level'], LocalEvidence.levelApplication);
    final m = (a['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_practice');
    expect(m['direction'], 'positive');
  });

  test('误解标记：只在陈述句里成立，方向为负；提问/引号/否定都不算', () {
    final stated = LocalEvidence.analyze('我认为人的本质就是抽象人性。', mode: 'chat');
    expect(stated['level'], LocalEvidence.levelMisconception);
    final m = (stated['matches'] as List)
        .whereType<Map>()
        .firstWhere((e) => e['node_id'] == 'kn_humannature');
    expect(m['level'], LocalEvidence.levelMisconception);
    expect(m['direction'], 'negative');

    final asked =
        LocalEvidence.analyze('为什么说人的本质是抽象人性？', mode: 'chat');
    expect(asked['level'], isNot(LocalEvidence.levelMisconception));
    expect(
        (asked['matches'] as List)
            .whereType<Map>()
            .any((e) => e['level'] == LocalEvidence.levelMisconception),
        isFalse,
        reason: '提问里提到错误说法不是用户自己的误解');

    final quoted = LocalEvidence.analyze(
        '有人说「人的本质就是抽象人性」。', mode: 'chat');
    expect(quoted['level'], isNot(LocalEvidence.levelMisconception),
        reason: '引号内是引述');

    final negated =
        LocalEvidence.analyze('人的本质不是抽象人性，而是社会关系的总和。', mode: 'chat');
    expect(negated['level'], isNot(LocalEvidence.levelMisconception),
        reason: '否定语境是在纠错');
  });

  test('没命中就不硬贴标签', () {
    final a = LocalEvidence.analyze('今天天气不错。', mode: 'chat');
    expect(a['concepts'], isEmpty);
    expect(a['nodes'], isEmpty);
    expect(a['level'], '');
    expect(a['matches'], isEmpty);
    expect(LocalEvidence.analyze('', mode: 'chat')['level'], '');
  });

  test('落库：用户消息带概念/知识点标签，证据进 signals，掌握度不动', () async {
    final r = await LocalDialogue.respond(
      dialogueId: 'ev1',
      content: '我的理解是人的本质就是社会关系的总和。',
      paragraphId: 'th1',
      mode: 'chat',
    );
    expect(r['type'], 'ai_message');
    expect((r['nodes'] as List).isNotEmpty, isTrue);

    final doc = LocalDb.dialogue('ev1')!;
    final msgs = (doc['messages'] as List).cast<Map>();
    final user = msgs.firstWhere((m) => m['role'] == 'user');
    expect((user['concepts'] as List).map((e) => e['name']), contains('人的本质'));
    expect((user['nodes'] as List).map((e) => e['id']), contains('kn_humannature'));
    expect(user['evidence_level'], LocalEvidence.levelRecognition);

    // AI 回答不该被当成用户证据
    final ai = msgs.firstWhere((m) => m['role'] == 'ai');
    expect(ai.containsKey('concepts'), isFalse);

    final sig = LocalDb.signals
        .whereType<Map>()
        .firstWhere((s) => s['node_id'] == 'kn_humannature');
    expect(sig['signal_type'], 'dialogue');
    expect(sig['source'], 'dialogue');
    expect(sig['level'], LocalEvidence.levelRecognition);
    expect(sig['direction'], 'positive');
    expect(sig['dialogue_id'], 'ev1');
    expect(sig['message_seq'], 0);
    expect('${sig['quote']}', contains('人的本质'));
    expect('${sig['created_at']}', isNotEmpty);

    // 本级只记证据，不改掌握度
    expect(LocalDb.mastery, isEmpty);

    // 证据可持久化（flushKey('signals') 后重载仍在）
    await LocalDb.flushKey('signals');
    final raw = (await SharedPreferences.getInstance()).getString(LocalStoreKeys.signals);
    expect(raw, isNotNull);
    expect(raw, contains('kn_humannature'));
  });

  test('被立场层拦截的消息不产生概念标签与证据', () async {
    final r = await LocalDialogue.respond(
      dialogueId: 'ev-blocked',
      content: '我觉得意识决定物质，这是不是也行？',
      mode: 'explain',
    );
    expect(r['type'], 'blocked');
    final user = ((LocalDb.dialogue('ev-blocked')!['messages'] as List).cast<Map>())
        .firstWhere((m) => m['role'] == 'user');
    expect(user.containsKey('concepts'), isFalse);
    expect(user.containsKey('nodes'), isFalse);
    expect(LocalDb.signals, isEmpty);
  });

  testWidgets('对话历史：用户消息展示命中的概念名，窄屏不溢出', (t) async {
    final now = DateTime.now().toIso8601String();
    LocalDb.dialogues['ev-ui'] = {
      'id': 'ev-ui',
      'title': '人的本质',
      'current_mode': 'chat',
      'created_at': now,
      'updated_at': now,
      'messages': [
        {
          'role': 'user',
          'content': '我的理解是人的本质就是社会关系的总和。',
          'mode': 'chat',
          'created_at': now,
          'concepts': [
            {'id': 'c1', 'name': '人的本质'},
            {'id': 'c2', 'name': '社会关系的总和'},
          ],
          'nodes': [
            {'id': 'kn_humannature', 'name': '人的本质'},
          ],
        },
        {
          'role': 'ai',
          'content': '原文里说：人的本质不是单个人所固有的抽象物。',
          'mode': 'chat',
          'created_at': now,
        },
      ],
    };

    // ChatService 续读历史时把标签带回界面
    final chat = ChatService(dialogueId: 'ev-ui');
    chat.connect();
    expect(chat.turns.first.concepts.map((e) => e['name']),
        containsAll(['人的本质', '社会关系的总和']));
    chat.dispose();

    await t.binding.setSurfaceSize(const Size(390, 844));
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(), home: const DialogueHistoryScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('人的本质'));
    await t.pumpAndSettle();

    expect(find.text('涉及'), findsOneWidget);
    expect(find.text('人的本质'), findsWidgets);
    expect(find.text('社会关系的总和'), findsOneWidget);
    // 不展示内部编码
    expect(find.textContaining('kn_'), findsNothing);
    expect(find.textContaining('c1'), findsNothing);
    expect(t.takeException(), isNull, reason: '窄屏标签行不应横向溢出');
    await t.binding.setSurfaceSize(null);
  });
}
