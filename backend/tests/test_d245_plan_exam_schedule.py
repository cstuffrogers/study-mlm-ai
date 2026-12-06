"""P3-12：按考试日期自动排程的门禁（后端与服务层同口径）。"""
from __future__ import annotations

from datetime import date

from services.learning_plan_service import create, squeeze_weeks

WEEKS4 = [["a", "b"], ["c", "d"], ["e", "f"], ["g", "h"]]


def test_squeeze_keeps_order_and_fills_weeks() -> None:
    out = squeeze_weeks(WEEKS4, date(2026, 3, 1), date(2026, 3, 11))
    assert out == [["a", "b", "c", "d"], ["e", "f", "g", "h"]]


def test_squeeze_puts_remainder_first() -> None:
    out = squeeze_weeks(WEEKS4, date(2026, 3, 1), date(2026, 3, 16))
    assert [len(w) for w in out] == [3, 3, 2]


def test_squeeze_single_week_when_exam_is_tomorrow() -> None:
    out = squeeze_weeks(WEEKS4, date(2026, 3, 1), date(2026, 3, 2))
    assert len(out) == 1
    assert out[0] == ["a", "b", "c", "d", "e", "f", "g", "h"]


def test_squeeze_never_duplicates() -> None:
    out = squeeze_weeks([["a"]], date(2026, 3, 1), date(2026, 6, 1))
    assert out == [["a"]]


def test_create_with_exam_date_shortens_plan() -> None:
    res = create("u_exam", "tpl_starter_4w", "2026-03-01", False, "2026-03-11")
    plan = res["plan"]
    assert plan["exam_date"] == "2026-03-11"
    assert len(plan["weeks"]) < 4
    assert [sid for wk in plan["weeks"] for sid in wk]


def test_create_rejects_exam_before_start() -> None:
    res = create("u_exam2", "tpl_starter_4w", "2026-03-05", False, "2026-03-01")
    assert res["error"] == "bad_exam_date"


def test_create_rejects_bad_exam_date() -> None:
    res = create("u_exam3", "tpl_starter_4w", "2026-03-01", False, "2026-02-30")
    assert res["error"] == "bad_date"


def test_create_without_exam_date_keeps_template_weeks() -> None:
    res = create("u_exam4", "tpl_starter_4w", "2026-03-01")
    plan = res["plan"]
    assert plan["exam_date"] == ""
    assert len(plan["weeks"]) == 4
