"""D187：延伸阅读的「收录范围」说法必须和馆藏实况对得上。

本轮发现的四类问题，每类配一条门禁：

  1. 同一部著作，一处说「全文」、另一处说「节选」—— 读者不知道该信哪个。
  2. 标题括注里列「/」分隔的节名，原文里根本没有这个小标题（D187 前有 2 条）。
  3. 标「节选」的其实本馆收了全文（《论列宁主义基础》《苏联社会主义经济问题》）。
  4. 收了节选、标题却不说，caution 还写「照录原文，一字未改」让人当全文看
     （《中国革命战争的战略问题》《哲学的贫困》）。
"""

from __future__ import annotations

import re

import pytest

from content.reading_extensions import READING_EXTENSIONS
from services import content_provider as cp

# 判「节选」用强信号：只有明确说裁过，才算节选。
# 「未收某编」「不含卷首凡例」这类范围说明不算 —— 那是《反杜林论》哲学篇的情形：
# 本馆收的正是哲学编全文，整本书别编不在本条目范围内，两处口径并不矛盾。
_PART = re.compile(r"节选|仅收|已裁去|只收")
_FULL = re.compile(r"全文|一字未改|照录")


def _entries():
    for sid, items in READING_EXTENSIONS.items():
        for e in items:
            yield sid, e


def _sig(e: dict) -> str:
    text = (e.get("title") or "") + " " + (e.get("caution") or "")
    if _PART.search(text):
        return "part"
    if _FULL.search(text):
        return "full"
    return "unknown"


def _body(work: str) -> str:
    if not work:
        return ""
    try:
        return "".join(c["text"] for c in cp.reading_chunks(work))
    except Exception:  # 不在馆藏：没有正文可比，跳过比对
        return ""


def _han(text: str) -> int:
    return sum(1 for c in text if "\u4e00" <= c <= "\u9fff")


def test_same_work_never_claims_both_full_and_excerpt():
    by_work: dict[str, list[tuple[str, str]]] = {}
    for sid, e in _entries():
        work = e.get("local_work") or ""
        if work:
            by_work.setdefault(work, []).append((sid, _sig(e)))

    conflicts = {
        work: sorted(set(sid for sid, _ in rows))
        for work, rows in by_work.items()
        if {"full", "part"} <= {sig for _, sig in rows}
    }
    assert conflicts == {}, (
        "同一部著作在不同章里一处说全文、一处说节选，读者无从判断：" f"{conflicts}"
    )


def test_title_bracket_sections_exist_in_the_text():
    """标题括注里用「/」列的节名，必须是原文里真有的字。"""
    missing: list[tuple[str, str, str]] = []
    bodies: dict[str, str] = {}
    for sid, e in _entries():
        m = re.search(r"[（(]([^（()）]*[/／][^（()）]*)[）)]", e.get("title") or "")
        work = e.get("local_work") or ""
        if not m or not work:
            continue
        if work not in bodies:
            bodies[work] = _body(work)
        body = bodies[work]
        if not body:  # 本馆无正文，无从比对
            continue
        for part in re.split(r"[/／]", m.group(1)):
            name = re.sub(r"^\d+[\.、]?", part.strip("「」『』 "))
            if len(name) < 4:
                continue
            if name not in body:
                missing.append((sid, e["title"], name))
    assert missing == [], f"标题里列了原文没有的节名：{missing}"


@pytest.mark.parametrize(
    "section_id,keyword,min_han",
    [
        ("sec_B_01", "列宁主义基础", 55000),
        ("sec_C_04", "苏联社会主义经济问题", 42000),
    ],
)
def test_two_mislabeled_excerpts_are_now_whole(section_id, keyword, min_han):
    """这两条曾标「节选」，但本馆收的是全文（D187 按实测字数纠正）。"""
    hits = [e for e in READING_EXTENSIONS[section_id] if keyword in e["title"]]
    assert hits, f"{section_id} 里找不到含「{keyword}」的条目"
    for e in hits:
        assert "节选" not in e["title"], f"标题仍标节选：{e['title']}"
        assert "全文" in (e["title"] + (e.get("caution") or "")), (
            f"标了全文却在标题与 caution 里都没说：{e['title']}"
        )
        assert _han(_body(e["local_work"])) >= min_han, (
            f"《{e['local_work']}》本馆只有 {_han(_body(e['local_work']))} 汉字，"
            f"不够「全文」的口径"
        )


@pytest.mark.parametrize(
    "section_id,keyword",
    [
        ("sec_A_03", "中国革命战争的战略问题"),
        ("sec_B_00", "哲学的贫困"),
    ],
)
def test_excerpts_must_disclose_the_excerpt(section_id, keyword):
    """收了节选就得说清楚：标题或 caution 必须披露，不许让读者当全文读。"""
    hits = [e for e in READING_EXTENSIONS[section_id] if keyword in e["title"]]
    assert hits, f"{section_id} 里找不到含「{keyword}」的条目"
    for e in hits:
        blob = e["title"] + (e.get("caution") or "")
        assert _PART.search(blob), f"没披露是节选：{e['title']}｜{e.get('caution')}"
        assert _sig(e) == "part"
