"""全文搜索 API — spec 002 US5

- GET /api/search/query?q=&work=&limit=&offset=
- GET /api/search/status
"""
from __future__ import annotations

from fastapi import APIRouter

from services import search_service

router = APIRouter()


@router.get("/")
async def query_root(q: str = "", work: str = "", limit: int = 50, offset: int = 0) -> dict:
    # 契约主路径是 `/api/search?q=`，兼容挂载下 `/api/search/` 也走这里
    return search_service.search(q, work=work, limit=limit, offset=offset)


@router.get("/query")
async def query(q: str = "", work: str = "", limit: int = 50, offset: int = 0) -> dict:
    return search_service.search(q, work=work, limit=limit, offset=offset)


@router.get("/status")
async def status() -> dict:
    return search_service.status()
