"""真实论证句式的仿写模板（A3「学着怎么说」）。

口径（与 D236 出处红线同一条）：
  · 每个句式的例句必须是**本机原文里真实存在的一句**，
    带 `chunk_id` / 著作 / 段落位置，界面点得回原文；
  · 不伪造、不改写、不拼接；找不到合规句子就不出这个句式；
  · 只做「句式骨架」这层，不宣称这是某位作者的「写法」，
    也不做义项或思想史判断。

句式骨架是**检索条件**（左右标记按顺序出现），不是对原句的改写。
"""
from __future__ import annotations

import re
from functools import lru_cache
from typing import Iterable

MAX_CHARS = 120
MIN_CHARS = 18
FORBIDDEN = ("【", "】", "http", "www.", "……")
_FOOTNOTE = re.compile(r"\[\d+\]")

#: 句式定义。`skeleton` 是「按顺序出现」的字面标记，用来在真句子里检索。
PATTERNS: list[dict] = [
    {
        "id": "pat_not_but",
        "name": "先排除，再下判断",
        "skeleton": ["不是", "而是"],
        "tip": "先否掉一种常见说法，再给出自己的判断。辨析错误理解时最顶用。",
        "task": "用「不是……而是……」说清一个你熟悉的概念："
                "先写出常见的错读，再写出正确理解，两句以内。",
    },
    {
        "id": "pat_if_then",
        "name": "条件推进",
        "skeleton": ["如果", "就"],
        "tip": "先把条件摆出来，再说在这种条件下会怎样。适合讲清机制。",
        "task": "用「如果……就……」说明一个条件的后果："
                "条件要具体，结论要能检验。",
    },
    {
        "id": "pat_only",
        "name": "必要条件",
        "skeleton": ["只有", "才"],
        "tip": "把话说到「缺了它就不成立」，比「很重要」有力得多。",
        "task": "用「只有……才……」写一句：说明某个概念成立所必需的那件事。",
    },
    {
        "id": "pat_because",
        "name": "因果交代",
        "skeleton": ["因为", "所以"],
        "tip": "把原因和结果连起来写。原因要具体到可以反驳。",
        "task": "用「因为……所以……」写一句：说明某个现象为什么会出现。",
    },
    {
        "id": "pat_two_sides",
        "name": "两面分说",
        "skeleton": ["一方面", "另一方面"],
        "tip": "一个概念常有两面，分开说才不糊成一团。",
        "task": "用「一方面……另一方面……」写一句：把一个概念的两面各说一句。",
    },
    {
        "id": "pat_define",
        "name": "先界定再说",
        "skeleton": ["所谓", "就是"],
        "tip": "先问你用的这个词指什么，再往下论证，讨论才不会各说各的。",
        "task": "用「所谓……就是……」写一句：把你正在用的一个关键概念界定清楚。",
    },
    {
        "id": "pat_instead",
        "name": "换一种说法",
        "skeleton": ["与其说", "不如说"],
        "tip": "把流行的说法掰正，常用于纠正被用歪的概念。",
        "task": "用「与其说……不如说……」写一句：纠正一个被用歪的说法。",
    },
    {
        "id": "pat_so",
        "name": "收束结论",
        "skeleton": ["因此"],
        "tip": "前面铺完条件，这里落一句结论，整段才收得住。",
        "task": "用「因此」写一句结论：把上面的推理收住，别喊口号。",
    },
]

_SENT_SPLIT = re.compile(r"(?<=[。！？])")


def _sentences(text: str) -> Iterable[str]:
    flat = (text or "").replace("\r", "").replace("\n", "")
    for raw in _SENT_SPLIT.split(flat):
        s = raw.strip()
        if s:
            yield s


def _ok(sentence: str) -> bool:
    if not (MIN_CHARS <= len(sentence) <= MAX_CHARS):
        return False
    if not sentence[-1] in "。！？":
        return False
    if _FOOTNOTE.search(sentence):
        return False
    return not any(f in sentence for f in FORBIDDEN)


def _match(sentence: str, skeleton: list[str]) -> bool:
    pos = 0
    for mark in skeleton:
        i = sentence.find(mark, pos)
        if i < 0:
            return False
        pos = i + len(mark)
    return True


@lru_cache(maxsize=1)
def pattern_list() -> list[dict]:
    """扫一遍真实分片，给每个句式找一句合规例句（找不到就不出该句式）。"""
    from content import book_chunks

    pending = {p["id"]: p for p in PATTERNS}
    found: dict[str, dict] = {}
    used_works: set[str] = set()
    chunks = sorted(book_chunks.all_book_chunks(), key=lambda c: str(c.get("id")))
    for chunk in chunks:
        if not pending:
            break
        text = str(chunk.get("text") or "")
        work = str(chunk.get("source") or "")
        if not text or work in used_works:
            continue
        for sentence in _sentences(text):
            if not _ok(sentence):
                continue
            for pid in list(pending):
                pat = pending[pid]
                if not _match(sentence, pat["skeleton"]):
                    continue
                found[pid] = {
                    **{k: v for k, v in pat.items() if k != "skeleton"},
                    "skeleton": list(pat["skeleton"]),
                    "example": sentence,
                    "chunk_id": str(chunk.get("id") or ""),
                    "work": work,
                    "section": str(chunk.get("source_location") or ""),
                }
                pending.pop(pid)
                used_works.add(work)
                break
            if work in used_works:
                break
    return [found[p["id"]] for p in PATTERNS if p["id"] in found]
