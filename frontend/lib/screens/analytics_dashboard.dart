// 学习分析看板（P3）— 学习健康度 + 掌握分布 + 保持率 + 校准 + 错因 + 短板 + 动机 + FSRS 拟合
import 'package:flutter/material.dart';

import '../widgets/rich_bold.dart';
import '../offline/local_concepts.dart';
import '../offline/local_db.dart';
import '../offline/local_dialogue_insight.dart';
import '../offline/local_quiz.dart';
import '../services/analytics_service_api.dart';
import '../services/api_client.dart';
import '../services/motivation_service_api.dart';
import '../services/review_service_api.dart';
import '../services/sync_controller.dart';
import '../widgets/dialogue_insight_card.dart';
import '../widgets/motivation_banner.dart';
import '../widgets/anim.dart';
import 'chapter_test.dart';
import '../theme/app_theme.dart';
import 'year_review_screen.dart';

const _dimLabels = {
  'materialism': '唯物论',
  'dialectics': '辩证法',
  'epistemology': '认识论',
  'historical_materialism': '历史唯物主义',
  'political_economy': '政治经济学',
};

const _levelLabels = {
  'unseen': '未接触',
  'beginner': '初学',
  'familiar': '熟悉',
  'proficient': '精通',
  'mastered': '贯通',
};

Map<String, Color> get _levelColors => {
  'unseen': AppColors.ink400,
  'beginner': AppColors.orange,
  'familiar': AppColors.warning,
  'proficient': AppColors.gold,
  'mastered': AppColors.success,
};

const _errLabels = {
  'term_misuse': '术语误用',
  'logic_gap': '逻辑断裂',
  'concept_layer_confusion': '概念层次混淆',
  'stance_deviation': '立场偏移',
  'real_unknown': '真实未掌握',
  'concept_application': '应用不当',
  'careless': '粗心',
};

/// 错因展示：未收录的编码回退到引擎统一标签（不再把内部编码抛给学习者）。
String _errName(String code) => _errLabels[code] ?? LocalQuiz.errorLabel(code);

class AnalyticsDashboardScreen extends StatefulWidget {
  final String routeId;
  const AnalyticsDashboardScreen({super.key, required this.routeId});

  @override
  State<AnalyticsDashboardScreen> createState() => _AnalyticsDashboardScreenState();
}

class _AnalyticsDashboardScreenState extends State<AnalyticsDashboardScreen> {
  final _api = AnalyticsApi();
  final _motApi = MotivationApi();
  final _reviewApi = ReviewApi();
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _motivation;
  Map<String, dynamic>? _fit;
  bool _loading = true;
  String? _error;
  bool _loadingDone = false;
  bool _busyWeak = false;
  bool _busyReset = false;
  // 分类掌握（D263）：6 个概念分类的已掌握 / 在学 / 未动条数，进页面时算一次。
  List<Map<String, dynamic>> _categories = const [];
  int _catClassified = 0;
  int _catUnmapped = 0;
  int _catNodesTotal = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 页面重新可见时刷新数据（从做题/复习返回后 initState 不执行，需主动刷新）
    if (_loadingDone && !_loading && mounted) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await _api.overview(routeId: widget.routeId);
      Map<String, dynamic>? mot;
      Map<String, dynamic>? fit;
      try {
        mot = await _motApi.state(routeId: widget.routeId);
      } catch (_) {}
      try {
        fit = await _reviewApi.fit(routeId: widget.routeId);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _data = d;
        _motivation = mot;
        _fit = fit;
        _loading = false;
        _loadingDone = true;
      });
      // 分类掌握单独一段异步（D263）：它要读概念图谱资产，塞进上面的
      // await 链会让整页卡在加载圈上（d161 用 pumpAndSettle 等页面静止，会超时）；
      // 看板主体本来不依赖它，读到再补上屏。
      // ignore: discarded_futures
      _loadCategories();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
        _loadingDone = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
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
            title: '学习分析',
            subtitle: '健康度 · 掌握分布 · 保持 · 校准',
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh, color: Colors.white),
                tooltip: '刷新',
                onPressed: _load,
              ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('加载失败：$_error', textAlign: TextAlign.center),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                    onPressed: _load, child: const Text('重试')),
                              ],
                            ),
                          ),
                        )
                      : _buildBody(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final d = _data!;
    final health = (d['health_score'] ?? 0) as int;
    final dist = (d['mastery_distribution'] as Map?)?.cast<String, dynamic>() ?? {};
    final total = (d['total_nodes'] ?? 12) as int;
    final avgRet = d['avg_retention'];
    final dueCount = (d['due_count'] ?? 0) as int;
    final cal = (d['calibration'] as Map?)?.cast<String, dynamic>() ?? {};
    final errs = (d['error_breakdown'] as Map?)?.cast<String, dynamic>() ?? {};
    final ability = (d['ability_radar'] as Map?)?.cast<String, dynamic>() ?? {};
    final weakest = (d['weakest_dim'] as Map?)?.cast<String, dynamic>() ?? {};
    final insights = LocalDialogueInsight.byNode(widget.routeId);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_motivation != null) AnimatedEntrance(child: MotivationBanner(state: _motivation!)),
        AnimatedEntrance(child: _healthCard(health, d)),
        if (insights.isNotEmpty) ...[
          const SizedBox(height: 12),
          AnimatedEntrance(
            delayMs: 40,
            child: DialogueInsightCard(insights: insights),
          ),
        ],
        const SizedBox(height: 12),
        AnimatedEntrance(
          delayMs: 60,
          child: _sectionCard('掌握度分布', [
            ..._levelLabels.entries.map((e) {
              final cnt = (dist[e.key] ?? 0) as int;
              final ratio = total == 0 ? 0.0 : cnt / total;
              final color = _levelColors[e.key] ?? AppColors.brand;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  SizedBox(
                      width: 56,
                      child: Text(e.value, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
                  Expanded(
                    child: AnimatedBar(value: ratio, height: 8, color: color),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 24,
                    child: Text('$cnt', textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: AppColors.ink500, fontWeight: FontWeight.w600)),
                  ),
                ]),
              );
            }),
            const SizedBox(height: 8),
            Text('五级按掌握度得分划分：未学 / 入门 / 熟悉 / 熟练 / 精通；'
                '得分由准确性、难度、稳定性、对话参与、费曼表达五项加权合成。',
                style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
          ]),
        ),
        const SizedBox(height: 12),
        AnimatedEntrance(delayMs: 80, child: _categoryCard()),
        const SizedBox(height: 12),
        AnimatedEntrance(
          delayMs: 100,
          child: _sectionCard('记忆与复习', [
            _kv('平均记忆保持率', avgRet == null ? '—' : '${(avgRet * 100).toStringAsFixed(0)}%'),
            _kv('到期积压', '$dueCount 项'),
            _kv('累计作答', '${d['total_attempts'] ?? 0} 题'),
            _kv('平均得分', d['avg_score'] == null ? '—' : '${((d['avg_score'] as num) * 100).toStringAsFixed(0)}%'),
            const SizedBox(height: 8),
            Text('保持率按记忆半衰期衰减估算：距上次复习越久越低，到期积压会拉低健康度。',
                style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
          ]),
        ),
        const SizedBox(height: 12),
        AnimatedEntrance(delayMs: 140, child: _calibrationCard(cal)),
        const SizedBox(height: 12),
        AnimatedEntrance(
          delayMs: 180,
          child: _sectionCard('错因分布', errs.isEmpty
              ? [Text('暂无明显错误，继续保持', style: TextStyle(fontSize: 12, color: AppColors.ink500))]
              : errs.entries.map((e) {
                  final label = _errName(e.key);
                  return _kv(label, '${e.value} 次');
                }).toList()),
        ),
        const SizedBox(height: 12),
        AnimatedEntrance(
          delayMs: 220,
          child: _sectionCard('能力短板', [
            _kv('最弱维度', weakest['dim'] == null ? '—' : '${_dimLabels[weakest['dim']] ?? weakest['dim']}'),
            _kv('短板得分', weakest['score'] == null ? '—' : '${((weakest['score'] as num) * 100).toStringAsFixed(0)}%'),
            const SizedBox(height: 8),
            ...ability.entries.map((e) {
              final v = (e.value as num).toDouble();
              final low = (weakest['dim'] == e.key);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  SizedBox(width: 88, child: Text(_dimLabels[e.key] ?? e.key, style: const TextStyle(fontSize: 12))),
                  Expanded(child: AnimatedBar(value: v, height: 7, color: low ? AppColors.danger : AppColors.brand)),
                  const SizedBox(width: 8),
                  Text('${(v * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              );
            }),
            const SizedBox(height: 8),
            Text('维度得分 = 该维度已评估知识点的掌握度均值（未评估节点不记 0 分）。',
                style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
            const SizedBox(height: 12),
            // D239：短板看完不给「怎么补」的落点，等于只诊断不开方。
            // 按「薄弱点最集中且这一章还有题」生成一小组专练，练完回来这里会重算。
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busyWeak ? null : _weakPractice,
                icon: _busyWeak
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.bolt_rounded, size: 19),
                label: Text(_busyWeak ? '正在挑题…' : '练一组薄弱点'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        AnimatedEntrance(delayMs: 260, child: _fitCard()),
        const SizedBox(height: 12),
        AnimatedEntrance(delayMs: 300, child: _yearReviewCard()),
        const SizedBox(height: 24),
        _dataManageCard(),
      ],
    );
  }

  /// 读概念图谱资产，算出 6 个分类的三档条数。
  ///
  /// 失败只记一条 debugPrint 并整块不显示 —— 概念图谱是可选资产，
  /// 缺了不该拦学情看板（但也绝不静默吞错，d198 门禁按这条口径卡）。
  Future<void> _loadCategories() async {
    Map<String, dynamic> cats;
    try {
      await LocalConcepts.ensure();
      cats = LocalConcepts.categoryMastery(widget.routeId);
    } catch (e) {
      debugPrint('分类掌握不可用：$e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _categories =
          (cats['categories'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];
      _catClassified = (cats['classified'] as num?)?.toInt() ?? 0;
      _catUnmapped = (cats['unmapped'] as num?)?.toInt() ?? 0;
      _catNodesTotal = (cats['nodes_total'] as num?)?.toInt() ?? 0;
    });
  }

  /// 分类掌握（D263）：87 条能对上概念的知识点按 6 个分类摊开。
  ///
  /// 为什么按知识点算而不是按概念算：掌握度本来记在知识点上，65 个概念里
  /// 只有 62 个有考点，按概念算剩下的格子永远是「未动」；
  /// 112 条知识点里 87 条能字面对上概念，摊到 6 个分类上才看得出哪一块偏弱。
  /// 对不上概念的 25 条**不计入**，卡片底部如实报数，不拿它们凑满 112。
  ///
  /// 三档只在掌握度五级上归并（不改写掌握度）：绿=已掌握（proficient /
  /// mastered）、橙=在学（有记录未到 proficient）、灰=还没开始。
  Widget _categoryCard() {
    if (_categories.isEmpty) return const SizedBox.shrink();
    return _sectionCard('分类掌握', [
      Text(
        '把能对上概念的知识点按 6 个分类摊开：绿=已掌握，橙=在学，灰=还没开始。'
        '掌握度照旧记在知识点上，这里只做归并，不改分数。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          _catLegend(AppColors.success, '已掌握'),
          const SizedBox(width: 12),
          _catLegend(AppColors.warning, '在学'),
          const SizedBox(width: 12),
          _catLegend(AppColors.ink400, '未动'),
        ],
      ),
      const SizedBox(height: 8),
      ..._categories.map((c) {
        final m = (c['mastered'] as num?)?.toInt() ?? 0;
        final l = (c['learning'] as num?)?.toInt() ?? 0;
        final u = (c['untouched'] as num?)?.toInt() ?? 0;
        final n = (c['nodes'] as num?)?.toInt() ?? 0;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Tooltip(
            message: '${c['category']}：已掌握 $m · 在学 $l · 未动 $u（共 $n 条知识点）',
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  child: Text(
                    '${c['category'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.ink700),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: SizedBox(
                      height: 9,
                      child: n == 0
                          ? ColoredBox(color: AppColors.line)
                          : Row(
                              children: [
                                if (m > 0)
                                  Expanded(
                                    flex: m,
                                    child: ColoredBox(
                                        color: AppColors.success),
                                  ),
                                if (l > 0)
                                  Expanded(
                                    flex: l,
                                    child: ColoredBox(
                                        color: AppColors.warning),
                                  ),
                                if (u > 0)
                                  Expanded(
                                    flex: u,
                                    child: ColoredBox(
                                        color: AppColors.ink400),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 58,
                  child: Text(
                    '$m·$l·$u',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink500),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
      const SizedBox(height: 8),
      Text(
        '知识点总数 $_catNodesTotal 条，其中 $_catClassified 条能对上概念并计入'
        '（同一条对上多个概念时只算一次）；其余 $_catUnmapped 条暂无对应概念。',
        style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400),
      ),
    ]);
  }

  Widget _catLegend(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(fontSize: 11, color: AppColors.ink500)),
        ],
      );

  /// 学习年报（A4）：把这一年已经发生的事数一遍，不新增功能中心入口。
  Widget _yearReviewCard() {
    return _sectionCard('这一年', [
      Text(
        '把这段时间的学习摊开看：学了多少天、最长连续多少天、做了多少题、'
        '写下多少笔记、掌握到哪一步。数字全部来自本机记录，不做估算。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.tonalIcon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => YearReviewScreen(routeId: widget.routeId),
            ),
          ),
          icon: const Icon(Icons.auto_awesome_outlined, size: 18),
          label: const Text('查看学习年报', style: TextStyle(fontSize: 12.5)),
        ),
      ),
    ]);
  }

  /// 数据管理：本机数据清除入口（使用说明里承诺的「应用内可重置进度」）。
  Widget _dataManageCard() {
    return _sectionCard('数据管理', [
      Text(
        '学习进度、作答记录、掌握度、复习计划与学情信号都存于本机。'
        '如需清空重来，可重置学习进度（阅读笔记与原文标注不受影响，'
        '学习路线、字号与朗读设置、大模型 API 配置也会保留；操作不可恢复）。',
        style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _busyReset ? null : _resetProgress,
        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
        label: const Text('重置学习进度'),
      ),
    ]);
  }

  Future<void> _resetProgress() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置学习进度？'),
        content: const RichBold(
          '将清除：掌握度、章节进度、作答记录、测验记录、复习计划、学情信号与勋章记录。\n\n'
          '阅读笔记、划线与书签**不会**被清除；学习路线、字号与朗读设置、'
          '大模型 API 配置也**不会**动。此操作不可恢复，建议先到「本机数据」页导出一份备份。',
          style: TextStyle(fontSize: 14, height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认重置')),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    setState(() => _busyReset = true);
    try {
      await LocalDb.resetLearning();
      // 清掉离线待同步队列：重置前的事件若回灌会把旧进度又写回来。
      await SyncController.clearQueue();
      // 清缓存：重置后各接口要立刻返回空数据，而不是命中重置前的缓存。
      ApiClient.invalidatePrefix();
      if (!mounted) return;
      setState(() => _busyReset = false);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyReset = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('重置失败：$e')));
    }
  }

  /// D239 薄弱点专练：挑出薄弱点最集中的那一章，练 3 道马上能练的题。
  Future<void> _weakPractice() async {
    setState(() => _busyWeak = true);
    try {
      final plan = await LocalQuiz.weakPracticePlan(widget.routeId);
      if (!mounted) return;
      setState(() => _busyWeak = false);
      if (plan == null) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('暂时没有可练的薄弱题：薄弱知识点所在的章节还没配题，先去学几节再来。')));
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChapterTestScreen(
            routeId: widget.routeId,
            sectionId: plan.sectionId,
            sectionTitle: plan.sectionTitle,
            retryItemIds: plan.itemIds,
          ),
        ),
      );
      if (mounted) await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyWeak = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('暂时没能挑出题：$e')));
    }
  }

  Widget _fitCard() {
    final fit = _fit;
    if (fit == null) return const SizedBox.shrink();
    final available = fit['available'] == true;
    final cur = (fit['current'] as Map?)?.cast<String, dynamic>() ?? {};
    final sug = (fit['suggested'] as Map?)?.cast<String, dynamic>() ?? {};
    return _sectionCard('复习参数自校准（FSRS）', [
      if (!available)
        Text('${fit['message'] ?? '样本不足，继续积累复习记录'}',
            style: TextStyle(fontSize: 12, color: AppColors.ink500))
      else ...[
        _kv('复习成功率', '${((fit['succ_rate'] ?? 0) * 100).toStringAsFixed(0)}%'),
        _kv('当前增益系数', '${cur['gain']}'),
        _kv('建议增益系数', '${sug['gain']}'),
        const SizedBox(height: 4),
        Text('${fit['note'] ?? ''}', style: TextStyle(fontSize: 12, color: AppColors.ink700)),
      ],
      const SizedBox(height: 4),
      Text('说明：基于你的真实复习日志估计记忆增益，仅给建议不自动改配置。',
          style: TextStyle(fontSize: 10, color: AppColors.ink400)),
    ]);
  }

  Widget _healthCard(int health, Map<String, dynamic> d) {
    // 无作答/无评估时健康度没有意义：不显示 0 分（刺眼）也不显示虚高分，
    // 直接给「—」并提示先做一次章节测试。
    final hasData = d['has_data'] == true;
    final color = !hasData
        ? AppColors.ink400
        : health >= 75
            ? AppColors.success
            : health >= 50
                ? AppColors.warning
                : AppColors.danger;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        AnimatedProgressRing(
          value: hasData ? health / 100 : 0,
          size: 92,
          strokeWidth: 10,
          color: color,
          center: hasData
              ? CountUp(
                  value: health,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color),
                )
              : Text('—',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('学习健康度', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text('已评估 ${d['assessed_nodes'] ?? 0}/${d['total_nodes'] ?? 0} 个知识点 · 连续学习 ${d['streak_days'] ?? 0} 天',
                style: TextStyle(fontSize: 12, color: AppColors.ink700)),
            const SizedBox(height: 4),
            Text(
                hasData
                    ? '掌握面 40% · 长期保持 25% · 元认知校准 15% · 近期正确 20%（无数据的维度不计入，权重按剩余维度归一）'
                    : '还没有作答记录：先做一次章节测试，健康度就会开始计算（无数据的维度不计分）',
                style: TextStyle(fontSize: 11, color: AppColors.ink400, height: 1.4)),
          ]),
        ),
      ]),
    );
  }

  Widget _calibrationCard(Map<String, dynamic> cal) {
    final verdict = cal['verdict'] ?? 'unknown';
    final color = verdict == 'overconfident'
        ? AppColors.danger
        : verdict == 'underconfident'
            ? AppColors.brand
            : verdict == 'calibrated'
                ? AppColors.success
                : AppColors.ink500;
    final label = {
      'overconfident': '元认知：偏高估',
      'underconfident': '元认知：偏低估',
      'calibrated': '元认知：校准良好',
      'unknown': '元认知：数据不足',
    }[verdict];
    final icon = verdict == 'calibrated'
        ? Icons.verified
        : verdict == 'unknown'
            ? Icons.help_outline
            : Icons.tune;
    return _sectionCard(
      '元认知校准',
      [Text('${cal['tip'] ?? ''}', style: const TextStyle(fontSize: 12, height: 1.5))],
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 4),
        Text('$label', style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _sectionCard(String title, List<Widget> children, {Widget? trailing}) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
        boxShadow: AppShadows.soft,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 4,
              height: 15,
              decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            ?trailing,
          ]),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(k, style: TextStyle(fontSize: 13, color: AppColors.ink500)),
        const Spacer(),
        Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
