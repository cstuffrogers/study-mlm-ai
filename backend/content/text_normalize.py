# -*- coding: utf-8 -*-
"""原著正文的空白规范化（D217）。

问题：`sources/texts/*.txt` 是从 PDF/扫描件转来的，原文的**着重号（黑体）**
在转换时变成了词两侧的 ASCII 空格——「只是从 客体 的或者 直观 的形式去理解」
「对 资本 进行了分析」「首先是 物质生产 。」。这些空格在原文阅读器、对话里的
「相关原文」、题库引文里原样显示，读起来是断开的；脚注标记两侧也会多出空格
（「[8] ，」）。

为什么在**分片层**做、而不去改 `sources/texts/*.txt`：
分片 id 是按书内段落序号编的（`CH-<前缀>-<三位序号>`），而「不足 60 字就并入
下一段」的阈值看的是**含空格的字数**。实测把 149 个源文件里的 25,955 处空格
删掉后，全库分片数 22330 → 22320，**3863 个分片 id 指向了别的段落**——知识
点锚点（`source_chunk_id`）、题库出处、`SECTION_SCOPES` 的首尾分片、拓展阅读
的定位范围全部错位。所以源文件保持原样，只在生成分片时统一清掉这些冗余空格：
显示层干净，分片 id 与所有锚点不动。

规则（只动 ASCII 空格与 TAB，**不动全角空格 U+3000**——那是真正的排版分隔）：

1. 空格两侧都是汉字或中文标点（含 `[]`、破折号、引号、省略号）→ 删；
2. 整行保留原样，避免把有意义的间隔删成连读：
   - 行首是序数字符：「一 哲学并不神秘——哲学与日常生活的关系」；
   - 行首是「第X章/节/篇/卷/部/讲/回/条款」：「第一章 科学的发现」；
   - 目录行（`……`/`!!!` 这类引导点 4 个以上）；
   - 整行没有任何句读（人名行「马克思 恩格斯」、表头「输 出 量」、
     目录条目「论合作社 [242]」、页脚「48 斯大林全集 第八卷」）。

红线：只删空白字符，不改任何一个字。`strip_cjk_gaps()` 的长度差必须正好等于
删掉的空格字符数（函数内断言），并有门禁测试逐片回查源文件。
"""
from __future__ import annotations

import re

# 参与判定的字符集：汉字、CJK 标点（U+3000–303F）、全角字符（U+FF00–FFEF）、
# 以及破折号/引号/省略号与半角方括号（脚注标记）。
_CJK_SIDE = (
    r"\u4e00-\u9fff\u3000-\u303f\uff00-\uffef"
    r"\u2014\u2018\u2019\u201c\u201d\u2026\[\]"
)
NUMERALS = "一二三四五六七八九十百零〇两"
# 「有没有句读」的判定：中文句读 + 半角句读（OCR 里常混着半角逗号）。
SENTENCE_PUNCT = "。，、；：！？…“”‘’（）《》〈〉〔〕【】—,.;:!?\"'"

GAP = re.compile(r"(?<=[%s])[ \t]+(?=[%s])" % (_CJK_SIDE, _CJK_SIDE))
CHAPTER = re.compile(r"^第[一二三四五六七八九十百零〇\d]+[章节篇卷部讲回条款]")
TOC_LEADER = re.compile(r"[.…!·]{4,}")


def _line_of(text: str, start: int, end: int) -> str:
    begin = text.rfind("\n", 0, start) + 1
    stop = text.find("\n", end)
    return text[begin:stop if stop > 0 else len(text)]


def is_meaningful(text: str, match: re.Match[str]) -> bool:
    """这处空白是不是「有意义的间隔」，必须保留。"""
    begin = text.rfind("\n", 0, match.start()) + 1
    head = text[begin:match.start()]
    line = _line_of(text, match.start(), match.end())
    if head and all(ch in NUMERALS for ch in head):
        return True
    if CHAPTER.match(line) or TOC_LEADER.search(line):
        return True
    return not any(ch in SENTENCE_PUNCT for ch in line)


def strip_cjk_gaps(text: str) -> str:
    """删掉汉字/中文标点之间的 ASCII 空格与 TAB（保留有意义的间隔）。"""
    pieces: list[str] = []
    last = 0
    removed = 0
    for m in GAP.finditer(text):
        if is_meaningful(text, m):
            continue
        pieces.append(text[last:m.start()])
        last = m.end()
        removed += m.end() - m.start()
    if not removed:
        return text
    pieces.append(text[last:])
    out = "".join(pieces)
    assert len(text) - len(out) == removed, "只许删空白，不许改字"
    return out
