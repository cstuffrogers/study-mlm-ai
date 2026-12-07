"""D267：《大众哲学》补节标题——只补出处，不动正文、不动分片 id。

用户提问：「《大众哲学》有没有必要补上节标题」。结论是有必要：第五章 134 片、
5.2 万字平铺，「二十 七十二变」「二十一 "谈虎色变"」这些节名本身是艾思奇点题的
比喻，导读也是按节写的，但正文里读不到节名，读者没法对照、也没法在章内定位。

落地方式（安全方案）：节名只写进 `source_location` 与新增的 `section` 字段，
**正文一字不改、分片 id / 数量 / 边界一律不动**，否则 3,863 个书本锚点要整体重排。

本文件钉住这几条红线：
  ① 白名单著作的节标题被识别出来，出处带节名、loc 不超过 50 字；
  ② 分片正文与数量不受影响（抽掉节标题不会让正文消失，加进来也不改正文）；
  ③ 非白名单著作一律没有节名（正文里的「一、本党定名为…」不是标题）；
  ④ 出处里的节名是节的主标题（不含 —— 副题），副题只在 `section` 里；
  ⑤ 插了节名之后，`source_location` 仍以章名开头（section_scopes 靠前缀裁范围）。
"""
from __future__ import annotations

import pytest

from content.book_chunks import all_book_chunks
from content.section_scopes import SECTION_SCOPES

WORK = "大众哲学"


@pytest.fixture(scope="module")
def chunks():
    return all_book_chunks()


@pytest.fixture(scope="module")
def dzj(chunks):
    rows = [c for c in chunks if c["source"] == WORK]
    assert rows, "《大众哲学》没入分片"
    return rows


def test_sections_recorded(dzj):
    """每片都有 section 字段，全书 24 节都出现了（从「一」到「二十四」不缺号）。"""
    secs = {c["section"] for c in dzj if c["section"]}
    assert len(secs) == 24, sorted(secs)
    starts = {s.split(" ")[0] for s in secs}
    want = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    want += [f"十{x}" for x in "一二三四五六七八九"]
    want += ["二十", "二十一", "二十二", "二十三", "二十四"]
    assert starts == set(want), starts ^ set(want)


def test_location_carries_section_main_title(dzj):
    row = next(c for c in dzj if c["id"] == "CH-DZ-247")
    assert row["section"] == "十八 再谈一次卖樱桃的事 ——思想的秘密"
    # 出处只写主标题（副题留在 section），且以章名开头、以段号结尾
    assert row["source_location"] == "第五章 思想和范畴 十八 再谈一次卖樱桃的事 第247段"
    assert row["source_location"].startswith("第五章 思想和范畴 ")


def test_text_and_ids_untouched(dzj):
    """正文、分片数量、id 序列都不受节标题影响（本轮红线的本体）。"""
    assert len(dzj) == 380
    assert [c["id"] for c in dzj] == [f"CH-DZ-{i:03d}" for i in range(1, 381)]
    first = dzj[0]
    # 这一片原本就以节标题开头（标题行本身是正文段落），补录后不许被抽掉
    assert first["text"].startswith("一 哲学并不神秘")
    # 短于 20 字的节标题行仍然不入正文（原文里本来就没有，不凭空造）
    assert all("二十 七十二变" not in c["text"].split("\n")[0] for c in dzj)


def test_no_section_outside_whitelist(chunks):
    """只有登记过的著作才有节名；正文里的「一、…」条款不能被当标题。"""
    others = {c["source"] for c in chunks if c.get("section")}
    assert others == {WORK}
    gangling = [c for c in chunks if c["source"] == "中国共产党第一个纲领"]
    assert gangling
    assert all(not c.get("section") for c in gangling)


def test_source_location_still_short(chunks):
    for c in chunks:
        assert len(c["source_location"]) <= 50, (c["id"], c["source_location"])


def test_chapter_prefix_still_first(dzj):
    """section_scopes 用章名前缀裁区间：插了节名之后章名必须仍在最前面。"""
    import re

    for c in dzj:
        loc = c["source_location"]
        assert re.match(r"^第[一二三四五六七八九十]+章 ", loc), (c["id"], loc)
    # 节名嵌在章名与段号之间，仍以登记的前缀（「第五章」）开头 → 范围能裁住
    sec_a10 = [c for c in dzj if c["source_location"].startswith("第五章")]
    assert len(sec_a10) == 134, len(sec_a10)
    for c in sec_a10:
        if c["id"] >= "CH-DZ-247":
            assert any(
                c["source_location"].startswith(s["chapters"][0])
                for s in SECTION_SCOPES.values()
                if s.get("chapters")
            ), c["source_location"]
