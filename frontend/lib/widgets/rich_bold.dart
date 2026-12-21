import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// 极简粗体标记渲染：`**xxx**` 渲染为加粗，其余原样显示。
///
/// D195：`changelog.dart`、法律页与几个确认框的文案里本来就写了 `**加粗**`，
/// 但「关于」页的更新说明、升级后的「更新说明」弹框、重置进度与恢复备份的
/// 确认框用的是纯 `Text()` —— 星号会原样漏到界面上，用户看到的是
/// 「**不会被删除**」。统一走这个部件渲染，只有成对的 `**` 才会变加粗。
///
/// 不引 markdown 依赖的理由与法律页一致：只为几条文案不值得。
class RichBold extends StatelessWidget {
  final String text;
  final TextStyle? style;

  /// 加粗段的额外样式（默认只加粗，颜色随 [style]）。
  final TextStyle? boldStyle;

  const RichBold(this.text, {super.key, this.style, this.boldStyle});

  static const TextStyle _bold = TextStyle(fontWeight: FontWeight.w800);

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final base = style ?? DefaultTextStyle.of(context).style;
    final parts = text.split('**');
    // 少于 3 段说明 `**` 没成对（0 段或单个标记）→ 原样显示，不做任何吞字。
    if (parts.length < 3) return Text(text, style: base);
    return RichText(
      text: TextSpan(
        style: base,
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(text: parts[i], style: i.isOdd ? (boldStyle ?? _bold) : null),
        ],
      ),
    );
  }
}
