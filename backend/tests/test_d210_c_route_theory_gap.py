"""D210：C 线「经济基础—上层建筑」与「矛盾学说」两处原理缺口的收口门禁。

背景：C 线（建设社会主义国家）没有任何一章专门讲这两条原理，却有两章直接建立在
它们之上——`sec_C_07`（原名「上层建筑与文艺」）的讨论题要求「运用唯物史观（经济
基础—上层建筑）来分析文艺」，`sec_C_05` 的背景写「对马克思主义矛盾学说的重大发展」。
实测（.local/audit_d205_report.md 第 11 节）：

  · 《在延安文艺座谈会上的讲话》全 47 片里「上层建筑」「经济基础」**0 命中**
    → 章名与讨论题承诺的是本章原文并不教的东西，属「承诺与内容不一致」；
  · 《提纲》（`sec_C_00`）13 片里六个相关术语全无 → 不能往地基章硬塞原理；
  · 两条原理的原型表述**都在 `sec_C_05` 原文里**：CH-LM-015「对立统一规律是宇宙的
    根本规律」，CH-LM-017「上层建筑和经济基础之间的矛盾」——只是原先没登记成
    知识点，导读也没写。

D210 处置：
  ① `sec_C_05` 补两个知识点（`kn_c05_universality` / `kn_c05_basesuper`）+ 各一题
     + 两节导读，让它成为 C 线的原理落点；
  ② `sec_C_07` 章名与讨论题降到本章真讲的东西（文艺与政治），不再借用上层建筑框架；
  ③ 新增门禁口径：C 线某章的章名／讨论题若用到原理术语，该章或**更早**的 C 线章
     必须已把该术语登记为知识点——防止再出现「用后面才讲的概念」的依赖倒置。
"""
from __future__ import annotations

from content.book_chunks import all_book_chunks
from content.chapter_content import ROUTE_NODES, guide_for
from content.routes import SECTIONS

_SECS = {s["id"]: s for s in SECTIONS}
_C_ROUTE = sorted(
    [s for s in SECTIONS if s["route_id"] == "route_C"], key=lambda s: s["order_index"]
)

# 原理术语：C 线自己有责任先讲清楚，再拿去用。
_PRINCIPLE_TERMS = ("经济基础", "上层建筑", "对立统一", "矛盾学说", "唯物史观")

# 术语的等价写法：知识点用「两类矛盾」而不是「矛盾学说」登记，也算覆盖。
_TERM_COVERS = {"矛盾学说": ("矛盾",)}


def _nodes(sid: str) -> list[dict]:
    return ROUTE_NODES.get(sid, [])


def _node_text(sid: str) -> str:
    return "".join(n["name"] + n.get("definition", "") for n in _nodes(sid))


def test_c05_registers_the_two_missing_principles():
    """`sec_C_05` 必须把两条原理登记成知识点，且锚在本章原文上。"""
    by_id = {n["id"]: n for n in _nodes("sec_C_05")}
    assert "kn_c05_universality" in by_id, "缺「对立统一规律」知识点"
    assert "kn_c05_basesuper" in by_id, "缺「社会主义社会的基本矛盾」知识点"

    uni = by_id["kn_c05_universality"]
    assert "对立统一" in uni["definition"], uni["definition"]
    base = by_id["kn_c05_basesuper"]
    assert "上层建筑" in base["definition"] and "经济基础" in base["definition"], base["definition"]

    chunk_ids = {c["id"] for c in all_book_chunks()}
    for node in (uni, base):
        assert node["source_chunk_id"] in chunk_ids, (node["id"], node["source_chunk_id"])


def test_c05_guide_explains_the_two_principles():
    """导读必须真的讲这两条原理（否则知识点在原文里悬空、读者无落点）。"""
    guide = guide_for("sec_C_05")
    body = " ".join(s["heading"] + s["body"] for s in guide["sections"])
    assert "对立统一" in body, "导读没讲对立统一规律"
    assert "上层建筑" in body and "经济基础" in body, "导读没讲经济基础—上层建筑"
    full = guide["background"] + body
    assert "对立统一" in full and "上层建筑" in full


def test_c07_no_longer_borrows_the_base_superstructure_frame():
    """`sec_C_07` 章名与讨论题不得再用本章原文查不到的框架（实测 0 命中）。"""
    sec, guide = _SECS["sec_C_07"], guide_for("sec_C_07")
    assert "上层建筑" not in sec["title"], sec["title"]
    assert sec["title"] == guide["title"], (sec["title"], guide["title"])
    surface = sec["title"] + "".join(guide["discussion"]) + guide["background"]
    for term in ("上层建筑", "经济基础", "唯物史观"):
        assert term not in surface, f"sec_C_07 又借用本章原文没有的框架：{term}"


def test_c_route_uses_only_concepts_it_has_already_registered():
    """C 线口径：章名／讨论题用到的原理术语，必须在本章或更早的 C 线章登记过。

    `sec_C_07`（order 6）曾要求「用经济基础—上层建筑分析文艺」，而唯一登记这两条
    原理的 `sec_C_05` 排在它后面（order 7）——这就是依赖倒置。本测试把它变成机器可查。
    """
    registered: set[str] = set()
    bad: list[str] = []
    for sec in _C_ROUTE:
        sid = sec["id"]
        guide = guide_for(sid) or {}
        surface = sec["title"] + "".join(guide.get("discussion", []))
        text = _node_text(sid)
        registered |= {t for t in _PRINCIPLE_TERMS if any(x in text for x in _TERM_COVERS.get(t, (t,)))}
        for term in _PRINCIPLE_TERMS:
            if term in surface and term not in registered:
                bad.append(f"{sid}（order {sec['order_index']}）用了「{term}」，此前没有章节登记它")
    assert not bad, "C 线依赖倒置：\n" + "\n".join(bad)
