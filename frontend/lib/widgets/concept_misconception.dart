import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'chunk_tag.dart';

/// 概念详情里的「常见误解」块（D264）。
///
/// 三层口径（与 `backend/content/concept_graph.py: MISCONCEPTIONS` 一致）：
///  · 第①层 `wrong`：学生容易想歪的话术，教学口径、教材通识级；
///  · 第②层 `why`：一句话纠正，同样不是原文摘抄；
///  · 第③层 `quote` + `chunk_id`：**原著原话**，必须能在真实分片里逐字找到，
///    点「读这一段原文」直接跳过去核对。
///
/// 所以标题必须写明「教学口径，非原著原文」，引文另起一行标「原著原话」——
/// 不许把前两句说成原著观点（内容红线）。
class ConceptMisconceptionBlock extends StatelessWidget {
  /// `{wrong, why, chunk_id, quote}`；缺这一层就不显示整块。
  final Map<String, dynamic> data;

  const ConceptMisconceptionBlock({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final wrong = '${data['wrong'] ?? ''}'.trim();
    final why = '${data['why'] ?? ''}'.trim();
    final quote = '${data['quote'] ?? ''}'.trim();
    final chunkId = '${data['chunk_id'] ?? ''}'.trim();
    if (wrong.isEmpty && why.isEmpty && quote.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(AppRadius.chip + 2),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.priority_high_rounded,
                  size: 14, color: AppColors.warning),
              const SizedBox(width: 4),
              const Expanded(
                child: Text(
                  '常见误解（教学口径，非原著原文）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          if (wrong.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '容易想歪成：「$wrong」',
              style: const TextStyle(
                  fontSize: 12.5, height: 1.7, color: AppColors.ink700),
            ),
          ],
          if (why.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '其实是：$why',
              style: const TextStyle(
                  fontSize: 12.5, height: 1.7, color: AppColors.ink900),
            ),
          ],
          if (quote.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.chip),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '原著原话',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brand,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '「$quote」',
                    style: const TextStyle(
                        fontSize: 12.5, height: 1.7, color: AppColors.ink900),
                  ),
                  if (chunkId.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ChunkTag(
                      chunkId: chunkId,
                      label: '读这一段原文',
                      fallbackText: quote,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
