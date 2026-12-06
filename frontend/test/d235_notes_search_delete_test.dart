// D235：读书笔记页「看不到新记的笔记」+ 搜索 + 删除。
//
// 用户实报：新加的笔记在读书笔记页看不到，而且要能搜索、能删除。
// 根因：阅读器长按选文后保存时，**同时**写了两处 ——
//   · `reader_<著作>_nt` 一条笔记（标注列表用）
//   · `reader_<著作>_hl` 一条标色（正文着色用）
// 只挑了颜色 / 只填了标签的「标色」只会写进 `_hl`，而汇总页以前只读 `_nt`，
// 于是「刚标的看不到」。现在两者都收（纯标色不收），同一处成对的按指纹去重。
//
// 删除同样要连配对一起删：只删一半，另一半带着同样的文字留在列表里，
// 用户会以为「删了还在」。删完索引条数要跟着变。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/notes_screen.dart';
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
  });

  String noteKey() => LocalStoreKeys.reader(work, LocalStoreKeys.readerNotes);
  String hlKey() =>
      LocalStoreKeys.reader(work, LocalStoreKeys.readerHighlights);

  Future<void> seed(String key, String json) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, json);
  }

  Future<List<dynamic>> rawList(String key) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(key) ?? '[]';
    return jsonDecodeList(raw);
  }

  Future<void> pumpNotes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 800) * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ChatService()),
          ChangeNotifierProvider(create: (_) => SyncController()),
        ],
        child: MaterialApp(theme: AppTheme.build(), home: const NotesScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  test('只写了标签的标色也算笔记；同一处的笔记+标色只算一条；纯标色不算', () async {
    await OfflineContent.ensureChunks();
    final chunkId = '${OfflineContent.chunksOfWork(work).first['id']}';
    await seed(
      noteKey(),
      '[{"ci":"$chunkId","i":0,"n":"想了点事","g":"实践","c":1,"t":1}]',
    );
    await seed(
      hlKey(),
      // ① 与笔记成对（同段落 / 同标签 / 同文字）→ 去重后只剩笔记
      '[{"p":0,"i":0,"s":0,"e":3,"c":1,"l":"实践","n":"想了点事","t":1},'
      // ② 只标了色、写了标签 → 算一条「标色」
      '{"p":0,"i":1,"s":0,"e":3,"c":1,"l":"标色乙","n":"","t":2},'
      // ③ 只挑了颜色、没写字 → 不算笔记
      '{"p":0,"i":2,"s":0,"e":3,"c":1,"l":"","n":"","t":3}]',
    );

    final rows = await LocalNotes.allNotes();
    expect(rows, hasLength(2));
    expect(rows[0]['kind'], 'note');
    expect(rows[0]['note'], '想了点事');
    // 配对时留下的是笔记那条：它带着分片 id，能跳到原文
    expect(rows[0]['chunk_id'], chunkId);
    expect(rows[1]['kind'], 'highlight');
    expect(rows[1]['tag'], '标色乙');
    expect('${rows[1]['storage_key']}', hlKey());
    expect(rows[1]['chunk_id'], isNotEmpty, reason: '标色也按段落补回分片 id');
  });

  test('删笔记时把配对的标色一起删掉，索引条数同步', () async {
    await seed(
      noteKey(),
      '[{"i":0,"n":"甲的想法","g":"重点","c":1,"t":1}]',
    );
    await seed(
      hlKey(),
      '[{"p":0,"i":0,"s":0,"e":3,"c":1,"l":"重点","n":"甲的想法","t":1},'
      '{"p":0,"i":1,"s":0,"e":3,"c":1,"l":"乙的标签","n":"","t":2}]',
    );
    await LocalNotes.rebuildIndex();
    expect(LocalNotes.index()['total'], 2);

    final rows = await LocalNotes.allNotes();
    expect(rows, hasLength(2));
    final removed = await LocalNotes.deleteRows([rows[0]]);
    expect(removed, 2, reason: '笔记 + 配对的标色一起删');

    expect(await rawList(noteKey()), isEmpty);
    final hl = await rawList(hlKey());
    expect(hl, hasLength(1), reason: '只删配对的那条标色，乙的标色留着');
    expect(await LocalNotes.allNotes(), hasLength(1));
    // 索引跟着变：列表页顶部「共 N 条」与「本机数据」页都以索引为准
    expect(LocalNotes.index()['total'], 1);
  });

  testWidgets('搜索：按内容筛，副标题显示匹配条数，清除后复原', (tester) async {
    await seed(
      noteKey(),
      '[{"i":0,"n":"实践是检验真理的标准","g":"","c":1,"t":1},'
      '{"i":1,"n":"矛盾的特殊性","g":"","c":1,"t":2}]',
    );
    await pumpNotes(tester);

    expect(find.text('实践是检验真理的标准'), findsOneWidget);
    expect(find.text('矛盾的特殊性'), findsOneWidget);
    expect(find.textContaining('共 2 条'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '矛盾');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('矛盾的特殊性'), findsOneWidget);
    expect(find.text('实践是检验真理的标准'), findsNothing);
    expect(find.textContaining('匹配 1 条'), findsOneWidget);

    // 搜不到时不能显示「还没有写过笔记」（会让人以为笔记被删了）
    await tester.enterText(find.byType(TextField).first, '不存在的词');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('没有匹配的笔记或原文'), findsOneWidget);
    expect(find.text('还没有写过笔记'), findsNothing);

    await tester.tap(find.text('清除搜索'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('实践是检验真理的标准'), findsOneWidget);
    expect(find.text('矛盾的特殊性'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单条删除：确认后列表与存储都少一条', (tester) async {
    await seed(noteKey(), '[{"i":0,"n":"要删的笔记","g":"","c":1,"t":1}]');
    await pumpNotes(tester);
    expect(find.text('要删的笔记'), findsOneWidget);

    await tester.tap(find.byTooltip('删除这条笔记'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('删除这条标注？'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('要删的笔记'), findsNothing);
    expect(find.text('还没有写过笔记'), findsOneWidget);
    expect(await rawList(noteKey()), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多选删除：选中几条一次删掉', (tester) async {
    await seed(
      noteKey(),
      '[{"i":0,"n":"笔记甲","g":"","c":1,"t":1},'
      '{"i":1,"n":"笔记乙","g":"","c":1,"t":2}]',
    );
    await pumpNotes(tester);

    await tester.tap(find.byTooltip('多选导出'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('笔记甲'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('删除选中'), findsOneWidget);
    expect(
      tester.widget<Checkbox>(find.byType(Checkbox).first).value,
      isTrue,
    );

    await tester.tap(find.text('删除选中'));
    await tester.pump(const Duration(milliseconds: 300));
    // 只选了一条时用单数文案（与「删除这条笔记」按钮同口径）
    expect(find.text('删除这条标注？'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('笔记甲'), findsNothing);
    expect(find.text('笔记乙'), findsOneWidget);
    expect(find.text('删除选中'), findsNothing, reason: '删完自动退出多选');
    final left = await rawList(noteKey());
    expect(left, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}

/// 只为了少写一遍 import —— 测试里解 JSON 数组。
List<dynamic> jsonDecodeList(String raw) {
  try {
    final v = jsonDecode(raw);
    return v is List ? v : <dynamic>[];
  } catch (_) {
    return <dynamic>[];
  }
}
