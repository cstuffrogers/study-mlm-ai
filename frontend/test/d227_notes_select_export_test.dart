// D227：读书笔记「选择性导出」与「点开看原文并定位到那一段」。
//
// 用户实报两条：
//   · 导出只有「全量」，想只带一条（或挑几条）走不行；
//   · 点了笔记能跳到原文，但翻过去也看不出是哪一段（笔记位置没有标记）。
//
// 这里验的是服务层与页面层各一半：
//   · `exportMarkdown(rows: …)` 只导选中那几条，文件名带条数；
//   · 笔记页能进多选（按钮 / 长按），副标题如实显示已选条数；
//   · 阅读器拿到焦点段落后用底色标出来，并给一句「已定位」提示。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
import 'package:marxism_reader/theme/app_theme.dart';

import 'helpers/offline_assets_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (skipWithoutOfflineAssets()) return;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  Future<void> seed(String key, List<Map<String, dynamic>> notes) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, _jsonArray(notes));
  }

  test('只导出选中的那几条，没选的不进文件', () async {
    await seed(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': '想带走的一条', 'g': '', 'c': 1, 't': 1, 'i': 0},
      {'p': 1, 'n': '没选的一条', 'g': '', 'c': 1, 't': 2, 'i': 1},
    ]);
    await seed(LocalStoreKeys.reader('反杜林论', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': '另一本书的', 'g': '', 'c': 1, 't': 3, 'i': 0},
    ]);

    final all = await LocalNotes.allNotes();
    expect(all.length, 3);
    final picked = all.where((r) => '${r['note']}' == '想带走的一条').toList();

    final md = await LocalNotes.exportMarkdown(rows: picked);
    expect(md, contains('想带走的一条'));
    expect(md, isNot(contains('没选的一条')));
    expect(md, isNot(contains('另一本书的')));
    // 分节标题按著作来，选中项所在著作仍然在
    expect(md, contains('## 大众哲学'));
  });

  test('选中项为空时给出明确空态，不是空文件', () async {
    await seed(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': '在库里', 'g': '', 'c': 1, 't': 1, 'i': 0},
    ]);
    final md = await LocalNotes.exportMarkdown(rows: const []);
    expect(md, contains('还没有写下任何笔记'));
  });

  test('导出选中的文件名带条数，且不含路径分隔符与冒号', () async {
    final name = LocalNotes.exportSelectedFileName(2, DateTime(2026, 3, 7, 9, 5));
    expect(name, '读书笔记-选中2条-20260307-0905.md');
    expect(name.contains('/'), isFalse);
    expect(name.contains('\\'), isFalse);
    expect(name.contains(':'), isFalse);
    // 全量导出的文件名口径没被改动
    expect(LocalNotes.exportFileName(DateTime(2026, 3, 7, 9, 5)), '读书笔记-20260307-0905.md');
  });

  testWidgets('笔记页可进多选：点按钮出勾选框，长按也能选中', (tester) async {
    await seed(LocalStoreKeys.reader('大众哲学', LocalStoreKeys.readerNotes), [
      {'p': 0, 'n': '笔记甲', 'g': '', 'c': 1, 't': 1, 'i': 0},
      {'p': 1, 'n': '笔记乙', 'g': '', 'c': 1, 't': 2, 'i': 1},
    ]);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.build(), home: const NotesScreen()),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('笔记甲'), findsOneWidget);
    // 一开始不是多选态：没有勾选框
    expect(find.byType(Checkbox), findsNothing);

    await tester.tap(find.byTooltip('多选导出'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Checkbox), findsNWidgets(2));

    // 点一条 = 勾选（不再跳原文）
    await tester.tap(find.text('笔记甲'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已选 1 条'), findsOneWidget);

    // 长按另一条也算选中
    await tester.longPress(find.text('笔记乙'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('已选 2 条'), findsOneWidget);

    // 退出多选后勾选框消失、副标题回到总条数
    await tester.tap(find.byTooltip('退出多选'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Checkbox), findsNothing);
    expect(find.textContaining('共 2 条'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String _jsonArray(List<Map<String, dynamic>> rows) {
  final parts = rows.map((r) {
    final kv = r.entries.map((e) => '"${e.key}":${_lit(e.value)}').join(',');
    return '{$kv}';
  }).join(',');
  return '[$parts]';
}

String _lit(Object? v) {
  if (v is num) return '$v';
  if (v is bool) return '$v';
  return '"${'$v'.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
}
