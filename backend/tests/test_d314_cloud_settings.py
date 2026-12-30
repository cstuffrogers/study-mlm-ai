"""D314 云端配置区：匿名身份删除云端数据接口 + 数据清理服务。"""
from __future__ import annotations

import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select

from app import app
from core.db import LearningBase
from model.models_learning import (
    EvidenceEvent,
    LearningProfile,
    LearningProgress,
    MasteryRecord,
    Recommendation,
    UserBadge,
)
from services import cloud_data
from services.learning_db import session_scope
from services.learning_startup import ensure_learning_ready

client = TestClient(app)
DEV = "423e4567-e89b-42d3-a456-426614174003"


def test_user_scoped_model_list_covers_all_learning_tables_with_user_id():
    actual = {
        table.name
        for table in LearningBase.metadata.tables.values()
        if "user_id" in table.columns
    }
    expected = {m.__tablename__ for m in cloud_data.USER_SCOPED_MODELS}
    assert expected == actual, (
        "学习闭环新增了带 user_id 的表，必须补进 cloud_data.USER_SCOPED_MODELS，"
        f"否则删除云端数据会漏表：{sorted(actual - expected)}"
    )


def test_delete_data_requires_identity_and_purges_token_user(monkeypatch):
    calls: list[str] = []

    async def fake_purge(user_id: str) -> dict:
        calls.append(user_id)
        return {"ok": True, "total": 2, "deleted": {"lr_mastery_records": 2}}

    monkeypatch.setattr(cloud_data, "purge_user_data", fake_purge)

    r0 = client.delete("/api/device/data")
    assert r0.status_code == 401
    assert r0.headers.get("www-authenticate") == "Bearer"

    reg = client.post("/api/device/register", json={"device_id": DEV})
    assert reg.status_code == 200
    body = reg.json()
    r = client.delete(
        "/api/device/data", headers={"Authorization": f"Bearer {body['token']}"}
    )
    assert r.status_code == 200, r.text
    assert r.json()["ok"] is True
    assert r.json()["total"] == 2
    assert calls == [body["user_id"]]


@pytest.mark.asyncio
async def test_purge_deletes_only_target_user_rows():
    await ensure_learning_ready()
    u1 = "a" + uuid.uuid4().hex[:31]
    u2 = "b" + uuid.uuid4().hex[:31]

    async with session_scope() as s:
        s.add_all([
            MasteryRecord(
                user_id=u1, node_id="kn_practice", route_id="route_A",
                level="proficient", score=0.8, basis={}, source_flags={},
            ),
            MasteryRecord(
                user_id=u2, node_id="kn_practice", route_id="route_A",
                level="proficient", score=0.8, basis={}, source_flags={},
            ),
            EvidenceEvent(
                user_id=u1, route_id="route_A", node_id="kn_practice",
                source="quiz", judgement="correct", dedupe_key=uuid.uuid4().hex,
            ),
            LearningProfile(user_id=u1, route_id="route_A"),
            Recommendation(user_id=u1, route_id="route_A", rec_type="start"),
            LearningProgress(user_id=u1, route_id="route_A", section_id="sec_A_01"),
            UserBadge(user_id=u1, badge_id="badge_1"),
        ])

    out = await cloud_data.purge_user_data(u1)
    assert out["ok"] is True
    assert out["total"] == 6
    assert out["deleted"]["lr_mastery_records"] == 1
    assert out["deleted"]["lr_evidence_events"] == 1
    assert out["deleted"]["lr_learning_profiles"] == 1
    assert out["deleted"]["lr_recommendations"] == 1
    assert out["deleted"]["lr_learning_progress"] == 1
    assert out["deleted"]["lr_user_badges"] == 1

    async with session_scope() as s:
        m1 = (await s.execute(
            select(MasteryRecord).where(MasteryRecord.user_id == u1)
        )).scalars().all()
        m2 = (await s.execute(
            select(MasteryRecord).where(MasteryRecord.user_id == u2)
        )).scalars().all()
        e1 = (await s.execute(
            select(EvidenceEvent).where(EvidenceEvent.user_id == u1)
        )).scalars().all()
    assert m1 == []
    assert e1 == []
    assert len(m2) == 1 and m2[0].score == 0.8


@pytest.mark.asyncio
async def test_purge_empty_user_is_noop():
    out = await cloud_data.purge_user_data("   ")
    assert out == {"ok": False, "total": 0, "deleted": {}}
