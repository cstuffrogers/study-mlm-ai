"""D276：概念图谱补漏门禁（认识论视图标签 / 缺口复检的同批数据改动）

背景：用户实报①「认识的此岸性」节点看不见文字、②「矛盾的普遍性与特殊性」名字被
截断（这两条是前端标签排版问题，见 `frontend/test/d276_concept_label_visibility_test.dart`），
并要求③再查一遍是否还缺知识点和关系。

第③项查法（脚本 `scripts/audit_concept_graph_gaps.py` + `.local/audit_gap4.py`）：
112 个教学知识点里 84 个不在图上，其中绝大多数是「教学口径概括语」（原著根本没这个
说法，按 D236 红线不上图）；真正能过出处红线、又能和既有概念同句对上的只有 3 个：

- 两类矛盾（CH-LM-003「这是性质完全不同的两类矛盾」）
- 两种生产（CH-JT-002「社会制度，受着两种生产的制约」）
- 社会主义社会的基本矛盾（CH-DZJX-141「社会主义社会的基本矛盾，不是对抗性的矛盾」）

另按「没有边、最短路径 ≥3 跳、却有明确关系句」筛出 8 条概念之间的关系。

本测试把这一批钉死：删掉或改错方向都要红。
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from content import concept_graph as cg  # noqa: E402
from content.book_chunks import all_book_chunks  # noqa: E402

BY_ID = {c["id"]: c for c in cg.CONCEPTS}
BY_NAME = {c["name"]: c for c in cg.CONCEPTS}

# (概念名, 分类, 出处分片)
NEW_CONCEPTS: list[tuple[str, str, str]] = [
    ("两类矛盾", "辩证法", "CH-LM-003"),
    ("两种生产", "历史观", "CH-JT-002"),
    ("社会主义社会的基本矛盾", "历史观", "CH-DZJX-141"),
]

# (from, type, to, source) —— 方向口径同 D273：determines = 前者决定后者，
# derives = 前者源出于后者。
NEW_RELATIONS: list[tuple[str, str, str, str]] = [
    ("两类矛盾", "form_of", "矛盾", "CH-LM-003"),
    ("两种生产", "determines", "人类社会", "CH-JT-002"),
    ("社会主义社会的基本矛盾", "form_of", "矛盾", "CH-LM-017"),
    ("社会主义社会的基本矛盾", "derives", "生产关系", "CH-LM-017"),
    ("剩余价值", "derives", "价值", "CH-ZBL-183"),
    ("垄断", "derives", "资本", "CH-DZJX-286"),
    ("共产主义", "determines", "国家消亡", "CH-GJGM-347"),
    ("人民群众", "determines", "人类社会", "CH-DZJX-431"),
    ("实践标准", "determines", "认识", "CH-WP-318"),
    ("劳动", "derives", "劳动力", "CH-ZBL-283"),
    ("资本", "opposes", "劳动", "CH-FLNZ-100"),
]


def _chunks() -> dict[str, str]:
    return {
        c["id"]: (c.get("text") or "").replace("\r", "").replace("\n", "")
        for c in all_book_chunks()
    }


def test_new_concepts_exist_with_category_and_source():
    problems = []
    for name, category, chunk in NEW_CONCEPTS:
        c = BY_NAME.get(name)
        if c is None:
            problems.append(f"{name}：概念不在库里")
            continue
        if c["category"] != category:
            problems.append(f"{name}：分类是 {c['category']}，应为 {category}")
        if c["source_chunk_id"] != chunk:
            problems.append(f"{name}：出处是 {c['source_chunk_id']}，应为 {chunk}")
    assert not problems, problems


def test_new_concepts_source_chunk_really_mentions_the_name():
    chunks = _chunks()
    missing = []
    for name, _category, chunk in NEW_CONCEPTS:
        text = chunks.get(chunk)
        if text is None:
            missing.append(f"{name}：分片 {chunk} 不存在")
            continue
        hit = name in text or any(a in text for a in cg.ALIASES.get(name, ()))
        if not hit:
            missing.append(f"{name}：分片 {chunk} 里没有这个名字或别名")
    assert not missing, missing


def test_new_relations_exist_and_point_the_right_way():
    edges = {
        (BY_ID[r["from"]]["name"], r["type"], BY_ID[r["to"]]["name"]): r["source"]
        for r in cg.RELATIONS
    }
    problems = []
    for frm, rtype, to, source in NEW_RELATIONS:
        key = (frm, rtype, to)
        if key not in edges:
            problems.append(f"缺边 {frm} --{rtype}--> {to}")
        elif edges[key] != source:
            problems.append(f"{frm} --{rtype}--> {to}：出处是 {edges[key]}，应为 {source}")
    assert not problems, problems


def test_new_relations_source_chunk_covers_an_endpoint():
    chunks = _chunks()
    bad = []
    for frm, _rtype, to, source in NEW_RELATIONS:
        text = chunks.get(source)
        if text is None:
            bad.append(f"{frm}/{to}：分片 {source} 不存在")
            continue
        covered = False
        for name in (frm, to):
            if name in text or any(a in text for a in cg.ALIASES.get(name, ())):
                covered = True
                break
        if not covered:
            bad.append(f"{frm}/{to}：分片 {source} 里两端一个都没出现")
    assert not bad, bad


def test_new_concepts_are_not_isolated_in_their_own_category():
    """单分类视图里不能出现新的孤点（D275 的白名单不许再增加）。"""
    isolated = []
    for name, category, _chunk in NEW_CONCEPTS:
        same = {x["name"] for x in cg.CONCEPTS if x["category"] == category}
        has_edge = False
        for r in cg.RELATIONS:
            a, b = BY_ID[r["from"]]["name"], BY_ID[r["to"]]["name"]
            if name in (a, b) and a in same and b in same:
                has_edge = True
                break
        if not has_edge:
            isolated.append(f"{name}（{category}）")
    assert not isolated, f"这些新概念在单分类视图里是孤点：{isolated}"


def test_new_concepts_have_a_definition_without_internal_codes():
    """留给读者看的文本不许出现分片 id、通路编号之类内部编码。"""
    import re

    code = re.compile(r"CH-[A-Z]+-\d+|[CD]-\S+")
    for name, _cat, _chunk in NEW_CONCEPTS:
        text = BY_NAME[name]["definition"]
        assert len(text) >= 20, f"{name} 的 definition 太短：{text}"
        assert not code.search(text), f"{name} 的 definition 夹带内部编码：{text}"
