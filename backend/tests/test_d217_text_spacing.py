# -*- coding: utf-8 -*-
"""D217 门禁：原著里「着重号空格」必须在分片层清掉。

背景：扫描件（PDF/OCR）里的着重号（黑体）转换后留下词两侧的 ASCII 空格——
「只是从 客体 的或者 直观 的形式去理解」「首先是 物质生产 。」「[8] ，」。
这些空格直接摆在原文阅读器与对话的「相关原文」里，读起来是断开的。

处置：源文件不动（改源文件会让 3863 个分片换内容、锚点全错，见
`content/text_normalize.py` 文档），只在生成分片时统一清掉。

本文件守五件事：
1. 全库分片不再有这类空格（有意义的间隔除外）；
2. 有意义的间隔（章节标题、人名行、目录条目）原样留着；
3. 只删空白、不动一个字——把规范化关掉重建一遍，逐片比对去空白后的文本；
4. 分片结构不许动（总数 / id 顺序与 D215 记录一致）；
5. D185「引号里必须是真原话」仍然成立——清完空格后引文能逐字检索。
"""
from __future__ import annotations

import re

import pytest

import content.book_chunks as bc
from content.book_chunks import all_book_chunks
from content.text_normalize import GAP, is_meaningful, strip_cjk_gaps

CHUNKS = all_book_chunks()


def _strip_all_space(text: str) -> str:
    return re.sub(r"[ \t\r\n\u3000]", "", text)


def _chunks_without_normalize() -> tuple[dict, ...]:
    """临时关掉空白规范化，重建一次分片（用来证明「只删了空白」）。"""
    original = bc.strip_cjk_gaps
    bc.strip_cjk_gaps = lambda text: text  # type: ignore[assignment]
    try:
        bc.all_book_chunks.cache_clear()
        return bc.all_book_chunks()
    finally:
        bc.strip_cjk_gaps = original  # type: ignore[assignment]
        bc.all_book_chunks.cache_clear()


def test_no_emphasis_gaps_in_any_chunk():
    """汉字/中文标点之间的 ASCII 空格必须清干净（除标题、人名、目录等间隔）。"""
    left = []
    for c in CHUNKS:
        for m in GAP.finditer(c["text"]):
            if not is_meaningful(c["text"], m):
                left.append((c["id"], c["text"][max(0, m.start() - 20):m.end() + 20]))
    assert left == [], left[:5]


def test_meaningful_spaces_survive():
    """有意义的间隔不许被当成噪声删掉：章标题的序号空格、目录条目、人名行。"""
    keep_spots = sum(1 for c in CHUNKS
                     for m in GAP.finditer(c["text"]) if is_meaningful(c["text"], m))
    # 标题行单独成片（目录锚点）后，有意义空格只增不减（原 253）。
    assert keep_spots >= 253, keep_spots
    head = next(c for c in CHUNKS if c["id"] == "CH-DZ-001")["text"]
    assert head.startswith("第一章 绪论"), head[:30]
    # 目录条目行（没有句读）整行留原样
    toc = next(c for c in CHUNKS if c["id"] == "CH-DG-788")["text"]
    assert "［资本主义生产以前的各种形式］ [228]" in toc


def test_only_whitespace_was_removed():
    """关掉规范化重建一遍：同 id 的分片去掉空白后必须完全相同（一个字都没换）。"""
    raw = _chunks_without_normalize()
    assert [c["id"] for c in raw] == [c["id"] for c in CHUNKS]
    gaps = 0
    for before, after in zip(raw, CHUNKS):
        assert _strip_all_space(before["text"]) == _strip_all_space(after["text"]), after["id"]
        gaps += sum(1 for m in GAP.finditer(before["text"]) if not is_meaningful(before["text"], m))
    assert gaps > 20000, gaps  # 规范化确实动手了


def test_strip_rule_examples():
    """规则样例：着重号空格删；标题序号后的空格、全角空格留。"""
    assert strip_cjk_gaps("首先是 物质生产 。") == "首先是物质生产。"
    assert strip_cjk_gaps("对 客体 的或者 直观 的形式去理解，而不是") == "对客体的或者直观的形式去理解，而不是"
    assert strip_cjk_gaps("见注 [8] ，第 3 页。") == "见注[8]，第 3 页。"
    # 没有句读的整行（标题/人名/表头/目录条目）原样留
    assert strip_cjk_gaps("第一章 科学的发现") == "第一章 科学的发现"
    assert strip_cjk_gaps("马克思 恩格斯") == "马克思 恩格斯"
    assert strip_cjk_gaps("论合作社 [242]") == "论合作社 [242]"
    # 全角空格是排版用的真分隔，不动
    assert strip_cjk_gaps("卡尔·马克思　弗里德里希·恩格斯") == "卡尔·马克思　弗里德里希·恩格斯"
    # 幂等
    once = strip_cjk_gaps("这是 一个 测试 。")
    assert strip_cjk_gaps(once) == once


@pytest.mark.parametrize("quote", [
    "政治制度在成为原因之前是结果",
    "制度在成为原因以前是结果",
    "只是从客体的或者直观的形式去理解",
])
def test_quotes_still_verbatim_after_cleanup(quote):
    """导读/题库的引文清完空格后必须还能在原文里逐字检索到（D185 红线）。"""
    assert any(quote in c["text"] for c in CHUNKS), quote


def test_chunk_structure_unchanged():
    """清空格不许动分片结构：总数与首尾 id 与 D215 记录一致。

    标题行单独成片（目录锚点）使总数从 22330 增至 23445，属有意的结构变化，
    非清空格引入。
    """
    assert len(CHUNKS) == 23445
    assert CHUNKS[0]["id"] == "CH-DZ-001"
    assert CHUNKS[-1]["id"].startswith("CH-")
