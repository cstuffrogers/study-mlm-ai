"""D207 门禁：把这一轮深审查出的四类「文案与事实不符」钉住。

起因（2026-12-03 著作/内容深审）：
  1. sec_A_01 导读结尾写「下一站《矛盾论》」，而这条路线的下一章是《关于费尔巴哈的提纲》，
     《实践论》《矛盾论》排在 route_A 第 7 章 —— 读者按导读走会找不到书。
  2. sec_B_04 导读 source_note 写「本篇暂无原文正文，仅提供导读」，
     而《怎样做一个好的领导者》在分片库里有 20 段正文 —— 明明能读，却告诉读者没有。
  3. 题库 15 道应用/论述题 options 与 answer 都为空，却标 subjective=false，
     判分按客观题走（永远判错），前端也渲染不出选项。
  4. 题库 5 条解析用「B 项」「C、D」定位选项，但展示层 choice_shuffle 会把选项顺序打乱
     （见 frontend/lib/widgets/quiz_review_card.dart 的注释），解析里的字母必然指错。

这四条都是读者一眼能看出的错，写死在这里防回归。
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest

from content.chapter_content import CHAPTER_GUIDES
from content.routes import SECTIONS
from services import content_provider as cp

ROOT = Path(__file__).resolve().parents[2]
BANK = ROOT / "backend" / "content" / "quiz_bank"

_OBJECTIVE_LETTERS = re.compile(r"[ABCD]")
# 只认「选项 A」「A 项」「A、B、C 项」这类**位置**指代；「一项」「三项」不算。
_POSITIONAL = re.compile(r"选项\s*[ABCD]|(?<![一二三四五六七八九十第])[ABCD]\s*项")


def _items() -> list[dict]:
    out: list[dict] = []
    for f in sorted(BANK.glob("*.json")):
        data = json.loads(f.read_text(encoding="utf-8"))
        for it in data.get("items", []):
            out.append(it)
    return out


# ── 1. 客观题必须有选项和答案，主观题不许有答案 ─────────────────────────
def test_every_item_is_either_objective_or_subjective():
    bad: list[str] = []
    for it in _items():
        has_answer = bool((it.get("answer") or "").strip())
        opts = it.get("options") or []
        if it.get("subjective"):
            if has_answer:
                bad.append(f"{it['id']}：主观题带了答案 {it['answer']}")
            continue
        if len(opts) < 2:
            bad.append(f"{it['id']}：客观题只有 {len(opts)} 个选项")
        if not has_answer:
            bad.append(f"{it['id']}：客观题没有答案（应标 subjective=true）")
        elif not _OBJECTIVE_LETTERS.fullmatch((it["answer"]).strip().upper()):
            bad.append(f"{it['id']}：答案 {it['answer']!r} 不是 ABCD")
    assert not bad, "题库里的客观/主观标记与作答数据对不上：\n" + "\n".join(bad)


# ── 2. 解析只许按内容指认选项，不许用 ABCD 位置 ─────────────────────────
def test_explanations_address_options_by_content_not_letters():
    bad: list[str] = []
    for it in _items():
        for key in ("stem", "explanation"):
            text = it.get(key) or ""
            m = _POSITIONAL.search(text)
            if m:
                bad.append(f"{it['id']}.{key} → {m.group(0)!r}：{text[:60]}")
    assert not bad, (
        "解析用选项字母定位了，但前端展示层会打乱选项顺序（choice_shuffle），"
        "读者看到的字母和解析对不上：\n" + "\n".join(bad)
    )


# ── 3. 导读的 source_note 与分片库是否真有正文一致 ──────────────────────
def _local_work(section_id: str) -> str:
    return next(s["local_work"] for s in SECTIONS if s["id"] == section_id)


@pytest.mark.parametrize("sec_id", sorted(CHAPTER_GUIDES))
def test_guide_source_note_matches_the_library(sec_id: str):
    note = CHAPTER_GUIDES[sec_id].get("source_note") or ""
    chunks = cp.reading_chunks(_local_work(sec_id))
    body = [c for c in chunks if (c.get("text") or "").strip()]
    if "暂无原文" in note or "仅提供导读" in note:
        assert not body, (
            f"{sec_id} 的导读说「暂无原文正文」，但分片库里有 {len(body)} 段正文，"
            "读者被劝退了"
        )
    if "已收录" in note:
        assert body, f"{sec_id} 的导读说原著正文已收录，但分片库里查不到正文"


# ── 4. 导读里的「下一站《X》」必须是这条路线上真的下一章 ─────────────────
_NEXT_STATION = re.compile(r"下一站《([^》]{1,40})》")


def _next_section(section_id: str) -> dict | None:
    me = next(s for s in SECTIONS if s["id"] == section_id)
    siblings = sorted(
        (s for s in SECTIONS if s["route_id"] == me["route_id"]),
        key=lambda s: s["order_index"],
    )
    for idx, s in enumerate(siblings):
        if s["id"] == section_id:
            return siblings[idx + 1] if idx + 1 < len(siblings) else None
    return None


def test_next_station_promises_point_at_the_real_next_chapter():
    bad: list[str] = []
    for sec_id, guide in CHAPTER_GUIDES.items():
        blob = json.dumps(guide, ensure_ascii=False)
        for m in _NEXT_STATION.finditer(blob):
            promised = m.group(1).strip()
            nxt = _next_section(sec_id)
            if nxt is None:
                bad.append(f"{sec_id}：已经是最后一章，却写下一站《{promised}》")
                continue
            works = f"{nxt['work']} {nxt.get('work_short') or ''}"
            if promised not in works:
                bad.append(
                    f"{sec_id}：导读写下一站《{promised}》，"
                    f"但这条路线的下一章是《{works.strip()}》"
                )
    assert not bad, "导读把下一站指错了：\n" + "\n".join(bad)


# ── 5. 章导读不许把非本章著作当成本章正文 ──────────────────────────────
def test_guide_work_matches_the_section_work():
    bad: list[str] = []
    for sec in SECTIONS:
        guide = CHAPTER_GUIDES.get(sec["id"])
        if not guide:
            continue
        gw = (guide.get("work") or "").strip()
        if gw and gw != sec["work"].strip():
            bad.append(f"{sec['id']}：导读 work={gw} ≠ 章节 work={sec['work']}")
    assert not bad, "导读标的著作和章节登记的著作不一致：\n" + "\n".join(bad)
