"""D179 门禁：同一部著作被学习路线拆成两章时，「查看原文」各读自己那部分。

用户实报：「可以全文放入，学习路径上不是分开两部分来学吗？每个部分对应的原文也要
分开来。」——《大众哲学》整本入库（408 片 / 16.6 万字），路线上是两章：
sec_A_00「建坐标系」= 第一章 + 第二章（93 片，本章知识点锚在第二章 CH-DZ-053），
sec_A_01「体系化」= 第三章 + 第四章（173 片，锚点全在认识论与基本规律）。
两章的「查看原文」原先都从全书第一段开始，读者得自己在全书里找本章那部分。
范围按「本章引用实际落点」倒推，不按「标题看起来该是哪一章」顺推。

本文件钉住四件事：
  ① 两章各自的范围正确、互不重叠、合起来正好是前四章；
  ② D266 之后第五章「思想和范畴」（142 片 / 5.2 万字）归 sec_A_10；D297 又把
     第五章按节拆开：sec_A_15 收十八～十九节（38 片），sec_A_10 收二十～二十四节
     （104 片）。各段与前三章互不重叠，合起来正好是全书 408 片（全文放入，不裁剪）；
  ③ 没登记的章节不带范围（整本），且旧调用方式（不传 section_id）行为不变；
  ④ 解析不出（著作不符 / index 为空）时退回整本，绝不产生打不开的死链。
"""
from __future__ import annotations

import pytest

from content.routes import SECTIONS, get_section
from content.section_scopes import SECTION_SCOPES, resolve_scope, scope_spec
from content.source_links import chapter_source, _work_index
from services import content_provider

DZ = "大众哲学"


def _chunks(work: str) -> list[dict]:
    return content_provider.reading_chunks(work)


def _in_scope(work: str, chapters: list[str]) -> list[dict]:
    return [c for c in _chunks(work)
            if any((c.get("source_location") or "").startswith(cp) for cp in chapters)]


def test_a00_scope_covers_chapter_one_and_two():
    """sec_A_00 的知识点「唯物论与唯心论两大阵营」锚在 CH-DZ-032（第二章），

    所以范围必须含第二章——只给第一章会让那条「溯源」跳不出本章范围。
    """
    scope = chapter_source(get_section("sec_A_00"), "sec_A_00")["scope"]
    assert scope["chapters"] == ["第一章", "第二章"]
    expect = _in_scope(DZ, ["第一章", "第二章"])
    assert scope["chunk_count"] == len(expect) == 93
    assert scope["first_chunk_id"] == expect[0]["id"] == "CH-DZ-001"
    assert scope["last_chunk_id"] == expect[-1]["id"] == "CH-DZ-093"


def test_a01_scope_covers_chapter_three_and_four():
    """sec_A_01「体系化」的锚点全在第三章（认识论）与第四章（基本规律）。"""
    scope = chapter_source(get_section("sec_A_01"), "sec_A_01")["scope"]
    assert scope["chapters"] == ["第三章", "第四章"]
    expect = _in_scope(DZ, scope["chapters"])
    assert scope["chunk_count"] == len(expect) == 173
    assert scope["first_chunk_id"] == expect[0]["id"] == "CH-DZ-094"
    assert scope["last_chunk_id"] == expect[-1]["id"] == "CH-DZ-266"


def test_scopes_are_disjoint_and_cover_the_first_four_chapters():
    a = chapter_source(get_section("sec_A_00"), "sec_A_00")["scope"]
    b = chapter_source(get_section("sec_A_01"), "sec_A_01")["scope"]
    all_ids = [c["id"] for c in _chunks(DZ)]
    first = all_ids.index(a["first_chunk_id"])
    last = all_ids.index(a["last_chunk_id"])
    a_ids = set(all_ids[first:last + 1])
    first = all_ids.index(b["first_chunk_id"])
    last = all_ids.index(b["last_chunk_id"])
    b_ids = set(all_ids[first:last + 1])
    assert not (a_ids & b_ids), "两章范围重叠，同一段原文会出现在两章里"
    assert len(a_ids) + len(b_ids) == a["chunk_count"] + b["chunk_count"] == 266
    # 合起来正好是前四章：第一章 25 + 第二章 68 + 第三章 76 + 第四章 97
    assert a["chunk_count"] == 93 and b["chunk_count"] == 173


def test_chapter_five_is_covered_by_a15_and_a10_and_stays_disjoint():
    """D297：第五章按节拆给 sec_A_15（十八～十九）与 sec_A_10（二十～二十四）。"""
    a15 = chapter_source(get_section("sec_A_15"), "sec_A_15")["scope"]
    a10 = chapter_source(get_section("sec_A_10"), "sec_A_10")["scope"]
    ch5 = _in_scope(DZ, ["第五章"])
    assert a15["chapters"] == ["第五章 思想和范畴 十八", "第五章 思想和范畴 十九"]
    assert a15["chunk_count"] == 38
    assert a15["first_chunk_id"] == ch5[0]["id"] == "CH-DZ-267"
    assert a15["last_chunk_id"] == "CH-DZ-304"
    assert a10["chapters"] == ["第五章 思想和范畴 二十", "第五章 思想和范畴 二十一",
                               "第五章 思想和范畴 二十二", "第五章 思想和范畴 二十三",
                               "第五章 思想和范畴 二十四"]
    assert a10["chunk_count"] == 104
    assert a10["first_chunk_id"] == "CH-DZ-305"
    assert a10["last_chunk_id"] == ch5[-1]["id"] == "CH-DZ-408"
    span = [c["id"] for c in _chunks(DZ)]
    ids15 = set(span[span.index(a15["first_chunk_id"]):span.index(a15["last_chunk_id"]) + 1])
    ids10 = set(span[span.index(a10["first_chunk_id"]):span.index(a10["last_chunk_id"]) + 1])
    assert not (ids15 & ids10), "第五章两段范围重叠"
    ids5 = ids15 | ids10
    assert len(ids15) == 38 and len(ids10) == 104 and len(ids5) == 142
    for sid in ("sec_A_00", "sec_A_01"):
        other = chapter_source(get_section(sid), sid)["scope"]
        lo = span.index(other["first_chunk_id"])
        hi = span.index(other["last_chunk_id"])
        assert not (ids5 & set(span[lo:hi + 1])), f"{sid} 的范围混进了第五章"
    # 各段合起来正好是全书五章 408 片（全文放入，不裁剪）
    covered = 38 + 104 + 93 + 173
    assert covered == len(span) == 408


def test_unscoped_sections_stay_whole_book():
    for sid in ("sec_A_02", "sec_B_00", "sec_C_00", "sec_C_01"):
        ch = chapter_source(get_section(sid), sid)
        assert "scope" not in ch, f"{sid} 不该有范围（正文里没有可用章标题可切）"
        assert ch["first_chunk_id"] == _chunks(ch["local_work"])[0]["id"]


def test_chapter_source_without_section_id_is_unchanged():
    """旧调用方式（只传 sec）行为不变：章节主文第一段仍是全书第一段。"""
    ch = chapter_source(get_section("sec_A_00"))
    assert "scope" not in ch
    assert ch["first_chunk_id"] == "CH-DZ-001"
    assert ch["chunk_count"] == 408


def test_scope_falls_back_when_work_or_index_missing():
    index = _work_index(DZ)
    # 著作不符（登记的是大众哲学，这里问的是提纲）
    assert resolve_scope("sec_A_00", "关于费尔巴哈的提纲", _work_index("关于费尔巴哈的提纲")) is None
    # index 为空
    assert resolve_scope("sec_A_00", DZ, ()) is None
    # 未登记的章节
    assert resolve_scope("sec_C_01", "哥达纲领批判", _work_index("哥达纲领批判")) is None
    # 章标题对不上（range 里的 chapter 前缀在本著作里不存在）
    assert resolve_scope("sec_A_00", "国家与革命", _work_index("国家与革命")) is None
    # 规格查询本身：著作不符返回 None
    assert scope_spec("sec_A_00", "大众哲学") is not None
    assert scope_spec("sec_A_00", "关于费尔巴哈的提纲") is None
    assert scope_spec("sec_ZZ_99", DZ) is None


def test_every_declared_scope_resolves():
    """凡是登记了范围的章节，必须解析得出来（否则等于登记了个死条目）。"""
    for sid in SECTION_SCOPES:
        sec = get_section(sid)
        assert sec, f"{sid} 不在路线里"
        work = (sec.get("local_work") or "").strip()
        assert scope_spec(sid, work), f"{sid} 登记的范围与 local_work 不符"
        scope = chapter_source(sec, sid).get("scope")
        assert scope and scope["chunk_count"] > 0, f"{sid} 的范围解析不出分片"
        assert scope["first_chunk_id"] != scope["last_chunk_id"] or scope["chunk_count"] == 1


def test_declared_sections_share_one_work():
    """登记范围的前提：要么这章和别的章共用同一部著作（不拆就重复读整本），
    要么导读里明说「本章只取全书某几章」（如艾思奇教科书只读下篇）。
    """
    by_work: dict[str, list[str]] = {}
    for sec in SECTIONS:
        by_work.setdefault((sec.get("local_work") or "").strip(), []).append(sec["id"])
    for sid, spec in SECTION_SCOPES.items():
        work = (get_section(sid) or {}).get("local_work") or ""
        if spec.get("partial"):
            assert spec.get("why"), f"{sid} 按「只读一部分」登记，必须写 why"
            continue
        assert len(by_work.get(work.strip(), [])) > 1, f"{sid} 的著作只被它一章使用，不必登记范围"


@pytest.mark.parametrize("sid", ["sec_A_00", "sec_A_01", "sec_A_14", "sec_B_02"])
def test_scope_chunks_are_contiguous_in_book_order(sid):
    """范围在全书里必须是连续的一段：前端按「起始/结束分片」取区间才不出错。"""
    sec = get_section(sid)
    work = (sec.get("local_work") or "").strip()
    scope = chapter_source(sec, sid)["scope"]
    ids = [c["id"] for c in _chunks(work)]
    lo = ids.index(scope["first_chunk_id"])
    hi = ids.index(scope["last_chunk_id"])
    span = ids[lo:hi + 1]
    expect = [c["id"] for c in _in_scope(work, scope["chapters"])]
    assert span == expect


# ── 范围必须覆盖本章全部引用（最重要的门禁）──────────────────────────

def _section_refs(sid: str) -> set[str]:
    """本章的原文引用：知识点锚点 + 题库出处 + 延伸阅读出处。"""
    import json
    from pathlib import Path

    from content.chapter_content import nodes_for_section
    from content.reading_extensions import extensions_for

    refs = {n.get("source_chunk_id") for n in nodes_for_section(sid) or []
            if n.get("source_chunk_id")}
    refs |= {e.get("source_chunk_id") for e in extensions_for(sid) or []
             if e.get("source_chunk_id")}
    bank = Path(__file__).resolve().parents[1] / "content" / "quiz_bank"
    for f in sorted(bank.glob("*.json")):
        d = json.loads(f.read_text(encoding="utf-8"))
        default_sid = d.get("section_id")
        for it in d.get("items", []):
            if (it.get("section_id") or default_sid) == sid and it.get("source_chunk_id"):
                refs.add(it["source_chunk_id"])
    return refs


@pytest.mark.parametrize("sid", sorted(SECTION_SCOPES))
def test_every_reference_lands_inside_the_scope(sid):
    """本章引用的每一段原文，都必须在「本章原文范围」里。

    否则读者点「溯源」会跳到本范围没有的分片：阅读器找不到 focus 分片，
    会静默退回上次进度（表现为「点了没反应」），比不给链接还糟。
    """
    work = (get_section(sid) or {}).get("local_work") or ""
    ids = [c["id"] for c in _chunks(work)]
    scope = chapter_source(get_section(sid), sid)["scope"]
    lo, hi = ids.index(scope["first_chunk_id"]), ids.index(scope["last_chunk_id"])
    inside = set(ids[lo:hi + 1])
    outside = sorted(c for c in _section_refs(sid) if c in set(ids) and c not in inside)
    assert not outside, f"{sid} 有引用落在范围外：{outside}"


@pytest.mark.parametrize("sid", sorted(SECTION_SCOPES))
def test_scope_chapter_prefixes_are_real(sid):
    """登记的章标题必须是这本书真实存在的章（写错就等于登记了个死范围）。"""
    sec = get_section(sid)
    work = (sec.get("local_work") or "").strip()
    scope = chapter_source(sec, sid)["scope"]
    locs = [(c.get("source_location") or "") for c in _chunks(work)]
    for cp_ in scope["chapters"]:
        assert any(loc.startswith(cp_) for loc in locs), f"{cp_} 不是《{work}》的章标题"
