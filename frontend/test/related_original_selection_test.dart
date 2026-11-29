// 「相关原文」列表页的选区交互回归。
//
// 用户实报：点「相关原文」弹出的列表页里，拖动选中摘录文字时弹的是系统
// 「复制 / 全选」工具条，而不是本应用的「对话 / 释义 / 追问 / 辩难 / 关联」浮框。
//
// 这里逐条钉死：
//   ① 摘录在 SelectionArea 区域里，且 contextMenuBuilder 返回空组件（屏蔽系统工具条）；
//   ② 区域级选中事件接到本页 _acceptSelection → 浮出 SelectionAskPanel（贴顶，不压正文）；
//   ③ 浮框里点非「对话」模式 → 走 ChatService 一次性发问；「对话」只挂起不发；
//   ④ 跳原文前先收起浮框（避免浮框压住跳转后的阅读器）；
//   ⑤ dispose 不许 setState（解锁生命周期后仍会炸 _lifecycleState == defunct）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _src = 'lib/widgets/related_original_button.dart';

String _read() => File(_src).readAsStringSync();

void main() {
  test('摘录可选中且屏蔽系统 copy/全选 工具条', () {
    final src = _read();
    // 安卓上逐条 SelectableText 的回调常常不触发（长按选中弹不出浮框），
    // 因此选区改到「区域级」：外层 SelectionArea 统一接管整页选区。
    expect(src.contains('SelectionArea('), isTrue,
        reason: '列表页必须用区域级选区（SelectionArea），否则安卓长按选不中/弹不出浮框');
    expect(src.contains('SelectableText('), isFalse,
        reason: '别再回退到逐条 SelectableText 的回调（安卓不可靠）');
    final i = src.indexOf('SelectionArea(');
    final block = src.substring(i, i + 420);
    expect(block.contains('contextMenuBuilder'), isTrue,
        reason: '没屏蔽系统工具条 → 选中会同时冒出「复制/全选」浮框');
    expect(block.contains('SizedBox.shrink()'), isTrue,
        reason: 'contextMenuBuilder 必须返回空组件');
    expect(block.contains('onSelectionChanged'), isTrue,
        reason: '选区必须回传给本页，否则弹不出释义浮框');
    expect(block.contains('_acceptSelection'), isTrue,
        reason: '选区要交给 unified 的 _acceptSelection');
  });

  test('选中摘录 → 浮出 SelectionAskPanel（贴顶、可拖动）', () {
    final src = _read();
    expect(src.contains('SelectionAskPanel('), isTrue,
        reason: '列表页必须复用全站同一个选区浮框');
    expect(src.contains('MovableBox('), isTrue, reason: '浮框要可拖动');
    // 贴顶出现：选中位置多在正文中段，放中间会盖住刚选中的那句话
    // （注意从 MovableBox( 处往后找——前面浮窗的 initialOffset 是另一回事）
    final mv = src.indexOf('MovableBox(');
    expect(mv, greaterThan(0));
    final i = src.indexOf('initialOffset: Offset(', mv);
    expect(i, greaterThan(0));
    // 取到这一整个 Offset( ... ) 为止（里面还嵌着 (bodySize.width - 360) / 2 这种算式）
    final open = src.indexOf('(', i);
    var depth = 0;
    var end = open;
    for (var k = open; k < src.length; k++) {
      if (src[k] == '(') depth++;
      if (src[k] == ')') {
        depth--;
        if (depth == 0) {
          end = k;
          break;
        }
      }
    }
    final ints = RegExp(r'\d+')
        .allMatches(src.substring(open + 1, end))
        .map((m) => int.parse(m.group(0)!))
        .toList();
    expect(ints, isNotEmpty);
    expect(ints.last, lessThanOrEqualTo(24),
        reason: '释义浮框要贴顶，不能盖住选中的文字');
  });

  test('五枚模式：对话只挂起，其余点一下即发', () {
    final src = _read();
    final i = src.indexOf('void _askWith(');
    expect(i, greaterThan(0), reason: '缺少 _askWith');
    final body = src.substring(i, src.indexOf('\n  void _openFloatingChat', i));
    expect(body.contains('stageSelection'), isTrue,
        reason: '「对话」只挂起选中原文，不替用户发问');
    expect(body.contains('askPrompt'), isTrue,
        reason: '释义/追问/辩难/关联要用对应模式的提示词');
    expect(body.contains('selectedText: anchor'), isTrue,
        reason: '选中原文必须作为锚点一起进提示词');
    // 「对话」分支要在 send 之前 return，别掉下去把消息发出去
    final chatIdx = body.indexOf('ChatMode.chat');
    final sendIdx = body.indexOf('svc.send(');
    expect(chatIdx, greaterThan(0));
    expect(body.indexOf('return;', chatIdx), lessThan(sendIdx),
        reason: '「对话」分支必须先 return，不能自动发问');
  });

  test('跳原文前先收起释义浮框', () {
    final src = _read();
    final i = src.indexOf('onTap: () {');
    expect(i, greaterThan(0));
    final block = src.substring(i, i + 220);
    expect(block.contains('onDismissSelection'), isTrue,
        reason: '跳转前不收浮框 → 浮框会压住跳过去的阅读器');
    expect(block.contains('openOriginalAt'), isTrue);
  });

  test('dispose 不 setState（否则退栈时 _lifecycleState == defunct 崩溃）', () {
    final src = _read();
    final i = src.indexOf('void dispose()');
    expect(i, greaterThan(0));
    final body = src
        .substring(i, src.indexOf('super.dispose()', i))
        // 注释里提到 setState 不算（本文件正在解释为什么不能调它）
        .replaceAll(RegExp(r'//.*'), '');
    expect(body.contains('setState'), isFalse,
        reason: 'dispose 里 setState 会抛 _lifecycleState != defunct');
    expect(body.contains('removeListener'), isTrue,
        reason: 'dispose 必须摘掉 ChatService 监听，避免泄漏');
  });
}
