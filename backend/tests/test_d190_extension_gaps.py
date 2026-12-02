"""D190：按实际需要补延伸阅读，并给「补」这件事装上不会撒谎的门。

D190 只补了三章（`sec_A_02` / `sec_C_00` / `sec_C_05`），理由是这三章是
「真缺一环」而不是「条数少」——用户口径是「没有强制要求，按实际情况补充」，
所以本文件**不设「每章至少 N 条」的硬线**，只守下面四条：

1. 补的条目必须真的在读者看得到的列表里（`READING_EXTENSIONS` 合并生效）；
2. 每条 `local_work` 必须在本馆书库里（否则「阅读原文」开空白页）；
3. 条目标题不许出现双层书名号（`《《…》》`）——这是渲染/数据双层包裹的典型事故；
4. `caution` 里不许出现**无据的版本断言**：`sources/texts/SOURCE_MANIFEST.md`
   逐个著作记了来源与卷次，manifest 没记的卷次就不能写在读者面前的卡片上。
"""
from __future__ import annotations

import pathlib
import re

from content import reading_extensions_d190 as d190
from content.reading_extensions import extensions_for
from content.routes import SECTIONS

_ROOT = pathlib.Path(__file__).resolve().parents[2]
_MANIFEST = (_ROOT / "sources" / "texts" / "SOURCE_MANIFEST.md").read_text(encoding="utf-8")
# 只管「全集 / 文集 / 选集 / 文稿」这类有权威卷次体系的书：写错卷次就是硬错。
# 期刊（周报 / 杂志 / 日报）的卷号期号多来自镜像页面的篇首出处行，manifest 不记，不做强制对账。
_VOL_CLAIM = re.compile(
    r"据\s*《[^》]{0,12}(?:全集|文集|选集|文稿)[^》]{0,12}》\s*第\s*[一二三四五六七八九十0-9]+\s*[卷册]")
_VOL = re.compile(r"第\s*[一二三四五六七八九十0-9]+\s*[卷册]")
_CLEAN = re.compile(r"[？?！!（）()「」『』《》“”\s]")


def _manifest_block(work: str, lines: list[str]) -> str:
    """该著作在 manifest 里的所有记载行。

    manifest 的附录表格列序是「来源页 | 文件名 | 字数 | 出处说明」，著作名常以
    `1-怎样做一个共产党员.txt` 这种形式出现（带序号前缀、不带问号），所以要拿
    去掉标点后的主千去比，不能拿带问号的原串直接比。
    """
    stem = _CLEAN.sub("", work)
    if not stem:
        return ""
    return "\n".join(ln for ln in lines if stem in _CLEAN.sub("", ln))


def _entries(section_id: str) -> list[dict]:
    return extensions_for(section_id)


def test_d190_entries_are_registered_in_the_live_list():
    """补的条目要真出现在章节列表里，而不是只躺在 d190 模块里。"""
    for sid, items in d190.D190_EXTENSIONS.items():
        live = _entries(sid)
        titles = {(e.get("title") or "") for e in live}
        for item in items:
            assert item["title"] in titles, f"{sid} 少了 {item['title']}"


def test_d190_three_gaps_are_filled():
    """三处「真缺一环」的章节各补到 3 条。不追求更多，只守住不再回落。"""
    for sid in ("sec_A_02", "sec_C_00", "sec_C_05"):
        n = len(_entries(sid))
        assert n >= 3, f"{sid} 只有 {n} 条延伸阅读，D190 补的那一环又丢了"


def test_d190_local_work_is_in_the_library():
    """`local_work` 必须能打开——书库里没有这本书，卡片上的「阅读原文」就是死链。"""
    from services import content_provider as cp

    available = set(cp.works())
    for sec in SECTIONS:
        for ext in _entries(sec["id"]):
            work = (ext.get("local_work") or "").strip()
            if not work:
                continue  # 无本地正文的经典条目按设计只给导读
            assert work in available, f"{sec['id']} 的「{ext.get('title')}」指向书库外的 {work}"


def test_extension_title_has_no_double_book_title():
    """标题里不许套两层书名号——数据里多包一层，界面上就是《《…》》。"""
    for sec in SECTIONS:
        for ext in _entries(sec["id"]):
            title = (ext.get("title") or "")
            assert "《《" not in title and "》》" not in title, f"{sec['id']} 标题双层书名号：{title}"
            assert title.count("《") == title.count("》"), f"{sec['id']} 书名号不配对：{title}"


def test_caution_volume_claims_are_backed_by_the_manifest():
    """`caution` 里「据《…》第 N 卷」必须有据：manifest 里该著作的记载要提到这个卷次。

    本馆 `sources/texts/*.txt` 按设计只留正文、不留版本行，所以版本只能来自
    `SOURCE_MANIFEST.md`。manifest 没记卷次的著作（如《实践论》《改造我们的学习》），
    卡片上就只写「照录镜像原文」，不替它认一门卷次。
    """
    lines = _MANIFEST.splitlines()
    for sec in SECTIONS:
        for ext in _entries(sec["id"]):
            caution = (ext.get("caution") or "")
            work = (ext.get("local_work") or "")
            for m in _VOL_CLAIM.finditer(caution):
                claim = m.group(0).replace(" ", "")
                book = re.search(r"《([^》]{3,30})》", claim)
                vol = re.search(r"第\s*([一二三四五六七八九十0-9]+)\s*[卷册]", claim)
                block = _manifest_block(work, lines)
                assert block, f"{sec['id']}「{ext.get('title')}」的 {work} 在 manifest 里没有记载"
                # 记载里出现「第 N 卷」= 有据；只有书名没卷次 = 无据。
                has_vol = _VOL.search(block) is not None
                assert book and vol and has_vol, (
                    f"{sec['id']}「{ext.get('title')}」的版本断言「{claim}」在 manifest 里查不到卷次")
