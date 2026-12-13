import 'package:flutter/foundation.dart';

// 朗读诊断：点了喇叭却没声音时，用户可以把这里的内容复制出来，
// 直接看清「走的哪条路、引擎有没有接任务、有没有真的开口」。
//
// 为什么要有它：朗读不出声的故障链在用户侧完全是静音的——喇叭亮着、没声音、
// 也没报错，我们拿不到任何信息，只能反复猜（D286 实报）。这里把关键节点记下来：
//  · 收到的原文长度 / 清洗后待念字数（不含正文，只记长度，隐私上没有负担；
//    id 是内部标识，页内可见，用户贴出来不会泄露书的内容）；
//  · 走的是本地语音包还是系统引擎；
//  · 引擎有没有接任务（speak 返回 true/false）、有没有真的开口（onStart）、
//    是念完（done）还是报错（failed）；
//  · 界面侧认定的原因文案。
//
// 只留最近 [kDiagLimit] 条：无常驻定时器、无落盘，纯内存环形表。

/// 最多保留多少条（够看清一次「点喇叭→没声音」的完整链路）。
const int kDiagLimit = 80;

final List<String> _lines = <String>[];

/// 有新增时自增，设置页据此刷新（避免每帧重建整页）。
final ValueNotifier<int> ttsDiagTick = ValueNotifier<int>(0);

/// 最近的事件（旧的在前）。返回只读副本，调用方随便遍历。
List<String> ttsDiagLines() => List<String>.unmodifiable(_lines);

/// 记一条事件（自动打时间戳 `HH:mm:ss`）。
void ttsDiag(String event) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  _lines.add('${two(now.hour)}:${two(now.minute)}:${two(now.second)} $event');
  while (_lines.length > kDiagLimit) {
    _lines.removeAt(0);
  }
  ttsDiagTick.value++;
}

/// 清空（用户在诊断弹层里点「清空」）。
void ttsDiagClear() {
  _lines.clear();
  ttsDiagTick.value++;
}
