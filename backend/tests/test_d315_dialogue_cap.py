"""D315：后端证据重放里的对话分量也必须封顶 0.5。

背景：单机 D309 与云端分析都把「只靠对话」的限制定为上限 0.5（familiar）。
旧 evidence_service 虽然把 dialogue-only 的 level 压到 familiar，但 basis.dialogue
与 score 仍可到 1.0，可能绕过按 score 判定的门控。这里钉住两侧同口径。
"""
from __future__ import annotations

import uuid

import pytest
from sqlalchemy import select

from model.models_learning import MasteryRecord
from services import evidence_service as es
from services import mastery_service as ms
from services.learning_db import session_scope
from services.learning_startup import ensure_learning_ready


def test_dialogue_basis_capped_at_half_even_if_all_correct():
    events = [
        {
            "source": "dialogue",
            "judgement": "correct",
            "confidence": 1.0,
            "counts_toward_mastery": True,
        }
        for _ in range(8)
    ]
    basis = es._evidence_to_basis(events)
    assert basis["dialogue"] == 0.5
    score = ms.compute_score(basis)
    # stability 来自证据条数，允许叠加；但仅对话证据时总分不应超过 0.75
    assert score <= 0.75
    # recompute() 还会把纯对话 level 压回 familiar；这里先钉住分数上限。
    assert score <= 0.75


@pytest.mark.asyncio
async def test_recompute_writes_capped_dialogue_basis_and_score():
    await ensure_learning_ready()
    user = "u_d315_" + uuid.uuid4().hex[:12]
    for i in range(4):
        r = await es.add_evidence(
            user,
            "route_A",
            "kn_practice",
            "dialogue",
            "correct",
            ref=f"dialogue-{i}",
            confidence=1.0,
        )
        assert r["written"] is True
    async with session_scope() as s:
        res = await s.execute(
            select(MasteryRecord).where(
                MasteryRecord.user_id == user,
                MasteryRecord.node_id == "kn_practice",
                MasteryRecord.route_id == "route_A",
            )
        )
        rec = res.scalars().first()
    assert rec is not None
    assert rec.basis["dialogue"] == 0.5
    assert rec.score <= 0.75
    assert rec.level == "familiar"
