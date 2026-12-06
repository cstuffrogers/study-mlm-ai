"""学习计划 API — spec 002 US3

- GET  /api/plans/templates     模板列表
- POST /api/plans/create        创建（已有 active 且未确认时 409）
- GET  /api/plans/current       当前计划 + 进度 + 本周章节
- POST /api/plans/checkin       打卡（同日幂等）
- POST /api/plans/section-done  章节完成（幂等，由测验通过驱动）
- POST /api/plans/status        状态流转（暂停/恢复/放弃）
"""
from __future__ import annotations

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

from services import learning_plan_service as svc

router = APIRouter()


class CreateIn(BaseModel):
    user_id: str = "demo_user"
    template_id: str
    start_date: str = ""
    replace_active: bool = False
    # 有考试日期就按它反推每周任务（P3-12）；空串=按模板节奏
    exam_date: str = ""


class CheckInIn(BaseModel):
    user_id: str = "demo_user"
    plan_id: str
    date: str = ""


class SectionDoneIn(BaseModel):
    user_id: str = "demo_user"
    plan_id: str
    section_id: str


class StatusIn(BaseModel):
    user_id: str = "demo_user"
    plan_id: str
    status: str


def _raise(res: dict) -> dict:
    err = res.get("error")
    if not err:
        return res
    code = 409 if err == "active_exists" else 404 if "not_found" in err else 400
    raise HTTPException(status_code=code,
                        detail=res.get("detail") or "操作未完成")


@router.get("/templates")
async def templates() -> dict:
    return svc.templates()


@router.post("/create")
async def create(body: CreateIn) -> dict:
    return _raise(svc.create(body.user_id, body.template_id,
                             body.start_date, body.replace_active,
                             body.exam_date))


@router.get("/current")
async def current(user_id: str = "demo_user") -> dict:
    return await svc.current_with_progress(user_id)


@router.post("/checkin")
async def checkin(body: CheckInIn) -> dict:
    return _raise(await svc.check_in(body.user_id, body.plan_id, body.date or None))


@router.post("/section-done")
async def section_done(body: SectionDoneIn) -> dict:
    return _raise(svc.section_done(body.user_id, body.plan_id, body.section_id))


@router.post("/status")
async def status(body: StatusIn) -> dict:
    return _raise(svc.set_status(body.user_id, body.plan_id, body.status))
