// 首页 = 选学习路线（三条路线卡片），红白渐变头部沿用原首页。
//
// 为什么改：旧首页把「路线 chips + 章节列表 + 底部主操作按钮」挤在一屏，
// 首屏信息过载；现在首页只负责「选哪条路线」，章节与「深入学习 / 查看原文」
// 交给路线地图页（screens/route_map.dart），动线变成 选路线 → 看章节 → 进章节。
//
// 头部入口（四个，等等）：功能中心 / LLM 大模型 API 配置 / 学习分析 / 使用说明。
// 「学习路线」按钮已去掉——首页本身就是选路线页，留着是自指跳转。
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../offline/data_compat.dart';
import '../offline/local_daily.dart';
import '../services/sync_controller.dart';
import '../services/badge_service_api.dart';
import '../services/daily_reminder.dart';
import '../services/review_service_api.dart';
import '../services/backup_reminder.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/author_art.dart';
import '../widgets/brand_title.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/route_cards.dart';
import '../widgets/sync_notice.dart';
import 'analytics_dashboard.dart';
import 'plan_screen.dart';
import 'daily_screen.dart';
import 'data_backup_screen.dart';
import 'llm_config_screen.dart';
import 'review_screen.dart';
import 'tools_screen.dart';
import 'badge_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _unseenBadges = 0;
  /// 今天到期该复习的知识点数（0 = 不显示首页复习条）。
  /// 读失败一律当 0：首页不因为复习服务出错而报错或多出提示。
  int _dueReviews = 0;

  /// 今天该打卡的提醒（有到期复习时让位给复习条，一次只说一件事）。
  Map<String, dynamic>? _checkinReminder;
  /// 上次备份时间戳（毫秒）；null = 从未备份。
  int? _lastBackupTs;
  /// 时间戳是否已经读出来了 —— 必须与「读出来是 null（从未备份）」分开，
  /// 否则初始的 null 会被当成「从未备份」而误报／或像以前那样把真·未备份也一并排除。
  bool _backupTsLoaded = false;
  /// 本机有没有值得备份的数据：一条都没有时不催备份（新装第一天不打扰）。
  bool _hasBackupWorthyData = false;
  /// 今日原文（A3）：取不到就留空，首页不显示这一条，不塞占位文案。
  String _dailyQuote = '';
  String _dailyConcept = '';

  /// 点过「去备份」的时间戳（毫秒）；null = 没点过。
  /// 点过就不再弹横幅（直到下一个提醒周期）——「点了去备份提醒还在」是用户实报。
  int? _backupAckTs;

  @override
  void initState() {
    super.initState();
    _loadUnseenBadges();
    _loadLastBackupTs();
    _loadDueReviews();
    _loadReminder();
    _loadDaily();
    // 启动时合并离线暂存并拉取断点（断点续学）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SyncController>().flush();
    });
  }

  /// 读上次备份时间：决定首页要不要弹「该备份了」提醒。
  /// 读取失败不阻断首页（最坏情况 = 不提醒）。
  Future<void> _loadLastBackupTs() async {
    try {
      final ts = await BackupReminder.readLastTs();
      final ack = await BackupReminder.readAckTs();
      var hasData = false;
      try {
        final s = await DataCompat.stats();
        hasData = s.entries
            .where((e) => e.key != 'llm_configured')
            .any((e) => e.value > 0);
      } catch (_) {
        hasData = true; // 统计不出来就按「有数据」算：宁可多提醒，不能漏提醒
      }
      if (!mounted) return;
      setState(() {
        _lastBackupTs = ts;
        _backupAckTs = ack;
        _backupTsLoaded = true;
        _hasBackupWorthyData = hasData;
      });
    } catch (_) {} // 提醒失败不阻断首页
  }

  /// 点「去备份」：先把这一轮提醒静默掉，再进备份页；回来重读时间戳。
  /// 回来重读是为了「在备份页真导出了」的情况 —— 那时横幅本来也不该再出现。
  Future<void> _openBackupFromBanner() async {
    try {
      await BackupReminder.markBannerHandled();
    } catch (_) {} // 标记失败不阻挡进页面（最多下次再提醒一次）
    if (!mounted) return;
    setState(() => _backupAckTs = DateTime.now().millisecondsSinceEpoch);
    await _push(const DataBackupScreen());
    if (!mounted) return;
    await _loadLastBackupTs();
  }

  Future<void> _loadUnseenBadges() async {
    try {
      final r = await BadgeApi.unseen(routeId: 'route_A', fresh: true);
      final n = (r['count'] as num?)?.toInt() ?? 0;
      if (mounted) setState(() => _unseenBadges = n);
    } catch (_) {} // 提醒失败不阻断首页
  }

  /// 每日一学（A3）：今天的那条原文。按日期定种子，同一天重开还是同一条。
  Future<void> _loadDaily() async {
    try {
      final d = await LocalDaily.today(routeId: 'route_A');
      final q = (d['quote'] as Map?)?.cast<String, dynamic>();
      if (q == null) return;
      final quote = '${q['quote'] ?? ''}'.trim();
      if (quote.isEmpty) return;
      if (!mounted) return;
      setState(() {
        _dailyQuote = quote;
        _dailyConcept = '${q['concept'] ?? ''}';
      });
    } catch (_) {} // 取不到就不显示，首页不因为这条报错
  }

  /// 今天的提醒（P3-14）：到期复习优先，其次才是「计划还没打卡」。
  Future<void> _loadReminder() async {
    try {
      final r = await DailyReminder.today(routeId: 'route_A');
      if (!mounted) return;
      setState(() => _checkinReminder = r?['kind'] == 'checkin' ? r : null);
    } catch (_) {} // 提醒算不出来不阻挡首页
  }

  /// 取到期复习数量：只有 > 0 才在首页加一行入口。
  Future<void> _loadDueReviews() async {
    try {
      final items = await ReviewApi().due();
      if (mounted) setState(() => _dueReviews = items.length);
    } catch (_) {} // 复习服务不可用不影响首页
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  /// 头部红白图高度：窄屏收小，宽屏恢复 116。
  static double _artHeight(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return (w * 0.30).clamp(88.0, 116.0);
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncController>();
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // 仅在有离线暂存或同步状态提示时显示
            if (sync.pending > 0 || !sync.online)
              SyncNotice(
                message: sync.message.isNotEmpty ? sync.message : '离线暂存 ${sync.pending} 条进度',
                offline: !sync.online,
                onRetry: () => context.read<SyncController>().flush(),
              ),
            // 本机数据是唯一副本（allowBackup=false），N 天没导出就提示备份。
            // 从未备份过（ts == null）也算过期 —— 否则新用户永远看不到提醒，
            // 而他们手上恰好只有一份没备份的数据。
            if (_backupTsLoaded &&
                _hasBackupWorthyData &&
                BackupReminder.shouldShowBanner(_lastBackupTs, _backupAckTs))
              _BackupReminderBanner(onTap: _openBackupFromBanner),
            Expanded(
              child: AuroraBackground(
                child: Column(
                  children: [
                    GradientHeader(
                      // 标题走自定义组件（两行「唯物」/「马哲精读」），
                      // titleHeight 是它在未缩放下的实测总高，供头部预留空间。
                      title: '唯物 马哲精读',
                      titleWidget: const BrandTitle(),
                      titleHeight: BrandTitle.baseHeight,
                      subtitle: '先选学习路线，再进章节精读',
                      // 头像高度随屏宽收一点：窄屏（360dp）上 116 高的横幅图宽达 177，
                      // 占掉近一半头部宽度会把标题挤成省略号。
                      art: AuthorArt(asset: kHomeArt, height: _artHeight(context)),
                      artWidth: AuthorArt.widthFor(
                          asset: kHomeArt, height: _artHeight(context)),
                      // 人物图往上提一点：贴底看着「压边」，用户要求不要太靠底。
                      artBottomInset: 12,
                      // 入口放在头部而不是右下浮动按钮：浮动按钮会压住底部主操作。
                      actions: [
                        _HeaderAction(
                          tooltip: '我的勋章',
                          icon: Icons.emoji_events_rounded,
                          badgeCount: _unseenBadges,
                          onTap: () async {
                            // 必须在从勋章页**返回之后**再刷新红点数量：
                            // 以前是进页面之前刷一次，收下勋章回来数字照旧挂着。
                            await _push(const BadgeScreen());
                            await _loadUnseenBadges();
                          },
                        ),
                        _HeaderAction(
                          tooltip: '功能中心',
                          icon: Icons.grid_view_rounded,
                          onTap: () => _push(const ToolsScreen()),
                        ),
                        _HeaderAction(
                          tooltip: 'LLM 大模型 API 配置',
                          icon: Icons.smart_toy_outlined,
                          onTap: () => _push(const LlmConfigScreen()),
                        ),
                        _HeaderAction(
                          tooltip: '学习分析',
                          icon: Icons.insights_rounded,
                          onTap: () =>
                              _push(const AnalyticsDashboardScreen(routeId: 'route_A')),
                        ),
                        _HeaderAction(
                          tooltip: '引导',
                          icon: Icons.help_outline_rounded,
                          onTap: () => showUsageGuide(context),
                        ),
                      ],
                    ),
                    if (_dueReviews > 0)
                      _DueReviewBar(
                        count: _dueReviews,
                        onTap: () async {
                          await _push(const ReviewScreen());
                          await _loadDueReviews();
                        },
                      ),
                    if (_dueReviews == 0 && _checkinReminder != null)
                      _CheckinReminderBar(
                        title: '${_checkinReminder!['title'] ?? ''}',
                        streak: (_checkinReminder!['streak'] as num?)?.toInt() ?? 0,
                        onTap: () async {
                          await _push(const PlanScreen(routeId: 'route_A'));
                          await _loadReminder();
                        },
                        onMute: () async {
                          await DailyReminder.muteToday();
                          if (!mounted) return;
                          setState(() => _checkinReminder = null);
                        },
                      ),
                    if (_dailyQuote.isNotEmpty)
                      _DailyBar(
                        quote: _dailyQuote,
                        concept: _dailyConcept,
                        onTap: () => _push(const DailyScreen()),
                      ),
                    const Expanded(child: RouteCardsView()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首页的「每日一学」条（A3）：一天一条原文，点进去看今天那道题。
///
/// 只在真取到原文时显示：取不到就整条不画，不用「暂无内容」占掉路线卡片的位置。
class _DailyBar extends StatelessWidget {
  final String quote;
  final String concept;
  final VoidCallback onTap;

  const _DailyBar({
    required this.quote,
    required this.concept,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.wb_sunny_outlined,
                    size: 17, color: AppColors.brand),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      quote.length > 46 ? '${quote.substring(0, 46)}…' : quote,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, height: 1.4, color: AppColors.ink700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      concept.isEmpty ? '每日一学 · 还有一道题' : '$concept · 每日一学',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10.5, color: AppColors.ink400),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18, color: AppColors.ink400),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 首页头部的圆形图标入口（白描边、半透明底，压在红色渐变上可读）。
class _HeaderAction extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final int badgeCount;

  const _HeaderAction({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.white.withValues(alpha: 0.16),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Stack(
                alignment: Alignment.topRight,
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 19, color: Colors.white),
                  if (badgeCount > 0)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        width: 16,
                        height: 16,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 2, vertical: 0),
                        constraints: const BoxConstraints(minWidth: 16),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.danger,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          badgeCount > 99 ? '99+' : '$badgeCount',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 首页的「今天有几个待复习」入口条（D237）。
///
/// 只在到期数 > 0 时出现：没有待复习就不占屏 —— 首页是选路线页，
/// 常驻一条空提示只会把路线卡片往下挤。
class _DueReviewBar extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _DueReviewBar({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.goldSoft,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.event_repeat_rounded,
                  size: 16, color: AppColors.gold),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '今天有 $count 个知识点到期复习',
                  style: const TextStyle(fontSize: 12, color: AppColors.ink700),
                ),
              ),
              const Text('去复习',
                  style: TextStyle(fontSize: 12, color: AppColors.brand)),
              const Icon(Icons.chevron_right_rounded,
                  size: 16, color: AppColors.brand),
            ],
          ),
        ),
      ),
    );
  }
}

/// 首页的「今天的打卡还没做」提醒条（P3-14）。
///
/// 只提醒一件事，且给一个「今天不再提醒」的出口：提醒是为了不漏，不是为了烦人。
class _CheckinReminderBar extends StatelessWidget {
  final String title;
  final int streak;
  final VoidCallback onTap;
  final VoidCallback onMute;

  const _CheckinReminderBar({
    required this.title,
    required this.streak,
    required this.onTap,
    required this.onMute,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.brandSoft,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              const Icon(Icons.today_outlined, size: 16, color: AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  streak > 0
                      ? '今天的计划还没打卡 · 已连续 $streak 天'
                      : '今天的计划还没打卡',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.ink700),
                ),
              ),
              const Text('去打卡',
                  style: TextStyle(fontSize: 12, color: AppColors.brand)),
              IconButton(
                tooltip: '今天不再提醒',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 15, color: AppColors.ink400),
                onPressed: onMute,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 首页顶部的「该备份了」提醒横幅。
///
/// 与 SyncNotice 同形态：一行图标 + 文案 + 操作按钮。点击直接进备份页，
/// 由用户自己决定什么时候导出（App 不强制弹窗打断阅读）。
class _BackupReminderBanner extends StatelessWidget {
  final VoidCallback onTap;

  const _BackupReminderBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = const Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: color.withValues(alpha: 0.1),
      child: Row(
        children: [
          Icon(Icons.backup_rounded, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '本机数据是唯一副本，建议每周导出一份备份，防丢机或卸载重装',
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
          TextButton(
            onPressed: onTap,
            child: const Text('去备份', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
