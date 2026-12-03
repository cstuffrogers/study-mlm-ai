"""D211：延伸阅读「错挂」收尾 —— 《列宁怎样学习外国语》从学风章迁到调查研究章。

背景（.local/audit_d205_report.md 10.2 ②）：D208 逐条读 244 条延伸阅读时，
把三篇判为"错挂"，D209 只落地了 P1《唯物主义史论丛》，另外两条
（《列宁怎样利用图书馆》《列宁怎样学习外国语》）留在了原地——报告 10.4 的
建议里根本没写它们，等于漏项，读者在 APP 上仍能看到"外语学习技巧"
挂在"改造我们的学习"底下。

口径（D211 定案）：
  · **不能靠删条目解决**：这两篇在全书库各只有一条引用（死书硬约束
    要求每本书至少被一章或一条拓展引用），删掉就成死书；删书代价更大
    （229 部 / 22374 片的既有断言）。
  · **改为"迁到同组 + 改话术"**：克鲁普斯卡娅的治学方法一组
    （研究马克思的著作 / 利用图书馆 / 是科学工作者）本来就在 sec_B_05，
    外语是读一手材料的工具，与"调查要占材料"同组；`how_to_use` 也从
    "学外语的方法论"改成接本章主题。
"""
from __future__ import annotations

import re

from content.reading_extensions import extensions_for
from content.routes import SECTIONS
from services import content_provider as cp

LANG_WORK = "列宁怎样学习外国语"
LIB_WORK = "列宁怎样利用图书馆"
LANG_SECTION = "sec_B_05"
FORMER_SECTION = "sec_B_10"

# 本章主题词：how_to_use 必须至少点到其中一个
_SECTION_TERMS = {
    LANG_SECTION: ("调查", "一手材料", "材料", "原文"),
}

_JARGON = re.compile(r"D\d{2,3}|sec_[A-C]_\d\d|分片|镜像|入库|\.txt|\.py")


def _entries():
    return {s["id"]: extensions_for(s["id"]) for s in SECTIONS}


def _item(sid: str, work: str) -> dict:
    for it in extensions_for(sid):
        if (it.get("local_work") or "").strip() == work:
            return it
    raise AssertionError(f"{sid} 下找不到《{work}》")


def test_language_entry_moved_to_investigation_chapter():
    """《列宁怎样学习外国语》必须在调查研究章，且不能再出现在学风章。"""
    sec = {s["id"] for s in SECTIONS}
    assert LANG_SECTION in sec and FORMER_SECTION in sec

    here = {it.get("local_work") for it in extensions_for(LANG_SECTION)}
    assert LANG_WORK in here, f"{LANG_SECTION} 缺《{LANG_WORK}》"

    there = {it.get("local_work") for it in extensions_for(FORMER_SECTION)}
    assert LANG_WORK not in there, (
        f"《{LANG_WORK}》仍挂在 {FORMER_SECTION}：外语学习技巧与"
        "「实事求是／主观主义批判」接不上，应留在调查研究章与治学三篇同组"
    )


def test_study_entries_hook_their_chapter_theme():
    """两条克鲁普斯卡娅治学条目，how_to_use 必须落到本章主题上，而不是通用技巧。"""
    for work, sid in ((LANG_WORK, LANG_SECTION), (LIB_WORK, LANG_SECTION)):
        it = _item(sid, work)
        text = it.get("how_to_use") or ""
        terms = _SECTION_TERMS[sid]
        assert any(t in text for t in terms), (
            f"{sid}/《{work}》how_to_use 没接本章主题（需含其一：{terms}）：{text}"
        )
        assert not _JARGON.search(text), f"{sid}/《{work}》how_to_use 暴露开发期术语"

    # 旧话术是纯通用建议，不许回流
    lang = _item(LANG_SECTION, LANG_WORK)["how_to_use"]
    assert "学外语最缺的不是教材" not in lang
    lib = _item(LANG_SECTION, LIB_WORK)["how_to_use"]
    assert "不是你钱的问题" not in lib


def test_no_book_lost_its_only_home():
    """无死书：这两本书仍在库，且各至少被一条延伸阅读引用一次。"""
    works = {w if isinstance(w, str) else w.get("work") for w in cp.works()}
    for work in (LANG_WORK, LIB_WORK):
        assert work in works, f"书库缺《{work}》"
        hits = [sid for sid, items in _entries().items()
                for it in items if (it.get("local_work") or "").strip() == work]
        assert len(hits) == 1, f"《{work}》应恰有一条挂接，实际 {hits}"
