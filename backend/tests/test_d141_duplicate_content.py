"""D141：正文「同书重出」清理 的门禁测试

对应 `sources/texts/SOURCE_MANIFEST.md` 附录二十六。实报：路线 A 第二章
「马克思本人登场：实践与新唯物主义」的原文视图里，《提纲》十一条讲了**两遍**；
顺着查下去，另外几部书的注释/结论整段重排（《唯物主义和经验批判主义》同一批
注释在第五、六章各印一遍，共 34 组重复）。

两类病因、两种处置：
  A. **同一部书被塞了两个译本** —— `sources/texts/0-关于费尔巴哈的提纲.txt` 里
     1888 年通行本十一条之后，紧接着全集编者附译的 1845 年手稿本十一条。
     → 手稿本切到附档 `0-关于费尔巴哈的提纲（1845年原稿）.txt`，**不注册进 BOOKS**
     （D131 已把库内十一条统一到通行本；两个译本并存正是重复的来源）。
     另：`theses_annotations` 的人工四层分片里 layer=1 存的是同一条条文，
     与原文文件 CH-MLTH-001…011 逐字相同 → 打 `reading_hidden` 标，
     「原文」视图只列一份（检索/溯源/引文照旧可用）。
  B. **镜像网页沿页重复输出** —— 注释块、结论段在相邻页各排一次。
     → `scripts/import_mirror.py::dedupe_mirror_dups()` 段落级精确去重
     （归一化后与前面某段完全相同才删，且只删后出现的那份；一字不删地留首现）。
     只对 3 部生效，`DEDUPE_KEEP` 是「允许重复」的白名单（算式行、目录小标题）。

本测试锁死：去重范围 = 这 3 部；删掉的每段都确有孪生段（不是真丢正文）；
产物可由 `import_mirror` 逐字节复现；库内《提纲》只剩一个译本、十一条各一份。
"""
from __future__ import annotations

import importlib.util
import re
from pathlib import Path

import pytest

from content.book_chunks import BOOKS, all_book_chunks

BASE = Path(__file__).resolve().parents[1]
ROOT = BASE.parent
TEXTS = ROOT / "sources" / "texts"
PRE_DEDUP = ROOT / "sources" / "_backup_d141_predup"
PRE_SPLIT = ROOT / "sources" / "_backup_d141_presplit"

DEDUPE_FILES = (
    "3-唯物主义和经验批判主义.txt",
    "4-剩余价值理论节选.txt",
    "4-资本论第三卷.txt",
)
# 去重前后段数差（逐部锁死；改口径必须同步改这里并写进 SOURCE_MANIFEST）
EXPECTED_REMOVED = {
    "3-唯物主义和经验批判主义.txt": 43,
    "4-剩余价值理论节选.txt": 4,
    "4-资本论第三卷.txt": 1,
}

THESES_MAIN = "0-关于费尔巴哈的提纲.txt"
THESES_DRAFT = "0-关于费尔巴哈的提纲（1845年原稿）.txt"
THESES_WORK = "关于费尔巴哈的提纲"

# 1845 年手稿本译本的特征词（通行本里没有），用来确认它真的不在正文里了
DRAFT_MARKERS = ("费尔巴哈啥", "而喜欢 直观", "全部社会生活")

_NORM = re.compile(r"[^0-9A-Za-z\u4e00-\u9fff]+")


def _key(p: str) -> str:
    return _NORM.sub("", p)


def _paras(text: str) -> list[str]:
    return [p for p in text.split("\n\n") if _key(p)]


def _load_import_module():
    p = ROOT / "scripts" / "import_mirror.py"
    spec = importlib.util.spec_from_file_location("import_mirror_d141", p)
    mod = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(mod)
    return mod


def _spec(mod, file: str) -> dict:
    return next(s for s in mod.SPECS if s["file"] == file)


# ---------------------------------------------------------------- 口径（范围）
def test_d141_scope_is_locked():
    """去重只作用于这 3 部；附档只有《提纲》一个；白名单键都在范围内。"""
    mod = _load_import_module()
    assert set(mod.DEDUPE_FILES) == set(DEDUPE_FILES)
    assert set(mod.DEDUPE_KEEP) <= set(mod.DEDUPE_FILES)
    assert set(mod.DRAFT_SPLIT) == {THESES_MAIN}
    assert mod.DRAFT_APPENDIX == {THESES_MAIN: THESES_DRAFT}
    assert {p.name for p in PRE_DEDUP.glob("*.txt")} == set(DEDUPE_FILES)
    assert {p.name for p in PRE_SPLIT.glob("*.txt")} == {THESES_MAIN}
    # 附档不是「书」：不能在 BOOKS 里，否则又变成两个译本
    assert THESES_DRAFT not in {b["file"] for b in BOOKS}
    assert THESES_MAIN in {b["file"] for b in BOOKS}


# ------------------------------------------------------------ 去重（病因 B）
def test_d141_no_duplicate_paragraphs_left():
    """3 部书里不再有「归一化后相同」的段落（白名单除外）。"""
    mod = _load_import_module()
    for f in DEDUPE_FILES:
        text = (TEXTS / f).read_text(encoding="utf-8")
        keep = mod.DEDUPE_KEEP.get(f, ())
        seen: dict[str, str] = {}
        for p in _paras(text):
            k = _key(p)
            if len(k) < mod.DEDUPE_MIN_KEY:
                continue
            if p.startswith(keep):
                continue
            assert k not in seen, (
                f"{f} 仍有重复段落：\n  {seen[k][:60]}\n  {p[:60]}")
            seen[k] = p


def test_d141_removed_paragraphs_all_had_twins():
    """删掉的段数逐部对得上；且每段在现库文本里都还留着一模一样的一份。"""
    for f in DEDUPE_FILES:
        old = _paras((PRE_DEDUP / f).read_text(encoding="utf-8"))
        new = _paras((TEXTS / f).read_text(encoding="utf-8"))
        assert len(old) - len(new) == EXPECTED_REMOVED[f], f
        left = {}
        for p in new:
            left[_key(p)] = left.get(_key(p), 0) + 1
        lost = []
        for p in old:
            k = _key(p)
            if left.get(k):
                left[k] -= 1
            else:
                lost.append(p)
        # 归一化去重会连「全角/半角括弧不同」的同一条注文一起算重复，
        # 所以 lost 只允许是「首现仍在」的情形：即每个 lost 段都能在现库文本里
        # 找到归一化后相同的孪生段。
        new_keys = {_key(p) for p in new}
        bad = [p for p in lost if _key(p) not in new_keys]
        assert not bad, f"{f} 丢了没有孪生的正文段落: {bad[:2]}"


def test_d141_artifacts_are_reproducible():
    """现库文本可由镜像重新 build 出来（一字不差），附档亦然。"""
    mod = _load_import_module()
    for f in DEDUPE_FILES:
        text, _cn, appendix = mod.build_with_appendix(_spec(mod, f))
        assert appendix is None
        assert text == (TEXTS / f).read_text(encoding="utf-8"), \
            f"{f} 与脚本产物不一致（手改过？）"
    text, _cn, appendix = mod.build_with_appendix(_spec(mod, THESES_MAIN))
    assert text == (TEXTS / THESES_MAIN).read_text(encoding="utf-8")
    assert appendix is not None
    assert appendix == (TEXTS / THESES_DRAFT).read_text(encoding="utf-8")


# ------------------------------------------------------ 提纲（病因 A，两个译本）
def test_d141_theses_has_single_translation():
    """正文文件只剩 1888 年通行本；手稿本的特征词一个都不在正文里。"""
    main = (TEXTS / THESES_MAIN).read_text(encoding="utf-8")
    for m in DRAFT_MARKERS:
        assert m not in _key(main) and m not in main, f"正文里仍混着手稿本：{m}"
    # 通行本独有的字句仍在（十一是最后一条）
    assert "哲学家们只是用不同的方式 解释 世界" in main
    assert main.count("（一）") == 1, "正文里应只有一套（一）—（十一）"
    draft = (TEXTS / THESES_DRAFT).read_text(encoding="utf-8")
    assert any(m in draft for m in DRAFT_MARKERS), "附档没切到手稿本？"


def test_d141_theses_chunks_not_duplicated():
    """库内《提纲》：十一条各出现一次，工作分片里没有同文重复。"""
    chunks = [c for c in all_book_chunks() if c["source"] == THESES_WORK]
    assert chunks, "《提纲》分片丢失"
    ids = [c["id"] for c in chunks]
    assert ids == sorted(ids)
    assert ids[0] == "CH-MLTH-001"
    # D131 的 11 个锚点必须还在原处（001…011）
    assert all(f"CH-MLTH-{n:03d}" in ids for n in range(1, 12))
    seen = set()
    for c in chunks:
        k = _key(c["text"])
        assert k not in seen, f"《提纲》分片同文重复：{c['id']}"
        seen.add(k)


def test_d141_theses_l1_marked_reading_hidden():
    """人工四层分片的 layer=1 打标（与原文文件重了），L2-L4 不打。"""
    from content.theses_annotations import build_chunks

    l1 = [c for c in build_chunks() if c["layer"] == 1]
    assert len(l1) == 11
    assert all(c.get("reading_hidden") is True for c in l1)
    assert all(c.get("reading_hidden") is not True
               for c in build_chunks() if c["layer"] != 1)


# --------------------------------------------------- 分片级（用户看到的东西）
def test_d141_no_duplicate_chunk_in_watched_works():
    """用户能看到的原文分片里，《唯批》《提纲》不再有整段重的分片。

    《剩余价值理论》《资本论》第三卷保留作者本人重复引用的段落（不是镜像噪声），
    因此只查这两部。
    """
    watched = ("唯物主义和经验批判主义", THESES_WORK)
    for work in watched:
        chunks = [c for c in all_book_chunks()
                  if c["source"] == work and not c.get("reading_hidden")]
        assert chunks
        seen: dict[str, str] = {}
        for c in chunks:
            k = _key(c["text"])
            if len(k) < 40:
                continue
            assert k not in seen, (
                f"《{work}》仍有重复分片：{seen[k]} 与 {c['id']}")
            seen[k] = c["id"]


# 依赖 sources/texts/ 原著正文与备份目录
pytestmark = pytest.mark.needs_texts
