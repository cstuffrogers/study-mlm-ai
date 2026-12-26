// D280 门禁（真实语料）：拿《大众哲学》整本跑一遍「查找」，验证每一处命中都
// 落到**真的含这个词**的那一页，而不是「段首所在页」。
//
// 为什么要用真书：用户实报「搜马克思说命中 22 处，实际只看到 10 多处，跳过去
// 那页还没有这个词」。合成小段落测不出这个问题 —— 这本书 380 段里有 16 个跨页
// 段落，命中 45 处中 25 处落在段落后半截：旧实现把「整段坐标」当页内坐标，
// 于是染色落空、跳转停在段首页。这里用不变量兜住：无论语料怎么换，每处命中都
// 必须能在一页上被画出来。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/screens/work_reader_screen.dart';
import 'package:marxism_reader/services/reader_paginator.dart';

import 'helpers/offline_assets_guard.dart';

const _style = TextStyle(fontSize: 16, height: 1.6);
const _corpus = 'assets/offline/chunks/w0107.json'; // 大众哲学（D294 新书入库后整体后移一号）

/// 按阅读页的口径把离线分片拼成段落（只取正文层、丢隐藏分片）。
List<String> _readerParagraphs(String path) {
  final chunks =
      (jsonDecode(File(path).readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final visible = chunks.where((c) => c['reading_hidden'] != true).toList();
  final layer1 =
      visible.where((c) => (c['layer'] as num?)?.toInt() == 1).toList();
  final use = layer1.isEmpty ? visible : layer1;
  final out = <String>[];
  for (final c in use) {
    final t = (c['text'] ?? '').toString().replaceAll('\r', '').trim();
    if (t.isNotEmpty) out.add(t);
  }
  return out;
}

String _blockOf(ReaderDoc doc, int page, int para) {
  final pg = doc.pages[page];
  final k = pg.paraIndexes.indexOf(para);
  if (k < 0) return '';
  final blocks = pg.text.split('\n\n');
  return k < blocks.length ? blocks[k] : '';
}

void main() {
  if (skipWithoutOfflineAssets()) return;
  if (!File(_corpus).existsSync()) return;

  final paragraphs = _readerParagraphs(_corpus);
  final texts = readerFindTexts(paragraphs);

  test('语料就位：这本书确实有跨页段落（否则下面的门禁没意义）', () {
    final doc = ReaderPaginator.paginate(
        paragraphs: paragraphs, width: 345, height: 620, style: _style);
    final seen = <int, int>{};
    for (final page in doc.pages) {
      for (final p in page.paraIndexes) {
        seen[p] = (seen[p] ?? 0) + 1;
      }
    }
    expect(paragraphs.length, greaterThan(100));
    expect(seen.values.where((n) => n > 1).length, greaterThan(0),
        reason: '这本该有跨页段落；若没有，说明语料或分页口径变了');
  });

  // 一套常见手机视口 + 两种字号：跨页位置随排版变化，命中必须始终可定位。
  for (final cfg in <List<double>>[
    [345, 620, 16],
    [345, 500, 16],
    [303, 620, 16],
    [345, 620, 18],
  ]) {
    final w = cfg[0], h = cfg[1], fs = cfg[2];
    test('视口 ${w.toInt()}×${h.toInt()} 字号 ${fs.toInt()}：每处命中都在页面上画得出来',
        () {
      final doc = ReaderPaginator.paginate(
          paragraphs: paragraphs,
          width: w,
          height: h,
          style: TextStyle(fontSize: fs, height: 1.6));
      final starts = ReaderPaginator.pieceStarts(doc);
      final hits = readerFindHits(texts, '马克思');
      expect(hits, isNotEmpty);

      for (final hit in hits) {
        final page = readerFindHitPage(doc, starts, hit.para, hit.start);
        expect(page, isNotNull, reason: '段${hit.para}@${hit.start} 找不到页');
        final block = _blockOf(doc, page!, hit.para);
        final base = starts[page][hit.para] ?? 0;
        final ranges = readerFindRangesInBlock(block, [hit], base);
        expect(ranges, hasLength(1),
            reason: '段${hit.para}@${hit.start} 不在第 ${page + 1} 页那一截里（base=$base）');
        final got = block.substring(ranges.single.$1, ranges.single.$2);
        // 只有一种例外：分页正好把词切断（页尾「马」、下一页「克思」）。
        // 那时本页染出的是词的前缀，剩余部分在下一页接着染。
        if (got == '马克思') continue;
        expect('马克思'.startsWith(got) && got.isNotEmpty, isTrue,
            reason: '段${hit.para}@${hit.start} 在第 ${page + 1} 页染到了「$got」'
                '（截长 ${block.length}，base=$base）');
        final next = _blockOf(doc, page + 1, hit.para);
        expect(next.startsWith('马克思'.substring(got.length)), isTrue,
            reason: '词被分页切断时，后半截应紧接在下一页那一截的开头');
      }
    });
  }

  test('旧口径（段首页 + 整段坐标当页内坐标）确实会出错 —— 说明门禁抓的是真问题', () {
    final doc = ReaderPaginator.paginate(
        paragraphs: paragraphs, width: 345, height: 620, style: _style);
    final hits = readerFindHits(texts, '马克思');
    var broken = 0;
    for (final hit in hits) {
      var page = doc.pages.length - 1;
      for (var i = 0; i < doc.pages.length; i++) {
        if (doc.pages[i].paraIndexes.contains(hit.para)) {
          page = i;
          break;
        }
      }
      final block = _blockOf(doc, page, hit.para);
      final s = hit.start.clamp(0, block.length);
      final e = hit.end.clamp(0, block.length);
      if (e <= s || block.substring(s, e) != '马克思') broken++;
    }
    expect(broken, greaterThan(0),
        reason: '若旧口径也不出错，说明这本语料已经没有跨页段落，门禁失去意义');
  });
}
