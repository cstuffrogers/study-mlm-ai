"""D188：《哥达纲领批判》三个知识点在 A/C 两章共用，掌握度只能算一份。

问题（D187 审计）：`sec_A_05` 与 `sec_C_01` 用的是同一部原著、同一段原文锚点，
两章各自建了三个名称/定义/锚点**完全相同**的节点（`kn_a05_*` / `kn_c01_*`）。
不处理的话：在 A 线学透「过渡时期」，切到 C 线同一条知识点还是 0 分；
徽章把它数成两个知识点；复习队列里也是两条互不相干的记录。
"""
import uuid

import pytest

from content.chapter_content import (
    SHARED_NODE_GROUPS, canonical_node_id, node_family, node_route,
    normalize_node_scope, nodes_for_section,
)
from services.learning_startup import ensure_learning_ready
from services import mastery_service as ms, review_service as rs, badge_service
from services.shared_node_migration import migrate_shared_nodes


def uid():
    return "t_" + uuid.uuid4().hex[:8]


# ---------------- 数据层：分组必须真的等价 ----------------

def test_three_groups_registered():
    assert len(SHARED_NODE_GROUPS) == 3
    assert all(len(g) == 2 for g in SHARED_NODE_GROUPS)


def test_grouped_nodes_really_share_name_definition_and_anchor():
    """分组的依据是「同一个知识点」：名称、定义、原文锚点必须逐字一样。

    这条断言是防退化的：以后谁把一边的定义改了，这里就会亮，提醒同步另一边，
    而不是让两章悄悄讲成两个知识点。
    """
    by_id = {}
    for group in SHARED_NODE_GROUPS:
        for nid in group:
            code = nid.split("_")[1]          # a05 / c01
            sec = "sec_" + code[0].upper() + "_" + code[1:]
            for node in nodes_for_section(sec):
                by_id[node["id"]] = node
    for group in SHARED_NODE_GROUPS:
        first = by_id[group[0]]
        for nid in group[1:]:
            other = by_id[nid]
            assert (other["name"], other["definition"], other["source_chunk_id"]) == (
                first["name"], first["definition"], first["source_chunk_id"])
            assert other["ability_dim"] == first["ability_dim"]


def test_groups_cross_routes_not_within_one_route():
    for group in SHARED_NODE_GROUPS:
        routes = {node_route(nid) for nid in group}
        assert len(routes) == len(group)


def test_normalize_maps_alias_to_canonical():
    for group in SHARED_NODE_GROUPS:
        canon = group[0]
        assert canonical_node_id(canon) == canon
        for alias in group[1:]:
            assert canonical_node_id(alias) == canon
            node, route = normalize_node_scope(alias, node_route(alias))
            assert node == canon
            assert route == node_route(canon)
        assert set(node_family(canon)) == set(group)
    # 非共享节点原样返回，绝不能被误归一
    assert normalize_node_scope("kn_a00_basic", "route_A") == ("kn_a00_basic", "route_A")
    assert canonical_node_id("kn_c02_xxx") == "kn_c02_xxx"


# ---------------- 写入：库里只留 canonical 一条 ----------------

@pytest.mark.asyncio
async def test_writing_alias_record_lands_on_canonical():
    await ensure_learning_ready()
    user = uid()
    # 从 C 线、用 C 线的节点 id 提交
    await ms.upsert_mastery(user, "kn_c01_transition", "route_C",
                            {"accuracy": 0.9}, source="quiz")
    m = await ms.get_mastery_map(user, "route_C")
    # C 线自己那一章查得到
    assert "kn_c01_transition" in m
    assert m["kn_c01_transition"]["score"] > 0.8
    # A 线同一知识点也查得到，而且是同一份分
    a = await ms.get_mastery_map(user, "route_A")
    assert a["kn_a05_transition"]["score"] == m["kn_c01_transition"]["score"]
    # 库里只有 canonical 一行
    from services.learning_db import session_scope
    from model.models_learning import MasteryRecord
    from sqlalchemy import select
    async with session_scope() as s:
        rows = (await s.execute(select(MasteryRecord).where(
            MasteryRecord.user_id == user))).scalars().all()
    assert [(r.node_id, r.route_id) for r in rows] == [("kn_a05_transition", "route_A")]


@pytest.mark.asyncio
async def test_mastery_map_hands_same_score_to_both_routes():
    await ensure_learning_ready()
    user = uid()
    await ms.upsert_mastery(user, "kn_a05_twostage", "route_A",
                            {"accuracy": 0.8, "difficulty": 0.8}, source="quiz")
    for alias in node_family("kn_a05_twostage"):
        for route in ("route_A", "route_C"):
            m = await ms.get_mastery_map(user, route)
            assert alias in m, (alias, route)
            assert m[alias]["score"] == m["kn_a05_twostage"]["score"]


# ---------------- 复习：两边都看得到 ----------------

@pytest.mark.asyncio
async def test_review_queue_reachable_from_the_other_route():
    await ensure_learning_ready()
    user = uid()
    await ms.upsert_mastery(user, "kn_c01_distribution", "route_C",
                            {"accuracy": 0.9, "stability": 0.3}, source="quiz",
                            schedule_review=True)
    # 把这条记录的时间拨到 30 天前，让它进入到期队列
    from services.learning_db import session_scope
    from model.models_learning import MasteryRecord
    from sqlalchemy import select
    from datetime import datetime, timedelta
    async with session_scope() as s:
        rec = (await s.execute(select(MasteryRecord).where(
            MasteryRecord.user_id == user))).scalars().first()
        rec.last_reviewed_at = datetime.utcnow() - timedelta(days=30)
        rec.next_review_at = datetime.utcnow() - timedelta(days=1)
        await s.flush()
    due_c = await rs.due_reviews(user, "route_C")
    due_a = await rs.due_reviews(user, "route_A")
    # 从 A 线进来也要看到这条（id 换成本路线的 kn_a05_*）
    assert any(d["node_id"] == "kn_a05_distribution" for d in due_a)
    # 从 C 线进来看到的是自己章节的 id
    assert any(d["node_id"] == "kn_c01_distribution" for d in due_c)


@pytest.mark.asyncio
async def test_apply_review_from_other_route_hits_the_same_record():
    await ensure_learning_ready()
    user = uid()
    await ms.upsert_mastery(user, "kn_a05_transition", "route_A",
                            {"accuracy": 0.9, "stability": 0.3}, source="quiz",
                            schedule_review=True)
    res = await rs.apply_review(user, "route_C", "kn_c01_transition", 1.0)
    assert res["applied"] is True
    assert res["node_id"] == "kn_c01_transition"  # 回给调用方的仍是它自己那一章的 id
    m = await ms.get_mastery_map(user, "route_A")
    assert m["kn_a05_transition"]["review_count"] == 1


# ---------------- 勋章：同一个知识点只能数一次 ----------------

@pytest.mark.asyncio
async def test_badge_metrics_count_shared_node_once():
    await ensure_learning_ready()
    user = uid()
    await ms.upsert_mastery(user, "kn_a05_transition", "route_A",
                            {"accuracy": 1.0, "difficulty": 1.0, "feynman": 0.9},
                            source="quiz")
    metrics = await badge_service.collect_metrics(user)
    assert metrics["mastered_count"] == 1
    assert metrics["journey_count"] == 1


# ---------------- 迁移：老数据要并过来 ----------------

@pytest.mark.asyncio
async def test_migration_merges_legacy_alias_rows():
    await ensure_learning_ready()
    user = uid()
    from services.learning_db import session_scope
    from model.models_learning import MasteryRecord
    from sqlalchemy import select

    # 模拟 D188 之前留下的两份记录
    async with session_scope() as s:
        s.add(MasteryRecord(user_id=user, node_id="kn_a05_twostage", route_id="route_A",
                            basis={"accuracy": 0.6}, source_flags={}, score=0.6,
                            level="familiar", review_count=1))
        s.add(MasteryRecord(user_id=user, node_id="kn_c01_twostage", route_id="route_C",
                            basis={"accuracy": 0.9}, source_flags={}, score=0.9,
                            level="familiar", review_count=2))
        await s.flush()

    out = await migrate_shared_nodes()
    assert out["groups"] >= 1

    async with session_scope() as s:
        rows = (await s.execute(select(MasteryRecord).where(
            MasteryRecord.user_id == user))).scalars().all()
    assert len(rows) == 1
    rec = rows[0]
    assert (rec.node_id, rec.route_id) == ("kn_a05_twostage", "route_A")
    assert rec.basis["accuracy"] == 0.9          # 后写者覆盖
    assert rec.review_count == 3                 # 次数相加
    assert rec.score > 0.8

    # 幂等：再跑一遍什么都不变
    again = await migrate_shared_nodes()
    assert again["mastery_rows"] == 0
    async with session_scope() as s:
        rows = (await s.execute(select(MasteryRecord).where(
            MasteryRecord.user_id == user))).scalars().all()
    assert len(rows) == 1


@pytest.mark.asyncio
async def test_migration_moves_evidence_and_signals():
    await ensure_learning_ready()
    user = uid()
    from services import evidence_service as es
    from services.learning_db import session_scope
    from model.models_learning import EvidenceEvent, StruggleSignal
    from sqlalchemy import select

    # 直接写一条挂在别名节点下的证据（模拟老数据）
    from model.models_learning import EvidenceEvent as EV
    from datetime import datetime
    async with session_scope() as s:
        s.add(EV(id="ev_" + uuid.uuid4().hex[:8], user_id=user, route_id="route_C",
                 node_id="kn_c01_transition", source="quiz", judgement="correct",
                 ref="legacy", confidence=1.0, strength=1.0, error_type="",
                 counts_toward_mastery=True, dedupe_key="legacy_" + user,
                 created_at=datetime.utcnow()))
        s.add(StruggleSignal(user_id=user, node_id="kn_c01_transition",
                             signal_type="confusion", intensity=0.3,
                             source="dialogue", created_at=datetime.utcnow()))
        await s.flush()

    await migrate_shared_nodes()

    async with session_scope() as s:
        evs = (await s.execute(select(EvidenceEvent).where(
            EvidenceEvent.user_id == user))).scalars().all()
        sigs = (await s.execute(select(StruggleSignal).where(
            StruggleSignal.user_id == user))).scalars().all()
    assert [e.node_id for e in evs] == ["kn_a05_transition"]
    assert [e.route_id for e in evs] == ["route_A"]
    assert [x.node_id for x in sigs] == ["kn_a05_transition"]
