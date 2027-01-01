// D203 门禁：失败路径不许把人堵死，也不许说反话。
//
// 本轮三类真问题：
//  1) 章节测试：`_submit()` 失败时把错误塞进 `_error`，而 build 里 `_error != null`
//     优先于结果页 → 用户答完全部题、点提交、后端出错，整页变成「无法开始测试：
//     …」，作答区消失、没有重试，只能退出去重来（重新取题=答案全丢）。文案还在
//     描述一个根本没发生的事（测试其实已经开始了）。
//  2) 学情档案：加载失败只有一行「加载失败：…」，页头也没有刷新按钮，
//     唯一出路是退出重进。
//  3) 关于页 / 技术栈文案写着「无后端 / 无网络依赖」，而产品的朗读合成正是
//     发往部署它的那台服务（隐私说明里自己承认了）—— 同一份文案自相矛盾。
//
// 这些都不是「代码能跑」层面的问题，是用户真会撞上的死路和错话，所以写成门禁。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String p) => File(p).readAsStringSync();

void main() {
  group('D203 · 提交失败不许把作答藏在错误页后面', () {
    test('章节测试：提交失败走 _submitError，不动 _error', () {
      final src = _read('lib/screens/chapter_test.dart');
      expect(src, contains('String? _submitError;'),
          reason: '「拉题失败」和「提交失败」必须是两个状态：后者页面上已经有题了');
      expect(src, contains("if (_submitting) return;"),
          reason: '连点两次会提交两份，第二份还带着已清空的作答');
      expect(src, contains('提交没成功'),
          reason: '失败原因要摆在提交按钮上方，用户才知道能不能再点一次');
      expect(src, isNot(contains("setState(() => _error = '\$e')")),
          reason: '_error 会让整页换成「没能开始」错误页，作答看起来全丢了');
    });

    test('章节测试：拉题失败页要有「重试」', () {
      final src = _read('lib/screens/chapter_test.dart');
      expect(src, contains("OutlinedButton(onPressed: _start, child: const Text('重试'))"),
          reason: '拉题失败只能靠左上角返回 = 死路');
      expect(src, contains('这次测试没能开始'),
          reason: '文案要说清是「没能开始」，不能和「提交失败」混用一句话');
    });

    test('学情档案：加载失败要有「重试」，不能只留一行字', () {
      final src = _read('lib/screens/profile_dashboard.dart');
      expect(src, contains("onPressed: _load, child: const Text('重试')"),
          reason: '这一页页头没有刷新按钮，报错后没有出路就只能退出重进');
    });

    test('学习分析：页头保留刷新入口', () {
      final src = _read('lib/screens/analytics_dashboard.dart');
      expect(src, contains('Icons.refresh'),
          reason: '报错页如果没有重试按钮，就必须有页头刷新');
    });
    test('对话历史：读本机会话要先拒错，不能只留一个转圈', () {
      final src = _read('lib/screens/dialogue_history_screen.dart');
      expect(src, contains("_error = '\$e';"),
          reason: '`LocalDb.ensure()` 抛错时，原来的 `_load()` 没有任何 catch，页面永远转圈');
      expect(src, contains("OutlinedButton(onPressed: _load, child: const Text('重试'))"),
          reason: '读失败和「确实没有会话」是两件事，前者要给重试');
      expect(src, contains('会话记录没能读出来'),
          reason: '要把失败原因写出来，不能报「还没有对话记录」误导人');
    });
  });

  group('D203 · 文案不许自相矛盾', () {
    test('关于页不再笼统说「无后端」', () {
      final about = _read('lib/screens/about_screen.dart');
      expect(about, isNot(contains('无后端 / 无外部 CDN')),
          reason: '网页版朗读合成走后端，笼统说「无后端」与隐私说明里承认的事实相反');
      expect(about, contains('安卓版不需要后端'),
          reason: '要限定清楚：安卓版读书与测试确实不需要后端');
      expect(about, contains('网页版只有朗读合成一项走部署它的那台服务'),
          reason: '有例外就要写出来，不能一句「无后端」带过');

      final meta = _read('lib/config/app_meta.dart');
      expect(meta, isNot(contains('（无后端、无网络依赖）')),
          reason: '同一句话在「技术栈」行里也出现过，会被复制到别处');
      expect(meta, contains('正文与测试全在本机'));
    });

    test('隐私说明：承诺的请求数量要与实际列出的条数一致', () {
      final src = _read('lib/screens/legal_screen.dart');
      expect(src, isNot(contains('只有两类')),
          reason: '正文实际列了三处（LLM / 查更新 / 网页版朗读），写「两类」再补一句等于自己打自己');
      expect(src, contains('只有下面六处'),
          reason: '列了几条就说几条（含可选自动云备份、云端对话分析与 D317 学习使用情况自动上传），多一处少一处都是错话');
      expect(src, contains('③ **网页版朗读**'),
          reason: '朗读是把正文发出去的请求，必须单独成条');
      expect(src, contains('安卓版用系统自带语音引擎在本机合成'),
          reason: '别让人以为安卓版朗读也要联网');
    });
  });
}
