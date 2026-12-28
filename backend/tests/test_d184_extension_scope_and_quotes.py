"""D184 —— 延伸阅读「点开却是整本书」+ 引号里搜不到的引文。

用户实报两组问题：

1. **条目标明读第几章，点开却是整本书**。《国家与革命》第五章 → 446 片全本；
   《资本论》第十一至十三章 → 1221 片；《1857-1858 年经济学手稿》只读导言第 3 节
   → 1154 片。读者要自己在几十万字里找那一章。
2. **引号里的话在本馆原文里搜不到**（「国家是阶级矛盾不可调和的产物」这类）。
   查下来多数是**术语/概括被加了引号**，不是伪造引文，但读者按引号去搜必然搜不到。

修法（不动正文一字）：

- 标题里写着「第 X 章 / 第十一至十三章 / 序言及第一章」时，解析成真实分片区间
  一起下发（`scope`），前端点「阅读原文」只翻那几章。解析不出（原书没有章标题、
  同名章标题出现两次）就退回整本 —— 裁错比不裁更糟。
- 术语与概括一律去引号；真要引原话就用原文措辞。
"""  # noqa: RUF002

from __future__ import annotations

import re

import pytest

from content.reading_extensions import READING_EXTENSIONS
from content.section_scopes import resolve_title_scope, title_chapters
from content.source_links import _work_index, extensions_payload
from services import content_provider as cp

pytestmark = pytest.mark.anyio

# ── 引文核对：只比「字」和「数字」，剥掉标点与脚注锚点 ───────────────────
_PUNCT = re.compile(r"[^0-9A-Za-z\u4e00-\u9fff]+")
_FOOTNOTE = re.compile(r"[〔［\[][0-9０-９\s]*[〕］\]]")
_QUOTE = re.compile(r"[「『“\"]([^」』”\"]{4,})[」』”\"]")
_ELLIPSIS = re.compile(r"…+|\.{3,}")

# 书名简称 → 本馆书名（只在「句子已经点名了这本书」时用来放行跨书引文）
_ALIASES = {
    "提纲": "关于费尔巴哈的提纲",
    "宣言": "共产党宣言",
    "内战": "法兰西内战",
    "国家与革命": "国家与革命",
}


def _norm(s: str) -> str:
    return _PUNCT.sub("", _FOOTNOTE.sub("", s or ""))


def _corpus() -> dict[str, list[str]]:
    return {w: [_norm(c.get("text") or "") for c in cp.reading_chunks(w)]
            for w in cp.works()}


def _contained(quote: str, corpus: list[str]) -> bool:
    parts = [_norm(p) for p in _ELLIPSIS.split(quote) if _norm(p)]
    if not parts:
        return True
    return all(any(p in t for t in corpus) for p in parts)


def _named_works(window: str, works: list[str]) -> list[str]:
    out = []
    low = _norm(window)
    for w in works:
        key = _norm(w)
        if key and key[:6] and key[:6] in low:
            out.append(w)
    for short, full in _ALIASES.items():
        if short in low and full in works:
            out.append(full)
    return out


def _entries():
    for sid, items in READING_EXTENSIONS.items():
        for e in items:
            yield sid, e


def _entry_body(e: dict) -> str:
    return " ".join(str(p) for p in (e.get("points") or [])) + " " + str(
        e.get("intro") or ""
    )


# ── ① 引号里的话必须真在本馆原文里（本条的原文，或被点名的另一本书）──────
def test_every_quoted_phrase_is_findable_in_the_library():
    corpus = _corpus()
    works = list(corpus)
    bad: list[str] = []
    for sid, e in _entries():
        work = (e.get("local_work") or "").strip()
        body = _entry_body(e)
        for m in _QUOTE.finditer(body):
            quote = m.group(1)
            if _contained(quote, corpus.get(work, [])):
                continue
            # 句子已经点了别的书名、且引文确实在那本书里 → 合规（不是伪造）
            window = body[max(0, m.start() - 140):m.end() + 80]
            if any(_contained(quote, corpus[w]) for w in _named_works(window, works)
                   if w != work):
                continue
            bad.append(f"{sid} | 《{e.get('title', '')[:24]}》 | {work} | 「{quote}」")
    assert not bad, "引文在本馆原文里找不到：\n" + "\n".join(bad)


def test_terms_are_not_dressed_up_as_quotations():
    """术语/概括不加引号 —— 这条盯的是用户实报的那批原话，别改回去。"""
    forbidden = [
        "「国家是阶级矛盾不可调和的产物」",
        "「实践是检验真理的标准」",
        "「农村包围城市」",
        "「半殖民地半封建」",
        "「又联合又斗争」",
        "「超帝国主义论」",
        "「谁战胜谁」",
        "「群众路线」",
        "「民主集中制」",
        "「异化劳动」",
        "「历史部分」",
        "「组织革命」",
        "「正—反—合」",
        "「一元论历史观」",
        "「公平分配」",
        "「矛盾特殊性」",
        "「绝对必需」",
        "「穷棒子社」",
        "「为什么人的问题」",
        "「全民政治」",
    ]
    text = "\n".join(_entry_body(e) for _, e in _entries())
    hit = [q for q in forbidden if q in text]
    assert not hit, f"这些术语又被加回引号了：{hit}"


# ── ② 标题里的章号能解析成真实分片区间 ────────────────────────────────
def test_title_chapter_parser():
    assert title_chapters("《国家与革命》第五章（国家消亡的经济基础）") == ["第五章"]
    assert title_chapters("《资本论》第一卷 第十一至十三章") == [
        "第十一章", "第十二章", "第十三章"]
    assert title_chapters("第一卷 第一、二章") == ["第一章", "第二章"]
    assert title_chapters("《国家与革命》序言及第一章") == ["第一章", "__intro__"]
    assert title_chapters("《共产党宣言》1888 年英文版序言") == ["__intro__"]
    assert title_chapters("《法兰西内战》") == []


def _scope_of(section_id: str, title_part: str) -> dict | None:
    for e in extensions_payload(section_id):
        if title_part in (e.get("title") or ""):
            return e.get("scope")
    raise AssertionError(f"{section_id} 里找不到标题含「{title_part}」的条目")


@pytest.mark.parametrize(
    "section_id,title_part,chunks,first,last",
    [
        ("sec_C_01", "国家与革命》第五章", 78, "CH-GJGM-302", "CH-GJGM-379"),
        ("sec_C_06", "国家与革命》第一章", 55, "CH-GJGM-008", "CH-GJGM-062"),
        ("sec_A_09", "国家与革命》第三章", 84, "CH-GJGM-117", "CH-GJGM-200"),
        ("sec_B_06", "国家与革命》序言及第一章", 62, "CH-GJGM-001", "CH-GJGM-062"),
        ("sec_A_08", "资本论》第一卷 第十一至十三章",
         394, "CH-ZBL-475", "CH-ZBL-868"),
        ("sec_A_01", "唯物主义和经验批判主义》第二章",
         143, "CH-WP-205", "CH-WP-347"),
        # D299：艾思奇教科书在 sec_A_10 / sec_A_15 的延伸阅读按相关章取范围
        # （第十一至十三章那类写法），不再让读者点进 468 片整本。
        ("sec_A_10", "第七章 唯物辩证法的基本范畴",
         27, "CH-DZJX-169", "CH-DZJX-195"),
        ("sec_A_15", "第八章 认识和实践、第九章 真理",
         62, "CH-DZJX-196", "CH-DZJX-257"),
        # D300：无章标题/同名章标题/大整本条目改走显式分片区间（EXTENSION_EXCERPTS）。
        ("sec_A_08", "第二版跋", 33, "CH-ZBL-1300", "CH-ZBL-1332"),
        ("sec_A_08", "1857-1858", 196, "CH-DG-048", "CH-DG-243"),
        ("sec_B_08", "怎么办", 114, "CH-ZMB-001", "CH-ZMB-114"),
        ("sec_B_08", "中国职工运动简史", 75, "CH-ZGYD-045", "CH-ZGYD-119"),
        ("sec_A_00", "费尔巴哈", 24, "CH-FEBH-025", "CH-FEBH-048"),
        ("sec_C_01", "读苏联", 126, "CH-DJKS-075", "CH-DJKS-200"),
        ("sec_A_13", "辩证唯物主义 历史唯物主义",
         43, "CH-DZJX-082", "CH-DZJX-124"),
        ("sec_A_10", "《哲学笔记》", 76, "CH-ZXBJ-005", "CH-ZXBJ-080"),
        ("sec_A_04", "唯物主义和经验批判主义",
         128, "CH-WP-205", "CH-WP-332"),
        ("sec_B_00", "唯物主义和经验批判主义",
         11, "CH-WP-322", "CH-WP-332"),
        # D301：第 1 批大体量延伸阅读按 how_to_use 收敛到对应篇/章。
        ("sec_A_08", "资本论》第二卷",
         498, "CH-ZBL2-090", "CH-ZBL2-587"),
        ("sec_A_08", "资本论》第三卷",
         179, "CH-ZBL3-063", "CH-ZBL3-241"),
        ("sec_A_08", "剩余价值理论",
         598, "CH-SYZ-181", "CH-SYZ-778"),
        ("sec_A_14", "论一元论历史观的发展",
         347, "CH-YYL-151", "CH-YYL-497"),
    ],
)
def test_scoped_entries_point_into_the_real_chapter(section_id, title_part,
                                                    chunks, first, last):
    scope = _scope_of(section_id, title_part)
    assert scope is not None, f"{title_part} 没解析出范围（用户点开还是整本）"
    assert scope["chunk_count"] == chunks
    assert scope["first_chunk_id"] == first
    assert scope["last_chunk_id"] == last
    assert scope["label"].strip()


def test_scope_slice_matches_the_promised_range():
    """范围给的是首尾 id + 章标题：前端按 id 切出来的段数必须与 chunk_count 一致。"""
    for sid in ("sec_C_01", "sec_A_08", "sec_B_06", "sec_A_01", "sec_A_09",
                "sec_C_06", "sec_A_10", "sec_A_15", "sec_A_00", "sec_A_04",
                "sec_A_13", "sec_B_00", "sec_B_08", "sec_A_14"):
        for e in extensions_payload(sid):
            scope = e.get("scope")
            if not scope:
                continue
            work = e["local_work"]
            ids = [c["id"] for c in cp.reading_chunks(work)]
            assert scope["first_chunk_id"] in ids
            assert scope["last_chunk_id"] in ids
            a = ids.index(scope["first_chunk_id"])
            b = ids.index(scope["last_chunk_id"])
            assert a <= b
            assert b - a + 1 == scope["chunk_count"]
            # 拿到的一片必须真的属于这一章（序言段除外：它没有章标题）
            head = cp.get_chunk(scope["first_chunk_id"]) or {}
            loc = (head.get("source_location") or "")
            titled = any(loc.startswith(p) for p in scope["chapters"])
            # 序言/导言段没有章标题，source_location 只是「第 N 段」
            untitled = re.fullmatch(r"第\d+段", loc.strip()) is not None
            # 显式分片区间（EXTENSION_EXCERPTS）不按章标题取，chapters 为空
            explicit_excerpt = not scope["chapters"]
            assert titled or untitled or explicit_excerpt or loc.strip() == ""
            assert scope["chunk_count"] < len(ids), (
                f"{work} 的范围等于整本，不该下发")


def test_philosophy_notes_card_opens_two_short_excerpts_not_whole_book():
    """D297 补：结集本《哲学笔记》300 段无章标题，但条目名点的是其中摘要，
    不能把 13.6 万字的整本丢给读者；两条各取相关节选（8 + 11 段）。"""
    items = [e for e in extensions_payload("sec_A_15")
             if "哲学笔记" in (e.get("title") or "")]
    assert len(items) == 2
    got = sorted((e["scope"]["first_chunk_id"], e["scope"]["last_chunk_id"],
                  e["scope"]["chunk_count"]) for e in items)
    assert got == [
        ("CH-ZXBJ-053", "CH-ZXBJ-063", 11),
        ("CH-ZXBJ-097", "CH-ZXBJ-104", 8),
    ]
    for e in items:
        assert e["local_work"] == "哲学笔记"
        assert e["scope"]["chunk_count"] < e["local_work_chunks"]
        assert e["scope"]["label"].strip()
        assert "excerpt" not in e


def test_ambiguous_chapter_title_uses_explicit_excerpt():
    """《中国职工运动简史》里「第七章」出现两次（正文 + 附录章程），解析标题时
    不猜（见上一测试）；该条目改由 EXTENSION_EXCERPTS 显式给分片区间。"""
    items = extensions_payload("sec_B_08")
    hit = [e for e in items if "中国职工运动简史" in (e.get("title") or "")]
    assert hit, "sec_B_08 应有《中国职工运动简史》条目"
    assert resolve_title_scope(
        hit[0]["title"], hit[0]["local_work"], _work_index(hit[0]["local_work"])
    ) is None
    scope = hit[0].get("scope")
    assert scope is not None
    assert scope["first_chunk_id"] == "CH-ZGYD-045"
    assert scope["last_chunk_id"] == "CH-ZGYD-119"
    assert scope["chunk_count"] == 75


def test_books_without_chapter_titles_stay_whole():
    """《1857-1858 年经济学手稿（大纲）》1154 片、分片里只有「第 N 段」——
    没有章标题可依，一律整本 + 定位提示，不许瞎猜。"""
    index = _work_index("1857-1858年经济学手稿（大纲）")
    assert resolve_title_scope("《大纲》导言第 3 节", "1857-1858年经济学手稿（大纲）",
                               index) is None
    assert resolve_title_scope("《国家与革命》第五章", "国家与革命",
                               _work_index("国家与革命")) is not None


def test_no_scope_for_tiny_or_missing_works():
    for sid in READING_EXTENSIONS:
        for e in extensions_payload(sid):
            if not e.get("has_local_text"):
                assert e.get("scope") is None


def test_entries_naming_a_chapter_always_get_a_hint():
    """标题里写了「第 X 章」却没有范围的条目（节选本原文无章标题），
    必须给定位提示——否则用户只看到「整本 173 段」的规模提示，还是得自己找。"""
    locates: list[tuple[str, str, str]] = []
    scopes = 0
    for sid in READING_EXTENSIONS:
        for e in extensions_payload(sid):
            named = [c for c in title_chapters(e.get("title") or "")
                     if c != "__intro__"]
            if e.get("scope"):
                scopes += 1
                continue
            if named and e.get("has_local_text"):
                assert e.get("locate_hint"), (
                    f"{sid} 《{e['title'][:24]}》点了章节却没有定位提示")
                locates.append((sid, e["title"], e["locate_hint"]))
    assert scopes >= 20, f"能解析出范围的条目不该变少（现在 {scopes}）"
    assert len(locates) <= 10, f"退化成提示的条目太多了：{len(locates)}"
    # D300：中职史/费尔巴哈等标题点了章号的条目已改为显式分片范围，不再退化提示；
    # 其余确实没有章结构的条目仍必须给出可搜的章号。
    assert any(h == "第二章" for sid, _, h in locates if sid == "sec_A_08")
    assert any(h == "第一章" for sid, _, h in locates if sid == "sec_A_14")
