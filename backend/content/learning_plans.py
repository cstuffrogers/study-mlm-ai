"""学习计划模板 — spec 002 US3

模板只声明「哪几周读哪些章节」，不写任何学习内容 —— 章节标题、时长、原文
全部来自既有 `content/routes.py`，避免同一段导读在两处维护、改了不同步。

周次划分规则（`build_weeks`）：按 `order_index` 顺序把章节**连续切分**到 N 周。
为什么不用「每周固定 2 节」：路线的章节数不能被周数整除时，最后会多出一节空周。
均分 + 余数前置，保证每周至少一节、且周数恰好等于模板声明的周数。
"""
from __future__ import annotations

from content.routes import ROUTES, SECTIONS

TEMPLATES: tuple[dict, ...] = (
    dict(
        id="tpl_starter_4w",
        title="四周入门：从哲学坐标系到《共产党宣言》",
        route_id="route_A",
        week_count=4,
        est_duration="约 4 周",
        ready_sections=("sec_A_00", "sec_A_01", "sec_A_02", "sec_A_06"),
    ),
    dict(
        id="tpl_route_a_8w",
        title="理论地基 8 周：马哲原理本体通读",
        route_id="route_A",
        week_count=8,
        est_duration="约 8 周",
    ),
    dict(
        id="tpl_route_b_6w",
        title="革命路线 6 周：从建党到调查研究",
        route_id="route_B",
        week_count=6,
        est_duration="约 6 周",
    ),
    dict(
        id="tpl_route_c_5w",
        title="建设路线 5 周：从国家起源到两类矛盾",
        route_id="route_C",
        week_count=5,
        est_duration="约 5 周",
    ),
)

_SECTION_BY_ID = {s["id"]: s for s in SECTIONS}
_ROUTE_BY_ID = {r["id"]: r for r in ROUTES}


def sections_of(route_id: str) -> list[dict]:
    rows = [s for s in SECTIONS if s["route_id"] == route_id]
    rows.sort(key=lambda s: s["order_index"])
    return rows


def build_weeks(route_id: str, week_count: int) -> list[list[str]]:
    """章节按顺序均分到 week_count 周（余数前置，每周非空）。"""
    ids = [s["id"] for s in sections_of(route_id)]
    if not ids:
        return []
    n = max(1, min(int(week_count or 1), len(ids)))
    base, extra = divmod(len(ids), n)
    weeks: list[list[str]] = []
    cursor = 0
    for w in range(n):
        take = base + (1 if w < extra else 0)
        weeks.append(ids[cursor:cursor + take])
        cursor += take
    return weeks


def template_payload() -> list[dict]:
    out = []
    for t in TEMPLATES:
        route = _ROUTE_BY_ID.get(t.get("route_id") or "")
        if t.get("ready_sections"):
            weeks = [list(t["ready_sections"][i:i + 1]) for i in range(len(t["ready_sections"]))]
        else:
            weeks = build_weeks(t["route_id"], t["week_count"])
        # 只保留真实存在的章节 id：模板与路线数据不同步时，宁可少一节也不给出死链
        weeks = [[sid for sid in wk if sid in _SECTION_BY_ID] for wk in weeks]
        weeks = [wk for wk in weeks if wk]
        out.append(
            {
                "id": t["id"],
                "title": t["title"],
                "route_id": t.get("route_id") or "",
                "route_name": route["name"] if route else "",
                "est_duration": t["est_duration"],
                "weeks": weeks,
                "section_count": sum(len(w) for w in weeks),
            }
        )
    return out


def template_by_id(tid: str) -> dict | None:
    for row in template_payload():
        if row["id"] == tid:
            return row
    return None


def section_title(sid: str) -> str:
    s = _SECTION_BY_ID.get(sid)
    return (s or {}).get("title") or ""


def section_meta(sid: str) -> dict:
    s = _SECTION_BY_ID.get(sid) or {}
    return {
        "section_id": sid,
        "title": s.get("title") or "",
        "work": s.get("work_short") or s.get("local_work") or "",
    }
