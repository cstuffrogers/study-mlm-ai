// D141：原文视图「同书重出」的前端口径
//
// 实报：路线 A 第二章「马克思本人登场：实践与新唯物主义」的原文里，《提纲》
// 十一条讲了两遍。原因之一在数据侧（同一段文字由两个生成器各出一份），后端
// 已用 `reading_hidden` 打标；前端阅读器必须遵守这个标，否则再怎么修数据都白搭。
//
// 这里测 `readerChunksFrom()` —— 阅读器唯一的筛选口径：
//   · 丢 `reading_hidden`
//   · 优先 layer == 1
//   · 全军覆没时退回「非隐藏的全部」（不能变白页）
import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/screens/work_reader_screen.dart';

Map<String, dynamic> _c(String id, String text, {int? layer, bool? hidden}) =>
    {
      'id': id,
      'text': text,
      'layer': ?layer,
      'reading_hidden': ?hidden,
    };

void main() {
  test('reading_hidden 的分片不进阅读视图（L1 副本与原文文件同文）', () {
    final chunks = [
      _c('CH-ME-TH-01-1', '从前的一切唯物主义', layer: 1, hidden: true),
      _c('CH-ME-TH-01-2', '命题二：人的思维是否具有客观真理性', layer: 2),
      _c('CH-MLTH-001', '从前的一切唯物主义', layer: 1),
      _c('CH-MLTH-002', '人的思维是否具有客观的真理性', layer: 1),
    ];
    final out = readerChunksFrom(chunks);
    expect(out.map((c) => c['id']), ['CH-MLTH-001', 'CH-MLTH-002']);
    // 十一条不会出现两遍：同一段文字在结果里只留一份
    final texts = out.map((c) => c['text']).toList();
    expect(texts.toSet().length, texts.length);
  });

  test('L2–L4 内部合成层不渲染，只取 layer==1', () {
    final out = readerChunksFrom([
      _c('CH-MLTH-001', '正文一', layer: 1),
      _c('CH-MLTH-002', '正文二', layer: 1),
      _c('CH-ME-TH-02-2', '命题二（合成层）', layer: 2),
      _c('CH-ME-TH-02-3', '注释层', layer: 3),
    ]);
    expect(out.map((c) => c['id']), ['CH-MLTH-001', 'CH-MLTH-002']);
  });

  test('没有 reading_hidden / layer 字段时原样全出（普通著作不受影响）', () {
    final out = readerChunksFrom([
      _c('CH-MLTH-001', '一'),
      _c('CH-MLTH-002', '二'),
    ]);
    expect(out.length, 2);
  });

  test('一片 layer 1 都没有时退回非隐藏的全部，不让书变白页', () {
    final out = readerChunksFrom([
      _c('X-001', '甲', layer: 2),
      _c('X-002', '乙', layer: 2),
      _c('X-003', '丙', layer: 2, hidden: true),
    ]);
    expect(out.map((c) => c['id']), ['X-001', 'X-002']);
  });

  test('混进非 Map 的元素不致死（后端加字段不该让阅读器崩）', () {
    final out = readerChunksFrom([
      _c('CH-MLTH-001', '正文', layer: 1),
      'oops',
      null,
    ]);
    expect(out.map((c) => c['id']), ['CH-MLTH-001']);
  });
}
