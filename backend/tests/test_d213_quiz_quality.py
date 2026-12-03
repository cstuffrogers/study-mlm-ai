"""D213 门禁：模板题不得优先出，且每个知识点都要有一道手写客观题。

背景（.local/audit_d205_report.md 13.4）：全库健康体检发现题库 417 道里还有
69 道是生成式模板题（题干固定为「关于「X」，下列说法正确的是？」，四个选项是
别的知识点的真实定义，"不看知识点也能靠排除法选"），其中 19 个知识点除了它
**一道客观题都没有**。更要紧的是选题器口径：`_select_items` 组内只按
「没做过 → 客观题优先 → 题型」排序，于是同一知识点既有手写题又有模板题时，
重考会把模板题轮回来 —— 用户连着两次做同一章就会撞见同一种句式（D169/D176
两次实报的同一个根）。

D213 口径：
  · **不删模板题**：它是 D176 保留的唯一客观题档，知识点没有手写题时还要靠它兜底
    （删掉等于让这些节点只出费曼主观题）；
  · 把「手写题优先」提到组内排序第一位，且**排在「最近做过」之前** ——
    宁可重做那道手写题，也不拿模板题来换花样；
  · 给 19 个只有模板题的知识点各补一道手写客观题（问机制/关系，不问「挑定义」），
    补完 `_core` 题，模板题退化成纯兜底。
"""
from __future__ import annotations

import json
import re
from collections import defaultdict
from pathlib import Path

import pytest

from content.knowledge_graph import get_node
from model.models_learning import QuizItem
from services import content_provider as cp
from services import quiz_service

ROOT = Path(__file__).resolve().parents[2]
BANK = ROOT / "backend" / "content" / "quiz_bank"

# 生成式模板题的存量：69 道（含 2 道带「（社会主义建设视角）」前缀的）。这个数字是
# 钉死的 —— 若 expand_quiz_bank.py 再生成模板题，或有人手改成别的句式，这里会先报。
FORMULA_COUNT = 69
FORMULA_PREFIXED = 2

CORE_SUFFIX = "_core"
_QUOTES = ("「", "」", "『", "』")


def _bank() -> list[dict]:
    out: list[dict] = []
    for p in sorted(BANK.glob("*.json")):
        for it in json.loads(p.read_text(encoding="utf-8")).get("items", []):
            it["_file"] = p.name
            out.append(it)
    return out


def _qi(raw: dict) -> QuizItem:
    """题库 dict → ORM 对象（只填判分/选题用得到的字段）。"""
    return QuizItem(
        id=raw["id"], section_id=raw.get("section_id") or "", node_id=raw.get("node_id") or "",
        type=raw.get("type") or "concept_discrimination", stem=raw.get("stem") or "",
        options=list(raw.get("options") or []), answer=raw.get("answer") or "",
        explanation=raw.get("explanation") or "", difficulty=raw.get("difficulty") or 0.5,
        source_chunk_id=raw.get("source_chunk_id") or "",
        authority_status=raw.get("authority_status") or "draft",
        exempt_marked=bool(raw.get("exempt_marked")), trial_only=bool(raw.get("trial_only")),
        subjective=bool(raw.get("subjective")),
    )


def _is_objective(raw: dict) -> bool:
    return not raw.get("subjective") and raw.get("type") != "application"


def test_formula_pool_is_pinned():
    """模板题存量钉死，且识别口径覆盖带前缀的句式。"""
    raws = _bank()
    formula = [it for it in raws if quiz_service.is_formula_item(_qi(it))]
    assert len(formula) == FORMULA_COUNT, (
        f"模板题应为 {FORMULA_COUNT} 道，实际 {len(formula)}；新增/删除请同步调本门禁与报告 13.4"
    )
    # 全部非主观，且题号都是生成器的 `_easy` 后缀
    assert all(not it["subjective"] for it in formula)
    assert all(it["id"].endswith("_easy") for it in formula), [
        it["id"] for it in formula if not it["id"].endswith("_easy")]
    # 识别不能用 ^ 锚定：有两条带（社会主义建设视角）前缀
    prefixed = [it for it in formula if not it["stem"].lstrip().startswith("关于「")]
    assert len(prefixed) == FORMULA_PREFIXED, [it["id"] for it in prefixed]
    assert all(quiz_service.is_formula_item(_qi(it)) for it in prefixed)


def test_every_objective_node_has_a_handwritten_item():
    """每个有客观题的知识点，至少有一道不是模板题的客观题。"""
    groups: dict[str, list[dict]] = defaultdict(list)
    for it in _bank():
        if it.get("node_id"):
            groups[it["node_id"]].append(it)

    bad = {}
    for node, items in groups.items():
        objs = [it for it in items if _is_objective(it)]
        if not objs:
            continue
        if all(quiz_service.is_formula_item(_qi(it)) for it in objs):
            bad[node] = items[0].get("section_id")
    assert not bad, f"这些知识点只有模板客观题，读者只能看到固定句式：{bad}"


def test_selector_prefers_handwritten_even_when_recently_done():
    """手写题刚做过，也不能换成模板题（D169/D176 的同一个根）。"""
    formula = _qi({
        "id": "q_kn_t_easy", "section_id": "sec_X", "node_id": "kn_t",
        "type": "concept_discrimination", "subjective": False,
        "stem": "关于「测试知识点」，下列说法正确的是？",
        "options": ["a", "b", "c", "d"], "answer": "A",
        "explanation": "其余三项分别是其他概念的表述。", "difficulty": 0.3,
        "source_chunk_id": "CH-1", "authority_status": "reviewed",
    })
    hand = _qi({
        "id": "q_kn_t_core", "section_id": "sec_X", "node_id": "kn_t",
        "type": "concept_discrimination", "subjective": False,
        "stem": "测试知识点在什么条件下会失效？",
        "options": ["甲", "乙", "丙", "丁"], "answer": "B",
        "explanation": "解析。", "difficulty": 0.6,
        "source_chunk_id": "CH-1", "authority_status": "reviewed",
    })
    chosen = quiz_service._select_items([formula, hand], exclude_ids={"q_kn_t_core"}, seed=3)
    ids = [it.id for it in chosen]
    assert ids == ["q_kn_t_core"], ids


def test_core_items_are_reader_ready():
    """20 道补的手写题：锚点真实、章节对得上、无引号、字母不恒为同一个。

    19 道来自 D213（只有模板客观题的节点各补一道）；第 20 道 `q_b02_power_core`
    来自 D214（`kn_b02_power` 连模板客观题都没有，只有两道主观题）。
    """
    raws = [it for it in _bank() if it["id"].endswith(CORE_SUFFIX)]
    assert len(raws) == 20, f"应补 20 道 `_core` 题，实际 {len(raws)}"

    chunk_ids = {c["id"] for c in cp.all_chunks()}
    letters = set()
    stems = set()
    for it in raws:
        node = get_node(it["node_id"])
        assert node, f"{it['id']} 的知识点不存在"
        assert it["section_id"] == node["section_id"], it["id"]
        assert it["source_chunk_id"] == node["source_chunk_id"], (
            f"{it['id']} 必须挂自己节点的分片，不许借别章的")
        assert it["source_chunk_id"] in chunk_ids, it["id"]
        assert it["authority_status"] == "reviewed" and not it["trial_only"]
        assert not it["subjective"] and it["type"] != "application"
        opts = it["options"]
        assert len(opts) == 4 and len(set(opts)) == 4, it["id"]
        assert it["answer"] in "ABCD", it["id"]
        assert 0 < it["difficulty"] < 1, it["id"]
        assert not quiz_service.is_formula_item(_qi(it)), it["id"]
        text = it["stem"] + "".join(opts) + (it["explanation"] or "")
        assert not any(q in text for q in _QUOTES), (
            f"{it['id']} 里出现了引号：题库只有能在原文逐字搜到的真原话才可以加引号（D185）")
        assert re.search(r"\S", it["explanation"] or ""), it["id"]
        letters.add(it["answer"])
        assert it["stem"] not in stems, f"{it['id']} 题干重复"
        stems.add(it["stem"])

    assert len(letters) >= 3, f"正确答案字母过于集中：{sorted(letters)}"


@pytest.mark.parametrize("node", [
    "kn_a01_practice", "kn_a04_reflect", "kn_a06_bourgeois", "kn_a07_contradiction",
    "kn_a08_accumulation", "kn_a09_state", "kn_a11_dialectic", "kn_a12_communism",
    "kn_b04_cadre", "kn_b06_five", "kn_b06_monopoly", "kn_b06_onesided",
    "kn_b08_leadership", "kn_b09_investigate", "kn_b10_method",
    "kn_c05_universality", "kn_c05_basesuper", "kn_c06_origin", "kn_c07_popularize",
])
def test_previously_template_only_nodes_now_have_core_item(node):
    """13.4 点名的 19 个知识点，逐个守住（漏一个就红）。"""
    raws = [it for it in _bank() if it.get("node_id") == node]
    core = [it for it in raws if it["id"].endswith(CORE_SUFFIX)]
    assert len(core) == 1, f"{node} 缺手写客观题（现有 {[it['id'] for it in raws]}）"
