"""P1-7：概念 → 知识点 → 题目（「考这个概念」）门禁。

口径：只认同名与原文别名，**不做同现匹配**（实测同现只会把顺带提及的
知识点算成该概念的考点）。没有对应知识点时返回 `found=False`，
不拿相邻概念的题凑数。
"""
from __future__ import annotations

from content import concept_graph as cg
from services import concept_quiz_service as svc


def test_only_named_nodes_are_mapped() -> None:
    mapped = {k: v for k, v in svc._map().items() if v}
    assert mapped, "至少要有同名知识点对上"
    # 「实践」只对应同名知识点，不该把「直观」算进来（同现匹配的老毛病）
    names = [n["name"] for n in svc.nodes_for("实践")]
    assert names == ["实践"]
    assert len(mapped) < len(cg.CONCEPTS), "未覆盖的概念必须如实没有映射"


def test_alias_node_is_mapped() -> None:
    names = [n["name"] for n in svc.nodes_for("人的本质")]
    assert "人的本质" in names
    assert "社会关系的总和" in names


def test_concept_without_node_reports_not_found() -> None:
    res = svc.quiz_for("商品", [])
    assert res["found"] is False
    assert res["reason"] == "no_node"
    assert res["concept"]["name"] == "商品"


def test_quiz_picks_one_section_with_most_items() -> None:
    nodes = {n["id"] for n in svc.nodes_for("实践")}
    node_id = sorted(nodes)[0]
    items = [
        {"id": "a1", "node_id": node_id, "section_id": "s1", "source_chunk_id": "c1"},
        {"id": "a2", "node_id": node_id, "section_id": "s1", "source_chunk_id": "c1"},
        {"id": "b1", "node_id": node_id, "section_id": "s2", "source_chunk_id": "c1"},
        # 无溯源 / 别的知识点 / 缺章节：都不该进卷子
        {"id": "x1", "node_id": node_id, "section_id": "s1", "source_chunk_id": ""},
        {"id": "x2", "node_id": "node_other", "section_id": "s1", "source_chunk_id": "c1"},
        {"id": "x3", "node_id": node_id, "section_id": "", "source_chunk_id": "c1"},
    ]
    res = svc.quiz_for("实践", items, limit=3)
    assert res["found"] is True
    assert res["section_id"] == "s1"
    assert res["item_ids"] == ["a1", "a2"]
    assert res["total"] == 2


def test_quiz_without_items_reports_not_found() -> None:
    res = svc.quiz_for("实践", [])
    assert res["found"] is False
    assert res["reason"] == "no_item"


def test_unknown_concept() -> None:
    res = svc.quiz_for("根本不存在的概念", [])
    assert res["found"] is False
    assert res["reason"] == "unknown_concept"
