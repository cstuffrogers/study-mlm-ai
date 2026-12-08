"""D271 门禁：两大阵营必须连回「第一性」的那一对概念（物质 / 意识）。

D271 审计发现的漏边（用户先看出来的）：图上只有
    物质 —决定→ 意识
    唯物主义 —从属→ 哲学基本问题 ←从属— 唯心主义
    唯物主义 —对立→ 唯心主义
三条线各自成立，却没有一条边把「阵营」和「它主张第一性的那个东西」连起来 ——
于是 {物质, 意识, 哲学基本问题, 唯物主义, 唯心主义} 被劈成两座互不相通的岛：
从「物质」出发永远走不到「唯物主义」。而唯物主义/唯心主义的定义就是
「承认物质第一性 / 承认意识第一性」，这条关系恰恰是唯物论最该被看见的一条。

这里钉住的不是具体边，而是**用户能走到的路径**：
1. 从「物质」能走到「唯物主义」，从「意识」能走到「唯心主义」；
2. 两大阵营互相连通（同一座岛）；
3. 「无产阶级专政」能走到「无产阶级」（同类漏边的另一例：专政定义了却连不到
   它专政的那个阶级）。

出处仍受 D236 红线约束（每条边都要落到真讲了两端的原著分片），
由 `test_d236_concept_graph_provenance.py` 继续把关，本文件不重复。
"""
from __future__ import annotations

import collections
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
        adj[r["to"]].add(r["from"])  # 图上双向可达：读图的人不关心箭头朝哪边
    return adj


def _hops(adj: dict[str, set[str]], src: str, dst: str) -> int:
    if src == dst:
        return 0
    seen = {src}
    queue = collections.deque([(src, 0)])
    while queue:
        cur, d = queue.popleft()
        for nxt in adj.get(cur, ()):  # type: ignore[union-attr]
            if nxt == dst:
                return d + 1
            if nxt not in seen:
                seen.add(nxt)
                queue.append((nxt, d + 1))
    return -1


def test_matter_and_consciousness_reach_their_camps():
    adj = _adjacency()
    cases = [
        ("C-物质", "C-唯物主义"),
        ("C-意识", "C-唯心主义"),
        ("C-物质", "C-哲学基本问题"),
        ("C-意识", "C-哲学基本问题"),
    ]
    unreachable = [(BY_ID[a]["name"], BY_ID[b]["name"]) for a, b in cases if _hops(adj, a, b) < 0]
    assert not unreachable, (
        "唯物论核心孤立成岛：这些概念对之间没有任何路径 %s —— "
        "阵营要连到它主张第一性的对象（物质 / 意识），否则从「物质」走不到「唯物主义」"
        % (unreachable,)
    )


def test_camps_are_mutually_reachable():
    adj = _adjacency()
    assert _hops(adj, "C-唯物主义", "C-唯心主义") > 0, "两大阵营必须同处一座岛"


def test_camp_edges_carry_a_note_and_real_provenance():
    """新增的阵营边必须写明「它主张谁第一性」，且不像借来的出处。"""
    pairs = {("C-唯物主义", "C-物质"), ("C-唯心主义", "C-意识"), ("C-唯心主义", "C-物质")}
    got = {(r["from"], r["to"]): r for r in cg.RELATIONS if (r["from"], r["to"]) in pairs}
    for pair in pairs:
        assert pair in got, f"缺边：{BY_ID[pair[0]]['name']} ↔ {BY_ID[pair[1]]['name']}"
        edge = got[pair]
        assert edge["note"].strip(), f"{pair} 缺说明"
        assert edge["source"].startswith("CH-"), f"{pair} 出处不是分片 id：{edge['source']}"


def test_proletarian_dictatorship_reaches_the_proletariat():
    adj = _adjacency()
    hops = _hops(adj, "C-无产阶级专政", "C-无产阶级")
    assert hops > 0, (
        "「无产阶级专政」连不到「无产阶级」：专政这个概念连了国家、过渡时期、工农联盟，"
        "却没连它专政的那个阶级"
    )
