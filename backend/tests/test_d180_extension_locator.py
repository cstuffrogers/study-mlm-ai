"""D180：延伸阅读的「能不能打开、打开后去哪」两项门禁。

背景（2026-12 普查）：240 条延伸阅读里

  · 34 条明确写了「只读第 X 章」，但「阅读原文」只能开整本（《资本论》第一卷
    1221 段 / 35.9 万字），读者得自己在里面翻；
  · 3 条所指著作本馆没收录（local_work 为空），卡片上没有任何交代；
  · 若干条把「概括/术语」写成带引号的整句，读者拿去原文里搜不到。

本文件固化三条：
  ① 每条都带「本馆原文规模」，无原文的必须标记 has_local_text=False（前端据此
     显示「本馆未收这一篇」而不是留一个空按钮）；
  ② 「本章原文」之外如果标题还提了第二部著作（《实践论》+《矛盾论》），必须给
     入口，且入口指向真实存在的分片；
  ③ 超过 18 字的引号内容必须能在本馆原文里逐字找到（脚注锚点〔1〕不计），
     否则不许加引号——宁可写成转述，也不让读者搜不到。
"""
from __future__ import annotations

import re

import pytest

from content.reading_extensions import READING_EXTENSIONS
from content.routes import SECTIONS, get_section
from content.source_links import chapter_source, extensions_payload
from services import content_provider as cp

# 原文里的脚注锚点〔1〕［2］[3] 不出现在引文里，比对前剥掉。
FOOTNOTE = re.compile(r"[〔［\[][0-9０-９\s]*[〕］\]]")
NOISE = re.compile(r"[^0-9A-Za-z\u4e00-\u9fff]+")
QUOTE = re.compile(r"[「『“\"]([^」』”\"]{18,})[」』”\"]")
ELLIPSIS = re.compile(r"…+|\.{3,}")

# 明确引自另一部经典的话（条目本身讲的是这本书，引的是别处的原话），
# 这类允许加引号——但必须在本文件的注释里写明出处，不许"看起来像"。
CROSS_BOOK_QUOTES = {
    # 李大钊《由经济上解释中国近代思想变动的原因》《读孙文主义之哲学的基础》：
    # 引的是马克思《德意志意识形态》的原话。
    "不是意识决定生活，而是生活决定意识",
}


def _norm(s: str) -> str:
    return NOISE.sub("", FOOTNOTE.sub("", s or ""))


def _work_text(work: str) -> str:
    return _norm("".join(c.get("text") or "" for c in cp.reading_chunks(work)))


def test_every_entry_carries_local_size():
    """每条都必须带规模字段；有原文的段数必须与阅读器一致。"""
    sizes = {}
    for sid in READING_EXTENSIONS:
        for e in extensions_payload(sid):
            for key in ("local_work_chunks", "local_work_chars", "has_local_text"):
                assert key in e, f"{sid} / {e.get('title')} 缺字段 {key}"
            work = (e.get("local_work") or "").strip()
            if work:
                sizes.setdefault(work, len(cp.reading_chunks(work)))
                assert e["local_work_chunks"] == sizes[work]
                assert e["has_local_text"] is True
            else:
                assert e["local_work_chunks"] == 0
                assert e["has_local_text"] is False


def test_entries_without_local_text_are_marked():
    """本馆没收录的那几条必须在数据里就是空的，而不是指向一个不存在的书名。"""
    works = set(cp.works())
    for sid, items in READING_EXTENSIONS.items():
        for e in items:
            work = (e.get("local_work") or "").strip()
            if work:
                assert work in works, f"{sid} / {e.get('title')} 指向库外著作 {work}"


@pytest.mark.parametrize("sid", sorted({s["id"] for s in SECTIONS}))
def test_extra_local_works_are_openable(sid):
    """一章提了两部著作时，第二部必须有可打开的入口。"""
    sec = get_section(sid) or {}
    extra = sec.get("extra_local_works") or []
    chapter = chapter_source(sec, sid)
    got = {x["work"] for x in chapter.get("extra") or []}
    for w in extra:
        assert w in got, f"{sid} 登记的配套著作 {w} 没出现在入口里"
    for x in chapter.get("extra") or []:
        real = cp.get_chunk(x["first_chunk_id"])
        assert real, f"{sid} 的配套入口指向不存在的分片 {x['first_chunk_id']}"
        assert x["chunk_count"] > 0


def test_sec_a_03_second_work_is_reachable():
    """sec_A_03 标题是「从《实践论》到《矛盾论》」：两部都要能点进去。"""
    chapter = chapter_source(get_section("sec_A_03"), "sec_A_03")
    assert chapter["local_work"] == "实践论"
    assert [x["work"] for x in chapter.get("extra") or []] == ["矛盾论"]
    # 该章两个知识点的锚点就落在《矛盾论》里，入口必须能覆盖它们
    from content.chapter_content import nodes_for_section

    refs = [n.get("source_chunk_id") for n in nodes_for_section("sec_A_03") or []]
    mdl = [c for c in refs if (c or "").startswith("CH-MDL-")]
    assert mdl, "《矛盾论》锚点消失了，配套入口就该撤掉"
    for cid in mdl:
        assert cp.get_chunk(cid), f"锚点 {cid} 不在库"


@pytest.mark.parametrize("sid", sorted(READING_EXTENSIONS))
def test_long_quotes_are_verbatim_or_not_quoted(sid):
    """超过 18 字的引号内容必须能在本书原文里逐字找到。"""
    bad = []
    for e in extensions_payload(sid):
        work = (e.get("local_work") or "").strip()
        if not work:
            continue
        text = _work_text(work)
        blobs = [str(e.get("intro") or ""), str(e.get("how_to_use") or ""),
                 str(e.get("caution") or "")] + [str(p) for p in e.get("points") or []]
        for blob in blobs:
            for q in QUOTE.findall(blob):
                if q in CROSS_BOOK_QUOTES:
                    continue
                parts = [p for p in ELLIPSIS.split(q) if len(_norm(p)) >= 8]
                if parts and all(_norm(p) in text for p in parts):
                    continue
                bad.append(f"{e.get('title')}：「{q[:40]}」")
    assert not bad, f"{sid} 有引文在原文里查不到：{bad}"
