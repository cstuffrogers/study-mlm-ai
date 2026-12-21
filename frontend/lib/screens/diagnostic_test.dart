// 摸底测页（T015）— 渐变头图 + 动画进度 + 单题卡 + 跳过 + 结果页推荐起点
import 'package:flutter/material.dart';
import 'dart:math';
import '../services/routes_service.dart';
import '../models/learning_models.dart';
import '../services/choice_shuffle.dart';
import '../widgets/anim.dart';
import '../theme/app_theme.dart';

class DiagnosticTestScreen extends StatefulWidget {
  final String routeId;
  final String routeName;
  const DiagnosticTestScreen({
    super.key,
    required this.routeId,
    required this.routeName,
  });

  @override
  State<DiagnosticTestScreen> createState() => _DiagnosticTestScreenState();
}

class _DiagnosticTestScreenState extends State<DiagnosticTestScreen> {
  final _svc = RoutesService();
  String? _diagId;
  List<QuizItem> _items = [];
  final Map<String, String> _answers = {};
  final Random _rng = Random();
  final Map<String, List<int>> _optOrder = {}; // itemId -> 展示顺序（origAt）
  int _index = 0;
  /// 题卡在滚动区里：翻页要回到题首，否则上一题滚了一半，下一题只剩半截。
  final ScrollController _scrollCtl = ScrollController();
  bool _loading = true;
  Map<String, dynamic>? _result;
  /// 拉题失败的原文：不能一直转圈，也不能把「加载失败」说成「题库建设中」。
  String? _error;
  /// 提交中：摸底结果重复提交会覆盖第一次的成绩，必须挡住连点。
  bool _submitting = false;

  /// section_id → 「阶段N · 标题」。结果里只有 id，直接显示就成了 `sec_A_03`。
  final Map<String, String> _secLabels = {};

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    if (mounted && _error != null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    // 标题表取不到也不影响做题：失败就退回显示 id（不编造标题）。
    try {
      for (final s in await _svc.sections(widget.routeId)) {
        final t = s.title.trim();
        _secLabels[s.id] = t.isEmpty ? s.id : '阶段 ${s.stageNo} · $t';
      }
    } catch (_) {}
    try {
      final j = await _svc.startDiagnostic(widget.routeId);
      final items = ((j['items'] as List?) ?? const [])
          .map((e) => QuizItem.fromJson(e as Map<String, dynamic>))
          .toList();
      if (!mounted) return;
      setState(() {
        _diagId = j['diag_id'] as String?;
        _items = items;
        _optOrder.clear();
        for (final it in _items) {
          if (it.options.length > 1) {
            _optOrder[it.id] = shuffledOptionOrder(it.options.length, _rng);
          }
        }
        _loading = false;
      });
    } catch (e) {
      // 没有这一步，拉题失败就永远转圈：界面既没有错误也没有出口。
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _items = [];
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _scrollCtl.dispose();
    super.dispose();
  }

  /// 翻页：题卡在滚动区里，翻完必须回题首（否则停在上一题的滚动偏移上）。
  void _go(int next) {
    if (next < 0 || next >= _items.length) return;
    setState(() => _index = next);
    if (_scrollCtl.hasClients) _scrollCtl.jumpTo(0);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_diagId == null) {
      setState(
        () => _result = {'recommended_start': null, 'note': '该路线题库建设中，可跳过摸底'},
      );
      return;
    }
    _submitting = true;
    try {
      final payload = _items
          .map((e) => {'item_id': e.id, 'answer': _origAnswer(e)})
          .toList();
      final res = await _svc.submitDiagnostic(_diagId!, payload);
      if (!mounted) return;
      setState(() => _result = res);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('摸底结果提交失败：$e')),
      );
    } finally {
      _submitting = false;
    }
  }

  /// 把展示字母映回原始选项字母（后续判分/统计基于原始顺序）。
  String _origAnswer(QuizItem it) {
    final raw = _answers[it.id] ?? '';
    final order = _optOrder[it.id];
    if (order == null || raw.isEmpty) return raw;
    final pos = raw.codeUnitAt(0) - 65;
    if (pos < 0 || pos >= order.length) return raw;
    return displayLetterToOrig(pos, order);
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_result != null) return _buildResult();
    if (_items.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('摸底测')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _error == null ? Icons.construction : Icons.cloud_off_rounded,
                  size: 54,
                  color: AppColors.ink400,
                ),
                const SizedBox(height: 12),
                Text(
                  _error == null
                      ? '该路线题库建设中，可跳过摸底直接选起点。'
                      : '摸底测没加载出来：$_error',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  FilledButton(
                    onPressed: _start,
                    child: const Text('重试'),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('跳过'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final it = _items[_index];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          GradientHeader(
            leading: Builder(
              builder: (ctx) => IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: '返回',
                onPressed: () => Navigator.maybePop(ctx),
              ),
            ),
            title: widget.routeName,
            subtitle: '摸底测 · 定位你的起点',
            height: 110,
            actions: [
              TextButton(
                onPressed: _submit,
                child: const Text('跳过', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    // 题卡必须能滚：低分辨率或题干/选项长的时候，原来「Column + Spacer
                    // + 按钮行」会整页溢出，按钮被画到屏幕外，连点都点不到。
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _scrollCtl,
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '第 ${_index + 1} / ${_items.length} 题',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.ink500,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${((_index + 1) / _items.length * 100).toStringAsFixed(0)}%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.brand,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            AnimatedBar(value: (_index + 1) / _items.length, height: 8),
                            const SizedBox(height: 22),
                            AnimatedEntrance(
                              key: ValueKey(_index),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.card,
                                  borderRadius: BorderRadius.circular(AppRadius.card),
                                  border: Border.all(color: AppColors.line),
                                  boxShadow: AppShadows.soft,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      it.stem,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        height: 1.5,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    // 选项卡外层是带背景色的 Container：RadioListTile 的水波纹只能画在
                                    // 最近的 Material 上，不垫这一层点击就没反馈（Debug 下还会 assert）。
                                    Material(
                                      type: MaterialType.transparency,
                                      child: RadioGroup<String>(
                                        groupValue: _answers[it.id],
                                        onChanged: (v) =>
                                            setState(() => _answers[it.id] = v!),
                                        child: Column(
                                          children: List.generate(it.options.length, (
                                            pos,
                                          ) {
                                            final letter = String.fromCharCode(
                                              65 + pos,
                                            );
                                            final order = _optOrder[it.id];
                                            final optIdx =
                                                (order != null && pos < order.length)
                                                ? order[pos]
                                                : pos;
                                            final opt = it.options[optIdx].toString();
                                            final selected = _answers[it.id] == letter;
                                            return Padding(
                                              padding: const EdgeInsets.only(bottom: 6),
                                              child: InkWell(
                                                borderRadius: BorderRadius.circular(10),
                                                onTap: () => setState(
                                                  () => _answers[it.id] = letter,
                                                ),
                                                // 选中态的底色必须由 Material 画：如果放在 RadioListTile
                                                // 上层的带色 Container/DecoratedBox 里，水波纹与点击反馈
                                                // 会被盖住（Debug 下 Flutter 直接 assert）。
                                                child: Material(
                                                  color: selected
                                                      ? AppColors.brandSoft.withValues(
                                                          alpha: 0.5,
                                                        )
                                                      : Colors.transparent,
                                                  borderRadius: BorderRadius.circular(
                                                    10,
                                                  ),
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      borderRadius:
                                                          BorderRadius.circular(10),
                                                      border: Border.all(
                                                        color: selected
                                                            ? AppColors.brand
                                                                  .withValues(
                                                                    alpha: 0.5,
                                                                  )
                                                            : Colors.transparent,
                                                      ),
                                                    ),
                                                    child: RadioListTile<String>(
                                                      dense: true,
                                                      contentPadding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                          ),
                                                      activeColor: AppColors.brand,
                                                      value: letter,
                                                      title: Text(
                                                        '$letter. $opt',
                                                        style: const TextStyle(
                                                          fontSize: 14,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          }),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        if (_index > 0)
                          OutlinedButton.icon(
                            onPressed: () => _go(_index - 1),
                            icon: const Icon(Icons.chevron_left, size: 18),
                            label: const Text('上一题'),
                          ),
                        const Spacer(),
                        SizedBox(
                          height: 46,
                          child: _index < _items.length - 1
                              ? FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.brand,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => _go(_index + 1),
                                  icon: const Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                  ),
                                  label: const Text('下一题'),
                                )
                              : FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.brand,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: _submit,
                                  icon: const Icon(Icons.check, size: 18),
                                  label: const Text('提交'),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _label(Object? id) {
    final k = '${id ?? ''}';
    return _secLabels[k] ?? k;
  }

  Widget _buildResult() {
    // 全章达标时后端不再给「起点」（不给假起点），这里改口说清结果；
    // 题库建设中（note）也要给出一句人话，不能把空着的起点卡片当结论摆出去。
    final note = '${_result!['note'] ?? ''}';
    final allCleared = _result!['all_cleared'] == true;
    final startLabel = note.isNotEmpty
        ? '题库情况'
        : (allCleared ? '全部章节达标' : '建议起点');
    final start = note.isNotEmpty
        ? note
        : (allCleared
            ? '每一章都已达标，可以从任意一章开始'
            : _label(_result!['recommended_start']));
    final skip = (_result!['skippable'] as List?) ?? const [];
    final reinforce = (_result!['to_reinforce'] as List?) ?? const [];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          GradientHeader(
            leading: Builder(
              builder: (ctx) => IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: '返回',
                onPressed: () => Navigator.maybePop(ctx),
              ),
            ),
            title: '摸底结果',
            subtitle: allCleared ? '整条路线都已达标' : '已为你定位起点',
            height: 110,
          ),
          Expanded(
            child: AuroraBackground(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  AnimatedEntrance(
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [AppColors.warmSoft, AppColors.goldSoft],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.hero),
                        border: Border.all(color: AppColors.dangerLine),
                      ),
                      child: Column(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              gradient: AppColors.brandGradient,
                              shape: BoxShape.circle,
                              boxShadow: AppShadows.lift,
                            ),
                            child: const Icon(
                              Icons.flag,
                              color: Colors.white,
                              size: 26,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            startLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.ink500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            start,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (skip.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    AnimatedEntrance(
                      delayMs: 80,
                      child: _resultSection(
                        '可跳过章节',
                        Icons.fast_forward,
                        skip.map((e) => _resultRow(_label(e))).toList(),
                      ),
                    ),
                  ],
                  if (reinforce.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    AnimatedEntrance(
                      delayMs: 140,
                      child: _resultSection(
                        '需补强',
                        Icons.error_outline,
                        reinforce
                            .map(
                              (e) => _resultRow(
                                '${e['name']}',
                                subtitle: '${e['reason'] ?? ''}',
                              ),
                            )
                            .toList(),
                        danger: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        '开始学习',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultSection(
    String title,
    IconData icon,
    List<Widget> rows, {
    bool danger = false,
  }) {
    final color = danger ? AppColors.danger : AppColors.brand;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...rows,
        ],
      ),
    );
  }

  Widget _resultRow(String text, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 5),
            child: Icon(Icons.circle, size: 6, color: AppColors.ink400),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: const TextStyle(fontSize: 13.5)),
                if (subtitle != null && subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.ink400,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
