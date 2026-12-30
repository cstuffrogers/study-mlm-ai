// 学情档案/仪表盘（T040）— 渐变头图 + 雷达 + 薄弱点TOP-N + 总结卡 + 时间筛选 + 空态
import 'package:flutter/material.dart';
import '../models/learning_models.dart';
import '../offline/local_db.dart';
import '../offline/local_dialogue_insight.dart';
import '../offline/offline_content.dart';
import '../services/mastery_service_api.dart';
import '../widgets/dialogue_insight_card.dart';
import '../widgets/radar_chart.dart';
import '../widgets/weak_point_card.dart';
import '../widgets/anim.dart';
import '../theme/app_theme.dart';
import 'chapter_guide_screen.dart';
import 'chapter_test.dart';
import 'analytics_dashboard.dart';
import 'cloud_analysis_screen.dart';

const _dimLabels = {
  'materialism': '唯物论',
  'dialectics': '辩证法',
  'epistemology': '认识论',
  'historical_materialism': '历史唯物主义',
  'political_economy': '政治经济学',
};

class ProfileDashboardScreen extends StatefulWidget {
  final String routeId;
  const ProfileDashboardScreen({super.key, required this.routeId});

  @override
  State<ProfileDashboardScreen> createState() => _ProfileDashboardScreenState();
}

class _ProfileDashboardScreenState extends State<ProfileDashboardScreen> {
  final _api = MasteryApi();
  Profile? _profile;
  Map<String, dynamic>? _summary;
  bool _loading = true;
  String? _error;
  String _period = 'week';
  bool _loadingDone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 页面重新可见时刷新数据（从章节测试返回后 initState 不执行，需主动刷新）
    if (_loadingDone && !_loading && mounted) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      await LocalDb.ensure();
      final p = await _api.profile(routeId: widget.routeId);
      final s = await _api.summary(routeId: widget.routeId, period: _period);
      if (!mounted) return;
      setState(() {
        _profile = p;
        _summary = s;
        _loading = false;
        _loadingDone = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
        _loadingDone = true;
      });
    }
  }

  /// 薄弱点所属章节：先用后端/单机回传的 section_id，没有就从知识点反查。
  ///
  /// 以前这里写的是 `sectionId.isNotEmpty ? sectionId : 'sec_A_02'` —— 没有章节的
  /// 知识点会被静默导航到《提纲》那一章，用户点「补学测验」做题却做到另一章（D193）。
  /// 推不出章节就明确说一声，不把人塞到别的章。（D192 同类地雷：写死的默认 id）
  void _openWeak(WeakPoint w, {required bool test}) {
    var sid = w.sectionId;
    if (sid.isEmpty) sid = '${OfflineContent.node(w.nodeId)?['section_id'] ?? ''}';
    if (sid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('这个知识点暂时没有对应的章节，请到章节地图里进入')));
      return;
    }
    Navigator.push(context, MaterialPageRoute(
        builder: (_) => test
            ? ChapterTestScreen(
                routeId: widget.routeId,
                sectionId: sid,
                sectionTitle: '${w.name} · 补学测验')
            : ChapterGuideScreen(
                routeId: widget.routeId,
                sectionId: sid,
                sectionTitle: '${w.name} · 深入学习')));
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
            title: '学情档案',
            subtitle: '五维能力 · 薄弱点 · AI 学习总结',
            actions: [
              PopupMenuButton<String>(
                initialValue: _period,
                icon: const Icon(Icons.filter_alt_outlined, color: Colors.white),
                onSelected: (v) {
                  setState(() => _period = v);
                  _load();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'week', child: Text('近一周')),
                  PopupMenuItem(value: 'month', child: Text('近一月')),
                  PopupMenuItem(value: 'all', child: Text('全部')),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.insights, color: Colors.white),
                tooltip: '学习分析',
                onPressed: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => AnalyticsDashboardScreen(routeId: widget.routeId))),
              ),
              IconButton(
                icon: const Icon(Icons.cloud_outlined, color: Colors.white),
                tooltip: '云端对话分析',
                onPressed: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => CloudAnalysisScreen(routeId: widget.routeId))),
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
    final p = _profile!;
    // 雷达画布需要 ≥3 个顶点才会绘制：只评估了 1~2 个维度时多边形会消失。
    // 未评估维度补 0.0（与分析页 ability_radar 的五维形状一致），保证雷达形状稳定。
    final radarValues = <String, double>{
      for (final d in _dimLabels.keys) d: 0.0,
      for (final e in p.abilityRadar.entries)
        e.key: (e.value as num).toDouble(),
    };
    // 空态判据：无评估节点即无学情数据。单机版中做题/复习/自评都会落掌握记录，
    // 「无评估节点」等价于「无作答记录」；旧判据（weakPoints 为空且雷达全 0）
    // 因未评估节点也算薄弱点而基本永不触发。
    final isEmpty = p.assessedNodes == 0;
    final insights = LocalDialogueInsight.byNode(widget.routeId);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AnimatedEntrance(
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: AppColors.line),
              boxShadow: AppShadows.soft,
            ),
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Row(children: [
                Container(
                  width: 4,
                  height: 16,
                  decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 8),
                const Text('五维能力雷达', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ]),
              const SizedBox(height: 10),
              RadarChart(values: radarValues, labels: _dimLabels, size: 240),
              const SizedBox(height: 8),
              Text('维度得分 = 该维度已评估知识点的掌握度均值（未评估维度不记 0 分）。',
                  style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        if (insights.isNotEmpty) ...[
          AnimatedEntrance(
            delayMs: 40,
            child: DialogueInsightCard(insights: insights),
          ),
          const SizedBox(height: 12),
        ],
        if (isEmpty)
          AnimatedEntrance(
            delayMs: 80,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.line),
              ),
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(children: [
                  Icon(Icons.auto_stories_outlined, size: 52, color: AppColors.ink400),
                  SizedBox(height: 12),
                  Text('还没有学情数据，去学习并完成一次章节测试吧～',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.ink500)),
                ]),
              ),
            ),
          )
        else ...[
          if (_summary != null) AnimatedEntrance(delayMs: 60, child: _buildSummaryCard(_summary!)),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 6),
            child: Text('薄弱点 TOP-N', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          ...p.weakPoints.take(5).toList().asMap().entries.map((e) => AnimatedEntrance(
                delayMs: 120 + e.key * 55,
                child: WeakPointCard(
                  item: e.value,
                  onReinforce: () => _openWeak(e.value, test: true),
                  onDeepLearn: () => _openWeak(e.value, test: false),
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildSummaryCard(Map<String, dynamic> s) {
    final mastered = (s['mastered'] as List?) ?? const [];
    final reinforce = (s['to_reinforce'] as List?) ?? const [];
    final nextStep = s['next_step'] ?? '';
    return GradientCard(
      gradient: LinearGradient(
        colors: [AppColors.warmSoft, AppColors.goldSoft],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.auto_awesome, size: 18, color: AppColors.brand),
            SizedBox(width: 6),
            Text('AI 学习总结', style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _statPill('已掌握', '${mastered.length}', AppColors.success),
            const SizedBox(width: 10),
            _statPill('待巩固', '${reinforce.length}', AppColors.danger),
          ]),
          const SizedBox(height: 10),
          if (mastered.isNotEmpty)
            Text('已掌握 ${mastered.length} 项：${mastered.take(4).join('、')}',
                style: TextStyle(fontSize: 13, color: AppColors.success, height: 1.5)),
          if (reinforce.isNotEmpty)
            Text('待巩固 ${reinforce.length} 项：${reinforce.take(4).join('、')}',
                style: TextStyle(fontSize: 13, color: AppColors.danger, height: 1.5)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.card.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              Icon(Icons.arrow_forward_rounded, size: 16, color: AppColors.brand),
              const SizedBox(width: 6),
              Expanded(
                child: Text('下一步：$nextStep',
                    style: TextStyle(fontSize: 13, color: AppColors.ink700)),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _statPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, color: AppColors.ink500)),
      ]),
    );
  }
}
