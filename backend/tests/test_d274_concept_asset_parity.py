"""D274 门禁：`concepts.json` 必须与 `content/concept_graph.py` 逐条一致。

D273 修了 4 条方向写反的边、换了 2 条出处、改了 1 条「常见误解」引文，全部只改了
Python 数据。`test_d114_offline_assets_fresh.py` 只校验资产**结构**和「著作集合 +
分片总数」的指纹 —— 概念图谱里改一条边的 note、翻一个方向、加一条边，它都不会报错，
于是 App 可能带上一份旧的图谱发版（D264 那次就是因为改了误解引文才被顺带抓到）。

所以这里把「资产 = 后端数据」钉死：概念、关系、别名、误解四张表逐项比对。
改了 `concept_graph.py` 就必须重跑 `scripts/export_offline_assets.py`。
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / "backend") not in sys.path:
    sys.path.insert(0, str(ROOT / "backend"))

from content import concept_graph as cg  # noqa: E402

ASSETS = ROOT / "frontend" / "assets" / "offline" / "concepts.json"
FIX_HINT = "改了 backend/content/concept_graph.py → 请重跑 scripts/export_offline_assets.py"


def _asset() -> dict:
    return json.loads(ASSETS.read_text(encoding="utf-8"))


def test_concept_list_matches() -> None:
    data = _asset()
    got = {
        (c["id"], c["name"], c["category"], c["camp"], c["definition"], c["source_chunk_id"])
        for c in data["concepts"]
    }
    want = {
        (
            c["id"],
            c["name"],
            c["category"],
            c["camp"],
            c["definition"],
            c["source_chunk_id"],
        )
        for c in cg.CONCEPTS
    }
    assert got == want, f"{FIX_HINT}（概念表不一致：差 {len(want ^ got)} 项）"


def test_relation_table_matches_verbatim() -> None:
    """边的 5 个字段全比：改类型、改方向、改说明、换出处都必须重新导出。"""
    data = _asset()
    got = {(r["from"], r["to"], r["type"], r["note"], r["source"]) for r in data["relations"]}
    want = {(r["from"], r["to"], r["type"], r["note"], r["source"]) for r in cg.RELATIONS}
    assert len(got) == len(data["relations"]), "导出资产里出现重复边"
    assert got == want, (
        f"{FIX_HINT}\n"
        f"  资产多：{sorted(got - want)[:5]}\n"
        f"  资产少：{sorted(want - got)[:5]}"
    )
    assert len(data["relations"]) == len(cg.RELATIONS)


def test_aliases_match() -> None:
    data = _asset()
    got = {k: tuple(v) for k, v in (data.get("aliases") or {}).items()}
    want = {k: tuple(v) for k, v in cg.ALIASES.items()}
    assert got == want, f"{FIX_HINT}（别名表不一致，差 {len(set(got) ^ set(want))} 组键）"


def test_misconception_blocks_match() -> None:
    data = _asset()
    got = {c["name"]: c.get("misconceptions") for c in data["concepts"] if c.get("misconceptions")}
    want = cg.MISCONCEPTIONS
    assert set(got) == set(want), f"{FIX_HINT}（带误解数据的概念不一致）"
    for name, m in want.items():
        assert got[name] == m, f"{FIX_HINT}（{name} 的三层误解内容与后端不一致）"


def test_asset_categories_and_types_match() -> None:
    data = _asset()
    cats = [c["label"] if isinstance(c, dict) else c for c in data["categories"]]
    assert tuple(cats) == cg.CATEGORIES
    types = [t["type"] if isinstance(t, dict) else t for t in data["relation_types"]]
    assert tuple(types) == tuple(t["type"] for t in cg.RELATION_TYPES)
