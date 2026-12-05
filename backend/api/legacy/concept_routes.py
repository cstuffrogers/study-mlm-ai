"""概念图谱 API — spec 002 US2

- GET /api/concepts/graph      完整图谱
- GET /api/concepts/detail     单概念详情（邻居 + 原文出处）
- GET /api/concepts/search     概念名检索
"""
from __future__ import annotations

from fastapi import APIRouter, HTTPException

from services import concept_graph_service

router = APIRouter()


@router.get("/graph")
async def graph() -> dict:
    return concept_graph_service.graph()


@router.get("/detail")
async def detail(name: str = "") -> dict:
    data = concept_graph_service.detail(name)
    if data is None:
        raise HTTPException(status_code=404, detail="未找到该概念")
    return data


@router.get("/search")
async def search(q: str = "") -> dict:
    return concept_graph_service.search(q)
