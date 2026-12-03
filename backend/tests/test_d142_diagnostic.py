# -*- coding: utf-8 -*-
"""D142 门禁：摸底测（诊断测试）不能出「点进去答不了」的题，也不能静默不出题。

症状：单机版「重新摸底测」点进去是空的 —— `LocalRouter` 直接返回 `items: []`。
修的时候顺手在**两侧**发现两个真问题，本门禁锁住它们：

  1. 「每章取前 3 题」会把**应用题/主观题**一起抽中，它们 `options == []`
     （走三维 rubric 评分），摸底测里没有选项可点，用户只能卡死。
     → 摸底测只出选项 ≥2 的题。
  2. 判分口径：逐章正确率 ≥ 解锁阈值（UNLOCK_THRESHOLD）判「可跳过」，
     起点 = 第一张「未达标或有数据缺口」的章；**没作答数据的章不能算可跳过**。

D215 修：抽样原先「每章取前 3 题、累计截断到 12 题」= 12÷3 只有前 4 章进得了卷子，
后面 10 章一道题都没有 → 全答对时建议起点恒为第 5 章（与真实水平无关）。
现口径：**先给每章铺 1 道**，再按章序回填第 2、3 道，上限 max(12, 章节数)；
整条路线全达标时 `recommended_start` 回 None + `all_cleared: True`，不给假起点。

与单机版 `LocalQuiz.startDiagnostic / submitDiagnostic` 同口径（`frontend/test/d142_diagnostic_test.dart`）。
"""
from __future__ import annotations

import uuid

import pytest

from content.routes import sections_for_route
from core.config import UNLOCK_THRESHOLD
from services import quiz_service
from services.learning_startup import ensure_learning_ready

ROUTES = ("route_A", "route_B", "route_C")


def uid() -> str:
    return "dg_" + uuid.uuid4().hex[:8]


def _sec_ids(route_id: str) -> list[str]:
    return [s["id"] for s in sections_for_route(route_id)]


@pytest.mark.asyncio
@pytest.mark.parametrize("route_id", ROUTES)
async def test_diagnostic_has_answerable_items(route_id):
    await ensure_learning_ready()
    t = await quiz_service.start_diagnostic(uid(), route_id)
    items = t["items"]
    assert items, f"{route_id} 摸底测不该是空的"
    assert t["diag_id"], "有题就必须给 diag_id，否则提交无处落"
    # D215：题量上限 = max(12, 章节数) —— 要铺满整条路线就不能卡在 12 题
    assert len(items) <= max(12, len(_sec_ids(route_id)))
    for it in items:
        assert len(it.get("options") or []) > 1, f"{it['id']} 没有选项，摸底测里答不了"
        assert it.get("source_chunk_id"), f"{it['id']} 缺溯源锚点，等于放行未溯源题"
        assert it.get("stem", "").strip()
        assert "answer" not in it and "explanation" not in it, "下发题面不能带答案"


@pytest.mark.asyncio
@pytest.mark.parametrize("route_id", ROUTES)
async def test_diagnostic_sampling_is_ordered_and_capped_per_section(route_id):
    await ensure_learning_ready()
    t = await quiz_service.start_diagnostic(uid(), route_id)
    from model.models_learning import QuizItem
    from services.learning_db import session_scope
    from sqlalchemy import select

    ids = [it["id"] for it in t["items"]]
    async with session_scope() as s:
        rows = (await s.execute(select(QuizItem).where(QuizItem.id.in_(ids)))).scalars().all()
    sec_of = {r.id: r.section_id for r in rows}

    per_sec: dict[str, int] = {}
    for i in ids:
        per_sec[sec_of[i]] = per_sec.get(sec_of[i], 0) + 1
    assert all(v <= 3 for v in per_sec.values()), per_sec

    order = _sec_ids(route_id)
    seen = [sec_of[i] for i in ids]
    uniq: list[str] = []
    for s in seen:
        if not uniq or uniq[-1] != s:
            uniq.append(s)
    assert uniq == order[: len(uniq)], "抽取必须按章节顺序走，不能跳章乱序"
    assert len(uniq) == len(per_sec), "同一章只能出现一段连续区间"

    # D215：先铺满每一章 —— 否则「12 题 ÷ 每章 3 题」只覆盖前 4 章，
    # 后段章节在摸底里永远没有数据（全对也只能跳过前 4 章）。
    assert uniq == order, f"{route_id} 每章至少 1 题，实测只盖到 {uniq}"
    assert len(ids) <= max(12, len(order)), "题量不得超过 max(12, 章节数)"


@pytest.mark.asyncio
async def test_all_correct_clears_the_whole_route():
    """全答对：整条路线每章都有数据且都达标 → 全部可跳过，且不给假起点。"""
    await ensure_learning_ready()
    route_id = "route_A"
    t = await quiz_service.start_diagnostic(uid(), route_id)
    ids = [it["id"] for it in t["items"]]

    from model.models_learning import QuizItem
    from services.learning_db import session_scope
    from sqlalchemy import select

    async with session_scope() as s:
        rows = (await s.execute(select(QuizItem).where(QuizItem.id.in_(ids)))).scalars().all()
    by_id = {r.id: r for r in rows}
    answers = [{"item_id": i, "answer": by_id[i].answer} for i in ids]

    res = await quiz_service.submit_diagnostic(t["diag_id"], uid(), answers)
    order = _sec_ids(route_id)
    answered = {by_id[i].section_id for i in ids}
    assert answered == set(order), "摸底测必须铺满整条路线，否则全对也只跳得了前几章"
    assert set(res["skippable"]) == set(order), "全对就该全标可跳过"
    assert res["order"] == [], "全章达标 → 没有「要学」的章"
    assert res["recommended_start"] is None, "全章达标时不给假起点（旧版回落到第一章）"
    assert res["all_cleared"] is True
    assert res["to_reinforce"] == []


@pytest.mark.asyncio
async def test_partial_data_never_marks_unanswered_sections_skippable():
    """旧版留下的诊断记录只抽了前几章：没作答数据的章不得判可跳过。"""
    await ensure_learning_ready()
    route_id = "route_A"
    order = _sec_ids(route_id)
    t = await quiz_service.start_diagnostic(uid(), route_id)
    ids = [it["id"] for it in t["items"]]

    from model.models_learning import QuizItem
    from services.learning_db import session_scope
    from sqlalchemy import select

    async with session_scope() as s:
        rows = (await s.execute(select(QuizItem).where(QuizItem.id.in_(ids)))).scalars().all()
    by_id = {r.id: r for r in rows}
    # 只保留前 3 章抽到的题，模拟「旧口径只覆盖前几章」的诊断记录
    old_ids = [i for i in ids if by_id[i].section_id in set(order[:3])]
    answers = [{"item_id": i, "answer": by_id[i].answer} for i in old_ids]

    res = await quiz_service.submit_diagnostic(t["diag_id"], uid(), answers)
    assert set(res["skippable"]) == set(order[:3])
    assert res["recommended_start"] == order[3], "起点落在第一张没数据的章"
    assert res["order"] == order[3:], "没作答数据的章必须留在要学清单里"
    assert res["all_cleared"] is False


@pytest.mark.asyncio
async def test_all_wrong_starts_from_first_section():
    await ensure_learning_ready()
    route_id = "route_B"
    t = await quiz_service.start_diagnostic(uid(), route_id)
    answers = [{"item_id": it["id"], "answer": "Z"} for it in t["items"]]
    res = await quiz_service.submit_diagnostic(t["diag_id"], uid(), answers)
    order = _sec_ids(route_id)
    assert res["recommended_start"] == order[0]
    assert res["skippable"] == []
    assert res["all_cleared"] is False
    assert res["order"] == order, "全错 = 每章都要学，顺序即路线顺序"
    assert res["to_reinforce"], "全错必须给出要补强的知识点"
    for r in res["to_reinforce"]:
        assert r["node_id"].startswith("kn_")
        assert r["name"] != r["node_id"], "要显示知识点名字，不能直接甩 id"
        assert r["reason"]


@pytest.mark.asyncio
async def test_unknown_diag_id_raises():
    await ensure_learning_ready()
    with pytest.raises(ValueError):
        await quiz_service.submit_diagnostic("local_diag_bogus", uid(), [])


@pytest.mark.asyncio
async def test_unlock_threshold_is_the_cut_line():
    """阈值口径必须单一来源：单机版硬编码 0.8 会与后端漂移。"""
    assert UNLOCK_THRESHOLD == pytest.approx(0.8)
