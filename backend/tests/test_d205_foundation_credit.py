"""D205 门禁：公共地基卡「学完一次，三条路线都算数」要对《提纲》也成立

背景（这次要钉住的问题）：
  地基卡上写着「《大众哲学》两章 + 《关于费尔巴哈的提纲》一章，只在『纯理论研究』
  路线里上课；学完一次，三条路线都算数」。但三条路线的记录是分开记的：
    · 《大众哲学》两章只排在 route_A → 地基卡锚 route_A，跨路线看得到（D152 已覆盖）；
    · 《提纲》在 B/C 有占位章（sec_B_00 / sec_C_00），D152 让占位章读**当前路线**的
      记录 → 在 A 学完 sec_A_02，切到 B 仍然显示「待补 / 0.00」，页头还是「已读 2/3」。
      UI 的承诺与行为相反。

钉住四件事：
  ① 在 route_A 学完 sec_A_02 → B/C 的地基行也是 completed、分数一致；
  ② 反向不串味：只在 B 学完占位章，A 的 sec_A_02 仍是未开始（占位章是本路线的事）；
  ③ 占位章与本体章都学过时取优（合并，不是覆盖）；
  ④ 《大众哲学》两章（B/C 完全没有）保持 D152 的锚 route_A 口径。
"""
import uuid

import pytest

from content.knowledge_graph import nodes_by_section
from services import mastery_service as ms, route_service
from services.learning_startup import ensure_learning_ready

FULL = {"accuracy": 1.0, "difficulty": 1.0, "stability": 1.0,
        "dialogue": 1.0, "feynman": 1.0}
HALF = {"accuracy": 0.5, "difficulty": 0.5}


def uid() -> str:
    return "t_" + uuid.uuid4().hex[:8]


async def _learn(user_id: str, section_id: str, route_id: str, basis: dict) -> None:
    for n in nodes_by_section(section_id):
        await ms.upsert_mastery(user_id, n["id"], route_id, dict(basis), source="quiz")


async def _row(user_id: str, route_id: str, section_id: str) -> dict:
    rows = (await route_service.get_routes_sections(user_id, route_id))["foundation"]
    return next(r for r in rows if r["id"] == section_id)


@pytest.mark.asyncio
async def test_tijiang_learned_in_a_counts_in_b_and_c():
    """在 A 学完《提纲》→ B/C 的地基行必须认账（否则「学完一次」是空话）。"""
    await ensure_learning_ready()
    u = uid()
    await _learn(u, "sec_A_02", "route_A", FULL)

    a_row = await _row(u, "route_A", "sec_A_02")
    assert a_row["status"] == "completed"
    for rid in ("route_B", "route_C"):
        row = await _row(u, rid, "sec_A_02")
        assert row["covered_by"] in ("sec_B_00", "sec_C_00")
        assert row["status"] == "completed", (
            f"{rid} 把已经学完的地基又算成没学 —— 地基卡会显示「待补」，"
            "页头「已读 x/3」也少算一章"
        )
        assert row["mastery_score"] == a_row["mastery_score"]


@pytest.mark.asyncio
async def test_placeholder_learning_does_not_leak_back_to_a():
    """只在 B 学完占位章 → A 的 sec_A_02 仍是未开始（占位章是本路线的章节）。"""
    await ensure_learning_ready()
    u = uid()
    await _learn(u, "sec_B_00", "route_B", FULL)

    b_row = await _row(u, "route_B", "sec_A_02")
    assert b_row["status"] == "completed"
    a_row = await _row(u, "route_A", "sec_A_02")
    assert a_row["status"] == "unlocked", "占位章的知识点不该给 A 线本体章发学分"
    assert a_row["mastery_score"] == 0.0


@pytest.mark.asyncio
async def test_credit_is_merged_not_overwritten():
    """两边都学过：取较高的一边，不因为占位章分数低就把已学完的地基降回去。"""
    await ensure_learning_ready()
    u = uid()
    await _learn(u, "sec_A_02", "route_A", FULL)
    await _learn(u, "sec_C_00", "route_C", HALF)

    row = await _row(u, "route_C", "sec_A_02")
    assert row["status"] == "completed"
    assert row["mastery_score"] == 1.0


@pytest.mark.asyncio
async def test_dazhongzheyi_still_anchors_route_a():
    """《大众哲学》两章 B/C 完全没有 → 仍锚 route_A（D152 口径不许回退）。"""
    await ensure_learning_ready()
    u = uid()
    await _learn(u, "sec_A_01", "route_A", FULL)

    for rid in ("route_B", "route_C"):
        row = await _row(u, rid, "sec_A_01")
        assert row["in_route"] is False and row["covered_by"] is None
        assert row["status"] == "completed"
        assert row["mastery_score"] == 1.0


@pytest.mark.asyncio
async def test_foundation_done_count_matches_card_copy():
    """页头「已读 x/3」：三章都在 A 学完时，B 的计数必须是 3（不是 2）。"""
    await ensure_learning_ready()
    u = uid()
    for sid in ("sec_A_00", "sec_A_01", "sec_A_02"):
        await _learn(u, sid, "route_A", FULL)

    for rid in ("route_B", "route_C"):
        rows = (await route_service.get_routes_sections(u, rid))["foundation"]
        done = sum(1 for r in rows if r["status"] == "completed")
        assert (done, len(rows)) == (3, 3), (
            f"{rid} 地基卡写「已读 {done}/{len(rows)}」，但卡片上写着「学完一次三条路线都算数」"
        )
