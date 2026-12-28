"""D208 门禁：「原文范围」这件事的边界结论，全部落成断言。

背景：D205/D207 审计反复报「30/32 章没有原文范围」（现为 34 章里 27 章无章结构
+ 1 章白名单）。逐章核过之后（实测见
`.local/audit_d208_scope.txt`、`audit_d208_scope2.txt`），结论分三类，不是漏登记：

① **其余章节的著作在分片库里没有章结构**（`source_location` 只有「第N段」）——
   《共产党宣言》是「一、资产者和无产者」体例，《德意志意识形态》是片段笔记体，
   《实践论》《反对本本主义》本来就是单篇文章。范围按「章标题前缀」解析，没有章
   标题就无从解析。要修得改分片器的章识别再重排全库 22374 片 id，锚点 / 题库 /
   拓展出处会整体位移，不在「登记范围」这层能做的范围里。
② **《资本论（第一卷节选）》带章标题，但不该切**：本章第一处锚点就落在第一章（全书第 21 段，
   商品二因素与劳动二重性）
   （第一章 商品），登记后入口位置一丝不变，只能把末尾（第二十四章 原始积累）
   切出去——零收益 + 藏书。
③ **《国家与革命》该切且能切**：三处锚点在前三章，导读的「打碎与重建」收到第五章
   （国家消亡的经济基础），只把第六章（批判机会主义）留在范围外；本章 source_note
   自称「侧重组织行动」，切掉考茨基论战正好对上。

带章标题的四本著作（大众哲学 408 片 / 资本论第一卷节选 1332 片 /
辩证唯物主义历史唯物主义 468 片 / 国家与革命 458 片）至此全都有结论。
"""
from __future__ import annotations

import re

import pytest

from content.knowledge_graph import nodes_by_section
from content.routes import SECTIONS, get_section
from content.section_scopes import SECTION_SCOPES
from content.source_links import _work_index, chapter_source
from services import content_provider

# 「有章标题」的判据，与 section_scopes 的章前缀解析口径一致。
_CHAPTER = re.compile(r"^\s*(第[零一二三四五六七八九十百\d]+[章篇节]|序言|导言|引言|绪论|跋)")
# 允许「带章标题却不登记范围」的章节：只有资本论，理由见模块文档 ②。
_CHAPTERED_BUT_WHOLE = {"sec_A_08"}

GJGM = "国家与革命"
ZBL = "资本论（第一卷节选）"


def _chunks(work: str) -> list[dict]:
    return content_provider.reading_chunks(work)


def _all_refs(sid: str) -> set[str]:
    """本章的全部原文引用：知识点锚点 + 题库出处 + 拓展条目出处。"""
    import json

    from pathlib import Path

    from content.chapter_content import nodes_for_section as _nodes
    from content.reading_extensions import extensions_for

    refs = {n.get("source_chunk_id") for n in _nodes(sid) or () if n.get("source_chunk_id")}
    refs |= {e.get("source_chunk_id") for e in extensions_for(sid) or ()
             if e.get("source_chunk_id")}
    bank = Path(__file__).resolve().parents[1] / "content" / "quiz_bank"
    for f in sorted(bank.glob("*.json")):
        d = json.loads(f.read_text(encoding="utf-8"))
        default_sid = d.get("section_id")
        for it in d.get("items", []):
            if (it.get("section_id") or default_sid) == sid and it.get("source_chunk_id"):
                refs.add(it["source_chunk_id"])
    return refs


def _locs(work: str) -> list[str]:
    return [(c.get("source_location") or "") for c in _chunks(work)]


def _chapter_first_last(work: str, prefix: str) -> tuple[int, int]:
    locs = _locs(work)
    hits = [i for i, loc in enumerate(locs) if loc.startswith(prefix)]
    assert hits, f"《{work}》里没有 {prefix}"
    return hits[0], hits[-1]


# ── ① 没有章结构：不是漏登记，是物理上切不了 ────────────────────────────
def test_unscoped_works_have_no_chapter_structure_to_cut_by():
    """没登记范围的章节，要么著作里没有章标题，要么在白名单里写明了为什么整本。"""
    offender: list[str] = []
    for sec in SECTIONS:
        sid, work = sec["id"], (sec.get("local_work") or "").strip()
        if sid in SECTION_SCOPES or sid in _CHAPTERED_BUT_WHOLE:
            continue
        if any(_CHAPTER.match(loc) for loc in _locs(work)):
            offender.append(f"{sid}（{work}）")
    assert not offender, (
        "这些章节的著作里有章标题、却没登记原文范围——要么登记，"
        "要么加进 _CHAPTERED_BUT_WHOLE 并写清理由：\n" + "\n".join(offender)
    )


# ── ② 资本论第一卷节选：能切，但切了只有坏处 ────────────────────────────
def test_capital_volume_one_stays_whole():
    """《资本论（第一卷节选）》不登记范围：入口已在第一章，切了只砍掉原始积累。"""
    sec = get_section("sec_A_08")
    assert "sec_A_08" not in SECTION_SCOPES
    assert "scope" not in chapter_source(sec, "sec_A_08")
    chunks = _chunks(ZBL)
    ids = [c["id"] for c in chunks]
    pos = {cid: i for i, cid in enumerate(ids)}
    refs = sorted(pos[c] for c in _all_refs("sec_A_08") if c in pos)
    assert refs, "sec_A_08 没有可解析的引用，本断言失去意义"
    # 第一处引用在第一章（全书第 21 段，「商品…是使用价值和交换价值 / 劳动的二重性…
    # 是理解政治经济学的枢纽」）：登记范围不会把入口往前挪一步——入口仍是全书第 1 段。
    assert refs[0] == pos["CH-ZBL-021"]
    assert chunks[refs[0]]["source_location"].startswith("第一章")
    # 要覆盖全部引用，范围必须一直伸到第二十三章（锚点 CH-ZBL-908 在资本主义积累
    # 的一般规律）；按章取整后是 0–1085 共 1086 片占全书 89%，只能把末尾
    # 第二十四章原始积累（1086–1220）切出去——收益为零，还藏掉全卷最出名的一章。
    # CH-ZBL-1300 起是补入的「第一卷第二版跋」，分片位置沿用了第二十四章标签，
    # 它不属于正文的章结构，单独排除后再看正文最后一处引用。
    postface_at = pos["CH-ZBL-1300"]
    body_refs = [i for i in refs if i < postface_at]
    last_ref_loc = chunks[body_refs[-1]]["source_location"]
    last_chapter = last_ref_loc.split(" ")[0]
    assert last_chapter == "第二十三章", last_ref_loc
    span = _chapter_first_last(ZBL, last_chapter)[1] + 1
    assert span / len(ids) > 0.85, f"按章只占 {span / len(ids):.0%}，重新评估要不要切"


# ── ③ 国家与革命：切第一～五章，第六章留在范围外 ────────────────────────
def test_b02_scope_is_first_five_chapters():
    scope = chapter_source(get_section("sec_B_02"), "sec_B_02")["scope"]
    want = ["第一章", "第二章", "第三章", "第四章", "第五章"]
    assert scope["chapters"] == want
    expect = [i for i, loc in enumerate(_locs(GJGM)) if loc.startswith(tuple(want))]
    assert scope["chunk_count"] == len(expect) == 372
    ids = [c["id"] for c in _chunks(GJGM)]
    assert scope["first_chunk_id"] == ids[expect[0]]
    assert scope["last_chunk_id"] == ids[expect[-1]]
    assert "第一章" in scope["label"] and "第五章" in scope["label"]


def test_b02_scope_leaves_out_only_chapter_six():
    """范围外只能是「第一章之前的 7 段出版说明」与第六章，别的章一片不能少。"""
    scope = chapter_source(get_section("sec_B_02"), "sec_B_02")["scope"]
    chunks = _chunks(GJGM)
    ids = [c["id"] for c in chunks]
    lo, hi = ids.index(scope["first_chunk_id"]), ids.index(scope["last_chunk_id"])
    outside = chunks[:lo] + chunks[hi + 1:]
    # 前面是第一章之前的出版说明（没有章标题），后面只有第六章
    heads = {(c.get("source_location") or "").split(" ")[0] for c in outside}
    assert heads <= {"第六章"} | {f"第{i}段" for i in range(1, lo + 1)}, (
        f"范围外混进了别的章：{heads}"
    )
    ch6_first, ch6_last = _chapter_first_last(GJGM, "第六章")
    assert (hi + 1, len(ids) - 1) == (ch6_first, ch6_last)
    assert ch6_last - ch6_first + 1 == 79


# ── 通用：范围的首尾必须真的是某章的首片/末片 ───────────────────────────
@pytest.mark.parametrize("sid", sorted(SECTION_SCOPES))
def test_scope_boundaries_snap_to_chapter_or_section_edges(sid):
    """范围首片是该章/节第一段、末片是该章/节最后一段：切半段等于藏正文。

    D297 起《大众哲学》第五章按节拆成 sec_A_15（十八～十九）与 sec_A_10
    （二十～二十四），边界落在节的首尾；其余仍可落在一章的首尾。
    """
    sec = get_section(sid)
    work = (sec.get("local_work") or "").strip()
    scope = chapter_source(sec, sid)["scope"]
    chunks = _chunks(work)
    ids = [c["id"] for c in chunks]
    lo = ids.index(scope["first_chunk_id"])
    hi = ids.index(scope["last_chunk_id"])
    locs = _locs(work)
    head, tail = _CHAPTER.match(locs[lo]), _CHAPTER.match(locs[hi])
    assert head and tail, f"{sid} 范围首尾不在章标题开头的分片上"

    # 把去掉段号后的 source_location 当作「章/节块」：边界必须整块取，不许切半块。
    def block(title: str) -> str:
        return re.sub(r"\s*第\d+段$", "", title).strip()

    blocks = [block(x) for x in locs]
    lo_block, hi_block = blocks[lo], blocks[hi]
    assert lo == blocks.index(lo_block), (
        f"{sid} 范围起点不是 {lo_block} 的第一段：{locs[lo]}"
    )
    assert hi == len(blocks) - 1 - blocks[::-1].index(hi_block), (
        f"{sid} 范围终点不是 {hi_block} 的最后一段：{locs[hi]}"
    )


@pytest.mark.parametrize("sid", sorted(SECTION_SCOPES))
def test_scope_is_registered_by_chapter_title_not_by_chunk_id(sid):
    """范围靠章标题解析，不靠写死的分片 id——重排分片后仍能对上。"""
    spec = SECTION_SCOPES[sid]
    assert spec["chapters"]
    assert "first_chunk_id" not in spec and "last_chunk_id" not in spec
    index = _work_index(spec["work"])
    assert index and index[0][0], f"{sid} 的著作不在分片库里"
