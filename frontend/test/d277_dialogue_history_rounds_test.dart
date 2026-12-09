// D277 门禁：AI 对话加载多少轮历史，由用户在「AI 对话引擎」页自己定。
//
// 背景：单机版的在线模型路径此前是**单轮**调用——只把当前问题 + 本轮检索到的
// 原文交给模型，之前说过的话一概不进 prompt，于是「那它呢」「刚才那个」这类
// 追问模型根本接不住。现在按设置带上最近 N 轮（默认 4，0 = 不带，上限 10）。
//
// 这里全部按行为验证，不锁源码字符串：
//   ① 默认 4 轮，缺字段/写坏/越界都能夹回 0–10；
//   ② 保存-读回-重启一条链路都认得这个数；
//   ③ prompt 里真的只出现最近 N 轮，更早的不出现；N=0 整段不出现；
//   ④ 上一轮长回答要截断（不然 4 轮就把 token 吃光）；
//   ⑤ 被拦截的一轮（role=blocked）不能当历史喂给模型。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_dialogue.dart';
import 'package:marxism_reader/services/llm_config_store.dart';

const String _dlg = 'd-d277';

/// 造一条会话：pairs 是 (用户问题, AI 回答)，最后可再挂一条无回答的用户消息。
void _seedDialogue(List<(String, String)> pairs, {String? danglingUser}) {
  final messages = <dynamic>[];
  for (final (q, a) in pairs) {
    messages.add({'role': 'user', 'content': q, 'mode': 'chat'});
    messages.add({'role': 'ai', 'content': a, 'mode': 'chat', 'engine': 'cloud:m'});
  }
  if (danglingUser != null) {
    messages.add({'role': 'blocked', 'content': danglingUser, 'mode': 'chat'});
  }
  LocalDb.dialogues[_dlg] = {
    'id': _dlg,
    'title': 't',
    'current_mode': 'chat',
    'messages': messages,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    LocalDb.settings.clear();
    LocalDb.dialogues.clear();
  });

  test('默认 4 轮；缺字段、写坏、越界都夹回 0–10', () {
    expect(LlmConfig.fromJson(const {}).historyRounds, 4);
    expect(LlmConfig.fromJson(const {'LLM_HISTORY_ROUNDS': ''}).historyRounds, 4);
    expect(LlmConfig.fromJson(const {'LLM_HISTORY_ROUNDS': 'abc'}).historyRounds, 4);
    expect(LlmConfig.fromJson(const {'LLM_HISTORY_ROUNDS': '-3'}).historyRounds, 0);
    expect(LlmConfig.fromJson(const {'LLM_HISTORY_ROUNDS': '99'}).historyRounds, 10);
    expect(LlmConfig.fromJson(const {'LLM_HISTORY_ROUNDS': '6'}).historyRounds, 6);
    // 存进本机再读回：口径不能两头不一致
    expect(const LlmConfig(historyRounds: 8).toJson()['LLM_HISTORY_ROUNDS'], '8');
  });

  test('保存 → 读回 → 重启后都还是用户选的那一档', () async {
    final saved = await LlmConfigStore.save(const {
      'api_key': 'sk-d277-abcdef123456',
      'base_url': 'https://api.deepseek.com/v1',
      'model': 'deepseek-chat',
      'history_rounds': '6',
    });
    expect(saved['history_rounds'], 6);
    expect(LlmConfigStore.load().historyRounds, 6);

    // 模拟重启：内存全丢，只剩磁盘数据
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    expect(LlmConfigStore.load().historyRounds, 6,
        reason: '重启后不该悄悄回到默认 4 轮');

    // 0 是合法值（= 不带历史），不能被当成「没填」丢掉
    final off = await LlmConfigStore.save(const {'history_rounds': '0'});
    expect(off['history_rounds'], 0);
    expect(LlmConfigStore.load().historyRounds, 0);
  });

  test('越界轮数被拒绝，不会静默改成别的值', () async {
    await expectLater(
      LlmConfigStore.save(const {
        'api_key': 'sk-d277-abcdef123456',
        'history_rounds': '11',
      }),
      throwsA(isA<LlmConfigError>()),
    );
  });

  test('prompt 里只出现最近 N 轮', () {
    _seedDialogue(const [
      ('第一轮的问题', '第一轮的回答'),
      ('第二轮的问题', '第二轮的回答'),
      ('第三轮的问题', '第三轮的回答'),
      ('第四轮的问题', '第四轮的回答'),
      ('第五轮的问题', '第五轮的回答'),
    ]);

    final p4 = LocalDialogue.promptWithHistoryForTest(_dlg, 4);
    expect(p4, contains('【此前的对话】'));
    for (final i in ['第二轮', '第三轮', '第四轮', '第五轮']) {
      expect(p4, contains(i), reason: '最近 4 轮必须都在里面：$i');
    }
    expect(p4, isNot(contains('第一轮')), reason: '第 5 轮之前的话题不该再进 prompt');

    final p0 = LocalDialogue.promptWithHistoryForTest(_dlg, 0);
    expect(p0, isNot(contains('【此前的对话】')),
        reason: '设为 0 就一条历史都不带');
  });

  test('上一轮长回答按上限截断，问题原文保留', () {
    _seedDialogue([
      ('为什么说实践是检验真理的唯一标准', '答' * 900),
    ]);
    final p = LocalDialogue.promptWithHistoryForTest(_dlg, 4);
    expect(p, contains('为什么说实践是检验真理的唯一标准'));
    // 截断后整体长度远小于原文（问题 17 字 + 回答 160 字 + 说明文字）
    final answerLine = p
        .split('\n')
        .firstWhere((l) => l.startsWith('你（上一轮回答，已截断）：'));
    expect(answerLine.length, lessThan(260),
        reason: '长回答必须截断，否则四轮就把 token 吃光了');
    expect(answerLine, endsWith('……'));
  });

  test('被拦截的一轮不算回答，不当历史喂给模型', () {
    _seedDialogue(const [
      ('正常问题', '正常回答'),
    ], danglingUser: '被判偏离的提问');
    final p = LocalDialogue.promptWithHistoryForTest(_dlg, 4);
    expect(p, contains('正常问题'));
    expect(p, isNot(contains('被判偏离的提问')),
        reason: '没有 AI 回答的一轮只配对不上，不能当历史');
  });
}
