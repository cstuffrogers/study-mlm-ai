"""D272 门禁：全节点审计后的图结构健康度。

D272 的动因：D271 补了「物质 ↔ 唯物主义」之后，把 65 个概念逐条过了一遍，发现
问题不是某几条边漏了，而是**整张图被切成几座互不相通的岛** —— 用户在概念页上
顺着关系走，走到某个门类就断了，看起来像「这个领域没有关系」，其实是边不在。
当时的状态：唯物论（物质、意识、唯物主义、唯心主义、哲学基本问题）5 个概念
一座岛，其余 60 个概念另一座岛，两岛之间零条边。

本文件钉住三条结构性底线，避免以后加概念时又悄悄裂开：
1. **单一连通分量**：任意概念都能顺着关系走到任意概念（方向不计，图是给读的人用的）；
2. **没有孤立节点**：每个概念至少有一条边 —— 只有名字没有关系的概念在详情页是死的；
3. **六大领域两两可达**：唯物论 / 辩证法 / 认识论 / 历史观 / 政治经济学 / 科学社会主义
   之间不能各自成岛（例如「唯物主义」与「辩证法」现在靠三条边才勉强接上）。

出处红线不在这里重复，由 `test_d236_concept_graph_provenance.py` 逐条把关。
"""
from __future__ import annotations

import collections
import itertools
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from content import concept_graph as cg  # noqa: E402

BY_ID = {c["id"]: c for c in cg.CONCEPTS}


def _adjacency() -> dict[str, set[str]]:
    adj: dict[str, set[str]] = collections.defaultdict(set)
    for r in cg.RELATIONS:
        adj[r["from"]].add(r["to"])
        adj[r["to"]].add(r["from"])
    for c in cg.CONCEPTS:
        adj.setdefault(c["id"], set())
    return adj


def _components(adj: dict[str, set[str]]) -> list[list[str]]:
    seen: set[str] = set()
    comps: list[list[str]] = []
    for cid in adj:
        if cid in seen:
            continue
        stack = [cid]
        seen.add(cid)
        comp: list[str] = []
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for nxt in adj[cur]:
                if nxt not in seen:
                    seen.add(nxt)
                    stack.append(nxt)
        comps.append(comp)
    comps.sort(key=len, reverse=True)
    return comps


def _hops(adj: dict[str, set[str]], src: str, dst: str) -> int:
    if src == dst:
        return 0
    seen = {src}
    queue = collections.deque([(src, 0)])
    while queue:
        cur, d = queue.popleft()
        for nxt in adj[cur]:
            if nxt == dst:
                return d + 1
            if nxt not in seen:
                seen.add(nxt)
                queue.append((nxt, d + 1))
    return -1


def test_graph_is_one_component():
    adj = _adjacency()
    comps = _components(adj)
    if len(comps) == 1:
        return
    detail = []
    for comp in comps:
        cats = sorted({BY_ID[c]["category"] for c in comp})
        detail.append(f"[{len(comp)}] {'、'.join(cats)}：{'、'.join(BY_ID[c]['name'] for c in comp)}")
    raise AssertionError(
        "概念图被切成 %d 座互不相通的岛，用户顺着关系走会莫名断掉：\n%s"
        % (len(comps), "\n".join(detail))
    )


def test_no_orphan_concept():
    adj = _adjacency()
    orphans = [BY_ID[cid]["name"] for cid, nbrs in adj.items() if not nbrs]
    assert not orphans, "这些概念一条关系都没有，详情页里是死节点：%s" % (orphans,)


def test_all_categories_are_reachable_from_each_other():
    adj = _adjacency()
    rep: dict[str, str] = {}
    for c in cg.CONCEPTS:
        rep.setdefault(c["category"], c["id"])
    missing = []
    for a, b in itertools.combinations(sorted(rep), 2):
        if _hops(adj, rep[a], rep[b]) < 0:
            missing.append((a, b))
    assert not missing, "这些领域之间没有任何关系通道：%s" % (missing,)


def test_every_concept_is_inside_the_largest_component():
    """上面的测试已经隐含这点，这里单独留一条便于定位：哪个概念掉队了。"""
    adj = _adjacency()
    big = set(_components(adj)[0])
    outside = [BY_ID[cid]["name"] for cid in adj if cid not in big]
    assert not outside, "这些概念落在主图之外：%s" % (outside,)
