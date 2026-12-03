# -*- coding: utf-8 -*-
"""D215 门禁：摸底测必须摸到整条路线，答满分不能只跳前 4 章。

实跑症状（D215 巡检 D）：三条路线全答对，建议起点一律「第 5 章」。
根因是抽样口径「每章取前 3 题、累计截断到 12 题」= 12 ÷ 3 只覆盖前 4 章，
后面章节从未进卷 → 在判分侧表现为「没有作答数据 → 要从该章开始」。

本门禁锁四件事（后端 `quiz_service` 与单机版 `LocalQuiz` 同口径）：
  1. 三条路线每一章都至少抽到 1 道题，题量 ≤ max(12, 章节数)；
  2. 一章最多 3 题，且同一章只出现在一段连续区间（卷面按章序走，不跳章乱序）；
  3. 全答对 → 全线可跳过、`order` 空、`recommended_start` 为 None、`all_cleared` True
     （不给假起点：不能一边说「全都可以跳过」一边让你从第 1 章开始）；
  4. 只有前几章有作答数据时，没数据的章不得判可跳过（旧诊断记录不能误判）。
"""
from __future__ import annotations

import uuid

import pytest
from sqlalchemy import select

from content.routes import sections_for_route
from model.models_learning import QuizItem
from services import quiz_service
from services.learning_db import session_scope
from services.learning_startup import ensure_learning_ready

ROUTES = ("route_A", "route_B", "route_C")


def uid() -> str:
    return "d215_" + uuid.uuid4().hex[:8]


def _sec_ids(route_id: str) -> list[str]:
    return [s["id"] for s in sections_for_route(route_id)]


async def _start(route_id: str) -> tuple[dict, dict[str, QuizItem]]:
    """出一次摸底卷，并取回题号的真实记录（答案/所属章在判分侧要用）。"""
    t = await quiz_service.start_diagnostic(uid(), route_id)
    ids = [it["id"] for it in t["items"]]
    async with session_scope() as s:
        rows = (await s.execute(select(QuizItem).where(QuizItem.id.in_(ids)))).scalars().all()
    return t, {r.id: r for r in rows}


@pytest.mark.asyncio
@pytest.mark.parametrize("route_id", ROUTES)
async def test_diagnostic_touches_every_section(route_id):
    """每章至少 1 题 —— 这是「摸到整条路线」的硬条件。"""
    await ensure_learning_ready()
    t, by_id = await _start(route_id)
    order = _sec_ids(route_id)
    seq = [by_id[it["id"]].section_id for it in t["items"]]

    per_sec: dict[str, int] = {}
    uniq: list[str] = []
    for sid in seq:
        per_sec[sid] = per_sec.get(sid, 0) + 1
        if not uniq or uniq[-1] != sid:
            uniq.append(sid)

    assert uniq == order, f"{route_id} 卷面必须按章序走且章章有着落，实测 {uniq}"
    assert len(per_sec) == len(uniq), "同一章只能出现一段连续区间（不能回去补同章）"
    assert all(v <= 3 for v in per_sec.values()), per_sec
    assert len(seq) <= max(12, len(order)), "题量上限 = max(12, 章节数)"
    assert len(seq) >= len(order), "每章至少 1 题，题量不该少于章数"


@pytest.mark.asyncio
@pytest.mark.parametrize("route_id", ("route_A", "route_C"))
async def test_all_correct_clears_whole_route_without_fake_start(route_id):
    """全答对 = 整条路线都达标：没有「建议起点」这种假结论。"""
    await ensure_learning_ready()
    t, by_id = await _start(route_id)
    answers = [{"item_id": it["id"], "answer": by_id[it["id"]].answer} for it in t["items"]]
    res = await quiz_service.submit_diagnostic(t["diag_id"], uid(), answers)

    order = _sec_ids(route_id)
    assert set(res["skippable"]) == set(order)
    assert res["order"] == []
    assert res["recommended_start"] is None
    assert res["all_cleared"] is True
    assert res["to_reinforce"] == []


@pytest.mark.asyncio
async def test_old_diagnostic_with_partial_answers_is_not_misjudged():
    """旧版诊断记录只盖前几章：没作答数据的章不得判可跳过，起点落在第一张没数据的章。"""
    await ensure_learning_ready()
    route_id = "route_A"
    order = _sec_ids(route_id)
    t, by_id = await _start(route_id)
    head = set(order[:3])
    answers = [
        {"item_id": it["id"], "answer": by_id[it["id"]].answer}
        for it in t["items"]
        if by_id[it["id"]].section_id in head
    ]
    res = await quiz_service.submit_diagnostic(t["diag_id"], uid(), answers)

    assert set(res["skippable"]) == head
    assert res["recommended_start"] == order[3]
    assert res["order"] == order[3:]
    assert res["all_cleared"] is False
