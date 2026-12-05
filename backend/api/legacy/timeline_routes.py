"""思想史时间线 API — spec 002 US4

- GET /api/timeline/works   年代带 + 全部著作年代 + 历史事件
- GET /api/timeline/events  历史事件单取
"""
from __future__ import annotations

from fastapi import APIRouter

from services import timeline_service

router = APIRouter()


@router.get("/works")
async def works() -> dict:
    return timeline_service.works_payload()


@router.get("/events")
async def events() -> dict:
    return timeline_service.events_payload()
