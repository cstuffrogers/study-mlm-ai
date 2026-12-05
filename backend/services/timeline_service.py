"""思想史时间线服务 — spec 002 US4

把 `works_timeline` 里的年代元数据与 `content_provider.works_meta()` 的著作清单
做全外连接：著作清单里没有年代信息的，一律标 `unknown`（不猜年），并计入
`unknown_era_count`，让前端能如实说明「有多少部作品的年代待考」。
"""
from __future__ import annotations

from content import works_timeline as wt
from services.content_provider import works_meta


def _era_for(year: int | None) -> dict | None:
    if year is None:
        return None
    for era in wt.ERAS:
        if era["year_from"] <= year <= era["year_to"]:
            return era
    return None


def _works(meta: list[dict]) -> list[dict]:
    out = []
    for row in meta:
        work = row.get("work") or ""
        info = wt.WORKS.get(work)
        if info is None:
            out.append(
                {
                    "work": work,
                    "author": row.get("author") or "",
                    "chunks": row.get("chunk_count") or row.get("chunks") or 0,
                    "year_start": None,
                    "year_end": None,
                    "precision": "unknown",
                    "era_id": None,
                    "kind": "",
                    "summary": "",
                }
            )
            continue
        y0, y1, precision, kind, summary = info
        era = _era_for(y0)
        out.append(
            {
                "work": work,
                "author": row.get("author") or "",
                "chunks": row.get("chunk_count") or row.get("chunks") or 0,
                "year_start": y0,
                "year_end": y1,
                "precision": precision,
                "era_id": era["id"] if era else None,
                "kind": kind,
                "summary": summary,
            }
        )
    # 有年代的按年代先后排；年代待考的排在最后，避免混进时间轴
    out.sort(key=lambda r: (r["year_start"] is None, r["year_start"] or 0, r["work"]))
    return out


def works_payload() -> dict:
    meta = works_meta()
    works = _works(meta)
    unknown = sum(1 for w in works if w["precision"] == "unknown")
    return {
        "eras": [dict(e) for e in wt.ERAS],
        "works": works,
        "events": [dict(e) for e in wt.EVENTS],
        "unknown_era_count": unknown,
    }


def events_payload() -> dict:
    rows = sorted(wt.EVENTS, key=lambda e: (e["year"], e["id"]))
    return {"events": [dict(e) for e in rows]}


def stats() -> dict:
    works = _works(works_meta())
    return {
        "works_total": len(works),
        "works_dated": sum(1 for w in works if w["precision"] != "unknown"),
        "works_unknown": sum(1 for w in works if w["precision"] == "unknown"),
        "eras": len(wt.ERAS),
        "events": len(wt.EVENTS),
    }
