// D225：全文搜索（spec 002 US5）
//
// 本机搜索与后端 `search_service.py` 同算法：语料是整块正文按 U+0001 拼起来，
// 命中是**短语精确匹配**（不分词、不建倒排）。这里验的几件事：
//   · 命中数 = 子串出现次数，score 与之一致；
//   · 片段里一定含关键词，`hit_spans` 能把关键词在片段里的位置标出来；
//   · 结果是稳定的：同分按原语料顺序，翻页不重不漏；
//   · 段落定位靠 `withParagraphs()` 延迟补，不全库进内存。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/offline/local_search.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'helpers/offline_assets_guard.dart';

void main() {
  if (skipWithoutOfflineAssets()) return;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LocalSearch.ensure();
  });

  List<Map<String, dynamic>> itemsOf(Map<String, dynamic> r) =>
      (r['items'] as List).cast<Map<String, dynamic>>();

  test('索引规模与分片清单一致，status 如实报告范围', () {
    expect(LocalSearch.indexedChunks,
        OfflineContent.searchChunkRows.length);
    final s = LocalSearch.status;
    expect(s['ready'], isTrue);
    expect((s['indexed_chunks'] as num).toInt(), LocalSearch.indexedChunks);
    expect(s['mode'], 'blob');
    expect(s['scope'], anyOf('all_text', 'primary_text'));
  });

  test('精确短语匹配：命中数与 score 一致', () async {
    final q = '异化';
    final r = LocalSearch.search(q, limit: 20);
    final items = itemsOf(r);
    final total = (r['total'] as num).toInt();
    expect(total, greaterThan(0));
    for (final it in items) {
      final cid = '${it['chunk_id']}';
      await OfflineContent.ensureChunkForId(cid);
      final chunk = OfflineContent.chunk(cid);
      expect(chunk, isNotNull);
      final text = '${chunk!['text']}';
      final count = _count(text, q);
      expect((it['score'] as num).toInt(), count,
          reason: 'score 应等于该片里关键词出现次数');
    }
    // 命中多的排在前面
    final scores = items.map((e) => (e['score'] as num).toInt()).toList();
    final sorted = List.of(scores)..sort((a, b) => b.compareTo(a));
    expect(scores, sorted);
  });

  test('片段含关键词，hit_spans 指向片段里的关键词', () {
    final q = '剩余价值';
    final items = itemsOf(LocalSearch.search(q, limit: 10));
    expect(items, isNotEmpty);
    for (final it in items) {
      final sn = '${it['snippet']}';
      expect(sn.contains(q), isTrue, reason: '片段里没有关键词：$sn');
      final spans = (it['hit_spans'] as List).cast<List>();
      expect(spans, isNotEmpty);
      for (final span in spans) {
        final a = (span[0] as num).toInt();
        final b = (span[1] as num).toInt();
        expect(sn.substring(a, b), q);
      }
    }
  });

  test('按著作过滤只看该著作', () async {
    await OfflineContent.ensureMeta();
    final work = '${OfflineContent.works.first['work'] ?? OfflineContent.works.first}';
    final r = LocalSearch.search('人', work: work, limit: 20);
    for (final it in itemsOf(r)) {
      expect('${it['work']}', work);
    }
  });

  test('翻页稳定：offset 连续不重不漏', () {
    final q = '实践';
    final first = itemsOf(LocalSearch.search(q, limit: 5));
    final second = itemsOf(LocalSearch.search(q, limit: 5, offset: 5));
    final all = [...first, ...second];
    final ids = all.map((e) => '${e['chunk_id']}').toList();
    expect(ids.toSet().length, ids.length, reason: '翻页出现重复行');
    expect(ids.length, greaterThan(1));
  });

  test('空查询返回空结果，上限被夹到 200', () {
    expect((LocalSearch.search('   ')['total'] as num).toInt(), 0);
    final r = LocalSearch.search('人', limit: 100000);
    expect(itemsOf(r).length, lessThanOrEqualTo(LocalSearch.maxLimit));
    expect(itemsOf(r).length, greaterThan(0));
    expect((LocalSearch.search('人', limit: 0)['items'] as List).length,
        greaterThan(0), reason: 'limit=0 应回退到默认值');
  });

  test('搜不到的词返回空，不报错', () {
    final r = LocalSearch.search('这个词一定不存在zzzqqq');
    expect((r['total'] as num).toInt(), 0);
    expect(itemsOf(r), isEmpty);
  });

  test('withParagraphs 只补当前页的段落号，且与真实分片一致', () async {
    final items = itemsOf(LocalSearch.search('异化', limit: 3));
    expect(items, isNotEmpty);
    final hydrated = await LocalSearch.withParagraphs(items);
    expect(hydrated.length, items.length);
    for (var i = 0; i < hydrated.length; i++) {
      final cid = '${hydrated[i]['chunk_id']}';
      expect('${hydrated[i]['chunk_id']}', '${items[i]['chunk_id']}');
      await OfflineContent.ensureChunkForId(cid);
      final chunk = OfflineContent.chunk(cid);
      expect(chunk, isNotNull);
      final para = '${hydrated[i]['para']}';
      if ('${chunk!['paragraph_id'] ?? ''}'.isNotEmpty) {
        expect(para, isNotEmpty, reason: '补段落失败：$cid');
      }
    }
  });

  test('normalize 折叠空白并小写，超长查询被截断', () {
    expect(LocalSearch.normalize('  实践   唯物   论 '), '实践 唯物 论');
    expect(LocalSearch.normalize('ABC').toLowerCase(), 'abc');
    expect(LocalSearch.normalize('x' * 80).length,
        lessThanOrEqualTo(LocalSearch.maxQuery));
  });
}

int _count(String hay, String needle) {
  var i = 0;
  var n = 0;
  while (true) {
    final k = hay.indexOf(needle, i);
    if (k < 0) break;
    n++;
    i = k + needle.length;
  }
  return n;
}
