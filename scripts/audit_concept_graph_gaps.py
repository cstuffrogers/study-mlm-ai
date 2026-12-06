"""概念图谱补全评估（P2-8 / P2-9）——只读审计，不改任何数据。

用途：回答「108 个教学知识点为什么只上了 18 个」「单边节点能不能补边」，
并给出**能过出处红线**的候选清单（人工复核后再入库）。

红线（D236）：概念的 `source_chunk_id` 分片正文里必须真出现概念名或别名；
关系的 `source` 至少覆盖一端。按这条门槛筛，绝大多数教学知识点过不了关 ——
它们是教学口径的概括语（如「哲学是世界观」），原文里没有这个说法，
上图就得编造出处。

用法：`backend/.venv/Scripts/python.exe scripts/audit_concept_graph_gaps.py`
"""
from __future__ import annotations

import collections
import io
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))

from content import concept_graph as cg  # noqa: E402
from content.book_chunks import all_book_chunks  # noqa: E402
from content.knowledge_graph import KNOWLEDGE_NODES  # noqa: E402

OUT = ROOT / ".local" / "concept_graph_gaps.md"


def main() -> None:
    chunks = all_book_chunks()
    idx = {c["id"]: c for c in chunks}
    on_graph = {c["name"] for c in cg.CONCEPTS}
    missing = [n for n in KNOWLEDGE_NODES if n["name"] not in on_graph]

    eligible = []
    for n in missing:
        ch = idx.get(n.get("source_chunk_id") or "")
        if not ch:
            continue
        if n["name"] not in ch["text"]:
            continue
        if not (n.get("definition") or "").strip():
            continue
        eligible.append((n, ch))

    degree: collections.Counter[str] = collections.Counter()
    for r in cg.RELATIONS:
        degree[r["from"]] += 1
        degree[r["to"]] += 1
    single = [c for c in cg.CONCEPTS if degree[c["id"]] == 1]

    works = {c["source"] for c in chunks if c["id"] in {x["source_chunk_id"] for x in cg.CONCEPTS}}

    lines: list[str] = []
    add = lines.append
    add("# 概念图谱补全评估（只读审计）\n")
    covered = len(KNOWLEDGE_NODES) - len(missing)
    add(f"- 教学知识点：{len(KNOWLEDGE_NODES)} 个；已在图上：{covered} 个；未上图：{len(missing)} 个")
    add(f"- 概念：{len(cg.CONCEPTS)} 个；关系：{len(cg.RELATIONS)} 条；概念出处分片覆盖著作：{len(works)} 部\n")
    add("## 一、能过出处红线（概念名真出现在自己的出处分片里）的知识点\n")
    if not eligible:
        add("无。\n")
    for n, ch in eligible:
        add(f"- **{n['name']}**（{n['ability_dim']}，{ch['source']}·{ch['source_location']}）")
        add(f"  - 定义：{n['definition']}")
        add(f"  - 分片：`{n['source_chunk_id']}`")
    add("")
    add(f"结论：{len(missing)} 个未上图知识点里，只有 {len(eligible)} 个能过门禁；其余是教学口径的概括语，")
    add("原文里没有这个说法，上图就必须编造出处 —— 按 D236 红线不上图。")
    add("是否接受「概括语也上图、但注明是教学口径」需要产品口径拍板。\n")

    add("## 二、单边节点（只有 1 条关系）\n")
    for c in single:
        partners = [
            r for r in cg.RELATIONS if c["id"] in (r["from"], r["to"])
        ]
        add(f"- **{c['name']}**：现有 {len(partners)} 条")
        for r in partners:
            other = r["to"] if r["from"] == c["id"] else r["from"]
            add(f"  - {r['type']} ↔ {other}（出处 `{r['source']}`）")
        own = idx.get(c["source_chunk_id"]) or {}
        co = [o["name"] for o in cg.CONCEPTS if o["name"] != c["name"] and o["name"] in (own.get("text") or "")]
        add(f"  - 自身出处分片里同段出现的概念：{('、'.join(co)) or '无'}")
    add("")
    add("补边建议：上表节点都已连进主图，再加边属于「丰富度」而非「连通性」；")
    add("而新增一条边必须同时满足「真实出处 + 语义成立」，语料不支持的宁可空着。\n")

    add("## 三、概念出处覆盖的著作\n")
    for w in sorted(works):
        add(f"- {w}")
    add("")
    text = "\n".join(lines)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    io.open(OUT, "w", encoding="utf-8", newline="\n").write(text)
    print(text)


if __name__ == "__main__":
    main()
