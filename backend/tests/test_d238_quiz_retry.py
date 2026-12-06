"""D238 门禁：错题重练（后端侧口径）。

单机版 `frontend/lib/offline/local_quiz.dart: startRetry()` 与本端点同一套语义，
前端门禁见 `frontend/test/d238_quiz_retry_test.dart`。这里锁三条：

1. `POST /api/quiz/retry/start` 只出**调用方指定**的题 —— 不重新抽题。
   否则「重练这一道」实际是「换一卷」，错题本的重练按钮就失去意义；
2. 不在本章的题号直接跳过，一个都不剩才 409 —— 不许开出一张空卷；
3. 重练卷走的是 `submit_test()` 同一条流水：解答完照常写作答流水与掌握度。
"""
from __future__ import annotations

import asyncio
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from fastapi.testclient import TestClient  # noqa: E402

from app import app  # noqa: E402

client = TestClient(app, raise_server_exceptions=False)

USER = {"user_id": "demo_user", "route_id": "route_A"}


def _start_section(section: str = "sec_A_00") -> dict:
    r = client.post(f"/api/quiz/section/{section}/start", json=USER)
    assert r.status_code == 200, r.text
    return r.json()


def test_retry_only_serves_requested_items() -> None:
    started = _start_section()
    pick = started["items"][-1]["id"]

    r = client.post("/api/quiz/retry/start",
                    json={**USER, "section_id": "sec_A_00", "item_ids": [pick]})
    assert r.status_code == 200, r.text
    body = r.json()
    assert [it["id"] for it in body["items"]] == [pick]
    assert body["section_id"] == "sec_A_00"
    # 与正常开卷同形状：界面不需要两套解析
    assert set(body["items"][0]) >= {"id", "stem", "options", "source_chunk_id"}


def test_retry_skips_unknown_ids_and_dedupes() -> None:
    started = _start_section()
    pick = started["items"][0]["id"]

    r = client.post("/api/quiz/retry/start",
                    json={**USER, "section_id": "sec_A_00",
                          "item_ids": [pick, pick, "zz_not_a_real_item"]})
    assert r.status_code == 200, r.text
    assert [it["id"] for it in r.json()["items"]] == [pick]


def test_retry_with_no_valid_item_is_409() -> None:
    r = client.post("/api/quiz/retry/start",
                    json={**USER, "section_id": "sec_A_00",
                          "item_ids": ["zz_not_a_real_item"]})
    assert r.status_code == 409, r.text


def test_retry_submits_like_a_normal_test() -> None:
    started = _start_section()
    item = started["items"][0]
    retry = client.post(
        "/api/quiz/retry/start",
        json={**USER, "section_id": "sec_A_00", "item_ids": [item["id"]]},
    ).json()
    before = client.get("/api/quiz/history?limit=500").json()["total"]

    sub = client.post(f"/api/quiz/{retry['test_id']}/submit",
                      json={"user_id": "demo_user",
                            "answers": [{"item_id": item["id"],
                                         "answer": item.get("answer") or "A",
                                         "confidence": "high"}]})
    assert sub.status_code == 200, sub.text
    after = client.get("/api/quiz/history?limit=500").json()
    assert after["total"] > before, "重练必须留下作答流水（否则错题本看不到进步）"


def test_retry_rejects_items_without_provenance() -> None:
    """无溯源题不许出（与 start_section_test 同红线）。"""
    from services import quiz_service

    class _Item:
        id = "zz_no_src"
        section_id = "sec_A_00"
        source_chunk_id = ""

    items = quiz_service._items_for_section

    async def fake_items(_sid):
        return [_Item()]

    quiz_service._items_for_section = fake_items
    try:
        with pytest.raises(quiz_service.OrthodoxyViolation):
            asyncio.run(quiz_service.start_retry_test(
                "demo_user", "sec_A_00", ["zz_no_src"], "route_A"))
    finally:
        quiz_service._items_for_section = items
