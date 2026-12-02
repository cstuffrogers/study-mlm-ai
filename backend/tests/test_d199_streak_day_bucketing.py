"""D199 门禁：连续学习天数按「学习日」分桶（UTC + 东八区），不按 UTC 日历日。

回归点（真实发生过的）：`_estimate_streak()` 以前用 `created_at.date()` 分桶。
东八区用户在本地 00:00–08:00 的学习活动，UTC 日期还是前一天，于是
「昨晚 22 点学 + 今早 7 点学」这两条流水被并成同一个 UTC 日 ——
连续天数从 2 变 1，里程碑「连续 3/7 天」与对应徽章也跟着晚一天解锁。

前端单机口径见 `frontend/test/d199_streak_and_speech_test.dart`
（它按**设备本地日**分桶；国内设备与本文件的东八区口径完全一致）。
"""

from datetime import date, datetime, time, timedelta, timezone

from services.motivation_service import (
    LEARNING_DAY_UTC_OFFSET_HOURS,
    _estimate_streak,
)

_SHIFT = timedelta(hours=LEARNING_DAY_UTC_OFFSET_HOURS)


def _now_utc() -> datetime:
    """当前 UTC（naive）：等价于服务里的 datetime.utcnow()，但无弃用告警。"""
    return datetime.now(timezone.utc).replace(tzinfo=None)


class _Row:
    """最小行适配器：`_estimate_streak()` 只读 `created_at`。"""

    def __init__(self, created_at):
        self.created_at = created_at


def _utc_at(local_day: date, hour: int, minute: int = 0) -> datetime:
    """把「本地某日某时」换成 UTC 时刻（模拟前端写入的 UTC 时间戳）。"""
    return datetime.combine(local_day, time(hour, minute)) - _SHIFT


def _learning_day(now_utc: datetime) -> date:
    return (now_utc + _SHIFT).date()


def test_offset_constant_is_east_eight():
    assert LEARNING_DAY_UTC_OFFSET_HOURS == 8


def test_evening_then_next_morning_counts_as_two_days():
    local_today = _learning_day(_now_utc())
    last_night = _utc_at(local_today - timedelta(days=1), 22)
    this_morning = _utc_at(local_today, 7)

    # 前置事实：这两条流水按 **UTC 日历日** 是同一天 —— 旧口径必然少算一天。
    assert last_night.date() == this_morning.date()

    assert _estimate_streak([_Row(last_night), _Row(this_morning)]) == 2


def test_consecutive_mornings_count():
    local_today = _learning_day(_now_utc())
    rows = [
        _Row(_utc_at(local_today, 7)),
        _Row(_utc_at(local_today - timedelta(days=1), 7)),
        _Row(_utc_at(local_today - timedelta(days=2), 7)),
    ]
    assert _estimate_streak(rows) == 3


def test_multiple_attempts_same_learning_day_count_once():
    local_today = _learning_day(_now_utc())
    rows = [_Row(_utc_at(local_today, 7 + i)) for i in range(3)]
    assert _estimate_streak(rows) == 1


def test_no_attempt_today_breaks_streak():
    """口径锁定：今天还没学习时连续天数归零（不是「延续到昨天」）。"""
    local_today = _learning_day(_now_utc())
    rows = [
        _Row(_utc_at(local_today - timedelta(days=1), 20)),
        _Row(_utc_at(local_today - timedelta(days=2), 20)),
    ]
    assert _estimate_streak(rows) == 0


def test_empty_rows():
    assert _estimate_streak([]) == 0
    assert _estimate_streak([_Row(None)]) == 0


def test_aware_utc_datetimes_are_shifted_too():
    """线上模式 asyncpg 回的是 aware datetime：加偏移后不能退化成 UTC 日期。"""
    local_today = _learning_day(_now_utc())
    last_night = _utc_at(local_today - timedelta(days=1), 22).replace(tzinfo=timezone.utc)
    this_morning = _utc_at(local_today, 7).replace(tzinfo=timezone.utc)
    assert _estimate_streak([_Row(last_night), _Row(this_morning)]) == 2
