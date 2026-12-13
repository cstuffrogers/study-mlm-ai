// 一次「点了喇叭却没出声」的失败事件。
//
// 为什么要有它：本机引擎的失败路径（系统引擎没装中文语音、引擎拒读这段文字、
// 本地语音包载入失败/被清理）以前只写进 debugPrint。用户侧看到的现象只有
// 「图标亮一下就灭，一句声都没有」—— 分不清是语音包没装、文本有问题，还是坏了。
// 用户报「导入书籍的原文界面喇叭和耳机都不能发音」就是这么被藏起来的。
//
// 带上 [id] 之后，提示只由「刚才那一条」负责弹，同页多个喇叭不会一起弹；
// 连续朗读（耳机）也能凭 `reader-auto-` 前缀判断该不该收摊。
class TtsFailure {
  const TtsFailure(this.id, this.message);

  /// 发起这次朗读的条目 id（与 ttsSpeak(id:) 一致）。
  final String id;

  /// 给用户看的原因（一句话，可带「去设置」入口）。
  final String message;

  @override
  String toString() => 'TtsFailure($id, $message)';
}
