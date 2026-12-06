"""学习计划服务 — spec 002 US3

状态机（见 data-model 实体 11）：

    active ──暂停──> paused ──恢复──> active
    active ──章节全部完成──> completed
    active/paused ──放弃──> abandoned（终态，打卡记录保留可查）

**连续天数口径（SC-09）**：`streak_days` 只能来自 `motivation_service`，
不做第二套计算。本模块不自己数天数，只把 `motivation_state()["streak_days"]`
原样带出来 —— 两处若各算一套，「计划页说 5 天、首页说 6 天」这种矛盾迟早出现。

后端这份实现只服务 pytest 与将来的服务端模式（`LEGACY_ROUTERS=1` 才挂载）。
App 真正的持久化在 `frontend/lib/offline/local_plans.dart`，两边的响应结构必须一致。
所以这里的存储是进程内字典 —— 测试关心的是状态机与幂等性，不是落库。
"""
from __future__ import annotations

from datetime import date, datetime, timedelta

from content import learning_plans as lpl
from services import motivation_service

UTC_OFFSET_HOURS = 8  # 与 motivation_service.LEARNING_DAY_UTC_OFFSET_HOURS 同步

_VALID_STATUS = {"active", "paused", "completed", "abandoned"}

# user_id -> {"plans": {plan_id: plan}, "active_id": plan_id | None}
_STORE: dict[str, dict] = {}


def today() -> str:
    return (datetime.utcnow() + timedelta(hours=UTC_OFFSET_HOURS)).date().isoformat()


def _user(user_id: str) -> dict:
    return _STORE.setdefault(user_id or "demo_user", {"plans": {}, "active_id": None})


def reset_for_tests() -> None:
    _STORE.clear()


# 毫秒级时间戳 + 自增序：同一毫秒内连建两个同模板计划也不会撞 id
# （撞了会让「替换计划」把新计划写成旧计划，进度直接串台）。
_ID_SEQ = 0


def _new_plan_id(template_id: str) -> str:
    global _ID_SEQ
    _ID_SEQ += 1
    return f"{int(datetime.utcnow().timestamp() * 1000)}_{_ID_SEQ}_{template_id}"


def _week_of(plan: dict, day: str) -> int:
    weeks = plan.get("weeks") or []
    total = len(weeks) or 1
    try:
        start = date.fromisoformat(plan["start_date"])
        cur = date.fromisoformat(day)
    except Exception:
        return 1
    idx = (cur - start).days // 7 + 1
    return max(1, min(total, idx))


def _progress(plan: dict, week: int, streak: int, checked_in_today: bool,
              review_due: int) -> dict:
    weeks = plan.get("weeks") or []
    done = set(plan.get("completed_sections") or [])
    all_ids = [sid for wk in weeks for sid in wk]
    week_ids = weeks[week - 1] if 1 <= week <= len(weeks) else []
    return {
        "overall_done": sum(1 for sid in all_ids if sid in done),
        "overall_total": len(all_ids),
        "week_done": sum(1 for sid in week_ids if sid in done),
        "week_total": len(week_ids),
        "weeks_left": max(0, len(weeks) - week),
        "streak_days": streak,
        "checked_in_today": checked_in_today,
        "review_due_count": review_due,
    }


def _week_sections(plan: dict, week: int) -> list[dict]:
    weeks = plan.get("weeks") or []
    if not (1 <= week <= len(weeks)):
        return []
    done = set(plan.get("completed_sections") or [])
    out = []
    for sid in weeks[week - 1]:
        meta = lpl.section_meta(sid)
        meta["done"] = sid in done
        out.append(meta)
    return out


async def _streak_and_due(user_id: str, route_id: str) -> tuple[int, int]:
    # 计划没记路线时宁可显示 0，也不静默兜到某条路线去（D195）——
    # 兜底会把别的路线的复习积压算到这条计划头上。
    if not route_id:
        return 0, 0
    try:
        state = await motivation_service.motivation_state(user_id, route_id)
    except Exception:
        # 动机服务不可用（无库/无学习记录）时按 0 处理，不能让计划页整页报错
        return 0, 0
    return int(state.get("streak_days") or 0), int(state.get("due_count") or 0)


def templates() -> dict:
    items = lpl.template_payload()
    return {"items": items, "total": len(items)}


def squeeze_weeks(weeks: list[list[str]], start: date, exam: date) -> list[list[str]]:
    """按考试日期把模板的章节顺序压进剩下的周数（P3-12）。

    模板给的是「四周读完某条线」的推荐节奏，但考试日期是死的：只剩 10 天就得
    10 天读完。排法只有一个原则 —— **顺序不动**（顺序是导读给的先后，改了就是
    乱读），把章节平均分到 `ceil(天数/7)` 周里，余数先给靠前的周。
    """
    flat = [sid for wk in weeks for sid in wk]
    if not flat:
        return []
    days = (exam - start).days
    total = max(1, (days + 6) // 7)
    total = min(total, len(flat))
    base, extra = divmod(len(flat), total)
    out: list[list[str]] = []
    i = 0
    for w in range(total):
        take = base + (1 if w < extra else 0)
        out.append(flat[i:i + take])
        i += take
    return out


def create(user_id: str, template_id: str, start_date: str,
           replace_active: bool = False, exam_date: str = "") -> dict:
    tpl = lpl.template_by_id(template_id or "")
    if tpl is None:
        return {"error": "template_not_found", "detail": "未找到该计划模板"}
    if not tpl["weeks"]:
        return {"error": "template_empty", "detail": "该模板暂无可排的章节"}
    try:
        start = date.fromisoformat(start_date or today())
    except Exception:
        return {"error": "bad_date", "detail": "开始日期格式不对"}
    weeks = [list(w) for w in tpl["weeks"]]
    exam = None
    if exam_date:
        try:
            exam = date.fromisoformat(exam_date)
        except Exception:
            return {"error": "bad_date", "detail": "考试日期格式不对"}
        if exam < start:
            return {"error": "bad_exam_date", "detail": "考试日期不能早于开始日期"}
        weeks = squeeze_weeks(weeks, start, exam)
    u = _user(user_id)
    active_id = u.get("active_id")
    if active_id and active_id in u["plans"]:
        if not replace_active:
            return {
                "error": "active_exists",
                "detail": "已有一个进行中的计划，是否替换？",
            }
        u["plans"][active_id]["status"] = "paused"
    plan = {
        "plan_id": _new_plan_id(tpl["id"]),
        "template_id": tpl["id"],
        "title": tpl["title"],
        "route_id": tpl["route_id"],
        "start_date": start.isoformat(),
        "exam_date": exam.isoformat() if exam else "",
        "weeks": weeks,
        "completed_sections": [],
        "check_ins": [],
        "status": "active",
        "created_at": int(datetime.utcnow().timestamp() * 1000),
    }
    u["plans"][plan["plan_id"]] = plan
    u["active_id"] = plan["plan_id"]
    return {"plan": plan}


def current(user_id: str) -> dict:
    u = _user(user_id)
    pid = u.get("active_id")
    plan = u["plans"].get(pid) if pid else None
    if plan is None:
        # 没有进行中的计划：退一步给「最近一个未放弃的」，让用户能恢复
        candidates = [p for p in u["plans"].values() if p.get("status") != "abandoned"]
        plan = candidates[-1] if candidates else None
    if plan is None:
        return {"plan": None, "progress": None, "week_sections": []}
    day = today()
    week = _week_of(plan, day)
    checked = any(c.get("date") == day for c in plan.get("check_ins") or [])
    return {
        "plan": plan,
        "week": week,
        "week_sections": _week_sections(plan, week),
        "day": day,
        "checked_in_today": checked,
    }


async def current_with_progress(user_id: str) -> dict:
    base = current(user_id)
    plan = base["plan"]
    if plan is None:
        return {"plan": None, "progress": None, "week_sections": []}
    streak, due = await _streak_and_due(user_id, str(plan.get("route_id") or ""))
    prog = _progress(plan, base["week"], streak, base["checked_in_today"], due)
    return {
        "plan": plan,
        "progress": prog,
        "week_sections": base["week_sections"],
        "day": base["day"],
        "week": base["week"],
    }


async def check_in(user_id: str, plan_id: str, day: str | None = None) -> dict:
    u = _user(user_id)
    plan = u["plans"].get(plan_id or "")
    if plan is None:
        return {"error": "plan_not_found", "detail": "未找到该计划"}
    if plan.get("status") == "abandoned":
        return {"error": "plan_abandoned", "detail": "该计划已放弃，不能再打卡"}
    day = day or today()
    try:
        date.fromisoformat(day)
    except Exception:
        return {"error": "bad_date", "detail": "日期格式不对"}
    already = any(c.get("date") == day for c in plan["check_ins"])
    streak, _due = await _streak_and_due(user_id, str(plan.get("route_id") or ""))
    if not already:
        plan["check_ins"].append({
            "date": day,
            "ts": int(datetime.utcnow().timestamp() * 1000),
            "streak_at_check_in": max(1, streak),
        })
    return {
        "ok": True,
        "already_checked_in": already,
        "streak_days": streak,
        "plan": plan,
    }


def section_done(user_id: str, plan_id: str, section_id: str) -> dict:
    u = _user(user_id)
    plan = u["plans"].get(plan_id or "")
    if plan is None:
        return {"error": "plan_not_found", "detail": "未找到该计划"}
    valid = {sid for wk in plan.get("weeks") or [] for sid in wk}
    if section_id not in valid:
        return {"error": "section_not_in_plan", "detail": "该章节不在这个计划里"}
    done = plan.setdefault("completed_sections", [])
    if section_id not in done:
        done.append(section_id)
    if len(done) >= len(valid) and plan.get("status") == "active":
        plan["status"] = "completed"
        plan["completed_at"] = int(datetime.utcnow().timestamp() * 1000)
    week = _week_of(plan, today())
    return {
        "ok": True,
        "plan": plan,
        "week": week,
        "week_sections": _week_sections(plan, week),
    }


def set_status(user_id: str, plan_id: str, status: str) -> dict:
    u = _user(user_id)
    plan = u["plans"].get(plan_id or "")
    if plan is None:
        return {"error": "plan_not_found", "detail": "未找到该计划"}
    if status not in _VALID_STATUS:
        return {"error": "bad_status", "detail": "不认识的状态"}
    if plan.get("status") == "abandoned":
        return {"error": "plan_abandoned", "detail": "已放弃的计划不能再改动"}
    if status == "active" and u.get("active_id") and u["active_id"] != plan_id:
        other = u["plans"].get(u["active_id"])
        if other and other.get("status") == "active":
            other["status"] = "paused"
    plan["status"] = status
    if status == "active":
        u["active_id"] = plan_id
    elif status == "abandoned":
        plan["abandoned_at"] = int(datetime.utcnow().timestamp() * 1000)
        if u.get("active_id") == plan_id:
            u["active_id"] = None
    elif status == "completed":
        plan["completed_at"] = int(datetime.utcnow().timestamp() * 1000)
        if u.get("active_id") == plan_id:
            u["active_id"] = None
    return {"ok": True, "plan": plan}
