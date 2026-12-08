"""P1-5：概念链路（`concept_graph_service.path`）门禁。

教学里最常见的问法是「A 是怎么推到 B 的」，而图谱只给散点关系。
链路必须满足：
- 每一步都有真实分片出处（`source` 在 `all_book_chunks()` 里真存在），
  没有出处的边不参与连通；
- 结果确定（同一对概念每次同一条链）；
- 分属两条链的概念之间返回 `found=False`，**不编造桥接概念**。
"""
from __future__ import annotations

from content.book_chunks import all_book_chunks
from services import concept_graph_service as svc


def test_path_every_step_has_real_chunk_and_quote() -> None:
    chunks = {c["id"] for c in all_book_chunks()}
    res = svc.path("商品", "国家")
    assert res["found"] is True
    steps = res["steps"]
    assert steps, "商品到国家应当连得上"
    assert res["hops"] == len(steps)
    for step in steps:
        assert step["source"] in chunks, f"出处分片必须真实存在: {step['source']}"
        assert step["quote"], "每一步都要能读出原文句子"
        assert step["from"]["name"] and step["to"]["name"]


def test_path_is_deterministic() -> None:
    a = svc.path("实践", "共产主义")
    b = svc.path("实践", "共产主义")
    assert [(s["from"]["id"], s["to"]["id"]) for s in a["steps"]] == [
        (s["from"]["id"], s["to"]["id"]) for s in b["steps"]
    ]


def test_path_bridges_camps_and_political_economy() -> None:
    """D272 把图接成一张：从「哲学基本问题」能一路走到「商品」，每一步都有出处。

    （D241 时这里断言的是「连不上」——那时唯物论 5 个概念自成一座岛。
    D272 补了「社会存在→物质 / 社会意识→意识 / 生产方式→商品」这一串带出处的边，
    两簇才真正接通；这条测试于是改成钉「接通之后每一步仍然有原文出处」。）
    """
    chunks = {c["id"] for c in all_book_chunks()}
    res = svc.path("哲学基本问题", "商品")
    assert res["found"] is True, "唯物论到政治经济学应当有带出处的通路"
    assert res["hops"] == len(res["steps"])
    assert res["hops"] <= 6
    for step in res["steps"]:
        assert step["source"] in chunks, f"出处分片必须真实存在: {step['source']}"
        assert step["quote"]



def test_path_same_concept_and_unknown_name() -> None:
    same = svc.path("实践", "实践")
    assert same["found"] is True and same["hops"] == 0 and same["steps"] == []
    none = svc.path("实践", "根本不存在的概念")
    assert none["found"] is False and none["from"] is None
