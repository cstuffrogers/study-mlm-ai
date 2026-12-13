// 导入书籍这一页本身：空态 / 列表 / 搜 / 改 / 删。
//
// 用户要的是「能增删查改」。文件选择在桌面测试环境里拿不到（安卓才走原生通道），
// 所以这里用「已经导入好一本书」的状态进去，验证除了选文件之外的其余路径。
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/screens/imported_books_screen.dart';
import 'package:marxism_reader/services/book_import/import_pick.dart';
import 'package:marxism_reader/services/book_import/imported_books.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/book_fixtures.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
    ImportedBooks.resetForTest();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(
          size: Size(390, 844), padding: EdgeInsets.only(top: 24)),
      child: MaterialApp(theme: AppTheme.build(), home: const ImportedBooksScreen()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('空态：说清支持哪些格式，并给出下一步', (tester) async {
    await pumpScreen(tester);
    expect(find.text('还没有导入过书'), findsOneWidget);
    expect(find.textContaining('.epub'), findsWidgets);
    // PDF 的口径要说在前面，别等用户导完才发现扫描版不行
    expect(find.textContaining('扫描版'), findsOneWidget);
  });

  testWidgets('列出一本书：书名 / 章数 / 格式 / 原文件名', (tester) async {
    // 抽取在后台 isolate 里跑，widget 测试的假时钟等不到它，必须 runAsync。
    await tester.runAsync(() => ImportedBooks.importBytes(
        bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt'));
    await pumpScreen(tester);

    expect(find.text('测试书'), findsOneWidget);
    expect(find.textContaining('3 章'), findsOneWidget);
    expect(find.text('来自 测试书.txt'), findsOneWidget);
    expect(find.text('还没有导入过书'), findsNothing);
  });

  testWidgets('看目录：三章都列出来', (tester) async {
    final book = (await tester.runAsync(() => ImportedBooks.importBytes(
        bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt')))!;
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('看目录'));
    await tester.pumpAndSettle();

    expect(find.text('《${book.title}》目录'), findsOneWidget);
    for (final t in ['第一章 起头', '第二章 中间', '第三章 收尾']) {
      expect(find.text(t), findsOneWidget);
    }
  });

  testWidgets('改书名：改完列表立刻变成新名字', (tester) async {
    // 抽取在后台 isolate 里跑，widget 测试的假时钟等不到它，必须 runAsync。
    await tester.runAsync(() => ImportedBooks.importBytes(
        bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt'));
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('改书名 / 作者'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '测试书'), '我的书');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('我的书'), findsOneWidget);
    expect(find.text('测试书'), findsNothing);
  });

  testWidgets('删书：二次确认后列表回到空态', (tester) async {
    final book = (await tester.runAsync(() => ImportedBooks.importBytes(
        bytes: Uint8List.fromList(plainBookBytes()), fileName: '测试书.txt')))!;
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除这本书'));
    await tester.pumpAndSettle();

    // 确认框里要写清「连带什么没了」，不然用户不敢点
    expect(find.textContaining('笔记'), findsWidgets);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(find.text('还没有导入过书'), findsOneWidget);
    expect(await tester.runAsync(() => ImportedBooks.find(book.id)), isNull);
  });

  testWidgets('桌面上点「选一本书」→ 明说这个环境选不了文件', (tester) async {
    // 桌面/CI 用的是 io 实现，canPickDocument 只在安卓/iOS 为真
    if (canPickDocument) return;
    await pumpScreen(tester);

    await tester.tap(find.text('从本机选一本书'));
    await tester.pumpAndSettle();

    expect(find.text('这个环境不能选文件'), findsOneWidget);
    expect(find.textContaining('浏览器'), findsWidgets);
  });
}
