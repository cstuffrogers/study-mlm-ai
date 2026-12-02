"""D188：把历史上记在「别名节点」下的掌握度并到 canonical 节点（幂等）。

背景：《哥达纲领批判》同一部原文被两章用（`sec_A_05` / `sec_C_01`），两章各自建了
三个名称、定义、原文锚点完全相同的节点。D188 之后写库统一归一到 canonical，
但**已经学过的人**库里仍有两份记录、两份证据流。不迁移的话，用户在 C 线学过的分会
凭空消失，复习队列里也会凭空多出/少掉一条。

迁移规则：
1. 每个共享组挑 canonical（组内第一项，落在 A 线）；
2. 掌握度：canonical 记录为基座，别名记录按 `updated_at` 先后把 basis 覆盖上去，
   `review_count` 相加，`last/next_review_at` 取较晚者，score/level 重算；
3. 证据/学情信号：直接把 `node_id` 改成 canonical（`route_id` 一并归一），
   证据幂等键撞车说明是同一条，删掉多余那条；
4. 全程幂等：跑第二遍没有别名行，什么都不做。
"""
from __future__ import annotations

import logging
from datetime import datetime

from sqlalchemy import delete, select

from content.chapter_content import SHARED_NODE_GROUPS, node_route
from model.models_learning import EvidenceEvent, MasteryRecord, StruggleSignal
from services.learning_db import session_scope

logger = logging.getLogger(__name__)

_ALIASES: tuple[str, ...] = tuple(
    nid for group in SHARED_NODE_GROUPS for nid in group[1:]
)


def _newer(a: datetime | None, b: datetime | None) -> datetime | None:
    if a is None:
        return b
    if b is None:
        return a
    return a if a >= b else b


def _merge_basis(base: dict | None, patch: dict | None) -> dict:
    """后写者覆盖先写者：分项值逐键覆盖（与 upsert 的补丁语义一致）。"""
    out = dict(base or {})
    for k, v in (patch or {}).items():
        if v is not None:
            out[k] = v
    return out


async def _migrate_mastery() -> tuple[int, int]:
    """返回 (合并组数, 删除别名行数)"""
    merged = removed = 0
    from services import mastery_service as ms

    for group in SHARED_NODE_GROUPS:
        canon, aliases = group[0], group[1:]
        canon_nid, canon_route = canon, node_route(canon)
        async with session_scope() as s:
            res = await s.execute(select(MasteryRecord).where(
                MasteryRecord.node_id.in_(aliases)))
            alias_rows = list(res.scalars().all())
            if not alias_rows:
                continue
            # 别名行可能是多个用户留下的，必须按用户分开合并
            by_user: dict[str, list[MasteryRecord]] = {}
            for r in alias_rows:
                by_user.setdefault(r.user_id, []).append(r)

            for user_id, rows in by_user.items():
                cres = await s.execute(select(MasteryRecord).where(
                    MasteryRecord.user_id == user_id,
                    MasteryRecord.node_id == canon_nid,
                    MasteryRecord.route_id == canon_route))
                base = cres.scalars().first()

                rows.sort(key=lambda r: (r.updated_at or datetime.min))
                basis: dict = dict(base.basis or {}) if base else {}
                review_count = (base.review_count or 0) if base else 0
                last_at = base.last_reviewed_at if base else None
                next_at = base.next_review_at if base else None
                flags: dict = dict(base.source_flags or {}) if base else {}
                confidence = base.confidence if base else 0.0
                for r in rows:
                    basis = _merge_basis(basis, r.basis)
                    review_count += r.review_count or 0
                    last_at = _newer(last_at, r.last_reviewed_at)
                    next_at = _newer(next_at, r.next_review_at)
                    flags = {**flags, **(r.source_flags or {})}
                    if r.confidence is not None:
                        confidence = max(confidence or 0.0, r.confidence)

                score = ms.compute_score(basis)
                level = ms.level_from_score(score, basis)
                if base is None:
                    base = MasteryRecord(user_id=user_id, node_id=canon_nid,
                                         route_id=canon_route, basis={},
                                         source_flags={})
                    s.add(base)
                base.basis = basis
                base.source_flags = flags
                base.score = score
                base.level = level
                base.confidence = confidence
                base.review_count = review_count
                base.last_reviewed_at = last_at
                base.next_review_at = next_at
                base.updated_at = _newer(base.updated_at, rows[-1].updated_at)
                # 先 flush 再删别名行，避免同一事务里唯一索引瞬时冲突
                await s.flush()
                for r in rows:
                    await s.delete(r)
                merged += 1
                removed += len(rows)
    return merged, removed


async def _migrate_events(model) -> int:
    """把证据/学情信号挂到 canonical 节点下。

    这两张表没有「用户+节点+路线」唯一约束（证据的幂等键里已经烧进了节点 id，
    改 node_id 不会撞），所以可以一条 UPDATE 批量改。
    """
    from sqlalchemy import update

    changed = 0
    for group in SHARED_NODE_GROUPS:
        canon, aliases = group[0], group[1:]
        canon_nid, canon_route = canon, node_route(canon)
        cols = {"node_id": canon_nid}
        if hasattr(model, "route_id"):
            cols["route_id"] = canon_route
        async with session_scope() as s:
            res = await s.execute(update(model)
                                  .where(model.node_id.in_(aliases))
                                  .values(**cols))
            changed += res.rowcount or 0
    return changed


async def migrate_shared_nodes() -> dict:
    """入口：幂等。任何异常只记日志，绝不阻断启动。"""
    if not _ALIASES:
        return {"groups": 0, "mastery_rows": 0, "signals": 0}
    try:
        groups, removed = await _migrate_mastery()
        signals = await _migrate_events(StruggleSignal)
        events = await _migrate_events(EvidenceEvent)
    except Exception as e:  # 迁移失败不影响使用，只是老数据没并过来
        logger.warning("共享知识点迁移失败（不影响启动）: %s", e)
        return {"groups": 0, "mastery_rows": 0, "signals": 0, "error": str(e)}
    if groups or signals or events:
        logger.info("共享知识点迁移完成：合并 %s 组 / 删除别名掌握度 %s 行 / 信号 %s / 证据 %s",
                    groups, removed, signals, events)
    return {"groups": groups, "mastery_rows": removed,
            "signals": signals, "evidence": events}
