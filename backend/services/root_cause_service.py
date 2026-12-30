"""根因定位（D309 / Phase 1）：沿知识点依赖图找「最基础的那个未掌握缺口」。

为什么不是简单取章节里分数最低的点：用户可能卡在《社会关系的总和》，但真正
没打牢的是它的前置《人的本质》，再往前是《实践》。直接推「社会关系的总和」
专项只会让他继续在结果上打转。这里对目标知识点求前置闭包，按 DAG 拓扑序
从根往下扫描，**第一个**未达门槛（未评估也视为未达）的节点就是根因：

  · 它前面的所有前置都已达标（或本来就没有前置）；
  · 目标节点本身的低分是它拖下来的，先补它收益最大。

区分 `unseen`（从没测过）/ `weak`（测过但未达门槛）/ `misconception`
（对话证据标了误解，由调用方传入 id 集合）。本模块只读掌握度与依赖图，
不写库，也不改任何接口响应键。
"""
from __future__ import annotations

import heapq

from content.knowledge_graph import KNOWLEDGE_NODES, get_node
from services.knowledge_graph_service import get_kg

_ORDER = {n["id"]: i for i, n in enumerate(KNOWLEDGE_NODES)}


def unresolved_chain(
    mastery_map: dict[str, dict],
    target_ids: list[str],
    threshold: float = 0.8,
    misconception_ids: set[str] | None = None,
) -> list[dict]:
    """目标前置闭包内、按拓扑序排列的全部未达标节点（第一个即根因）。"""
    targets = [str(t) for t in target_ids if str(t) in _ORDER]
    if not targets:
        return []
    kg = get_kg()
    closure: set[str] = set(targets)
    for tid in targets:
        closure |= {p for p in kg.prereq_closure(tid) if p in _ORDER}

    indeg = {nid: 0 for nid in closure}
    children: dict[str, list[str]] = {nid: [] for nid in closure}
    for nid in closure:
        for pre in kg.prereq_map.get(nid, []):
            if pre in closure:
                children[pre].append(nid)
                indeg[nid] += 1

    # 拓扑序按 KNOWLEDGE_NODES 定义顺序稳定出堆（同一份数据每次结果一致）
    heap = [(_ORDER[nid], nid) for nid, d in indeg.items() if d == 0]
    heapq.heapify(heap)
    topo: list[str] = []
    while heap:
        _, cur = heapq.heappop(heap)
        topo.append(cur)
        for nxt in children[cur]:
            indeg[nxt] -= 1
            if indeg[nxt] == 0:
                heapq.heappush(heap, (_ORDER[nxt], nxt))
    if len(topo) < len(closure):
        # 依赖图理论上无环（check_dag 守门）；万一有环也不让剩余节点消失
        topo.extend(sorted(closure - set(topo), key=lambda x: _ORDER[x]))

    mcs = misconception_ids or set()
    out: list[dict] = []
    for nid in topo:
        rec = mastery_map.get(nid)
        rec = rec if isinstance(rec, dict) else None
        score = float(rec.get("score", 0.0) or 0.0) if rec else 0.0
        if rec is not None and score >= threshold:
            continue
        node = get_node(nid) or {}
        if nid in mcs:
            kind = "misconception"
        elif rec is None:
            kind = "unseen"
        else:
            kind = "weak"
        out.append(
            {
                "node_id": nid,
                "name": node.get("name", nid),
                "section_id": node.get("section_id", ""),
                "score": round(score, 4),
                "level": (rec or {}).get("level", "unseen"),
                "kind": kind,
            }
        )
    return out


def diagnose(
    mastery_map: dict[str, dict],
    target_ids: list[str],
    threshold: float = 0.8,
    misconception_ids: set[str] | None = None,
) -> dict | None:
    """最基础的未掌握缺口；全部达标（闭包内无缺口）时返回 None。"""
    chain = unresolved_chain(
        mastery_map, target_ids, threshold=threshold, misconception_ids=misconception_ids
    )
    return chain[0] if chain else None
