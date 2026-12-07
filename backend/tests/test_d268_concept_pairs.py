"""D268 门禁：四对基本范畴（现象与本质 / 形式与内容 / 必然与偶然 / 可能性与现实性）
必须有图谱节点、能对上第五章知识点，且每条边都能落回原文。

背景：D266 给《大众哲学》第五章设了专章（4 个知识点），但概念图谱里一直没有对应节点
—— 词典查不到、知识点右侧的「图谱」按钮不出现、分类掌握把它们算成「没对上」。
D268 补 4 个**复合**概念（每对范畴算 1 个点，不拆成 8 个）＋ 6 条边 ＋ 4 组别名。

这里钉死四件事：

1. 概念存在、属「辩证法」分类、非批判对象；
2. 每条新增边都**两端同现**在同一段原文里（比 D236 的「至少一端」更严，
   因为这几条边是我们自己加的，必须一次做对）；
3. 第五章四个知识点的名字能直接对上概念（「图谱」按钮的触发条件）；
4. 别名字表要能覆盖原著用词（原著写「本质和现象」「形式和内容」等，顺序不同），
   并且**检索范围要按别名命得中** —— 否则读者在词典里按原文用词搜不到；
5. 同主题并读（`LocalTheme.paragraphs`）能扫出真实段落（前端对应门禁在 d268；
   这里钉后端侧的检索与别名一致性）。

"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from content import concept_graph as cg  # noqa: E402
from content import knowledge_graph as kg  # noqa: E402
from content.book_chunks import all_book_chunks  # noqa: E402

PAIRS = ("现象与本质", "形式与内容", "必然与偶然", "可能性与现实性")

# 我们新加的边：(from, to) → 出处必须两端同现
NEW_EDGES = {
    ("C-现象与本质", "C-辩证法"),
    ("C-形式与内容", "C-辩证法"),
    ("C-必然与偶然", "C-辩证法"),
    ("C-可能性与现实性", "C-辩证法"),
    ("C-现象与本质", "C-形式与内容"),
    ("C-可能性与现实性", "C-对立统一规律"),
    ("C-必然与偶然", "C-可能性与现实性"),
}


def _chunks() -> dict[str, str]:
    out = {}
    for c in all_book_chunks():
        out[c["id"]] = (c.get("text") or "").replace("\r", "").replace("\n", "")
    return out


def test_pairs_are_concepts_in_dialectics():
    for name in PAIRS:
        c = cg.by_name(name)
        assert c is not None, f"图谱里没有「{name}」"
        assert c["category"] == "辩证法", f"「{name}」分类应是辩证法：{c['category']}"
        assert c["camp"] == "primary", f"「{name}」不该被标成批判对象"
        assert c["definition"].strip(), f"「{name}」没有定义"


def test_not_split_into_single_terms():
    """每对范畴只建 1 个点：拆成「现象」「本质」两个点会多出孤立节点，
    也和既有「矛盾的普遍性与特殊性」的颗粒度口径不一致。"""
    single = {"现象", "本质", "形式", "内容", "必然", "偶然", "可能性", "现实性"}
    names = {c["name"] for c in cg.CONCEPTS}
    overlap = single & names
    assert not overlap, f"不该把成对范畴拆成单点：{sorted(overlap)}"


# 成对范畴的「同现」口径：原著常常把两半分着说（「形式往往造成假象，模糊了
# 内容」就是讲形式与内容），所以除了名字/别名，两半都在同一段里也算讲过。
TOKENS = {
    "现象与本质": ("现象", "本质"),
    "形式与内容": ("形式", "内容"),
    "必然与偶然": ("必然", "偶然"),
    "可能性与现实性": ("可能性", "现实性"),
}


def _hit(text: str, cid: str) -> bool:
    name = cg.by_id(cid)["name"]
    if name in text or any(a in text for a in cg.ALIASES.get(name, ())):
        return True
    toks = TOKENS.get(name)
    return bool(toks) and all(t in text for t in toks)


def test_new_edges_have_both_endpoints_in_source():
    chunks = _chunks()
    hit = _hit

    seen = set()
    for r in cg.RELATIONS:
        key = (r["from"], r["to"])
        if key not in NEW_EDGES:
            continue
        seen.add(key)
        text = chunks.get(r["source"])
        assert text, f"{key} 的出处分片不存在：{r['source']}"
        assert hit(text, key[0]), f"{key} 的出处里没有起点概念：{r['source']}"
        assert hit(text, key[1]), f"{key} 的出处里没有终点概念：{r['source']}"
        assert r["note"].strip(), f"{key} 没有说明文字"
    assert seen == NEW_EDGES, f"缺边：{sorted(NEW_EDGES - seen)}"


def test_aliases_cover_original_wording():
    assert "现象和本质" in cg.ALIASES["现象与本质"]
    assert "形式和内容" in cg.ALIASES["形式与内容"]
    assert {"必然性", "偶然性"} <= set(cg.ALIASES["必然与偶然"])
    assert {"可能性", "现实性"} <= set(cg.ALIASES["可能性与现实性"])


def test_chapter5_nodes_map_to_concepts():
    """第五章的 4 个知识点必须能字面对上概念（D261 的按钮条件）。"""
    nodes = [n for n in kg.concept_nodes() if n.get("section_id") == "sec_A_10"]
    assert len(nodes) == 4, f"sec_A_10 知识点数变了：{len(nodes)}"
    names = {n["name"] for n in nodes}
    assert names == set(PAIRS), f"知识点名与范畴名不一致：{sorted(names)}"


def test_every_pair_has_two_edges():
    for name in PAIRS:
        c = cg.by_name(name)
        assert len(cg.neighbors(c["id"])) >= 2, f"「{name}」只有一条关系，图上像孤点"


def test_search_covers_alias_and_category():
    """按原著词序搜（「现象和本质」「必然性」）必须能命中这对范畴。"""
    for q, want in (
        ("现象和本质", "现象与本质"),
        ("本质和现象", "现象与本质"),
        ("形式和内容", "形式与内容"),
        ("必然性", "必然与偶然"),
        ("偶然性", "必然与偶然"),
        ("现实性", "可能性与现实性"),
    ):
        names = [r["name"] for r in cg.search(q)]
        assert want in names, f"搜「{q}」应命中「{want}」，实际：{names}"

    names = [r["name"] for r in cg.search("辩证法")]
    for name in PAIRS:
        assert name in names, f"按分类搜「辩证法」应含「{name}」"
