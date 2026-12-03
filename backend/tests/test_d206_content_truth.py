"""D206 门禁：内容审计落地后的四条「读者可见」红线。

审计（`.local/audit_d205_report.md`）指出三处内容问题，这里把它们钉住：

① **sec_A_01 导读写成了通用教材**：420 字全是定义，看不见《大众哲学》的糖、胡桃、
   岳飞；第一节讲「唯物论」（第二章，属 sec_A_00）——导读越界、讨论题问的也是
   sec_A_00 的「哲学并不神秘」。现在改成按第三、四章原文的实例讲，并逐条钉住。
② **sec_C_04 唯一的 private 拓展无法溯源**（作者栏写「民间左翼学者 / 老干部回忆
   （示例：…）」），撞上 `READING_BLACKLIST` 第 5 条。改成薄一波回忆录（公开出版、
   有作者/版本）后，这里要求：不许再出现无法溯源的条目。
③ **sec_A_14 书名里重复作者名**（艾思奇《辩证唯物主义历史唯物主义（艾思奇）》），
   出现在路线页与章节页两处。
④ 阶段号 0 在路线 B/C 页会渲染成裸数字——由前端 `d206_stage_label_test.dart` 管。
"""
from __future__ import annotations

import re

from content.chapter_content import CHAPTER_GUIDES
from content.reading_extensions import (
    KIND_PRIVATE, READING_BLACKLIST, READING_EXTENSIONS,
)
from content.routes import SECTIONS, get_section
from services import content_provider

DZ = "大众哲学"
DZJX = "辩证唯物主义历史唯物主义（艾思奇）"


def _guide(sid: str) -> dict:
    return CHAPTER_GUIDES[sid]


def _guide_blob(sid: str) -> str:
    g = _guide(sid)
    parts = [g.get("background") or ""]
    parts += [s.get("heading", "") + s.get("body", "") for s in g.get("sections") or []]
    parts += [str(x) for x in g.get("discussion") or []]
    return "\n".join(parts)


def _dz_text() -> str:
    return "\n".join(c["text"] for c in content_provider.reading_chunks(DZ))


# ── ① sec_A_01 导读：贴住第三、四章原文 ────────────────────────────────
def test_a01_guide_uses_the_books_own_examples():
    """导读里提到的三个例子，必须真是《大众哲学》里的（读者能去原文核）。"""
    blob = _guide_blob("sec_A_01")
    for token in ("糖", "胡桃", "岳飞"):
        assert token in blob, f"sec_A_01 导读丢了《大众哲学》的{token}这个例子"
        assert token in _dz_text(), f"《大众哲学》原文里没有{token}？导读写错了"


def test_a01_guide_quotes_match_the_book():
    """三句关键表述逐字可查（D185 口径：能加引号只因为原文真有）。"""
    text = _dz_text()
    for phrase in (
        "都可以反映外物的一方面或一部分真相",
        "打破胡桃壳的行动",
        "包含着互相反对的许多方面",
    ):
        assert phrase in text, f"导读里的表述在原文里搜不到：{phrase}"


def test_a01_guide_does_not_trespass_into_a00():
    """sec_A_01 只读第三、四章：不许再讲第一章的「哲学并不神秘」与第二章的两大阵营。"""
    blob = _guide_blob("sec_A_01")
    assert "哲学并不神秘" not in blob, "sec_A_01 又把 sec_A_00 的讨论题搬来了"
    assert "两大阵营" not in blob, "两大阵营是第二章（sec_A_00）的内容"
    # 讨论题必须落在认识论/辩证法上
    disc = " ".join(_guide("sec_A_01").get("discussion") or [])
    assert ("实践" in disc) and ("矛盾" in disc or "普遍性与特殊性" in disc)


def test_a01_guide_covers_all_three_nodes():
    """本章三个知识点（物质与意识/实践与认识/对立统一）都要在导读里出现。"""
    blob = _guide_blob("sec_A_01")
    assert "不可知论" in blob or "外物可以认识" in blob, "物质与意识（可知论）没讲到"
    assert "实践" in blob, "实践与认识没讲到"
    assert "对立统一" in blob, "对立统一规律没讲到"


# ── ② 拓展条目必须可溯源 ────────────────────────────────────────────────
_UNTRACEABLE = re.compile(r"示例|民间|佚名|不明|网络|转载|据说")


def test_no_private_entry_without_publisher():
    """private 档仍在（红线没变），但当前一条都不该有：无法溯源的不许进书单。"""
    offenders = []
    for sid, items in READING_EXTENSIONS.items():
        for it in items:
            if it["kind"] == KIND_PRIVATE:
                offenders.append(f"{sid}:{it['title']}")
    assert not offenders, "又出现无法溯源的私人版本：\n" + "\n".join(offenders)


def test_every_extension_has_a_traceable_author():
    bad = []
    for sid, items in READING_EXTENSIONS.items():
        for it in items:
            author = (it.get("author") or "").strip()
            if not author or _UNTRACEABLE.search(author):
                bad.append(f"{sid}:{it['title']} → {author!r}")
    assert not bad, "条目作者无法溯源：\n" + "\n".join(bad)


def test_c04_has_the_published_memoir():
    """sec_C_04 换上了薄一波回忆录：有书名、作者、出版社，且不是「示例」。"""
    items = READING_EXTENSIONS["sec_C_04"]
    hit = [it for it in items if "若干重大决策与事件的回顾" in it["title"]]
    assert hit, "sec_C_04 找不到换上的回忆录条目"
    it = hit[0]
    assert it["author"] == "薄一波"
    assert "中共中央党校出版社" in it["title"]
    assert it["kind"] != KIND_PRIVATE
    assert it.get("caution"), "回忆录也要提示「以正式党史著作口径为准」"


def test_blacklist_still_has_the_untraceable_rule():
    """红线本身不许删：书单可以变，判据不能松。"""
    assert any("无法溯源" in b for b in READING_BLACKLIST)


# ── ③ 书名不许重复作者名 ────────────────────────────────────────────────
def test_section_work_does_not_repeat_the_author():
    """「艾思奇《辩证唯物主义历史唯物主义（艾思奇）》」这种书名内重复作者名的写法。"""
    bad = []
    for sec in SECTIONS:
        work = sec.get("work") or ""
        m = re.match(r"^(.+?)《(.+)》$", work)
        if not m:
            continue
        author, title = m.group(1), m.group(2)
        if author and author in title:
            bad.append(f"{sec['id']}: {work}")
    assert not bad, "书名里又重复了作者名：\n" + "\n".join(bad)


def test_local_work_is_still_the_library_key():
    """改的只是给读者看的书名；local_work 必须仍是分片库里的著作名（否则死链）。"""
    sec = get_section("sec_A_14")
    assert sec["work"] == f"艾思奇《辩证唯物主义历史唯物主义》"
    assert sec["local_work"] == DZJX
    assert content_provider.reading_chunks(sec["local_work"]), "local_work 在分片库里查不到"
