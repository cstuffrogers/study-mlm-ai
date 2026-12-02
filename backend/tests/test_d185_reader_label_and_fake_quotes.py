"""D185 —— 「打开后可搜索『第X章』定位」承诺了一个不存在的按钮 + 导读术语引号。

用户接着问「还有没有其他问题」，复查出四类：

1. **提示文案承诺了没有的功能**。延伸阅读卡片写「打开后按小标题或搜索定位」，
   可原文阅读器从来就没有全文搜索（`work_reader_screen.dart` 里连 search 都没有）。
   读者照着提示去找搜索框，必然找不到 → 改写提示，只承诺「逐段往后翻」。
2. **导读里把术语当原话加了引号**（『哲学基本问题』『劳动二重性』『教条主义』
   『四个特征』『实践—认识—再实践』…）。读者按引号去原文里搜，一句也搜不到。
   与 D184 同一口径：术语/概括不加引号，真引原话用原文措辞。
3. **两道题的引文与原文有出入**：
   - `q_changeworld_text` 少了「而」（原文「…解释 世界，而问题在于 改变 世界」）；
   - `q_a13_6` 把译文里的「党底世界观」写成了「党的世界观」。
4. **延伸阅读标题给章节起的名字不是原书小标题**：`第二章「哲学基本问题」`
   （原书标准作「哲学的基本问题」、且该节选本无小标题）、
   `第一章「费尔巴哈」`（同一本无小标题）、`第七章「…‘二七’惨杀」`（原文用全角“二七”）。
   标题里的「」是引用标记，引的必须是书上真实印着的字。

另外顺手修掉一处**串味**：`REWRITE_FIXES` 的键用的是标题前缀 `《资本论》第一卷`，
把「第十一至十三章」那条的 intro 也改写成了「第二版跋」里那句话，两条同时显示同一段引文。
"""

from __future__ import annotations

import json
import re
from pathlib import Path

import pytest

from content.chapter_content import CHAPTER_GUIDES, guide_for
from content.reading_extensions import READING_EXTENSIONS
from services import content_provider as cp

pytestmark = pytest.mark.anyio

_BACKEND = Path(__file__).resolve().parents[1]
_PUNCT = re.compile(r"[^0-9A-Za-z\u4e00-\u9fff]+")
_FOOTNOTE = re.compile(r"[〔［\[][0-9０-９\s]*[〕］\]]")
_QUOTE = re.compile(r"[「『“\"]([^」』”\"]{4,})[」』”\"]")


def _norm(s: str) -> str:
    return _PUNCT.sub("", _FOOTNOTE.sub("", s or ""))


CHAPTER_GUIDE_IDS = tuple(CHAPTER_GUIDES)


def _quiz_items() -> list[dict]:
    items: list[dict] = []
    for f in sorted((_BACKEND / "content" / "quiz_bank").glob("*.json")):
        items.extend(json.loads(f.read_text(encoding="utf-8"))["items"])
    return items


def _quiz(item_id: str) -> dict:
    for it in _quiz_items():
        if it["id"] == item_id:
            return it
    raise AssertionError(f"题库里没有 {item_id}")


# ── 1. 提示文案不许承诺没有的功能 ────────────────────────────────────────
def test_reader_has_no_search_so_hints_must_not_promise_it():
    reader = (_BACKEND.parent / "frontend" / "lib" / "screens" /
              "work_reader_screen.dart").read_text(encoding="utf-8")
    assert "Search" not in reader and "搜索" not in reader, (
        "阅读器一旦真的加了搜索，这条门禁的假设就变了：请同时恢复提示里的「搜索定位」"
    )

    hint = (_BACKEND.parent / "frontend" / "lib" / "utils" /
            "extension_hint.dart").read_text(encoding="utf-8")
    # 注释里可以提「没有搜索」，但对读者说的话（字符串字面量）里不许出现。
    for line in hint.splitlines():
        code = line.strip()
        if code.startswith("//") or code.startswith("///"):
            continue
        assert "搜索" not in code, f"提示文案又承诺了搜索：{code}"


# ── 2. 导读里的术语不再加引号 ───────────────────────────────────────────
_DEQUOTED_TERMS = [
    "哲学基本问题",
    "劳动二重性",
    "教条主义",
    "多数人的意见",
    "实践标准",
    "普及与提高",
    "四个特征",
    "实践—认识—再实践",
    "一切联合",
    "一切斗争",
]


def test_guide_terms_are_not_dressed_up_as_quotes():
    src = (_BACKEND / "content" / "chapter_content.py").read_text(encoding="utf-8")
    for term in _DEQUOTED_TERMS:
        for left, right in (("『", "』"), ("「", "」")):
            assert f"{left}{term}{right}" not in src, (
                f"导读里又把术语「{term}」当原话加引号了"
            )


def test_guide_still_keeps_real_quotes():
    """去引号的只有术语；真原话（可在馆藏原文里搜到）必须保留。"""
    g = guide_for("sec_A_03") or {}
    blob = json.dumps(g, ensure_ascii=False)
    assert "『真理的标准只能是社会的实践』" in blob
    _quote_must_be_in("真理的标准只能是社会的实践", "实践论")


# ── 3. 两道题的引文回到原文措辞 ─────────────────────────────────────────
def _quote_must_be_in(quote: str, work: str) -> None:
    corpus = [_norm(c.get("text") or "") for c in cp.reading_chunks(work)]
    assert any(_norm(quote) in t for t in corpus), f"《{work}》原文里搜不到：{quote}"


def test_q_changeworld_text_quote_matches_the_thesis():
    stem = _quiz("q_changeworld_text")["stem"]
    quote = _QUOTE.search(stem)
    assert quote, "题干里的引文不见了"
    assert "而问题在于" in quote.group(1), "引自《提纲》第十条时漏了「而」"
    _quote_must_be_in(quote.group(1), "关于费尔巴哈的提纲")


def test_q_a13_6_quote_keeps_the_old_translation():
    exp = _quiz("q_a13_6")["explanation"]
    quote = _QUOTE.search(exp)
    assert quote
    assert "党底世界观" in quote.group(1), "1930 年代译本用的是「党底世界观」，别改成「党的」"
    _quote_must_be_in(quote.group(1), "辩证唯物主义和历史唯物主义")


# ── 4. 标题里引的章名必须是书上印着的字 ─────────────────────────────────
_CHAPTER_QUOTE = re.compile(r"第[一二三四五六七八九十\d]+章[^「」]{0,4}「([^」]{2,40})」")


def test_extension_title_chapter_names_are_verbatim():
    bad: list[str] = []
    for sid, exts in READING_EXTENSIONS.items():
        for ext in exts:
            work = ext.get("local_work")
            if not work:
                continue
            heads = "\n".join(
                c.get("source_location") or "" for c in cp.reading_chunks(work)
            )
            for m in _CHAPTER_QUOTE.finditer(ext.get("title", "")):
                if m.group(1) not in heads:
                    bad.append(f"[{sid}] {ext['title'][:46]} → 「{m.group(1)}」")
    assert not bad, "标题里的章名在原文里找不到：\n" + "\n".join(bad)


# ── 5. 同一章内两条条目不许显示同一段 intro ──────────────────────────────
def test_entries_in_one_section_do_not_share_the_same_intro():
    dup: list[str] = []
    for sid, exts in READING_EXTENSIONS.items():
        seen: dict[str, str] = {}
        for ext in exts:
            key = _norm(ext.get("intro") or "")
            if len(key) < 30:
                continue
            if key in seen:
                dup.append(f"[{sid}] {seen[key][:22]} ≡ {ext['title'][:22]}")
            seen[key] = ext["title"]
    assert not dup, "两条条目用了同一段导读：\n" + "\n".join(dup)


def test_capital_volume_one_entries_have_their_own_intro():
    exts = {e["title"][:24]: e for e in READING_EXTENSIONS["sec_A_08"]}
    post = next(e for t, e in exts.items() if "跋" in t)
    ch11 = next(e for t, e in exts.items() if "第十一" in t)
    assert _norm(post["intro"]) != _norm(ch11["intro"]), (
        "「第二版跋」那条的引文又串到「第十一至十三章」那条上了"
    )


# ── 6. 导读与题库里的引号，逐条按「全库能不能搜到」核 ───────────────────
_CORPUS_CACHE: dict[str, list[str]] = {}


def _flat_corpus() -> list[str]:
    if not _CORPUS_CACHE:
        _CORPUS_CACHE["all"] = [
            _norm(c.get("text") or "") for w in cp.works() for c in cp.reading_chunks(w)
        ]
    return _CORPUS_CACHE["all"]


_ELLIPSIS = re.compile(r"…+|\.{3,}")

# 「查看原文」是按钮名字，不是原著里的话
_UI_LABELS = frozenset({"查看原文"})


def _quote_found(quote: str) -> bool:
    parts = [_norm(p) for p in _ELLIPSIS.split(quote) if _norm(p)]
    if not parts:
        return True
    flat = _flat_corpus()
    return all(any(p in t for t in flat) for p in parts)


def _walk_strings(obj, path: list[str], out: list[tuple[str, str]]) -> None:
    if isinstance(obj, dict):
        for k, v in obj.items():
            _walk_strings(v, path + [k], out)
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            _walk_strings(v, path + [str(i)], out)
    elif isinstance(obj, str):
        out.append(("·".join(path), obj))


def test_guide_quotes_all_exist_in_the_library():
    bad: list[str] = []
    for sids in (CHAPTER_GUIDE_IDS,):
        for sid in sids:
            rows: list[tuple[str, str]] = []
            _walk_strings(guide_for(sid) or {}, [sid], rows)
            for path, s in rows:
                for m in _QUOTE.finditer(s):
                    q = m.group(1)
                    if q in _UI_LABELS:
                        continue
                    if not _quote_found(q):
                        bad.append(f"{path} → 「{q[:36]}」")
    assert not bad, "导读里的引号在全库原文里搜不到：\n" + "\n".join(bad)


# 引文口径（D185）：整句 ≥18 字、每段 ≥8 字才算「引用原话」。
# 阈值再放宽会把知识点名（如「唯物论与唯心论两大阵营」）当成引文，噪声比信号多。
# `q_app_practice` 引的是题目自己编的“某同学说……”错例，不是原著原话。
_QUOTE_MIN_TOTAL = 18
_QUOTE_MIN_PART = 8
_NOT_ORIGINAL_QUOTES = frozenset({"q_app_practice"})


def test_quiz_long_quotes_exist_in_the_library():
    bad: list[str] = []
    for it in _quiz_items():
        if it["id"] in _NOT_ORIGINAL_QUOTES:
            continue
        for key, val in it.items():
            if not isinstance(val, str):
                continue
            for m in _QUOTE.finditer(val):
                parts = [_norm(p) for p in _ELLIPSIS.split(m.group(1)) if _norm(p)]
                if not parts or len("".join(parts)) < _QUOTE_MIN_TOTAL:
                    continue
                if not all(len(p) >= _QUOTE_MIN_PART for p in parts):
                    continue
                if not all(any(p in t for t in _flat_corpus()) for p in parts):
                    bad.append(f"{it['id']}.{key} → 「{m.group(1)[:36]}」")
    assert not bad, "题库里的长引文在原文里搜不到：\n" + "\n".join(bad)
