// D219：全站主页面在窄屏 / 小屏 + 系统字号放大下的横向溢出回归。
//
// 背景：D218 修的是摸底测「下一题」按钮在低分辨率下被挤出屏幕（纵向溢出）。
// 顺着同一类问题把 lib/screens 下的主页面挨个在小屏上跑了一遍，挖出五处
// 横向溢出（RenderFlex overflowed on the right）——都是「一行里塞了不可压缩的
// 文字/按钮，没有 Expanded/Flexible/Wrap」：
//   · widgets/anim.dart        头部图标行（首页 5 个圆形入口 + 右侧人物图占位）
//   · widgets/motivation_banner.dart  「贯通 X 点 · 连续 Y 天」统计条、里程碑类别名
//   · widgets/recommendation_card.dart 「今日推荐 · tag」标签
//   · widgets/route_cards.dart  路线卡底部「预估时长 + 共享地基」
//   · screens/llm_config_screen.dart 「端点速查」长标题
//   · screens/tts_settings_screen.dart 朗读档位右侧「音调 / 语速」
//   · screens/chapter_test.dart 「把握度」三档 chip 行、选项行 ListTile 的 Material
//
// 这些溢出在 360dp（主流安卓）或字号放大 1.3 倍时就会真的切掉内容，
// 所以这里不看源码字符串，直接把页面渲染出来断言「没有任何异常」——
// 溢出、assert、表达式异常都会被 tester.takeException() 抓到。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/about_screen.dart';
import 'package:marxism_reader/screens/analytics_dashboard.dart';
import 'package:marxism_reader/screens/badge_screen.dart';
import 'package:marxism_reader/screens/concept_graph_screen.dart';
import 'package:marxism_reader/screens/chapter_guide_screen.dart';
import 'package:marxism_reader/screens/concept_dictionary_screen.dart';
import 'package:marxism_reader/screens/chapter_test.dart';
import 'package:marxism_reader/screens/cloud_analysis_screen.dart';
import 'package:marxism_reader/screens/cloud_backup_screen.dart';
import 'package:marxism_reader/screens/data_backup_screen.dart';
import 'package:marxism_reader/screens/dialogue_history_screen.dart';
import 'package:marxism_reader/screens/home_screen.dart';
import 'package:marxism_reader/screens/imitation_screen.dart';
import 'package:marxism_reader/screens/origin_quiz_screen.dart';
import 'package:marxism_reader/screens/year_review_screen.dart';
import 'package:marxism_reader/screens/legal_screen.dart';
import 'package:marxism_reader/screens/llm_config_screen.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
import 'package:marxism_reader/screens/plan_custom_screen.dart';
import 'package:marxism_reader/screens/plan_screen.dart';
import 'package:marxism_reader/screens/review_screen.dart';
import 'package:marxism_reader/screens/profile_dashboard.dart';
import 'package:marxism_reader/screens/route_map.dart';
import 'package:marxism_reader/screens/source_browser_screen.dart';
import 'package:marxism_reader/screens/study_calendar_screen.dart';
import 'package:marxism_reader/screens/theme_reading_screen.dart';
import 'package:marxism_reader/screens/test_history_screen.dart';
import 'package:marxism_reader/screens/timeline_screen.dart';
import 'package:marxism_reader/screens/tools_screen.dart';
import 'package:marxism_reader/screens/tts_settings_screen.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/screens/writing_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

/// 小屏 / 窄屏 + 系统字号：真机上最容易出事的四种组合。
const List<(String, Size, double)> _viewports = [
  ('320x568@1.0', Size(320, 568), 1.0),
  ('320x568@1.3', Size(320, 568), 1.3),
  ('320x568@1.5', Size(320, 568), 1.5),
  ('360x640@1.0', Size(360, 640), 1.0),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  late String secId;
  late String secTitle;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    await OfflineContent.ensureQuiz();
    await OfflineContent.ensureChunks();
    final s = OfflineContent.sectionsOf('route_A').first;
    secId = '${s['id']}';
    secTitle = '${s['title'] ?? '阶段一'}';
  });

  final screens = <String, Widget Function()>{
    '首页': () => const HomeScreen(),
    '功能中心': () => const ToolsScreen(),
    '原著浏览': () => const SourceBrowserScreen(),
    '学习分析': () => const AnalyticsDashboardScreen(routeId: 'route_A'),
    '学情看板': () => const ProfileDashboardScreen(routeId: 'route_A'),
    '勋章': () => const BadgeScreen(),
    '测试历史': () => const TestHistoryScreen(routeId: 'route_A'),
    '章节地图': () => const RouteMapScreen(routeId: 'route_A', routeName: '路线 A'),
    '章节导读': () => ChapterGuideScreen(
          routeId: 'route_A',
          sectionId: secId,
          sectionTitle: secTitle,
          hasBank: true,
        ),
    '章节测试': () => ChapterTestScreen(
          routeId: 'route_A',
          sectionId: secId,
          sectionTitle: secTitle,
        ),
    '原文阅读': () => const WorkReaderScreen(work: '大众哲学', title: '大众哲学'),
    '关于': () => const AboutScreen(),
    '法律与隐私': () => const LegalScreen(),
    '大模型配置': () => const LlmConfigScreen(),
    '语音包设置': () => const TtsSettingsScreen(),
    '本机数据': () => const DataBackupScreen(),
    '云备份': () => const CloudBackupScreen(),
    '云端对话分析': () => const CloudAnalysisScreen(),
    '对话历史': () => const DialogueHistoryScreen(),
    '概念图谱': () => const ConceptGraphScreen(),
    '思想史脉络': () => const TimelineScreen(),
    '今日': () => const ReviewScreen(routeId: 'route_A'),
    '学习计划': () => const PlanScreen(routeId: 'route_A'),
    '写作训练': () => const WritingScreen(),
    '读书笔记': () => const NotesScreen(),
    '学习日历': () => const StudyCalendarScreen(routeId: 'route_A'),
    '概念词典': () => const ConceptDictionaryScreen(),
    '同主题并读': () => const ThemeReadingScreen(),
    '自定义计划': () => const PlanCustomScreen(routeId: 'route_A'),
    '学着怎么说': () => const ImitationScreen(),
    '这句在哪本书里': () => const OriginQuizScreen(),
    '学习年报': () => const YearReviewScreen(routeId: 'route_A'),
  };

  for (final screen in screens.entries) {
    for (final (name, size, scale) in _viewports) {
      testWidgets('${screen.key} @ $name 不溢出', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => ChatService()),
              ChangeNotifierProvider(create: (_) => SyncController()),
            ],
            child: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: const EdgeInsets.only(top: 24),
                textScaler: TextScaler.linear(scale),
              ),
              child: MaterialApp(theme: AppTheme.build(), home: screen.value()),
            ),
          ),
        );
        // 不能用 pumpAndSettle：勋章页有常驻呼吸动画，会一直等下去。
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        // 页面真的渲染出来了（否则下面的断言等于什么都没验）
        expect(find.byType(Scaffold), findsWidgets);

        // 溢出 / assert / 异常都会被框架记成 exception
        final errors = <String>[];
        var ex = tester.takeException();
        while (ex != null) {
          errors.add('$ex'.split('\n').first);
          ex = tester.takeException();
        }
        expect(errors, isEmpty,
            reason: '${screen.key} 在 $name 下有渲染异常（横向溢出会把内容切掉）');
      });
    }
  }
}
