// 首页 = 选学习路线（三条路线卡片），红白渐变头部沿用原首页。
//
// 为什么改：旧首页把「路线 chips + 章节列表 + 底部主操作按钮」挤在一屏，
// 首屏信息过载；现在首页只负责「选哪条路线」，章节与「深入学习 / 查看原文」
// 交给路线地图页（screens/route_map.dart），动线变成 选路线 → 看章节 → 进章节。
//
// 头部入口：我的勋章 / 功能中心 / 日·夜模式 / 导入书籍 / 使用说明。
// 大模型 API 配置与学习分析已从首页移到「功能中心」，首页只留常用入口；
// 「学习路线」按钮已去掉——首页本身就是选路线页，留着是自指跳转。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../offline/data_compat.dart';
import '../offline/local_retry_queue.dart';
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
import 'data_backup_screen.dart';
import 'review_screen.dart';
import 'tools_screen.dart';
import 'badge_screen.dart';
import 'imported_books_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _unseenBadges = 0;
  /// 今天到期该复习的知识点数（0 = 不算这一项）。
  /// 读失败一律当 0：首页不因为复习服务出错而报错或多出提示。
  int _dueReviews = 0;

  /// 错题队列里今天到期的题数（A4，题目级，不进 SRS 队列）。
  int _retryDue = 0;

  /// 今天的计划还没打卡时的那条（含标题与连续天数）；null = 不用管。
  Map<String, dynamic>? _checkinReminder;
  /// 上次备份时间戳（毫秒）；null = 从未备份。
  int? _lastBackupTs;
  /// 时间戳是否已经读出来了 —— 必须与「读出来是 null（从未备份）」分开，
  /// 否则初始的 null 会被当成「从未备份」而误报／或像以前那样把真·未备份也一并排除。
  bool _backupTsLoaded = false;
  /// 本机有没有值得备份的数据：一条都没有时不催备份（新装第一天不打扰）。
  bool _hasBackupWorthyData = false;

  /// 点过「去备份」的时间戳（毫秒）；null = 没点过。
  /// 点过就不再弹横幅（直到下一个提醒周期）——「点了去备份提醒还在」是用户实报。
  int? _backupAckTs;

  @override
  void initState() {
    super.initState();
    // 独立挂载本页（测试/局部预览）时也把全局模式偏好读进来。
    unawaited(AppThemeMode.instance.load());
    AppThemeMode.instance.addListener(_onThemeModeChanged);
    _loadUnseenBadges();
    _loadLastBackupTs();
    _loadToday();
    // 启动时合并离线暂存并拉取断点（断点续学）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SyncController>().flush();
    });
  }

  void _onThemeModeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppThemeMode.instance.removeListener(_onThemeModeChanged);
    super.dispose();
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

  /// 读今天的三件事（D255）：到期复习 / 错题重练 / 计划打卡。
  ///
  /// 三个数各有各的来源（SRS 队列 / 错题队列 / 计划进度），但首页只画一条汇总，
  /// 出口也只有一个「今日」页 —— 以前三条并排 + 路线图一张复习卡，同一份到期
  /// 队列在五个地方各显一遍，看着就像功能重复（用户实报）。
  ///
  /// 三处都 `fresh: true` 读：自评完回首页数字必须是新的（以前首页吃 30s 缓存）。
  Future<void> _loadToday() async {
    var due = _dueReviews;
    var retry = _retryDue;
    Map<String, dynamic>? checkin;
    try {
      final items = await ReviewApi().due(fresh: true);
      due = items.length;
    } catch (_) {} // 复习服务不可用不影响首页
    try {
      retry = (LocalRetryQueue.due(routeId: 'route_A')['count'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    try {
      checkin = await DailyReminder.checkinPending(routeId: 'route_A');
    } catch (_) {} // 提醒算不出来不阻挡首页
    if (!mounted) return;
    setState(() {
      _dueReviews = due;
      _retryDue = retry;
      _checkinReminder = checkin;
    });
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
    AppThemeMode.watch(context);
    final sync = context.watch<SyncController>();
    final dark = AppThemeMode.instance.isDark;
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
                          tooltip: '日/夜模式',
                          icon: dark
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          onTap: () => AppThemeMode.instance.toggle(),
                        ),
                        _HeaderAction(
                          tooltip: '导入书籍',
                          icon: Icons.library_add_outlined,
                          onTap: () => _push(const ImportedBooksScreen()),
                        ),
                        _HeaderAction(
                          tooltip: '引导',
                          icon: Icons.help_outline_rounded,
                          onTap: () => showUsageGuide(context),
                        ),
                      ],
                    ),
                    // D257：今天是首页的常驻入口。以前只有「有到期/错题/待打卡」
                    // 时才冒出这条，等于新用户或当天做完的人找不到「今日」页；
                    // 现在永远在，没有待办时如实写「今天没有待办」。
                    _TodayBar(
                        due: _dueReviews,
                        retry: _retryDue,
                        checkin: _checkinReminder,
                        onTap: () async {
                          await _push(const ReviewScreen());
                          await _loadToday();
                        },
                        onMute: _checkinReminder == null
                            ? null
                            : () async {
                                await DailyReminder.muteToday();
                                if (!mounted) return;
                                setState(() => _checkinReminder = null);
                              },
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

/// 首页的「今日」汇总条（D255）：一条，点进「今日」页。
///
/// 文案里只放**数字**，不放三个动作入口：到期复习 / 错题重练 / 计划打卡各自的
/// 去处（自评、错题本、计划页）都在「今日」页里，首页不再各开一个门。
class _TodayBar extends StatelessWidget {
  final int due;
  final int retry;
  final Map<String, dynamic>? checkin;
  final VoidCallback onTap;
  final VoidCallback? onMute;

  const _TodayBar({
    required this.due,
    required this.retry,
    required this.checkin,
    required this.onTap,
    this.onMute,
  });

  String get _summary {
    final parts = <String>[
      if (due > 0) '复习 $due 项',
      if (retry > 0) '错题 $retry 道',
      if (checkin != null) '计划待打卡',
    ];
    if (parts.isEmpty) return '今天没有待办';
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Material(
      color: AppColors.brandSoft,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          child: Row(
            children: [
              Icon(Icons.today_outlined, size: 16, color: AppColors.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '今日 · $_summary',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.ink700),
                ),
              ),
              Text('去看看',
                  style: TextStyle(fontSize: 12, color: AppColors.brand)),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: AppColors.brand),
              if (onMute != null)
                IconButton(
                  tooltip: '今天不再提醒',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 15, color: AppColors.ink400),
                  onPressed: onMute,
                ),
            ],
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
    AppThemeMode.watch(context);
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
/// 首页顶部的「该备份了」提醒横幅。
///
/// 与 SyncNotice 同形态：一行图标 + 文案 + 操作按钮。点击直接进备份页，
/// 由用户自己决定什么时候导出（App 不强制弹窗打断阅读）。
class _BackupReminderBanner extends StatelessWidget {
  final VoidCallback onTap;

  const _BackupReminderBanner({required this.onTap});

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final color = AppColors.warning;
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
