"""云端学习数据清理（D314）。

匿名身份没有账号密码，也没有服务端用户表；云端按 `user_id` 归属的学习记录散落在
学习闭环各表。用户要求「删除云端数据」时，只清理当前令牌对应的 `user_id`，
不触碰其他用户，也不触碰本机数据。
"""
from __future__ import annotations

from sqlalchemy import delete

from model import models_learning as ml
from services.learning_db import session_scope


# 所有带 user_id 的学习闭环表；新增表时记得补进来（测试会核对覆盖清单）。
USER_SCOPED_MODELS = (
    ml.QuizAttempt,
    ml.SectionTest,
    ml.DiagnosticTest,
    ml.MasteryRecord,
    ml.EvidenceEvent,
    ml.StruggleSignal,
    ml.ReviewLog,
    ml.LearningProfile,
    ml.LearningProgress,
    ml.Recommendation,
    ml.FeedbackReport,
    ml.UserBadge,
)


async def _exec(session, stmt):
    from services.evidence_service import _exec as exec_stmt

    return await exec_stmt(session, stmt)


async def purge_user_data(user_id: str) -> dict:
    """删除某个匿名身份在云端的全部学习记录，返回各表删除条数与总数。"""
    uid = (user_id or "").strip()
    if not uid:
        return {"ok": False, "total": 0, "deleted": {}}
    deleted: dict[str, int] = {}
    async with session_scope() as session:
        for model in USER_SCOPED_MODELS:
            result = await _exec(session, delete(model).where(model.user_id == uid))
            deleted[model.__tablename__] = int(result.rowcount or 0)
    total = sum(deleted.values())
    return {"ok": True, "total": total, "deleted": deleted}
