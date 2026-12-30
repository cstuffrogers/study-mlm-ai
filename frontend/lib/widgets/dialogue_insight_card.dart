// D312：「从对话看你的理解」卡片（学情档案与学习分析共用）。
//
// 口径：
//   · 只展示用户自己说过的对话证据（source=dialogue），按知识点归并；
//   · 正向复述/举例优先展示，误解单独标记；
//   · 原话可点回对话历史并高亮那条消息；
//   · 不展示内部节点 id，也不在界面上改掌握度。
import 'package:flutter/material.dart';

import '../offline/local_dialogue_insight.dart';
import '../screens/dialogue_history_screen.dart';
import '../theme/app_theme.dart';

class DialogueInsightCard extends StatelessWidget {
  final List<Map<String, dynamic>> insights;

  const DialogueInsightCard({super.key, required this.insights});

  void _openDialogueQuote(BuildContext context, Map<String, dynamic> q) {
    final id = '${q['dialogue_id'] ?? ''}'.trim();
    if (id.isEmpty) return;
    final seqRaw = q['message_seq'];
    final seq = seqRaw is int ? seqRaw : int.tryParse('${seqRaw ?? ''}');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DialogueHistoryScreen(
          initialDialogueId: id,
          initialMessageSeq: seq,
        ),
      ),
    );
  }

  String _dateLabel(String iso) =>
      iso.length >= 10 ? iso.substring(0, 10) : '';

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('从对话看你的理解',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(
          '来自你在对话框里自己说过的话，只作学习参考；点一句可以回到那段对话。',
          style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < insights.length; i++) ...[
          if (i > 0) const Divider(height: 22),
          _buildInsightGroup(context, insights[i]),
        ],
      ]),
    );
  }

  Widget _buildInsightGroup(BuildContext context, Map<String, dynamic> g) {
    final status = '${g['status'] ?? LocalDialogueInsight.statusExposure}';
    final statusLabel =
        '${g['status_label'] ?? LocalDialogueInsight.statusLabels[status] ?? '提到过'}';
    final color = status == LocalDialogueInsight.statusApplication
        ? AppColors.success
        : status == LocalDialogueInsight.statusRecognition
            ? AppColors.brand
            : status == LocalDialogueInsight.statusMisconception
                ? AppColors.danger
                : AppColors.ink500;
    final sectionTitle = '${g['section_title'] ?? ''}'.trim();
    final meta = [
      if (sectionTitle.isNotEmpty) sectionTitle,
      '${g['dialogues'] ?? 0} 段对话',
      '${g['total'] ?? 0} 条记录',
    ].join(' · ');
    final quotes = ((g['quotes'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Text('${g['node_name'] ?? ''}',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink700)),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(statusLabel,
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: color)),
        ),
      ]),
      const SizedBox(height: 3),
      Text(meta,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10.5, color: AppColors.ink400)),
      if (g['has_misconception'] == true &&
          status != LocalDialogueInsight.statusMisconception)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('也出现过误解，建议回到章节用验证题核对。',
              style: TextStyle(fontSize: 11, color: AppColors.danger)),
        ),
      for (final q in quotes)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openDialogueQuote(context, q),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '“${q['quote'] ?? ''}”',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: AppColors.ink700),
                  ),
                  const SizedBox(height: 5),
                  Row(children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text('${q['level_label'] ?? ''}',
                          style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: color)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        [
                          if ('${q['dialogue_title'] ?? ''}'.trim().isNotEmpty)
                            '《${q['dialogue_title']}》',
                          if (_dateLabel('${q['created_at'] ?? ''}').isNotEmpty)
                            _dateLabel('${q['created_at'] ?? ''}'),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 10.5, color: AppColors.ink400),
                      ),
                    ),
                    Icon(Icons.open_in_new,
                        size: 12, color: AppColors.ink400),
                  ]),
                ],
              ),
            ),
          ),
        ),
    ]);
  }
}
