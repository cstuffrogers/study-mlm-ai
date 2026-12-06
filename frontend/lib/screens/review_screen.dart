// 今日复习（D237）—— 把已经算好的到期队列做成功能入口。
//
// 为什么必须有这一页：间隔复习的算法（`LocalMastery.dueReviews()` 与后端
// `review_service.due_reviews()`）一直在跑，但此前只作为「学习分析 → 记忆与复习」
// 里的一个数字影响健康度，用户**看不到今天该复习什么** —— 等于 SRS 没做成功能。
//
// 口径（与后端同源，不另造一套）：
//  · 队列顺序完全交给 `dueReviews()`（风险降序 → node_id 升序），本页不再排序；
//  · 自评三档：记得 / 有点模糊 / 想不起来 → correctRatio 1.0 / 0.6 / 0.2，
//    交给 `LocalMastery.applyReview()` 回写稳定性与下次复习时间；
//  · 没有掌握记录的知识点**不进队列**（`applyReview` 也不凭空建档），
//    所以空态是「今天没有到期的复习」，而不是「你还没学」；
//  · 复习完立刻显示「再复习一次 / 回学习」两个出口，不自动退出页面。
import 'package:flutter/material.dart';

import '../models/learning_models.dart';
import '../services/review_service_api.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';

class ReviewScreen extends StatefulWidget {
  final String routeId;
  const ReviewScreen({super.key, this.routeId = 'route_A'});

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _loading = true;
  bool _busy = false;
  List<ReviewItem> _items = const [];
  int _reviewed = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<ReviewItem> items;
    try {
      items = await ReviewApi().due(routeId: widget.routeId, fresh: true);
    } catch (_) {
      // 队列读不出来不清空已有内容：最坏是不刷新，不能显示成「没有待复习」
      items = _items;
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _rate(ReviewItem item, double ratio) async {
    if (_busy) return;
    setState(() => _busy = true);
    var applied = false;
    var message = '';
    try {
      final r = await ReviewApi().submit(
        nodeId: item.nodeId,
        correctRatio: ratio,
        routeId: widget.routeId,
      );
      applied = r['applied'] == true;
      message = '${r['reason'] ?? ''}';
    } catch (_) {
      applied = false;
      message = '没记住这次结果，稍后再试';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (applied) {
        _reviewed += 1;
        _items = _items.where((x) => x.nodeId != item.nodeId).toList();
      }
    });
    _snack(applied
        ? (ratio >= 0.8 ? '已记录：记得。下次复习时间已后移' : '已记录：还需要再看一遍')
        : (message.isEmpty ? '没有记下这次结果' : message));
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 2),
      ));
  }

  String _levelLabel(double score) {
    if (score >= 0.85) return '已掌握';
    if (score >= 0.6) return '基本掌握';
    if (score >= 0.35) return '刚起步';
    return '薄弱';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('今日复习'),
        actions: [
          IconButton(
            tooltip: '刷新队列',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                    _summary(),
                    const SizedBox(height: 12),
                    if (_items.isEmpty) _empty() else ..._cards(),
                    if (_reviewed > 0) ...[
                      const SizedBox(height: 8),
                      _doneNote(),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _summary() {
    final n = _items.length;
    final minutes = (n * 0.5).ceil();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_repeat_rounded,
                  size: 18, color: AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  n == 0 ? '今天没有到期的复习' : '待复习 $n 个知识点',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink900,
                  ),
                ),
              ),
              if (n > 0)
                Text('约 $minutes 分钟',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.ink500)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            n == 0
                ? '按记忆曲线排的队已经清空了。去学新内容，或看看学情分析。'
                : '顺序按「忘得最快」排在前面。凭印象自评就行，不用翻原文。',
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink700),
          ),
        ],
      ),
    );
  }

  List<Widget> _cards() {
    return [
      for (final item in _items) ...[
        _card(item),
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _card(ReviewItem item) {
    final keep = (item.retention * 100).round();
    final days = item.elapsedDays.toStringAsFixed(item.elapsedDays < 10 ? 1 : 0);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink900,
                  ),
                ),
              ),
              _pill('${_levelLabel(item.score)} · 掌握 ${(item.score * 100).round()}%'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '距上次复习 $days 天 · 记忆保持约 $keep%',
            style: const TextStyle(fontSize: 12, color: AppColors.ink500),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _rateButton(
                  item,
                  '记得',
                  Icons.check_circle_outline_rounded,
                  1.0,
                  AppColors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _rateButton(
                  item,
                  '有点模糊',
                  Icons.help_outline_rounded,
                  0.6,
                  AppColors.warning,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _rateButton(
                  item,
                  '想不起来',
                  Icons.refresh_rounded,
                  0.2,
                  AppColors.ink500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rateButton(
      ReviewItem item, String label, IconData icon, double ratio, Color color) {
    return SizedBox(
      height: 34,
      child: OutlinedButton.icon(
        onPressed: _busy ? null : () => _rate(item, ratio),
        icon: Icon(icon, size: 15, color: color),
        label: Text(label, style: TextStyle(fontSize: 12, color: color)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          side: BorderSide(color: color.withValues(alpha: 0.45)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.chip),
          ),
        ),
      ),
    );
  }

  Widget _pill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.brandSoft,
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Text(text,
            style: const TextStyle(fontSize: 11, color: AppColors.brand)),
      );

  Widget _empty() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          const Icon(Icons.done_all_rounded,
              size: 34, color: AppColors.success),
          const SizedBox(height: 10),
          Text(
            _reviewed > 0 ? '这一轮复习完成了' : '今天没有到期的复习',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.ink900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _reviewed > 0
                ? '已复习 $_reviewed 个知识点，下次到期时会自动排进来。'
                : '学过、并且掌握度在 0.2 以上的知识点，按记忆曲线到期后会自动排进这里。',
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 12, height: 1.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(
                onPressed: _load,
                child: const Text('刷新队列'),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('回学习'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _doneNote() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.goldSoft,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Row(
        children: [
          const Icon(Icons.emoji_events_outlined,
              size: 16, color: AppColors.gold),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '本轮已记下 $_reviewed 次复习，打卡与勋章会一起更新。',
              style: const TextStyle(fontSize: 12, color: AppColors.ink700),
            ),
          ),
        ],
      ),
    );
  }
}
