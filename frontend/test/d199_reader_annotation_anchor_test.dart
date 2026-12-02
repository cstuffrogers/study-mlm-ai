// D199 门禁：阅读页的书签 / 笔记 / 划线必须锚定**段落**，不能只记页码。
//
// 回归点（真实发生过的）：页码是分页结果的产物。改字号、转屏、改系统字号都会
// 重新分页，「第 20 页」对应的正文换了一批 —— 只存页码时：
//   · 点书签跳到完全不相干的地方；
//   · 列表里那句「第 20 页」不再指向用户当时看的文字；
//   · `_setFont()` 后停在「旧页号」= 跳到别处继续读。
//
// 这些断言全是源码级：`_Bookmark` / `_Note` / `_Highlight` 是页面私有类，
// 测试无法直接构造，只能锁住「跳转一律经过 `_pageOfAnno()`」这条口径。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src() {
  final raw = File('lib/screens/work_reader_screen.dart').readAsStringSync();
  // 先剥掉行注释再比对：注释里出现 `_goto(b.page)` 这种示例不算违规（D194）。
  return raw
      .split('\n')
      .map((l) {
        final i = l.indexOf('//');
        return i >= 0 ? l.substring(0, i) : l;
      })
      .join('\n');
}

void main() {
  test('跳转到标注必须经过 _pageOfAnno()，不许直接用存下的页码', () {
    final src = _src();
    expect(src, contains('_pageOfAnno('));
    for (final bad in ['_goto(b.page)', '_goto(n.page)', '_goto(h.page)']) {
      expect(src, isNot(contains(bad)), reason: '标注跳转仍按页码：$bad');
    }
  });

  test('书签 / 笔记 / 划线都要写段落下标字段 i', () {
    final src = _src();
    for (final cls in ['_Bookmark', '_Note', '_Highlight']) {
      expect(RegExp('class $cls').hasMatch(src), isTrue);
    }
    // 三处 toJson 都必须带 `if (para != null) 'i': para`
    expect(RegExp(r"if \(para != null\) 'i': para").allMatches(src).length,
        greaterThanOrEqualTo(3));
  });

  test('加书签要锚定本页首段，并按「解析后的页」判重', () {
    final src = _src();
    expect(src, contains('_Bookmark(_page,'));
    expect(src, contains('para: para'));
    expect(src, contains('_pageOfAnno(b.page, b.para) == _page'));
  });

  test('改字号重新分页后按段落回位，而不是停在旧页号', () {
    final src = _src();
    expect(src, contains('_keepPara = _firstParaOfPageIn(_doc, _page)'));
    expect(src, contains('_pageOfParaIn(doc, _keepPara)'));
  });

  test('旧数据缺字段不许把整份标注列表读没', () {
    final src = _src();
    // fromJson 逐字段容错：缺 i / s / e / p 都不许抛异常（抛了会被 `_decode`
    // 的 catch 吞掉，用户写下的备注一起消失且没有提示）。
    expect(src, isNot(contains("(j['i'] as num).toInt()")));
    expect(src, isNot(contains("(j['s'] as num).toInt()")));
    expect(src, contains("(j['i'] as num?)?.toInt()"));
  });

  test('没有段落锚点的旧划线不画在别的段上', () {
    final src = _src();
    expect(src, contains('if (p == null) continue;'));
  });

  test('划线渲染也按解析后的页过滤（否则重排后整批消失）', () {
    final src = _src();
    expect(src, contains('_highlights.where((h) => _pageOfAnno(h.page, h.para) == i)'));
    expect(src, isNot(contains('_highlights.where((h) => h.page == i)')));
  });
}
