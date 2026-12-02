"""D192：题库的「章节归属」必须与知识点归属一致。

D181 手工修过 4 处「题目问的是 A，却被记在 B 名下」。那种错不会报错，只会让
用户在 B 章看到一道讲 A 的题。这条门禁把它变成机器可查：

  ① 每题的 `section_id`（顶层缺省回填后）必须真是一个章节 id；
  ② 题的知识点 `node_id` 若在知识库里，则它的 `section_id` 必须与题目一致；
     只有 D188 登记的**跨路线共享知识点组**（SHARED_NODE_GROUPS）允许同组内互换。
"""
from __future__ import annotations

import json
from pathlib import Path

from content.chapter_content import SHARED_NODE_GROUPS
from content.knowledge_graph import KNOWLEDGE_NODES
from content.routes import SECTIONS

BANK = Path(__file__).resolve().parents[1] / "content" / "quiz_bank"
FILES = ("outline_chapter.json", "route_A.json", "route_B.json", "route_C.json")


def _items():
    for f in FILES:
        d = json.loads((BANK / f).read_text(encoding="utf-8"))
        top = d.get("section_id")
        for q in (d if isinstance(d, list) else d.get("items", [])):
            yield f, q, (q.get("section_id") or top)


def _node_section() -> dict[str, str]:
    return {n["id"]: n["section_id"] for n in KNOWLEDGE_NODES}


def _same_family(a: str, b: str) -> bool:
    return any(a in g and b in g for g in SHARED_NODE_GROUPS)


def test_every_item_has_a_real_section():
    ids = {s["id"] for s in SECTIONS}
    bad = [f"{f}:{q['id']} → {sid!r}" for f, q, sid in _items() if sid not in ids]
    assert not bad, "题目挂在不存在的章节上（或漏写 section_id）：\n" + "\n".join(bad)


def test_item_section_matches_node_section():
    owner = _node_section()
    bad = []
    for f, q, sid in _items():
        want = owner.get(str(q.get("node_id") or ""))
        if not want or want == sid:
            continue
        if _same_family(str(q.get("node_id")), sid):
            continue
        bad.append(f"{f}:{q['id']} node={q.get('node_id')} 属 {want}，题却挂在 {sid}")
    assert not bad, "题目与知识点的章节归属不一致：\n" + "\n".join(bad)
