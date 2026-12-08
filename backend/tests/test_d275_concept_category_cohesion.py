"""D275：分类内聚性门禁 —— 每个分类单独看时不能是一堆散点

背景：用户实报「政治经济学 / 科学社会主义 两个分类的知识点太分散、连不起来」。
D272 只保证**全图**连通，全图连通不等于单分类视图连通 —— 前端
`LocalConcepts.graph(category: ...)` 会先按分类过滤概念，再丢掉两端不在结果集
里的关系，于是「类内没有边」的概念在单分类视图里就是一个孤点。

本测试锁住三件事：
1. 除历史观外，每个分类的**类内**关系图单连通（历史观允许 1 个跨类孤点）；
2. 孤立点白名单写死，新增孤立点必须显式加进来并说明理由；
3. 每个概念在全图里至少有一条边（不能真悬空）。
"""

from __future__ import annotations

from collections import defaultdict

from content import concept_graph as cg

# 单分类视图里允许出现「类内没有边」的概念：它们的关系全部落在别的分类。
# 前端在画布上给这类点画灰色虚线外圈 + 图例「关系在别的分类」。
ALLOWED_CATEGORY_ISOLATED = {"世俗基础"}

# 允许类内不连通的分类（历史观的「世俗基础」只连市民社会 / 社会存在等，
# 这些概念在唯物论或认识论下）。
CATEGORY_MULTI_COMPONENT_ALLOWED = {"历史观"}


def _name_of(cid: str) -> str:
    return _BY_ID[cid]


_BY_ID = {c["id"]: c["name"] for c in cg.CONCEPTS}
_CATEGORY = {c["name"]: c["category"] for c in cg.CONCEPTS}


def _category_graph(category: str):
    nodes = {n for n, c in _CATEGORY.items() if c == category}
    adj = defaultdict(set)
    edges = 0
    for rel in cg.RELATIONS:
        a, b = _BY_ID[rel["from"]], _BY_ID[rel["to"]]
        if a in nodes and b in nodes:
            adj[a].add(b)
            adj[b].add(a)
            edges += 1
    return nodes, adj, edges


def _components(nodes, adj):
    seen = set()
    comps = []
    for start in nodes:
        if start in seen:
            continue
        comp = []
        stack = [start]
        while stack:
            cur = stack.pop()
            if cur in seen:
                continue
            seen.add(cur)
            comp.append(cur)
            stack.extend(adj[cur] - seen)
        comps.append(comp)
    return comps


def test_categories_are_internally_connected():
    for category in cg.CATEGORIES:
        nodes, adj, _edges = _category_graph(category)
        comps = _components(nodes, adj)
        if category in CATEGORY_MULTI_COMPONENT_ALLOWED:
            assert len(comps) <= 1 + len(ALLOWED_CATEGORY_ISOLATED), (
                f"{category} 分类内碎成了 {len(comps)} 块："
                f"{[sorted(c) for c in comps if len(c) < 4]}"
            )
            continue
        assert len(comps) == 1, (
            f"{category} 分类内碎成了 {len(comps)} 块："
            f"{[sorted(c) for c in comps if len(c) < 4]}，"
            "单分类视图里这些点会各自孤立。"
        )


def test_only_whitelisted_concepts_lack_intra_category_edges():
    isolated = set()
    for category in cg.CATEGORIES:
        nodes, adj, _edges = _category_graph(category)
        isolated |= {n for n in nodes if not adj[n]}
    assert isolated <= ALLOWED_CATEGORY_ISOLATED, (
        f"这些概念在自己的分类里没有任何关系：{sorted(isolated - ALLOWED_CATEGORY_ISOLATED)}"
    )


def test_no_concept_is_globally_isolated():
    degree = defaultdict(int)
    for rel in cg.RELATIONS:
        degree[_BY_ID[rel["from"]]] += 1
        degree[_BY_ID[rel["to"]]] += 1
    dangling = [c["name"] for c in cg.CONCEPTS if degree[c["name"]] == 0]
    assert not dangling, f"全图里完全孤立的概念：{dangling}"


def test_political_economy_and_scientific_socialism_have_enough_internal_edges():
    """用户投诉的两个分类：类内边数不少于「概念数 - 1」，即至少能连成一棵树。"""
    for category in ("政治经济学", "科学社会主义"):
        nodes, _adj, edges = _category_graph(category)
        assert edges >= len(nodes) - 1, (
            f"{category} 类内只有 {edges} 条边、{len(nodes)} 个概念，连不成体系。"
        )


def test_relation_types_are_limited_to_five():
    assert {t["type"] for t in cg.RELATION_TYPES} == {
        "determines",
        "opposes",
        "equivalent",
        "form_of",
        "derives",
    }
