"""D186 门禁：读者可见文案里的「指代」不能指错，题库不许出现完全相同的题干。

三条来历（都是用户「再检查其他问题」时查出来的）：

1. **导读用数字指代章节**。`sec_A_00` 的 source_note 写着「哲学基本问题的经典表述见
   第 11 章《路德维希·费尔巴哈和德国古典哲学的终结》」——而那一章在界面上排第 6，
   id 却是 `sec_A_11`。同理 `sec_B_00`/`sec_C_00` 写「第 2 章《关于费尔巴哈的提纲》」
   （实际第 3 章）、`sec_B_02` 写「第 5 章《国家与革命》」（实际第 16 章）。
   根因是这些数字跟着**章节 id** 走，章节换过序就成了错话；更要紧的是**界面根本不显示
   章节编号**（路线图/章节卡只显示标题），读者拿着「第 11 章」无处可对。
   → 现在一律改成点书名，不再出现「第 N 章《…》」。

2. **延伸阅读的「本章《X》」指错了书**。`sec_C_04`（本章《论十大关系》）有一条推荐写
   「与本章《关于农业合作化问题》连读」，`sec_A_11`（本章《费尔巴哈论》）写「读完本章
   《反杜林论》哲学篇」，`sec_B_08`（本章《左派幼稚病》）写「与本章《两种策略》连读」。
   读者按字面去翻「本章」的那部书，翻到的是别一本。

3. **题库有 9 组题干逐字相同**。`sec_A_05`（路线 A 第 11 章）与 `sec_C_01`（路线 C 第 3 章）
   讲的是同一部《哥达纲领批判》，知识点三要素（名/定义/锚点）也逐字相同，于是按模板生成的
   费曼题、应用题、选择题题干一模一样。同一份题库里出现两条一模一样的题，无论是跨路线
   重复做还是抽查覆盖度，都说不清。
   → 题干按各章视角加限定（C 路线写「社会主义建设视角」），题目与答案一个字没动。

注意本门禁**不禁止**「第 N 章《X》」出现在延伸阅读的 points/caution 里：那里说的是被推荐
那本书自己的章（如《中国革命和中国共产党》第一章《中国社会》），是对的。
"""
from __future__ import annotations

import json
import re
from collections import defaultdict
from pathlib import Path

import pytest

from content.chapter_content import CHAPTER_GUIDES
from content.reading_extensions import READING_EXTENSIONS
from content.routes import SECTIONS

_BANK = Path(__file__).resolve().parents[1] / "content" / "quiz_bank"

# 导读里「第 N 章《书名》」＝ 只在指「本应用的某一章」时才这么写，而这种写法读者无处可对。
_CHAPTER_REF = re.compile(r"第\s*(?:[0-9]+|[零一二三四五六七八九十]+)\s*章\s*《")
# 延伸阅读的 how_to_use 里「本章《X》」，X 必须是本章主著作。
_LOCAL_CHAPTER_REF = re.compile(r"本章\s*《([^》]+)》")


def _walk_strings(obj, path=()):
    if isinstance(obj, dict):
        for k, v in obj.items():
            yield from _walk_strings(v, path + (str(k),))
    elif isinstance(obj, (list, tuple)):
        for i, v in enumerate(obj):
            yield from _walk_strings(v, path + (str(i),))
    elif isinstance(obj, str):
        yield "·".join(path), obj


def _local_work_by_section() -> dict[str, str]:
    return {s["id"]: (s.get("local_work") or "") for s in SECTIONS}


@pytest.mark.parametrize("section_id", sorted(CHAPTER_GUIDES))
def test_guides_do_not_number_the_apps_own_chapters(section_id):
    """导读不许用「第 N 章《…》」指本应用的另一章（界面没有章节编号，数字只会指错）。"""
    for where, text in _walk_strings(CHAPTER_GUIDES[section_id], (section_id,)):
        m = _CHAPTER_REF.search(text)
        assert m is None, (
            f"{section_id} 的未读文案里还有「{m.group(0) if m else ''}」这种章节编号：{text[:60]}"
            " —— 界面不显示章节编号，请直接点书名"
        )


def test_extension_how_to_use_points_at_the_right_chapter():
    """延伸阅读写「本章《X》」时，X 必须是本章主著作，不能串到别的书上去。"""
    work = _local_work_by_section()
    bad = []
    for section_id, entries in READING_EXTENSIONS.items():
        want = work.get(section_id, "")
        if not want:
            continue
        for e in entries:
            text = e.get("how_to_use") or ""
            if not isinstance(text, str):
                continue
            for m in _LOCAL_CHAPTER_REF.finditer(text):
                got = m.group(1)
                if got in want or want in got or got[:6] in want:
                    continue
                bad.append(f"{section_id}（本章是《{want}》）写了「本章《{got}》」：{e.get('title', '')[:30]}")
    assert not bad, "延伸阅读的「本章」指错了书：\n" + "\n".join(bad)


def test_quote_bank_has_no_byte_identical_stems():
    """同一份题库里不许有两条题干逐字相同（跨路线复制粘贴的痕迹）。"""
    by_stem = defaultdict(list)
    for path in sorted(_BANK.glob("*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        for item in data["items"]:
            by_stem[item["stem"]].append(item["id"])
    dup = {k: v for k, v in by_stem.items() if len(v) > 1}
    assert not dup, "题干完全重复：\n" + "\n".join(f"{v} | {k[:60]}" for k, v in dup.items())


def test_shared_work_chapters_still_ask_different_questions():
    """共用同一部著作的两章（如 sec_A_05 / sec_C_01 共用《哥达纲领批判》），题目也要分开。"""
    by_work = defaultdict(list)
    for s in SECTIONS:
        by_work[s.get("local_work") or ""].append(s["id"])
    shared = {w: ids for w, ids in by_work.items() if w and len(ids) > 1}
    # 这些是「同一部书排在不同路线」的正常情况；要保证的是两章的题干不逐字相同，
    # 上面 test_quote_bank_has_no_byte_identical_stems 已全局覆盖，这里只留一条回归线索。
    assert "哥达纲领批判" in shared, "共用著作清单变了？先看一眼是不是章节被挪动了"


def test_capital_examples_survive_the_narrowing():
    """反向校验：门禁不能把「原著自己的章」也一起禁掉。

    《中国革命和中国共产党》的推荐条目写「第一章《中国社会》」，说的是那本书自己的章，
    是对的 —— 这条必须仍然允许存在，否则上面那条正则就写宽了。
    """
    texts = [t for _, t in _walk_strings(READING_EXTENSIONS, ())]
    assert any("第一章《中国社会》" in t for t in texts), (
        "延伸阅读里《中国革命和中国共产党》原著章名的写法被误删了"
    )
