// 功能菜单页 — 汇聚全站入口（学习分析 / 原著浏览 / 对话历史 / 错题本 / 大模型配置 / 语音包设置 / 本机数据 / 关于 / 法律与隐私）
//
// 「学习路线」入口已删（D143）：首页本身就是选学习路线页，这里再放一份是重复入口；
// 要换路线直接返回首页即可。
//
// 排序口径（D265）：**按使用频率从高到低**分五组，组的先后就是频率的先后，
// 组内按「学习闭环的先后」排（读 → 测 → 记 → 回顾 → 配置）：
//   每天用        今日 / 原著浏览 / 学习计划      —— 每天上手第一屏
//   每次学完会点  错题本 / 读书笔记 / 概念词典    —— 读完、测完顺手收尾
//   隔几天看一次  学习分析 / 学习日历 / 我的勋章 / 同主题并读
//   想深挖时才用  思想史脉络 / 写作训练 / 对话历史
//   配置与说明    语音包 / 大模型 API / 本机数据 / 关于 / 法律与隐私  —— 装一次、偶尔调
//
// 只动顺序、不动入口：仍是 19 项（d256 / d265 门禁按 `_ToolItem('名字'` 数条目）。
// 「导入书籍」是与「原著浏览」并列的读入口（用户自己带进来的书），放在它下面。
// 加/删功能时把新条目放进对应组，别打乱「越常用越靠上」这条线。
import 'package:flutter/material.dart';
import '../widgets/anim.dart';
import '../theme/app_theme.dart';
import 'analytics_dashboard.dart';
import 'source_browser_screen.dart';
import 'imported_books_screen.dart';
import 'dialogue_history_screen.dart';
import 'test_history_screen.dart';
import 'data_backup_screen.dart';
import 'llm_config_screen.dart';
import 'tts_settings_screen.dart';
import 'about_screen.dart';
import 'legal_screen.dart';
import 'badge_screen.dart';
import 'concept_dictionary_screen.dart';
import 'notes_screen.dart';
import 'plan_screen.dart';
import 'review_screen.dart';
import 'study_calendar_screen.dart';
import 'theme_reading_screen.dart';
import 'timeline_screen.dart';
import 'writing_screen.dart';

class ToolsScreen extends StatelessWidget {
  final String routeId;
  const ToolsScreen({super.key, this.routeId = 'route_A'});

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    // 组标题只在组变化时插一条；组内顺序即频率顺序。
    final items = <_ToolItem>[
      _ToolItem(
        '每天用',
        '今日',
        '到期复习 · 错题重练 · 计划打卡',
        Icons.today_outlined,
        AppColors.info,
        (_) => ReviewScreen(routeId: routeId),
      ),
      _ToolItem(
        '每天用',
        '原著浏览',
        '原著全文 · 逐段对照',
        Icons.menu_book,
        AppColors.brand,
        (_) => const SourceBrowserScreen(),
      ),
      _ToolItem(
        '每天用',
        '导入书籍',
        '自己的书 · txt/epub/pdf/mobi · 与原著同样读法',
        Icons.library_add_outlined,
        AppColors.brandDeep,
        (_) => const ImportedBooksScreen(),
      ),
      _ToolItem(
        '每天用',
        '学习计划',
        '按周推进 · 打卡 · 进度',
        Icons.event_available,
        AppColors.success,
        (_) => PlanScreen(routeId: routeId),
      ),
      _ToolItem(
        '每次学完会点',
        '错题本',
        '测试历史 · 逐题回顾',
        Icons.fact_check_outlined,
        AppColors.warning,
        (_) => TestHistoryScreen(routeId: routeId, onlyWrongDefault: true),
      ),
      _ToolItem(
        '每次学完会点',
        '读书笔记',
        '汇总各书笔记 · 导出 Markdown / Anki 卡片',
        Icons.bookmarks_outlined,
        AppColors.warning,
        (_) => const NotesScreen(),
      ),
      _ToolItem(
        '每次学完会点',
        '概念词典',
        '按名字查概念 · 定义、别名、原文出处，也能看图里的关系',
        Icons.menu_book_outlined,
        AppColors.brandDeep,
        (_) => const ConceptDictionaryScreen(),
      ),
      _ToolItem(
        '隔几天看一次',
        '学习分析',
        '健康度 · 校准 · 错因',
        Icons.insights,
        AppColors.ink,
        (_) => AnalyticsDashboardScreen(routeId: routeId),
      ),
      _ToolItem(
        '隔几天看一次',
        '学习日历',
        '哪几天在学 · 接下来 7 天复习负荷 · 导出周报',
        Icons.calendar_month_outlined,
        AppColors.info,
        (_) => StudyCalendarScreen(routeId: routeId),
      ),
      _ToolItem(
        '隔几天看一次',
        '我的勋章',
        '成就徽章 · 达成条件 · 进度追踪',
        Icons.emoji_events_rounded,
        AppColors.gold,
        (_) => BadgeScreen(routeId: routeId),
      ),
      _ToolItem(
        '隔几天看一次',
        '同主题并读',
        '同一概念在不同著作里的段落',
        Icons.library_books_outlined,
        AppColors.ink700,
        (_) => const ThemeReadingScreen(),
      ),
      _ToolItem(
        '想深挖时才用',
        '思想史脉络',
        '按年代读原著 · 历史事件',
        Icons.timeline,
        AppColors.gold,
        (_) => const TimelineScreen(),
      ),
      _ToolItem(
        '想深挖时才用',
        '写作训练',
        '论证题 · 三维评分 · 立场红线',
        Icons.edit_note,
        AppColors.brandDeep,
        (_) => const WritingScreen(),
      ),
      _ToolItem(
        '想深挖时才用',
        '对话历史',
        '会话回看 · 防偏离标记',
        Icons.forum_outlined,
        AppColors.success,
        (_) => const DialogueHistoryScreen(),
      ),
      _ToolItem(
        '配置与说明',
        '语音包设置',
        '系统语音包 · 音调语速 · 离线语音包下载',
        Icons.record_voice_over_outlined,
        AppColors.success,
        (_) => const TtsSettingsScreen(),
      ),
      _ToolItem(
        '配置与说明',
        'LLM 大模型 API 配置',
        'API Key · 端点 · 模型 · 立即生效',
        Icons.smart_toy_outlined,
        AppColors.brandDeep,
        (_) => const LlmConfigScreen(),
      ),
      _ToolItem(
        '配置与说明',
        '本机数据',
        '升级不丢 · 一键导出 · 合并恢复',
        Icons.backup_outlined,
        AppColors.info,
        (_) => const DataBackupScreen(),
      ),
      _ToolItem(
        '配置与说明',
        '关于',
        '软件版本 · 项目地址 · 作者 · 使用说明',
        Icons.info_outline,
        AppColors.gold,
        (_) => const AboutScreen(),
      ),
      _ToolItem(
        '配置与说明',
        '法律与隐私',
        '隐私政策 · 用户协议 · 免责声明 · 内容版权',
        Icons.privacy_tip_outlined,
        AppColors.info,
        (_) => const LegalScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('功能')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
          children: [
            AnimatedEntrance(
              child: GradientCard(
                radius: AppRadius.hero,
                gradient: AppColors.heroGradient,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Row(
                  children: [
                    const Icon(
                      Icons.grid_view_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            '功能中心',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            '精读 · 测验 · 学情 · 复习 · 溯源 · 配置',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ..._groupedTiles(context, items),
          ],
        ),
      ),
    );
  }

  /// 按组摊平：组变了先插一行组标题，再放这一组的卡片。
  List<Widget> _groupedTiles(BuildContext context, List<_ToolItem> items) {
    final out = <Widget>[];
    String? group;
    for (final it in items) {
      if (it.group != group) {
        group = it.group;
        if (out.isNotEmpty) out.add(const SizedBox(height: 8));
        out.add(Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: AppColors.brand.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                group,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink500,
                ),
              ),
            ],
          ),
        ));
      }
      out.add(_toolTile(context, it));
    }
    return out;
  }

  Widget _toolTile(BuildContext context, _ToolItem it) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: it.builder)),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: it.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(it.icon, color: it.color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        it.title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppColors.ink700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        it.subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.ink400,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.ink400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolItem {
  /// 所属分组（组的先后 = 使用频率的高低，见文件头排序口径）。
  final String group;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final WidgetBuilder builder;
  _ToolItem(this.group, this.title, this.subtitle, this.icon, this.color,
      this.builder);
}
