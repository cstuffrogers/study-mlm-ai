"""D273 门禁：边的方向必须和 note 说的是同一件事。

D273 审计发现 4 条边的方向写反了 —— 图上靠近目标端有一个方向点，读者据此理解
「谁依赖谁」，方向反了就是把关系说反：

- `实践标准 --derives--> 思维的此岸性`（此岸性才是被实践标准规定的那一端）
- `生产方式 --derives--> 社会存在`（原文是「生产方式制约着整个社会生活」，是决定）
- `私有制 --derives--> 阶级`（原文是「私有制是阶级对立的经济根源」，阶级才依赖私有制）
- `工农联盟 --derives--> 无产阶级专政`（原文是「工农联盟是无产阶级专政的阶级基础」）

因此这里把 `derives` / `determines` 的方向约定钉死，并抽查一组最容易被改反的
成对边（A 决定 B 与 B 源出 A 必须同时成立、方向相反）。
"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from content import concept_graph as cg  # noqa: E402

NAME = {c["id"]: c["name"] for c in cg.CONCEPTS}


def _edges() -> set[tuple[str, str, str]]:
    return {(NAME[r["from"]], NAME[r["to"]], r["type"]) for r in cg.RELATIONS}


# 方向约定：determines(A,B) = A 决定/派生 B；derives(A,B) = A 源出于 B（A 依赖 B）。
# ① 成对概念：两个方向都要有，且方向相反（A 决定 B + B 源出 A）。
PAIRS: list[tuple[str, str]] = [
    ("物质", "意识"),
    ("实践", "认识"),
    ("生产力", "生产关系"),
    ("经济基础", "上层建筑"),
    ("社会存在", "社会意识"),
]

# ② 单向依赖：只有一条边，方向必须写对（D273 曾把其中几条写反）。
SINGLE: list[tuple[str, str, str]] = [
    ("实践", "实践标准", "determines"),
    ("私有制", "阶级", "determines"),
    ("生产方式", "社会存在", "determines"),
    ("异化劳动", "私有制", "determines"),
    ("阶级斗争", "社会革命", "determines"),
    ("实践标准", "思维的此岸性", "determines"),
    ("思维的此岸性", "实践", "derives"),
    ("无产阶级专政", "工农联盟", "derives"),
    ("人民民主专政", "工农联盟", "derives"),
]


def test_pairs_are_directed_both_ways_but_never_the_same_way():
    """成对概念必须是「A 决定 B」+「B 源出 A」，两条边方向相反。"""
    edges = _edges()
    missing = []
    for a, b in PAIRS:
        if (a, b, "determines") not in edges:
            missing.append(f"{a} --determines--> {b}")
        if (b, a, "derives") not in edges:
            missing.append(f"{b} --derives--> {a}")
    assert not missing, "方向约定被破坏（缺边或方向写反）：%s" % (missing,)


def test_reverse_direction_edges_do_not_exist():
    """不许出现「B 决定 A」或「A 源出 B」这种把话说反的边。"""
    edges = _edges()
    wrong = []
    for a, b in PAIRS:
        if (b, a, "determines") in edges:
            wrong.append(f"{b} --determines--> {a}（反了）")
        if (a, b, "derives") in edges:
            wrong.append(f"{a} --derives--> {b}（反了）")
    assert not wrong, "这些边的方向与 note 矛盾：%s" % (wrong,)


def test_single_direction_edges_point_the_right_way():
    """单向依赖的边（D273 修过的那几条）方向不能再被写反。"""
    edges = _edges()
    missing = [f"{a} --{t}--> {b}" for a, b, t in SINGLE if (a, b, t) not in edges]
    assert not missing, "方向写反或缺边：%s" % (missing,)
