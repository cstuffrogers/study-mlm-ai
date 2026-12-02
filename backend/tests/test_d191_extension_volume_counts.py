"""D191：延伸阅读卡片上的「N 段 / 约 N 万字」必须与实测一致。

D190 修 caution 时踩过一次：把 `SOURCE_MANIFEST.md` 里的**行数**（181 / 19）
当成**分片数**写进了卡片，实测是 140 段 / 16 段。读者点「阅读原文」一数就露馅。

所以这条门禁守的是：**读者能自己验证的数字，必须算得出来是对的**。
口径：
  · `N 段 / N 片` 与 `len(reading_chunks(work))` 比，允许差 1（分片边界可能随分页漂）；
  · `约 N 万字` 允许 ±20%；不带「约」的写死字数允许 ±5%。
"""
from __future__ import annotations

import re

from content.reading_extensions import extensions_for
from content.routes import SECTIONS
from services import content_provider as cp

HAN = re.compile(r"[\u4e00-\u9fff]")
CHUNK_CLAIM = re.compile(r"(\d{1,4})\s*(?:段|片|个分片)")
WAN_CLAIM = re.compile(r"(约\s*)?(\d+(?:\.\d+)?)\s*万\s*汉字")
ZI_CLAIM = re.compile(r"(约\s*)?([\d,]{3,7})\s*汉字")
FIELDS = ("intro", "points", "how_to_use", "caution")

_CACHE: dict[str, tuple[int, int]] = {}


def _stat(work: str) -> tuple[int, int]:
    if work not in _CACHE:
        chunks = cp.reading_chunks(work)
        han = sum(len(HAN.findall(c.get("text") or "")) for c in chunks)
        _CACHE[work] = (len(chunks), han)
    return _CACHE[work]


def _texts(ext: dict):
    for f in FIELDS:
        v = ext.get(f)
        if isinstance(v, str):
            yield f, v
        elif isinstance(v, list):
            for x in v:
                yield f, str(x)


def _entries():
    for sec in SECTIONS:
        for ext in extensions_for(sec["id"]):
            work = (ext.get("local_work") or "").strip()
            if work:
                yield sec["id"], ext, work


def test_chunk_counts_match_reality():
    """「N 段」不许抄 manifest 的行数——要数分片。"""
    bad = []
    for sid, ext, work in _entries():
        n_chunk, _ = _stat(work)
        for field, t in _texts(ext):
            for m in CHUNK_CLAIM.finditer(t):
                if abs(int(m.group(1)) - n_chunk) > 1:
                    bad.append(f"{sid}.{field}「{ext.get('title')}」说 {m.group(0)}，实测 {n_chunk} 段")
    assert not bad, "延伸阅读的段数与实测不符：\n" + "\n".join(bad)


def test_hanzi_counts_match_reality():
    """「约 N 万字 / N 汉字」不许凭印象写。"""
    bad = []
    for sid, ext, work in _entries():
        _, n_han = _stat(work)
        for field, t in _texts(ext):
            for pat in (WAN_CLAIM, ZI_CLAIM):
                for m in pat.finditer(t):
                    loose = bool(m.group(1))
                    if pat is WAN_CLAIM:
                        claimed = int(float(m.group(2)) * 10000)
                    else:
                        claimed = int(m.group(2).replace(",", ""))
                    tol = 0.20 if loose else 0.05
                    if n_han and abs(claimed - n_han) / n_han > tol:
                        bad.append(
                            f"{sid}.{field}「{ext.get('title')}」说 {m.group(0)}，实测 {n_han} 汉字")
    assert not bad, "延伸阅读的字数与实测不符：\n" + "\n".join(bad)
