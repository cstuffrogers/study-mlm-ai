"""概念图谱 API — spec 002 US2

- GET /api/concepts/graph      完整图谱
- GET /api/concepts/detail     单概念详情（邻居 + 原文出处）
- GET /api/concepts/search     概念名检索
- GET /api/concepts/path       两个概念之间的最短链路（每步带原文出处）
- GET /api/concepts/quiz       这个概念能练的题（概念 → 知识点 → 题）
"""
from __future__ import annotations

from fastapi import APIRouter, HTTPException
from sqlalchemy import select

from model.models_learning import QuizItem
from services import concept_graph_service, concept_quiz_service
from services.learning_db import session_scope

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


@router.get("/path")
async def path(from_name: str = "", to_name: str = "") -> dict:
    return concept_graph_service.path(from_name, to_name)


@router.get("/quiz")
async def quiz(name: str = "", limit: int = concept_quiz_service.MAX_ITEMS) -> dict:
    """「考这个概念」：概念 → 知识点 → 同一章的一小组题。

    没有知识点或没有可练的题时返回 `found=False`（界面据此不给按钮），
    绝不拿相邻概念的题凑数。
    """
    nodes = concept_quiz_service.nodes_for(name)
    items: list[dict] = []
    if nodes:
        ids = [n["id"] for n in nodes]
        async with session_scope() as s:
            res = await s.execute(select(QuizItem).where(QuizItem.node_id.in_(ids)))
            rows = list(res.scalars().all())
        items = [
            {
                "id": r.id,
                "node_id": r.node_id,
                "section_id": r.section_id,
                "source_chunk_id": r.source_chunk_id,
            }
            for r in rows
        ]
    return concept_quiz_service.quiz_for(name, items, limit)
