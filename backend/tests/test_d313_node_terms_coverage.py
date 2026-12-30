# -*- coding: utf-8 -*-
"""D313：27 个未映射概念的知识点补齐 node_terms 覆盖率（对话证据层）。

背景：D309 导出的 `knowledge.json.node_terms` 只有 96/123 个节点有术语，
剩下 27 个（概念图谱字面对不上任何概念的节点）只能靠节点名逐字命中，
用户换个说法就完全识别不到。本批只补术语/误解话术，不改概念映射表
（仍保持 27 个空映射），并钉住导出资产与云端分析口径一致。
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))

from content.concept_keywords import CONCEPT_KEYWORDS  # noqa: E402
from content.concept_node_map import NODE_CONCEPTS  # noqa: E402
from content.knowledge_graph import KNOWLEDGE_NODES  # noqa: E402
from services import analysis_service as aas  # noqa: E402

ROOT = BACKEND.parent
KNOWLEDGE_JSON = ROOT / "frontend" / "assets" / "offline" / "knowledge.json"


def test_all_nodes_have_terms_after_d313():
    data = json.loads(KNOWLEDGE_JSON.read_text(encoding="utf-8"))
    terms = data.get("node_terms")
    assert isinstance(terms, dict)
    ids = {n["id"] for n in KNOWLEDGE_NODES}
    assert ids <= set(terms)
    for nid in ids:
        row = terms[nid]
        assert isinstance(row, dict)
        ts = [str(t).strip() for t in row.get("terms", []) if str(t).strip()]
        assert ts, f"{nid} 仍缺 node_terms"
        assert all(len(t) >= 2 for t in ts), f"{nid} 有单字术语"
        assert len(ts) == len(set(ts)), f"{nid} 术语重复"
        mcs = row.get("misconceptions", [])
        assert isinstance(mcs, list)


def test_d313_added_27_entries_keep_empty_concept_map():
    # 本批只补术语，不改概念映射：空映射仍为 27 个
    empties = [nid for nid, hits in NODE_CONCEPTS.items() if not hits]
    assert len(empties) == 27
    added = [
        "kn_a00_basic", "kn_a00_agnostic", "kn_a04_logic_reflect", "kn_b01_theory",
        "kn_b02_smash", "kn_b03_enemy", "kn_b03_peasant", "kn_b04_cadre",
        "kn_b05_survey", "kn_b05_independent", "kn_c00_reality", "kn_c03_build",
        "kn_c04_factor", "kn_c04_agric", "kn_c04_balance", "kn_c05_method",
        "kn_a08_method", "kn_a08_dialectic", "kn_b06_onesided", "kn_b08_strategy",
        "kn_b08_masses", "kn_b09_peasant", "kn_b09_revolution", "kn_b10_method",
        "kn_c07_service", "kn_c07_politics", "kn_c07_popularize",
    ]
    assert len(added) == 27
    assert set(added) == set(empties)
    for nid in added:
        assert nid in CONCEPT_KEYWORDS
        assert CONCEPT_KEYWORDS[nid]["terms"]


def test_analysis_service_recognizes_d313_terms_and_misconceptions():
    aas._INDEX = None  # 清进程内缓存，确保读到更新后的 CONCEPT_KEYWORDS
    a = aas.analyze_message("我的理解是没有调查就没有发言权。")
    assert "kn_b05_survey" in [n["id"] for n in a["nodes"]]
    assert a["level"] == aas.LEVEL_RECOGNITION
    m = next(x for x in a["matches"] if x["node_id"] == "kn_b05_survey")
    assert m["direction"] == "positive"

    bad = aas.analyze_message("我认为文艺与政治无关。")
    assert bad["level"] == aas.LEVEL_MISCONCEPTION
    bm = next(x for x in bad["matches"] if x["node_id"] == "kn_c07_politics")
    assert bm["level"] == aas.LEVEL_MISCONCEPTION
    assert bm["direction"] == "negative"

    # 否定/纠错语境不算误解
    neg = aas.analyze_message("文艺不是与政治无关，而是从属于政治。")
    assert neg["level"] != aas.LEVEL_MISCONCEPTION
