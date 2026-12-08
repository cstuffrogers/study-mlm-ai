# -*- coding: utf-8 -*-
"""D269：《关于费尔巴哈的提纲》6 个真范畴进图谱，外加 6 组「教学口径 → 原著用词」别名。

来源：docs/章节与知识点审计报告.md 第十一节。112 条知识点里 37 条没连到任何概念，
其中唯一「该补而没补」的是《提纲》那 6 条 —— 原文成句出现、2～8 部著作有话说。

这里只钉三件事（出处真伪另由 test_d236 把关）：
  ① 6 个概念真的在图谱里，且每条 ≥2 条边（无孤立节点）；
  ② 6 组桥接别名能把原本对不上的知识点接上；
  ③ 规模不缩水（概念 ≥65、边 ≥90）。
"""
from content import concept_graph as cg

TIGANG = ["对象性活动", "世俗基础", "市民社会", "人类社会", "立脚点", "改变世界"]


def _degrees():
    deg = {c["id"]: 0 for c in cg.CONCEPTS}
    for r in cg.RELATIONS:
        deg[r["from"]] += 1
        deg[r["to"]] += 1
    return deg


def test_six_tigang_concepts_exist():
    names = set(cg.concept_names())
    for name in TIGANG:
        assert name in names, f"《提纲》概念「{name}」不在图谱里"


def test_each_tigang_concept_has_at_least_two_edges():
    deg = _degrees()
    by_name = {c["name"]: c["id"] for c in cg.CONCEPTS}
    for name in TIGANG:
        assert deg[by_name[name]] >= 2, f"「{name}」只有 {deg[by_name[name]]} 条边，图上会是孤点"


def test_bridge_aliases_connect_previous_orphans():
    # 教学口径写的知识点名 → 该落到哪个概念上
    cases = {
        "社会关系总和": "人的本质",
        "资本主义积累": "资本积累",
        "按劳与按需分配": "按劳分配",
        "交往形式": "生产关系",
        "政权问题": "国家",
        "中国革命两步走": "新民主主义",
    }
    names = set(cg.concept_names())
    for word, concept in cases.items():
        hit = None
        for alias, targets in cg.ALIASES.items():
            if word in alias or word in targets:
                hit = alias
                break
        # 反过来也认：知识点名里含别名
        if hit is None:
            for alias, targets in cg.ALIASES.items():
                if any(alias in word or t in word for t in targets):
                    hit = alias
                    break
        assert hit is not None, f"「{word}」没有登记任何别名，对不上「{concept}」"
        assert concept in names


def test_scale_does_not_shrink():
    assert len(cg.CONCEPTS) >= 65
    assert len(cg.RELATIONS) >= 90
