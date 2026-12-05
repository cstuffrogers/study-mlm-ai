"""写作训练 API — spec 002 US6

- GET  /api/writing/prompts      题库（含维度权重与标签）
- POST /api/writing/submit       提交批改
- GET  /api/writing/draft        取草稿
- POST /api/writing/draft        存草稿
- GET  /api/writing/history      某题历史提交
- GET  /api/writing/rubric       该题参考术语与常见误用
- GET  /api/writing/stats        汇总
"""
from __future__ import annotations

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

from services import writing_service as svc

router = APIRouter()


class SubmitIn(BaseModel):
    user_id: str = "demo_user"
    prompt_id: str
    text: str


class DraftIn(BaseModel):
    user_id: str = "demo_user"
    prompt_id: str
    text: str = ""


def _raise(res: dict) -> dict:
    err = res.get("error")
    if not err:
        return res
    code = 404 if "not_found" in err else 400
    raise HTTPException(status_code=code, detail=res.get("detail") or "操作未完成")


@router.get("/prompts")
async def prompts() -> dict:
    return svc.prompts()


@router.post("/submit")
async def submit(body: SubmitIn) -> dict:
    return _raise(svc.submit(body.user_id, body.prompt_id, body.text))


@router.get("/draft")
async def get_draft(prompt_id: str, user_id: str = "demo_user") -> dict:
    return svc.draft(user_id, prompt_id)


@router.post("/draft")
async def save_draft(body: DraftIn) -> dict:
    return _raise(svc.save_draft(body.user_id, body.prompt_id, body.text))


@router.get("/history")
async def history(prompt_id: str, user_id: str = "demo_user") -> dict:
    return svc.history(user_id, prompt_id)


@router.get("/rubric")
async def rubric(prompt_id: str) -> dict:
    return _raise(svc.rubric_for(prompt_id))


@router.get("/stats")
async def stats(user_id: str = "demo_user") -> dict:
    return svc.stats(user_id)
