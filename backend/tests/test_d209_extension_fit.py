"""D209：延伸阅读「贴题度」核查后的三处处置，写成门禁。

背景（.local/audit_d205_report.md 第 10 节）：244 条延伸阅读逐条读完后，
结构项全为 0（无死链、无缺 caution、无空 points、无同章重名），问题集中在三处：

  1. **自列主书**：`sec_B_04` 的延伸阅读里列了本章主文《怎样做一个好的领导者》，
     读者点它和点「查看原文」是同一篇 → 删除（并撤掉 mirror_upgrades 的对应升级行）。
  2. **错挂**：普列汉诺夫《唯物主义史论丛》挂在 `sec_C_04`（论十大关系）——
     它讲唯物史观与法国唯物论、黑格尔的关系，是《论一元论历史观的发展》的姊妹篇，
     与该章十对关系无关 → 迁到 `sec_A_14`（历史唯物主义要义），与同作者两条并列。
  3. **一章偏移**：`sec_C_06`（家庭、私有制和国家的起源）13 条里 9 条是妇女文献，
     而导读只写了「两种生产／私有制与国家」两支，**缺恩格斯原书三支里的『家庭』那一支**，
     所以条目的 how_to_use 一直在指「本章讲私有制怎样使妇女降到从属地位那几节」——
     而那几节根本不存在 → 补一节「家庭形式的演变与妇女地位」+ 一条讨论题，
     让这批文献有落点。不新增章节、不动知识点与题库。
"""
from __future__ import annotations

import re

from content.chapter_content import guide_for
from content.reading_extensions import extensions_for
from content.routes import SECTIONS

_SECS = {s["id"]: s for s in SECTIONS}

# 同书但指向本章正文的另几章／另几篇（提读指引，有信息增量，不算重复）：
# 标题里带「第 N 章」「…跋」「序言」这类定位词，就说明它不是把本章正文重列一遍。
_SUB_ENTRY = re.compile(
    r"第[零一二三四五六七八九十百\d]+(?:[至、][零一二三四五六七八九十百\d]+)*[章篇节]|跋|序言|导言")


def _titles(sid: str) -> str:
    return "".join((it.get("local_work") or "") + it.get("title", "") for it in extensions_for(sid))


def test_no_section_lists_its_own_main_work():
    """延伸阅读不得把本章主文再列一遍（零增量的重复条目）。

    例外：同一本书但标题指向另几章／另几篇（如《资本论》第一卷的「第二版跋」
    「第十一至十三章」）——那是提读指引，读者靠它知道该读哪几章，不是重复。
    """
    bad = []
    for s in SECTIONS:
        main = (s.get("local_work") or "").strip()
        if not main:
            continue
        for it in extensions_for(s["id"]):
            if (it.get("local_work") or "").strip() != main:
                continue
            if _SUB_ENTRY.search(it.get("title") or ""):
                continue
            bad.append(f"{s['id']} 把本章主文《{it['title']}》列为延伸阅读")
    assert not bad, "自列主书：\n" + "\n".join(bad)


def test_plekhanov_history_of_materialism_at_histmat_chapter():
    """《唯物主义史论丛》属历史唯物主义一支，落在体系收拢（历史唯物主义要义）章。"""
    assert "唯物主义史论丛" in _titles("sec_A_14")
    assert "唯物主义史论丛" not in _titles("sec_C_04")


def test_c06_guide_covers_family_branch():
    """C_06 导读必须有『家庭』这一支——恩格斯原书是家庭、私有制、国家三支。"""
    g = guide_for("sec_C_06")
    heads = [s["heading"] for s in g["sections"]]
    assert any("家庭" in h for h in heads), f"sec_C_06 导读缺家庭一支：{heads}"
    body = " ".join(s["body"] for s in g["sections"])
    for kw in ("专偶制", "妇女解放", "公共劳动"):
        assert kw in body, f"sec_C_06 家庭那一节缺「{kw}」"
    # 讨论题要能把这一支用起来
    assert any("家庭" in q for q in g["discussion"]), "sec_C_06 讨论题没有落到家庭一支"


def test_c06_women_entries_point_at_the_family_section():
    """妇运文献是这一支的延伸，必须指到导读里真实存在的节，而不是指不存在的节。"""
    g = guide_for("sec_C_06")
    heads = "".join(s["heading"] for s in g["sections"])
    hits = 0
    for it in extensions_for("sec_C_06"):
        how = it.get("how_to_use") or ""
        if "家庭形式" in how:
            assert "家庭形式" in heads, f"《{it['title']}》指向的节在导读里不存在"
            hits += 1
    assert hits >= 1, "sec_C_06 没有一条妇运条目指到家庭那一节"
