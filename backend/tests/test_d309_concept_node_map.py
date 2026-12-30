# -*- coding: utf-8 -*-
"""D309 门禁：概念 ↔ 知识点权威映射表与导出资产一致。"""
from __future__ import annotations

import json
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))

from content import concept_graph as cg  # noqa: E402
from content.concept_node_map import (  # noqa: E402
    HOW_VALUES,
    NODE_CONCEPTS,
    concept_ids_for_node,
    literal_hits,
    validate_map,
)
from content.knowledge_graph import KNOWLEDGE_NODES  # noqa: E402
from services import concept_quiz_service as cqs  # noqa: E402

ROOT = BACKEND.parent
KNOWLEDGE_JSON = ROOT / "frontend" / "assets" / "offline" / "knowledge.json"


def test_map_covers_all_nodes_and_validates():
    validate_map()
    ids = {n["id"] for n in KNOWLEDGE_NODES}
    assert set(NODE_CONCEPTS) == ids
    assert len(NODE_CONCEPTS) == 123
    concept_ids = {c["id"] for c in cg.CONCEPTS}
    for nid, hits in NODE_CONCEPTS.items():
        assert isinstance(hits, tuple)
        for cid, how in hits:
            assert cid in concept_ids
            assert how in HOW_VALUES


def test_empty_mappings_are_explicit():
    empties = [nid for nid, hits in NODE_CONCEPTS.items() if not hits]
    assert len(empties) == 27
    assert "kn_a00_basic" in empties
    assert "kn_practice" not in empties


def test_map_matches_literal_three_level_rule():
    mismatches = []
    for n in KNOWLEDGE_NODES:
        got = NODE_CONCEPTS.get(n["id"])
        want = literal_hits(n["name"])
        if got != want:
            mismatches.append((n["id"], n["name"], got, want))
    assert mismatches == [], f"映射表与字面三级规则不一致: {mismatches[:5]}"


def test_concept_ids_for_node_dedupes():
    assert concept_ids_for_node("kn_practice") == ("C-实践",)
    assert concept_ids_for_node("kn_a00_basic") == ()
    # 多概念节点保持权威表顺序且不重复
    ids = concept_ids_for_node("kn_a15_laws")
    assert len(ids) == len(set(ids)) == 3


def test_quiz_map_only_uses_strong_name_or_alias():
    cqs._map.cache_clear()
    mapping = cqs._map()
    assert "实践" in mapping and "kn_practice" in mapping["实践"]
    # contains 级节点（如「革命的实践」）不能拿来出「考实践」的题
    assert "kn_rev_practice" not in mapping["实践"]
    strong = {
        cid
        for hits in NODE_CONCEPTS.values()
        for cid, how in hits
        if how in ("name", "alias")
    }
    assert strong, "强命中映射不应为空"
    # 每个出题映射都来自强命中
    id_to_name = {c["id"]: c["name"] for c in cg.CONCEPTS}
    for name, node_ids in mapping.items():
        for nid in node_ids:
            assert any(
                id_to_name.get(cid) == name and how in ("name", "alias")
                for cid, how in NODE_CONCEPTS[nid]
            ), f"{name} -> {nid} 不是 name/alias 强命中"


def test_exported_knowledge_has_node_concepts():
    data = json.loads(KNOWLEDGE_JSON.read_text(encoding="utf-8"))
    exported = data.get("node_concepts")
    assert isinstance(exported, dict)
    assert set(exported) == {n["id"] for n in KNOWLEDGE_NODES}
    empties = [k for k, v in exported.items() if v == []]
    assert len(empties) == 27
    practice = exported["kn_practice"]
    assert practice == [{"id": "C-实践", "how": "name"}]
