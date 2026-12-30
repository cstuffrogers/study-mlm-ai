# -*- coding: utf-8 -*-
"""D309 根因定位：前置闭包 + 稳定拓扑序 + unseen/weak/misconception。"""
from __future__ import annotations

import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))

from content.knowledge_graph import KNOWLEDGE_NODES  # noqa: E402
from services.knowledge_graph_service import get_kg  # noqa: E402
from services.root_cause_service import diagnose, unresolved_chain  # noqa: E402

ORDER = {n["id"]: i for i, n in enumerate(KNOWLEDGE_NODES)}


def rec(score: float, level: str = "beginner") -> dict:
    return {"score": score, "level": level}


def test_empty_targets_and_mastered_closure():
    assert unresolved_chain({}, []) == []
    assert diagnose({}, ["kn_not_exist"]) is None
    assert unresolved_chain({}, ["kn_practice"])[0]["kind"] == "unseen"
    m = {"kn_practice": rec(0.9, "proficient")}
    assert unresolved_chain(m, ["kn_practice"]) == []
    assert diagnose(m, ["kn_practice"]) is None


def test_closure_is_topological_and_first_is_root():
    # 只给末端薄弱，前置未评估 → 根因是最前面的「实践」
    m = {"kn_socialsum": rec(0.2)}
    chain = unresolved_chain(m, ["kn_socialsum"])
    ids = [c["node_id"] for c in chain]
    assert ids[0] == "kn_practice"
    assert "kn_humannature" in ids and "kn_socialsum" in ids
    # 每个前置在目标之前
    pos = {nid: i for i, nid in enumerate(ids)}
    for nid in ids:
        for pre in get_kg().prereq_map.get(nid, []):
            if pre in pos:
                assert pos[pre] < pos[nid]
    kinds = {c["node_id"]: c["kind"] for c in chain}
    assert kinds["kn_practice"] == "unseen"
    assert kinds["kn_socialsum"] == "weak"


def test_mastered_prereq_skips_to_next_gap():
    m = {
        "kn_practice": rec(0.95, "proficient"),
        "kn_humannature": rec(0.3),
        "kn_socialsum": rec(0.2),
    }
    chain = unresolved_chain(m, ["kn_socialsum"])
    assert [c["node_id"] for c in chain] == ["kn_humannature", "kn_socialsum"]
    root = diagnose(m, ["kn_socialsum"])
    assert root["node_id"] == "kn_humannature"
    assert root["name"] == "人的本质"
    assert root["score"] == 0.3


def test_misconception_kind_wins():
    m = {"kn_practice": rec(0.95), "kn_humannature": rec(0.4), "kn_socialsum": rec(0.2)}
    root = diagnose(m, ["kn_socialsum"], misconception_ids={"kn_humannature"})
    assert root["node_id"] == "kn_humannature"
    assert root["kind"] == "misconception"


def test_chain_is_deterministic_and_ordered():
    m = {"kn_socialsum": rec(0.2)}
    a = [c["node_id"] for c in unresolved_chain(m, ["kn_socialsum"])]
    b = [c["node_id"] for c in unresolved_chain(m, ["kn_socialsum"])]
    assert a == b
    # 同一闭包内按定义顺序稳定输出
    assert a == sorted(a, key=lambda x: ORDER[x])


def test_multi_target_closure_union():
    m = {"kn_socialsum": rec(0.2), "kn_a00_basic": rec(0.2)}
    chain = unresolved_chain(m, ["kn_socialsum", "kn_a00_basic"])
    ids = [c["node_id"] for c in chain]
    assert "kn_practice" in ids
    assert "kn_a00_basic" in ids
    # 两个独立分支的根都在
    assert ids.count("kn_practice") == 1
