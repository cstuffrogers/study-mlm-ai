"""D236 门禁：概念图谱的每个出处都必须是「真的讲了这个概念」的分片。

背景（D236 深度审计）：`concept_graph.py` 的 53 个概念里有 16 个、64 条关系里有
50 条的 `source_chunk_id` / `source` 指向的分片文本里**根本没有出现该概念名**——
有的指向了同章的相邻段落，有的指向了另一部著作，结果详情页「原文出处」引用
一段与概念无关的话。关系也一样：一半的边把出处写成概念节点自己的分片，而那段
原文并没有把那两个概念放在一起讲。

因此这里把「出处必须能对得上」钉死：

1. 概念 `source_chunk_id` 必须在语料里存在，且文本里真的出现该概念名，
   或 `ALIASES` 承认的同义表述（原著用词与教学口径不一致时才用别名）；
2. 关系 `source` 必须在语料里存在，且至少覆盖两端之一 —— 两端同现优先，
   单端也要能对上，绝不允许「两端都不出现」；
3. 图结构本身：不悬空、不自环、不重复、类型合法、无孤立节点。

修复原则见 `concept_graph.py` 的模块 docstring：**找不到出处就删边，不靠推理入库**。
"""
from __future__ import annotations

import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from content import concept_graph as cg  # noqa: E402
from content.book_chunks import all_book_chunks  # noqa: E402


@pytest.fixture(scope="module")
def chunks() -> dict[str, str]:
    out: dict[str, str] = {}
    for c in all_book_chunks():
        text = c.get("text") or ""
        out[c["id"]] = text.replace("\r", "").replace("\n", "")
    return out


def _hit(chunk: str | None, name: str) -> str | None:
    """返回命中的原词（None = 分片不存在，'' = 文本里没讲这个）。"""
    if chunk is None:
        return None
    if name in chunk:
        return name
    for alias in cg.ALIASES.get(name, ()):
        if alias in chunk:
            return alias
    return ""


BY_ID = {c["id"]: c for c in cg.CONCEPTS}


def test_every_concept_source_chunk_mentions_the_concept(chunks: dict[str, str]):
    missing_chunk = []
    not_mentioned = []
    for c in cg.CONCEPTS:
        text = chunks.get(c["source_chunk_id"])
        if text is None:
            missing_chunk.append((c["name"], c["source_chunk_id"]))
            continue
        hit = _hit(text, c["name"])
        if hit is None:
            missing_chunk.append((c["name"], c["source_chunk_id"]))
        elif hit == "":
            not_mentioned.append((c["name"], c["source_chunk_id"]))
    assert not missing_chunk, f"概念出处分片不存在：{missing_chunk}"
    assert not not_mentioned, (
        "概念出处分片里没出现这个概念（详情页会引用无关的话）：%s —— "
        "要么换成真讲到它的分片，要么在 ALIASES 里登记原文同义表述" % (not_mentioned,)
    )


def test_every_relation_source_covers_at_least_one_endpoint(chunks: dict[str, str]):
    bad_chunk = []
    no_endpoint = []
    for r in cg.RELATIONS:
        text = chunks.get(r["source"])
        if text is None:
            bad_chunk.append((r["from"], r["to"], r["source"]))
            continue
        frm = _hit(text, BY_ID[r["from"]]["name"])
        to = _hit(text, BY_ID[r["to"]]["name"])
        if frm is None or to is None:
            bad_chunk.append((r["from"], r["to"], r["source"]))
        elif frm == "" and to == "":
            no_endpoint.append((BY_ID[r["from"]]["name"], BY_ID[r["to"]]["name"], r["source"]))
    assert not bad_chunk, f"关系出处分片不存在：{bad_chunk}"
    assert not no_endpoint, (
        "关系出处里两端概念一个都没出现（等于没出处）：%s —— "
        "换成语料里真讲了这条关系的分片，或删掉这条边" % (no_endpoint,)
    )


def test_relation_sources_prefer_both_endpoints(chunks: dict[str, str]):
    """两端同现的比例不许退化（当前 76/80）。"""
    both = 0
    for r in cg.RELATIONS:
        text = chunks[r["source"]]
        if _hit(text, BY_ID[r["from"]]["name"]) and _hit(text, BY_ID[r["to"]]["name"]):
            both += 1
    assert both >= 66, f"两端同现的关系只剩 {both}/{len(cg.RELATIONS)} 条，出处质量退化了"


def test_graph_structure_is_sound():
    ids = [c["id"] for c in cg.CONCEPTS]
    names = [c["name"] for c in cg.CONCEPTS]
    assert len(set(ids)) == len(ids), "概念 id 重复"
    assert len(set(names)) == len(names), "概念名重复"

    known = set(ids)
    dangling = [r for r in cg.RELATIONS if r["from"] not in known or r["to"] not in known]
    assert not dangling, f"关系指向不存在的概念：{dangling}"

    loops = [r for r in cg.RELATIONS if r["from"] == r["to"]]
    assert not loops, f"自环：{loops}"

    seen = set()
    dup = []
    for r in cg.RELATIONS:
        key = (r["from"], r["to"], r["type"])
        if key in seen:
            dup.append(key)
        seen.add(key)
    assert not dup, f"同向重复边：{dup}"

    types = {t["type"] for t in cg.RELATION_TYPES}
    unknown = [(r["from"], r["to"], r["type"]) for r in cg.RELATIONS if r["type"] not in types]
    assert not unknown, f"未知关系类型：{unknown}"

    degree = {c["id"]: 0 for c in cg.CONCEPTS}
    for r in cg.RELATIONS:
        degree[r["from"]] += 1
        degree[r["to"]] += 1
    isolated = [BY_ID[cid]["name"] for cid, d in degree.items() if d == 0]
    assert not isolated, f"孤立概念（图上点不到任何关系）：{isolated}"


def test_every_concept_has_definition_and_camp():
    for c in cg.CONCEPTS:
        assert c["definition"].strip(), f"{c['name']} 缺定义"
        assert c["camp"] in {"primary", "criticized"}, f"{c['name']} camp 非法"
        assert c["category"] in cg.CATEGORIES, f"{c['name']} 分类非法"
        assert 0.0 <= float(c["authority_score"]) <= 1.0


def test_every_concept_yields_a_real_quote():
    """详情页的「原文出处」：每个概念都得能从自己的出处分片里引出一句真话。"""
    from services import concept_graph_service as svc

    empty = []
    not_own = []
    for c in cg.CONCEPTS:
        d = svc.detail(c["name"])
        assert d is not None
        sources = d.get("sources") or []
        if not sources:
            empty.append(c["name"])
            continue
        if sources[0]["chunk_id"] != c["source_chunk_id"]:
            not_own.append((c["name"], sources[0]["chunk_id"]))
        for s in sources:
            assert s["quote"].strip(), f"{c['name']} 的出处缺引用文本"
            assert len(s["quote"]) <= 168
    assert not empty, f"这些概念详情页没有任何原文出处：{empty}"
    assert not not_own, f"首条出处不是概念自己的分片：{not_own}"


def test_scale_does_not_regress():
    """审计基线：53 概念 / 64 关系（D236 修复后 55 / 73，D268 后 59 / 80），只许增不许减。"""
    assert len(cg.CONCEPTS) >= 59
    assert len(cg.RELATIONS) >= 80
