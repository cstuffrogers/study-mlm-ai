# -*- coding: utf-8 -*-
"""D181 门禁：题库的每一道题都必须挂在本章设计的知识点上。

用户问的是「测试题目是否都跟本章节设计知识点对应上」。原先没有门禁，
于是出现四种「挂着 A 考 B」的错位，人眼很难在 392 道题里发现：

  · `q_b04_3` 考的是群众路线（认识论在领导工作中的运用），却挂在 `kn_b04_cadre`
    （出主意用干部）上；
  · `q_a13_8` 考的是辩证法「运动发展」这一特征，却挂在 `kn_a13_worldview`
    （世界观与方法论）上；
  · `q_b02_1` 考的是「打碎旧国家机器」，却挂在 `kn_b02_power`（政权问题）上；
  · `q_a04_3` 考的是唯物主义地「翻转」黑格尔辩证法，却挂在 `kn_a04_reflect`
    （能动的反映论）上。

还查出一条更隐蔽的：`kn_rev_practice`（革命的实践）的 `definition` 与
`kn_practice`（实践）一字不差 —— `chapter_content._with_definition()` 原先
一遍扫下去做 `name.endswith(c["name"])`，「革命的实践」先撞上了排在它前面的
「实践」，于是把人家定义抄了过来，三道人造题的材料也跟着抄错。

本文件把这些都钉住：①题→节点必须同章；②本章每个节点都要有题（不漏考）；
③同章两个节点的定义不许完全相同；④题库文件改了必须能追上已有数据库。
"""
from __future__ import annotations

import json
from collections import Counter, defaultdict
from pathlib import Path
import sys

import pytest
from sqlalchemy import select

BACKEND = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BACKEND))

from content.knowledge_graph import KNOWLEDGE_NODES  # noqa: E402
from content.chapter_content import nodes_for_section  # noqa: E402
from content.routes import SECTIONS  # noqa: E402
from services.learning_bootstrap import _load_quiz_items  # noqa: E402

BANK = BACKEND / "content" / "quiz_bank"
SECTION_IDS = [s["id"] for s in SECTIONS]
NODES = {n["id"]: n for n in KNOWLEDGE_NODES}
ITEMS = _load_quiz_items()


def _sec_of_item(it: dict) -> str:
    return it.get("section_id") or ""


def test_bank_is_not_empty():
    assert len(ITEMS) > 300, f"题库只有 {len(ITEMS)} 道题，加载链路可能断了"
    for f in sorted(BANK.glob("*.json")):
        data = json.loads(f.read_text(encoding="utf-8"))
        assert data.get("items"), f"{f.name} 没读到题"


@pytest.mark.parametrize("it", ITEMS, ids=[i["id"] for i in ITEMS])
def test_every_item_belongs_to_a_real_section(it):
    assert _sec_of_item(it) in SECTION_IDS, f"{it['id']} 的 section_id={_sec_of_item(it)!r} 不是真章节"


@pytest.mark.parametrize("it", ITEMS, ids=[i["id"] for i in ITEMS])
def test_every_item_points_at_a_node_of_its_own_section(it):
    """题目挂的节点必须存在，且属于本题所在章节（不能张冠李戴到别章）。"""
    nid = (it.get("node_id") or "").strip()
    assert nid in NODES, f"{it['id']} 的 node_id={nid!r} 不是已登记知识点"
    assert NODES[nid]["section_id"] == _sec_of_item(it), (
        f"{it['id']} 在 {_sec_of_item(it)}，却挂在 {NODES[nid]['section_id']} 的 {nid} 上"
    )


@pytest.mark.parametrize("sid", SECTION_IDS)
def test_each_designed_node_has_questions(sid):
    """本章设计的知识点，每个都至少有一道题（不能有「教了不考」的空节点）。"""
    nodes = [n["id"] for n in nodes_for_section(sid) or []]
    assert nodes, f"{sid} 没有知识点"
    have = Counter(it.get("node_id") for it in ITEMS if _sec_of_item(it) == sid)
    missing = [n for n in nodes if not have.get(n)]
    assert not missing, f"{sid} 这些知识点一道题都没有：{missing}"


@pytest.mark.parametrize("sid", SECTION_IDS)
def test_no_node_is_over_drilled(sid):
    """一个知识点最多 7 道（D176：一道正题 + 3 个轮换变体，另允许 3 道手写深化题）。

    上限不是审美：超过它就是同一句定义换着问法反复问（D176 的教训）。
    """
    have = Counter(it.get("node_id") for it in ITEMS if _sec_of_item(it) == sid)
    over = {k: v for k, v in have.items() if v > 7}
    assert not over, f"{sid} 这些知识点题量超 7：{over}"


@pytest.mark.parametrize("sid", SECTION_IDS)
def test_nodes_of_one_section_have_distinct_definitions(sid):
    """同章两个知识点不许共用一字不差的定义（D181：革命的实践曾抄了实践的定义）。"""
    defs = defaultdict(list)
    for n in nodes_for_section(sid) or []:
        d = (n.get("definition") or "").strip()
        if d:
            defs[d].append(n["id"])
    dup = {d[:24]: ids for d, ids in defs.items() if len(ids) > 1}
    assert not dup, f"{sid} 存在定义完全相同的知识点：{dup}"


def test_rev_practice_definition_is_its_own():
    """点名盯住 D181 修的那一条：`革命的实践` 不能等于 `实践`。"""
    nodes = {n["id"]: n for n in nodes_for_section("sec_A_02")}
    a = (nodes["kn_practice"].get("definition") or "").strip()
    b = (nodes["kn_rev_practice"].get("definition") or "").strip()
    assert a and b and a != b
    assert "环境" in b and "人" in b, b


def test_open_items_carry_no_options_and_no_answer_letter():
    """开放题（费曼/应用/错因诊断）不该带选项与答案字母。

    这些题在 `subjective` 标记上并不统一（错因诊断题多为 False），所以这里按
    「有没有选项」判定，而不是按标记 —— 只看标记会漏掉 106 道错因诊断题。
    """
    bad = []
    for it in ITEMS:
        if it.get("options"):
            continue
        if (it.get("answer") or "").strip():
            bad.append(f"{it['id']}(answer={it['answer']!r})")
        if it.get("type") not in ("application", "error_diagnosis"):
            bad.append(f"{it['id']}(type={it.get('type')!r})")
    assert not bad, f"开放题带了选项外的答案/类型不对：{bad[:8]}"


def test_choice_items_have_valid_answer():
    """带选项的题必须有 2–4 个选项，且答案是范围内的大写字母。"""
    bad = []
    for it in ITEMS:
        opts = it.get("options") or []
        if not opts:
            continue
        ans = (it.get("answer") or "").strip().upper()
        if not 2 <= len(opts) <= 4 or ans not in ("A", "B", "C", "D")[:len(opts)]:
            bad.append(f"{it['id']}(opts={len(opts)}, ans={ans!r})")
    assert not bad, f"选择题选项/答案不合法：{bad[:8]}"


# ---------------- 已有数据库必须吃到内容修正 ----------------

def test_seed_syncs_content_into_existing_database():
    """改过题库文件后，老库里的同一 id 必须被同步（只插不更新＝修正永远不到用户）。"""
    import asyncio
    from core.db_learning import init_learning_db
    from services.learning_db import session_scope
    from services import learning_bootstrap as lb
    from model.models_learning import QuizItem

    target = next(i for i in ITEMS if i["id"] == "q_b04_3")
    stale_node = "kn_b04_cadre"

    async def run():
        await init_learning_db()

        async with session_scope() as s:
            row = await s.get(QuizItem, "q_b04_3")
            if row is None:
                s.add(QuizItem(**{
                    "id": "q_b04_3", "section_id": target["section_id"],
                    "node_id": stale_node, "type": target["type"], "stem": "旧题干",
                    "options": [], "answer": "A", "explanation": "旧解析",
                    "difficulty": 0.5, "source_chunk_id": target["source_chunk_id"],
                    "authority_status": "reviewed", "exempt_marked": False,
                    "trial_only": False, "subjective": False,
                }))
            else:
                row.node_id = stale_node
                row.stem = "旧题干"

        await lb.seed_all()

        async with session_scope() as s:
            res = await s.execute(select(QuizItem).where(QuizItem.id == "q_b04_3"))
            got = res.scalars().first()
            assert got is not None
            assert got.node_id == target["node_id"] == "kn_b04_massline"
            assert got.stem == target["stem"]

    asyncio.run(run())
