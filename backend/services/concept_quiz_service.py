"""概念 → 知识点 → 题目（P1-7）。

概念图谱讲的是「概念之间怎么推」，题库考的是「知识点」。两张网原先不接头，
于是用户看完「实践」的概念详情，还得自己去猜该练哪一章。

映射口径（宁少勿滥，全部可复核）：

1. 知识点名与概念名完全相同；
2. 知识点名是概念的原文别名（`ALIASES`）。

**不做「同现」匹配**：实测概念出处分片里提到别的知识点名的情形，绝大多数
是顺带提及（「实践」那一段里有「直观」、「人民民主专政」那一段里有「工农
联盟」），照此映射会把 A 的考点算成 B 的考点。宁可只覆盖 89 个概念里强
字面命中的 31 个，也不给用户一套「考的不是这个概念」的题。

D309 起映射统一取自 `content/concept_node_map.py` 的显式权威表（只取 how 为
name/alias 的强命中；contains 仅用于「章节知识点 → 图谱按钮」展示）。

没有任何知识点对上的概念，`quiz_for()` 返回 `found=False`，界面据此不给
「考这个概念」按钮，而不是拿一个相邻概念凑数。
"""
from __future__ import annotations

from functools import lru_cache

from content import concept_graph as cg
from content.concept_node_map import NODE_CONCEPTS
from content.knowledge_graph import KNOWLEDGE_NODES

MAX_ITEMS = 3


@lru_cache(maxsize=1)
def _map() -> dict[str, tuple[str, ...]]:
    """概念名 → 知识点 id 元组（D309：读显式映射表的强字面命中）。

    顺序与 KNOWLEDGE_NODES 一致（同一节点表内自然保持稳定）；只取
    how ∈ {name, alias}，contains 会把「实践与认识」同时算给实践和认识，
    不适合拿来出「考这个概念」的题。
    """
    id_to_name = {c["id"]: c["name"] for c in cg.CONCEPTS}
    buckets: dict[str, list[str]] = {c["name"]: [] for c in cg.CONCEPTS}
    for node in KNOWLEDGE_NODES:
        nid = node["id"]
        for cid, how in NODE_CONCEPTS.get(nid, ()):
            if how not in ("name", "alias"):
                continue
            name = id_to_name.get(cid)
            if name is None:
                continue
            if nid not in buckets[name]:
                buckets[name].append(nid)
    return {name: tuple(ids) for name, ids in buckets.items()}


def nodes_for(name: str) -> list[dict]:
    """这个概念对应的教学知识点（含名称与所属章节）。"""
    concept = cg.by_name(name)
    if concept is None:
        return []
    ids = set(_map().get(concept["name"], ()))
    return [
        {
            "id": n["id"],
            "name": n["name"],
            "section_id": n.get("section_id") or "",
            "source_chunk_id": n.get("source_chunk_id") or "",
        }
        for n in KNOWLEDGE_NODES
        if n["id"] in ids
    ]


def quiz_for(name: str, items: list[dict], limit: int = MAX_ITEMS) -> dict:
    """按概念挑一小卷题。

    `items` 由调用方传入（ORM 行或题库字典均可，需含 id / node_id /
    section_id / source_chunk_id 字段），这样本模块不依赖数据库层。
    只在**同一章**内挑题：重练接口是章节级的，跨章的小卷开不出来。
    """
    concept = cg.by_name(name)
    if concept is None:
        return {"found": False, "concept": None, "reason": "unknown_concept"}
    nodes = nodes_for(concept["name"])
    if not nodes:
        return {
            "found": False,
            "concept": {"id": concept["id"], "name": concept["name"]},
            "reason": "no_node",
        }
    node_ids = {n["id"] for n in nodes}
    by_section: dict[str, list[dict]] = {}
    for it in items:
        nid = (it.get("node_id") or "").strip()
        if nid not in node_ids:
            continue
        if not (it.get("source_chunk_id") or "").strip():
            continue  # 与出题红线一致：无溯源题不进入练习
        sec = (it.get("section_id") or "").strip()
        if not sec:
            continue
        by_section.setdefault(sec, []).append(it)
    if not by_section:
        return {
            "found": False,
            "concept": {"id": concept["id"], "name": concept["name"]},
            "reason": "no_item",
        }
    # 题最多的那一章；并列取章节 id 字典序小的，保证每次一样
    section = sorted(by_section, key=lambda s: (-len(by_section[s]), s))[0]
    picked = sorted(by_section[section], key=lambda it: it.get("id") or "")[:limit]
    return {
        "found": True,
        "concept": {"id": concept["id"], "name": concept["name"]},
        "section_id": section,
        "node_ids": [n["id"] for n in nodes],
        "node_names": [n["name"] for n in nodes],
        "item_ids": [it.get("id") for it in picked],
        "total": len(by_section[section]),
    }
