// 导入的书进原文界面：正文能读、目录能跳、**路线入口不在**。
//
// 用户口径：「点击已导入的书籍，就进入了原文界面，就除了路线功能外其他功能
// 都要保留」。所以这里按真实阅读器跑一遍：
//   · 正文与章标题渲染出来（不是空白页，也不是「加载中」卡住）；
//   · 路线按钮 `Icons.alt_route_rounded` 不出现；
//   · 目录 sheet 里能看到三章，点一章能跳过去。
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/book_fixtures.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  late ImportedBook book;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    await OfflineContent.ensureMeta();
    ImportedBooks.resetForTest();
    book = await ImportedBooks.importBytes(
        bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt');
  });

  Future<void> pumpReader(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
            size: Size(390, 844), padding: EdgeInsets.only(top: 24)),
        child: MaterialApp(
          theme: AppTheme.build(),
          home: WorkReaderScreen(work: book.work, title: book.title),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('导入的书能读出正文，且没有路线入口', (tester) async {
    await pumpReader(tester);

    // 正文真的渲染了（第一章的段落）
    expect(find.textContaining('读书要读原文'), findsOneWidget);
    expect(find.textContaining('第一章 起头'), findsWidgets);
    // 路线入口不出现 —— 导入的书没有路线章节
    expect(find.byIcon(Icons.alt_route_rounded), findsNothing);
    // 没卡在加载态
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('目录能看到三章，点一章能跳过去', (tester) async {
    await pumpReader(tester);

    await tester.tap(find.byIcon(Icons.list_alt_rounded));
    await tester.pumpAndSettle();

    for (final title in ['第一章 起头', '第二章 中间', '第三章 收尾']) {
      expect(find.text(title), findsWidgets, reason: '目录里应有「$title」');
    }

    await tester.tap(find.text('第三章 收尾').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('第三章的正文段落'), findsWidgets);
  });
}
