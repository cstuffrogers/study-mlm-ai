"""概念图谱服务 — spec 002 US2

职责：
- 组装概念图谱（节点 + 边 + 分类 + 边类型字典）；
- 概念详情：邻居关系 + **真实原文出处**（从分片正文里截取句子，不改写、不补写）。

红线：`quote` 只能来自 `all_book_chunks()` 里真实存在的分片文本。找不到分片或
分片里没有该概念名时不返回该条出处 —— 宁缺勿造。
"""
from __future__ import annotations

import re
from functools import lru_cache

from content import concept_graph as cg
from content.book_chunks import all_book_chunks

_SENT_SPLIT = re.compile(r"(?<=[。！？；!?;])")
MAX_QUOTE = 160


@lru_cache(maxsize=1)
def _chunk_index() -> dict[str, dict]:
    return {c["id"]: c for c in all_book_chunks()}


def _locator(chunk: dict) -> dict:
    loc = (chunk.get("source_location") or "").strip()
    return {
        "work": chunk.get("source") or "",
        "section": loc,
        "para": chunk.get("paragraph_id") or "",
    }


def _term_in(text: str, name: str, aliases: tuple[str, ...] = ()) -> str:
    """原文里的实际用词：原名优先，其次 `ALIASES` 承认的同义表述；都没有返回空串。

    原著用词与教学口径不完全一致（如原文说「能动的革命的反映论」、教材说
    「能动的反映论」），承认同义表述才能不编造地引用那一段。
    """
    if not name:
        return ""
    if name in text:
        return name
    for alias in aliases:
        if alias and alias in text:
            return alias
    return ""


def _quote(chunk: dict, name: str, aliases: tuple[str, ...] = ()) -> str:
    """从真实分片文本里截取包含概念名的句子；截不到就返回空串。"""
    text = (chunk.get("text") or "").replace("\r", "").replace("\n", "").strip()
    if not text:
        return ""
    term = _term_in(text, name, aliases)
    if not term:
        return ""
    for sent in _SENT_SPLIT.split(text):
        s = sent.strip()
        if s and term in s:
            if len(s) > MAX_QUOTE:
                i = s.find(term)
                start = max(0, i - MAX_QUOTE // 2)
                s = ("……" if start > 0 else "") + s[start:start + MAX_QUOTE] + "……"
            return s
    i = text.find(term)
    if i < 0:
        return ""
    start = max(0, i - 40)
    return ("……" if start > 0 else "") + text[start:start + MAX_QUOTE]


def graph() -> dict:
    return cg.graph()


def search(q: str) -> dict:
    items = cg.search(q)
    return {"items": items, "total": len(items)}


def detail(name: str) -> dict | None:
    concept = cg.by_name(name)
    if concept is None:
        return None
    sources: list[dict] = []
    chunk = _chunk_index().get(concept["source_chunk_id"])
    if chunk:
        quote = _quote(chunk, concept["name"], cg.ALIASES.get(concept["name"], ()))
        if quote:
            sources.append(
                {
                    "chunk_id": concept["source_chunk_id"],
                    "quote": quote,
                    "locator": _locator(chunk),
                }
            )
    # 关系的出处也一并摆出来（去重），让「这个说法依据哪一段」可点开核对。
    # 引文一律截**这个概念自己**出现的那句话：这段列表挂在概念详情页上，
    # 若截邻接概念那一句（例如给「物质」摆一段只讲社会意识的话），
    # 读者会以为原文在这里讲了物质 —— 宁可少列一段，也不赔这句可核对性。
    seen = {s["chunk_id"] for s in sources}
    for nb in cg.neighbors(concept["id"]):
        cid = nb.get("source") or ""
        if not cid or cid in seen:
            continue
        ch = _chunk_index().get(cid)
        if not ch:
            continue
        quote = _quote(ch, concept["name"], cg.ALIASES.get(concept["name"], ()))
        if not quote:
            continue
        seen.add(cid)
        sources.append({"chunk_id": cid, "quote": quote, "locator": _locator(ch)})
        if len(sources) >= 5:
            break
    return {
        "concept": cg.concept_with_misconceptions(concept),
        "neighbors": cg.neighbors(concept["id"]),
        "sources": sources,
    }


def stats() -> dict:
    return {
        "concepts": len(cg.CONCEPTS),
        "relations": len(cg.RELATIONS),
        "categories": len(cg.CATEGORIES),
    }

def _node_ref(concept: dict) -> dict:
    return {
        "id": concept["id"],
        "name": concept["name"],
        "category": concept.get("category", ""),
        "camp": concept.get("camp", "primary"),
    }


def path(from_name: str, to_name: str, max_hops: int = 6) -> dict:
    """两个概念之间的最短链路（无向）+ 每一步的真实原文出处。

    教学上最常用的问法是「A 是怎么推到 B 的」，而图谱只给了散点关系。
    这里在既有边上跑 BFS（层数优先，不按边类型加权 —— 边类型是语义标注，
    不是「难易度」，加权反而会绕更远），**每条边都必须有真实分片出处**，
    没有出处的边不参与连通；找不到就 `found=false`，绝不编造中间概念。
    """
    a = cg.by_name(from_name)
    b = cg.by_name(to_name)
    if a is None or b is None:
        return {"found": False, "from": None, "to": None, "hops": 0, "steps": []}
    start, goal = a["id"], b["id"]
    base = {"from": _node_ref(a), "to": _node_ref(b)}
    if start == goal:
        return {**base, "found": True, "hops": 0, "steps": []}

    adj: dict[str, list[tuple[str, dict]]] = {}
    for rel in cg.RELATIONS:
        if not rel.get("source"):
            continue  # 无出处边不参与（宁可查不到，也不给一条没依据的链）
        adj.setdefault(rel["from"], []).append((rel["to"], rel))
        adj.setdefault(rel["to"], []).append((rel["from"], rel))

    prev: dict[str, tuple[str, dict]] = {}
    frontier = [start]
    seen = {start}
    hops = 0
    while frontier and hops < max_hops:
        hops += 1
        nxt: list[str] = []
        for cur in frontier:
            for nid, rel in adj.get(cur, []):
                if nid in seen:
                    continue
                seen.add(nid)
                prev[nid] = (cur, rel)
                if nid == goal:
                    frontier = []
                    break
                nxt.append(nid)
        if goal in seen:
            break
        frontier = nxt

    if goal not in prev:
        return {**base, "found": False, "hops": 0, "steps": []}

    chain: list[tuple[str, dict]] = []
    node = goal
    while node != start:
        cur, rel = prev[node]
        chain.append((cur, rel))
        node = cur
    chain.reverse()

    steps: list[dict] = []
    for frm, rel in chain:
        to = rel["to"] if rel["from"] == frm else rel["from"]
        head, tail = cg.by_id(frm), cg.by_id(to)
        step = {
            "from": _node_ref(head) if head else {"id": frm, "name": frm},
            "to": _node_ref(tail) if tail else {"id": to, "name": to},
            "type": rel.get("type", ""),
            "label": rel.get("label", ""),
            "note": rel.get("note", ""),
            "source": rel.get("source", ""),
            "quote": "",
            "locator": {},
        }
        chunk = _chunk_index().get(rel.get("source") or "")
        if chunk:
            step["locator"] = _locator(chunk)
            for name in (step["from"]["name"], step["to"]["name"]):
                q = _quote(chunk, name, cg.ALIASES.get(name, ()))
                if q:
                    step["quote"] = q
                    break
        steps.append(step)

    return {**base, "found": True, "hops": len(steps), "steps": steps}
