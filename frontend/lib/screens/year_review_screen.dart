// 学习年报（A4 / D259）—— 一年一份，只数已经发生的事。
//
// 不做积分、不做排名、不生成假数据：窗口内活跃不足 7 天就明说「再学几天再来」。
// 每个数字都来自原页面同源（见 `local_year_review.dart` 头注释）。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../offline/local_year_review.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';

class YearReviewScreen extends StatefulWidget {
  final String routeId;
  const YearReviewScreen({super.key, required this.routeId});

  @override
  State<YearReviewScreen> createState() => _YearReviewScreenState();
}

class _YearReviewScreenState extends State<YearReviewScreen> {
  bool _loading = true;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Map<String, dynamic> d = const {};
    try {
      d = await LocalYearReview.build(widget.routeId);
    } catch (_) {
      d = const {};
    }
    if (!mounted) return;
    setState(() {
      _data = d;
      _loading = false;
    });
  }

  int _n(String k) => (_data[k] as num?)?.toInt() ?? 0;

  String get _range {
    final s = '${_data['start_date'] ?? ''}';
    final e = '${_data['end_date'] ?? ''}';
    if (s.isEmpty || e.isEmpty) return '';
    return '$s 至 $e';
  }

  Future<void> _share() async {
    final rate = (_data['accuracy'] as num?)?.toDouble();
    final lines = <String>[
      '我的学习年报（$_range）',
      '· 学习 ${_n('active_days')} 天，最长连续 ${_n('longest_streak')} 天',
      if (_n('attempts') > 0)
        '· 作答 ${_n('attempts')} 道，答对 ${_n('correct')} 道'
            '${rate == null ? '' : '（${(rate * 100).round()}%）'}',
      if (_n('notes') > 0) '· 写下 ${_n('notes')} 条笔记，涉及 ${_n('note_works')} 部原著',
      '· 已掌握知识点 ${_n('mastered')} 个（共 ${_n('total_nodes')} 个）',
      '',
      '原著原话、逐段可查；数字全部来自本机记录。',
    ];
    SharePlus.instance.share(ShareParams(text: lines.join('\n')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('学习年报'),
        actions: [
          if (!_loading && _data['available'] == true)
            IconButton(
              tooltip: '导出文字版',
              icon: const Icon(Icons.ios_share_rounded, size: 20),
              onPressed: _share,
            ),
        ],
      ),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  _header(),
                  const SizedBox(height: 12),
                  if (_data['available'] != true) ..._notYet() else ..._report(),
                ],
              ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppRadius.hero),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          const _Stamp(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('学习年报',
                    style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink900)),
                const SizedBox(height: 4),
                Text(
                  _range.isEmpty ? '只数本机记录' : _range,
                  style: const TextStyle(fontSize: 11, color: AppColors.ink500),
                ),
                const SizedBox(height: 6),
                const Text('每个数字都来自你各页留下的记录，不做估算、不补零。',
                    style: TextStyle(
                        fontSize: 11.5, height: 1.5, color: AppColors.ink700)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _notYet() => [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('这一段时间学满了 ${_n('active_days')} 天',
                  style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink900)),
              const SizedBox(height: 8),
              Text(
                '年报至少要 ${LocalYearReview.minDays} 天有学习记录才出得来，'
                '现在还差 ${math.max(0, LocalYearReview.minDays - _n('active_days'))} 天。'
                '先照常学，过几天再来，那时候数字才是真的。',
                style: const TextStyle(
                    fontSize: 12.5, height: 1.7, color: AppColors.ink700),
              ),
            ],
          ),
        ),
      ];

  List<Widget> _report() => [
        _bigNumbers(),
        const SizedBox(height: 12),
        if (_n('attempts') > 0) ...[_quizCard(), const SizedBox(height: 12)],
        if (_n('notes') > 0) ...[_notesCard(), const SizedBox(height: 12)],
        _masteryCard(),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '这一年只写了你自己看得到的数字：不排名、不上传、不跟别人比。',
            style: TextStyle(fontSize: 11, height: 1.6, color: AppColors.ink400),
          ),
        ),
      ];

  Widget _bigNumbers() {
    final cells = [
      ('学习天数', '${_n('active_days')}'),
      ('最长连续', '${_n('longest_streak')}'),
      ('当前连击', '${_n('streak_days')}'),
    ];
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: _card(
              pad: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cells[i].$2,
                      style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                          color: AppColors.brand)),
                  const SizedBox(height: 4),
                  Text(cells[i].$1,
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.ink500)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _quizCard() {
    final rate = (_data['accuracy'] as num?)?.toDouble() ?? 0;
    final pct = (rate * 100).round();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('做题',
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${_n('attempts')}',
                  style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      color: AppColors.ink900)),
              const SizedBox(width: 4),
              const Padding(
                padding: EdgeInsets.only(bottom: 3),
                child: Text('道作答',
                    style: TextStyle(fontSize: 11.5, color: AppColors.ink500)),
              ),
              const Spacer(),
              Text('答对 ${_n('correct')} 道 · $pct%',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.ink700)),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedBar(value: rate, height: 8),
          const SizedBox(height: 8),
          Text(
            pct >= 80
                ? '正确率不低；继续把错题弄明白，比多刷几套更管用。'
                : pct >= 60
                    ? '一半以上是对的；错的那几类才是真正要补的。'
                    : '答对的不多没关系，先把错过的题按知识点补一遍。',
            style: const TextStyle(
                fontSize: 11.5, height: 1.6, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }

  Widget _notesCard() {
    final top = ((_data['top_works'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('读书与笔记',
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          const SizedBox(height: 8),
          Text('写下 ${_n('notes')} 条笔记，涉及 ${_n('note_works')} 部原著',
              style: const TextStyle(
                  fontSize: 12.5, height: 1.6, color: AppColors.ink700)),
          if (top.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final w in top)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.menu_book_outlined,
                        size: 15, color: AppColors.ink400),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${w['work'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.ink700)),
                    ),
                    Text('${w['count'] ?? 0} 条',
                        style: const TextStyle(
                            fontSize: 11, color: AppColors.ink400)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _masteryCard() => _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('掌握情况',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
            const SizedBox(height: 8),
            Text(
              _n('assessed_nodes') == 0
                  ? '还没有测过的知识点，做一次摸底测或章节测试，这里就会有数。'
                  : '已掌握 ${_n('mastered')} 个，测过 ${_n('assessed_nodes')} 个，'
                      '全部 ${_n('total_nodes')} 个知识点。',
              style: const TextStyle(
                  fontSize: 12.5, height: 1.7, color: AppColors.ink700),
            ),
            if (_n('total_nodes') > 0) ...[
              const SizedBox(height: 10),
              AnimatedBar(
                  value: (_n('mastered') / math.max(1, _n('total_nodes')))
                      .clamp(0.0, 1.0),
                  height: 8),
            ],
          ],
        ),
      );

  Widget _card({required Widget child, double pad = 14}) => Container(
        width: double.infinity,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );
}

/// 自绘印章：双圈 + 年份字样，纯装饰，不承载任何数字。
class _Stamp extends StatelessWidget {
  const _Stamp();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: CustomPaint(painter: _StampPainter(DateTime.now().year.toString())),
    );
  }
}

class _StampPainter extends CustomPainter {
  final String year;
  _StampPainter(this.year);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = AppColors.brand;
    canvas.drawCircle(c, r - 1, paint);
    canvas.drawCircle(c, r - 5, paint..strokeWidth = 0.8);
    final tp = TextPainter(
      text: TextSpan(
        text: year,
        style: const TextStyle(
            fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.brand),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _StampPainter old) => old.year != year;
}
