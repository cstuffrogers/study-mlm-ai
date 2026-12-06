// P3-13：读书笔记导出成 Anki CSV。
//
// Markdown 只能自己回看，导进 Anki 才能按记忆曲线复习。版面约定：
// 正面 = 原文句子（没有原文时退到著作名），背面 = 我的笔记 + 出处，标签 = 著作 + 标签。
// 转义按 RFC 4180：字段整体加双引号、内部双引号翻倍、换行压成空格
// （Anki 的字段是 HTML，留真换行会让导入时列错位）。
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_notes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalDb.resetAll();
    await LocalDb.ensure();
  });

  List<String> lines(String csv) =>
      csv.split('\n').where((l) => l.trim().isNotEmpty).toList();

  test('表头与 Anki 需要的元信息都在', () async {
    final csv = await LocalNotes.exportAnkiCsv(rows: const []);
    final ls = lines(csv);
    expect(ls.first, contains('#separator:Comma'));
    expect(ls[1], contains('#html:true'));
    expect(ls[2], '正面,背面,标签');
  });

  test('没有原文时正面退到著作名，背面带笔记与出处', () async {
    final csv = await LocalNotes.exportAnkiCsv(rows: [
      {'work': '大众哲学', 'tag': '唯物论', 'note': '世界是物质的', 'para': 2, 'chunk_id': ''},
    ]);
    final row = lines(csv).last;
    expect(row, contains('"大众哲学"'));
    expect(row, contains('世界是物质的'));
    expect(row, contains('出处：大众哲学 · 第3段'));
    expect(row, contains('"大众哲学 唯物论"'));
  });

  test('字段里的双引号翻倍、换行压平（不然导入会错列）', () async {
    final csv = await LocalNotes.exportAnkiCsv(rows: [
      {
        'work': '论持久战',
        'tag': '',
        'note': '他说"持久"不是速胜\n第二阶段最苦',
        'para': null,
        'chunk_id': '',
      },
    ]);
    final row = lines(csv).last;
    expect(row, contains('""持久""'));
    expect(row.split('\n').length, 1);
    expect(row, isNot(contains('最苦\n')));
  });

  test('文件名带 .csv 且不含路径分隔符与冒号', () {
    final name = LocalNotes.ankiFileName(DateTime(2026, 3, 7, 9, 5));
    expect(name, '读书笔记-Anki-20260307-0905.csv');
    expect(name.contains('/'), isFalse);
    expect(name.contains(':'), isFalse);
  });
}
