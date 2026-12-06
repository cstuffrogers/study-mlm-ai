// P1-6：原文 → 概念（阅读器长按段落「看这一段的要点」）。
//
// 反向链路以前是断的：概念能跳回原文段落，读到一段话却不知道它对应哪个概念。
// 匹配口径故意保守（宁少勿滥）：
//   · 只认「概念名或原文别名在正文里真出现」，不做推理式贴标签；
//   · 单字概念名不参与（几乎每段都含，纳入等于没筛）；
//   · 长的命中优先（「矛盾的普遍性与特殊性」先于「矛盾」）；
//   · 匹配不到就直说匹配不到。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_concepts.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/chat_service.dart';
import 'package:marxism_reader/services/sync_controller.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  const work = '大众哲学';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await LocalConcepts.ensure();
  });

  test('段落里真出现的概念才算命中，且长名优先', () {
    final hits = LocalConcepts.conceptsInText('实践是检验真理的唯一标准，人民群众是历史的创造者。');
    final names = hits.map((h) => '${h['name']}').toList();
    expect(names, contains('实践'));
    expect(names, contains('实践标准'));
    expect(names, contains('人民群众'));
    // 长名优先：具体概念排在泛化概念前面
    expect(names.indexOf('实践标准') < names.indexOf('实践'), isTrue);
    // 命中的用词也要如实回报（用户要能看出「凭什么说这段在讲这个概念」）
    final practice = hits.firstWhere((h) => '${h['name']}' == '实践');
    expect('${practice['hit']}', '实践');
  });

  test('没提概念、或只提单字概念名时不硬贴标签', () {
    expect(LocalConcepts.conceptsInText('今天天气不错，风吹得人很舒服。'), isEmpty);
    expect(LocalConcepts.conceptsInText(''), isEmpty);
  });

  test('别名也算命中（教材口径与原著用词不一致时）', () {
    // 哲学基本问题的原文别名「思维和存在的关系问题」
    final hits = LocalConcepts.conceptsInText('全部哲学的重大的基本问题，是思维和存在的关系问题。');
    final names = hits.map((h) => '${h['name']}').toList();
    expect(names, contains('哲学基本问题'));
  });

  testWidgets('长按段落 → 看这一段的要点 → 列出概念', (tester) async {
    await tester.runAsync(() async {
      await OfflineContent.ensureMeta();
      await OfflineContent.ensureChunksForWork(work);
    });
    tester.view.physicalSize = const Size(360, 640) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChatService()),
        ChangeNotifierProvider(create: (_) => SyncController()),
      ],
      child: MaterialApp(
        theme: AppTheme.build(),
        home: const WorkReaderScreen(work: work, title: work),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }

    final paragraphs = find.byWidgetPredicate(
      (w) => w is GestureDetector && w.onLongPress != null,
    );
    expect(paragraphs, findsWidgets);
    await tester.longPress(paragraphs.first);
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('看这一段的要点'), findsOneWidget);
    await tester.tap(find.text('看这一段的要点'));
    await tester.pump(const Duration(milliseconds: 400));
    // 面板要读概念资产（真实异步），交给 runAsync 跑完
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('这一段提到的概念').evaluate().isNotEmpty) break;
    }
    expect(find.text('这一段提到的概念'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
