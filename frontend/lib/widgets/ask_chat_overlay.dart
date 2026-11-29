// 「选中一段话 → 追问」的统一落点（弹层里用）。
//
// 为什么单独抽出来：
//  · 会话浮窗（FloatingChat）的打开逻辑原本在三个页面各抄了一份
//    （导读页 / 阅读器 / 相关原文列表页），弹层里再抄第四份必然漏关监听；
//  · 导弹层（GUIDE-* 导读溯源卡片）没有原著分片可定位，不能像阅读器那样
//    「带着选文跳进原文」，只能在会话里追问，所以需要一个不依赖页面的入口。
//
// 行为与页面一致：总阅（对话）只挂起选文等用户自己打字，其余四种模式点一下就发。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/message.dart';
import '../services/chat_service.dart';
import '../services/tts.dart';
import 'floating_chat.dart';
import 'related_original_button.dart';

/// 把选中文字交给会话并弹出会话浮窗，返回关闭函数（调用方不用时必须调）。
VoidCallback askOnSelection(BuildContext host, String text, ChatMode mode) {
  final svc = host.read<ChatService>();
  final overlay = Overlay.of(host, rootOverlay: true);
  final size = MediaQuery.of(host).size;
  final w = (size.width - 64).clamp(280.0, 372.0);
  final h = (size.height * 0.62).clamp(300.0, 560.0);

  OverlayEntry? entry;
  late VoidCallback close;

  void markDirty() {
    if (entry != null && entry!.mounted) entry!.markNeedsBuild();
  }

  close = () {
    // 浮窗收起后正在念的那条既看不到也点不到，必须先停。
    ttsStop();
    svc.removeListener(markDirty);
    if (entry != null && entry!.mounted) entry!.remove();
    entry = null;
  };

  entry = OverlayEntry(
    builder: (_) => FloatingChat(
      turns: svc.turns,
      status: svc.status,
      criticalReading: svc.criticalReading,
      onToggleCritical: svc.toggleCriticalReading,
      onSend: (t) => svc.send(content: t),
      onClear: svc.clear,
      onClose: close,
      onOpenOriginal: (ids) async {
        close();
        await showRelatedOriginals(host, ids);
      },
      stagedSelection: svc.stagedSelection,
      onClearStaged: svc.clearStagedSelection,
      pending: svc.pending,
      error: svc.lastError,
      onRetry: svc.retryLast,
      initialOffset: Offset(size.width - w - 16, 96),
      bounds: size,
      size: Size(w, h),
    ),
  );
  svc.addListener(markDirty);
  overlay.insert(entry!);

  final anchor = text.trim();
  if (mode == ChatMode.chat) {
    svc.stageSelection(text: anchor);
  } else {
    svc.switchMode(mode);
    svc.send(content: mode.askPrompt(), selectedText: anchor);
  }
  return close;
}
