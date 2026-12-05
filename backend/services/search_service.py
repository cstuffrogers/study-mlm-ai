"""全文检索服务 — spec 002 US5

**为什么不建倒排索引**（实测，见 `research.md` D10/D11 更新）：

- 全库正文合计 5.76 MB / 22,330 片；
- 2-gram 倒排压缩后约 17.6 MB、1-gram 约 8.1 MB，条目数 2.67M 起，
  在手机上常驻内存与首屏解析成本都超过「扫一遍正文」；
- 直线扫描 5.76 MB 字符串在本机是十几毫秒量级，且是**短语精确匹配**，
  不需要分词、不会因为词表缺词而漏检。

所以索引资产只存「定位表 + 拼好的正文」（`search_index.json` +
`search_corpus.txt`），检索时在同一份正文上做子串查找。这样还有个附带好处：
本机实现与后端实现是同一套算法（本文件），`test_d225` 才能拿同一批查询
逐条比对 `total` 与 `items[0].chunk_id`。

匹配规则（前后端必须一致，D-搜索口径）：
1. 查询去首尾空白、内部连续空白折叠为一个空格；长度 > 50 截断；
2. 大小写折叠（拉丁字母）；中文按原字符匹配；
3. 空查询 → `total=0, items=[]`（不报错）；
4. 命中按分片在库中的顺序返回，`score` = 该片内命中次数（越大越靠前，
   同分保持库内顺序）；
5. 片段：命中位置前后各 30 个字符，越界处补「……」，`hit_spans` 为相对片段
   的 `[起, 止)` 偏移。
"""
from __future__ import annotations

import re
from functools import lru_cache

from content.book_chunks import all_book_chunks

MAX_Q = 50
MAX_LIMIT = 200
DEFAULT_LIMIT = 50
CONTEXT = 30

_WS = re.compile(r"\s+")


@lru_cache(maxsize=1)
def _chunks() -> tuple[dict, ...]:
    return all_book_chunks()


@lru_cache(maxsize=1)
def _scope() -> str:
    """索引范围：全部是正典正文时 all_text，否则如实降级为 primary_text_only。"""
    rows = _chunks()
    if all(c.get("is_primary_text") for c in rows):
        return "all_text"
    return "primary_text_only"


def normalize(q: str) -> str:
    term = _WS.sub(" ", (q or "").strip())
    if len(term) > MAX_Q:
        term = term[:MAX_Q]
    return term.casefold()


def _participation(c: dict) -> bool:
    if _scope() == "all_text":
        return True
    return bool(c.get("is_primary_text"))


def _snippet(text: str, pos: int, qlen: int) -> tuple[str, list[list[int]]]:
    start = max(0, pos - CONTEXT)
    end = min(len(text), pos + qlen + CONTEXT)
    head = "……" if start > 0 else ""
    tail = "……" if end < len(text) else ""
    body = text[start:end].replace("\n", " ")
    hit_from = len(head) + (pos - start)
    return head + body + tail, [[hit_from, hit_from + qlen]]


def search(q: str, work: str = "", limit: int = DEFAULT_LIMIT,
           offset: int = 0) -> dict:
    term = normalize(q)
    if not term:
        return {"query": "", "total": 0, "scope": _scope(), "items": []}
    lim = max(1, min(int(limit or DEFAULT_LIMIT), MAX_LIMIT))
    off = max(0, int(offset or 0))
    matched: list[dict] = []
    needle = term
    for c in _chunks():
        if not _participation(c):
            continue
        if work and (c.get("source") or "") != work:
            continue
        text = (c.get("text") or "")
        hay = text.casefold()
        hits = hay.count(needle)
        if not hits:
            continue
        pos = hay.find(needle)
        snippet, spans = _snippet(text, pos, len(needle))
        matched.append({
            "chunk_id": c["id"],
            "work": c.get("source") or "",
            "section": c.get("source_location") or "",
            "para": c.get("paragraph_id") or "",
            "snippet": snippet,
            "hit_spans": spans,
            "score": float(hits),
        })
    matched.sort(key=lambda r: -r["score"])
    total = len(matched)
    return {
        "query": term,
        "total": total,
        "scope": _scope(),
        "items": matched[off:off + lim],
    }


def status() -> dict:
    rows = _chunks()
    return {
        "ready": True,
        "mode": "blob",
        "indexed_chunks": len(rows),
        "scope": _scope(),
        "build_version": "",
    }
