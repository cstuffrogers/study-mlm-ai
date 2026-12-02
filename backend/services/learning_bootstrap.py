"""学习闭环内容种子 — 将 routes / knowledge_graph / quiz_bank 灌入 DB（幂等）

启动时与测试前置调用。路线、章节、知识点、依赖边、题库均按主键 upsert。
"""
from __future__ import annotations

import json
import os
import logging
from functools import lru_cache

from sqlalchemy import select

from services.learning_db import session_scope
from model.models_learning import (
    LearningRoute, RouteSection, KnowledgeNode, NodePrerequisite, QuizItem,
)
from content.routes import ROUTES, SECTIONS
from content.knowledge_graph import KNOWLEDGE_NODES, PREREQUISITES

logger = logging.getLogger(__name__)

_QUIZ_DIR = os.path.join(os.path.dirname(__file__), "..", "content", "quiz_bank")


def _load_quiz_items() -> list[dict]:
    """加载 quiz_bank 目录下所有 *.json 的题目（每题自带 section_id）。"""
    import glob
    items: list[dict] = []
    for path in sorted(glob.glob(os.path.join(_QUIZ_DIR, "*.json"))):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        for it in data.get("items", []):
            # 缺省用顶层 section_id 回填（键存在但值为 null 时也要回填：
            # `outline_chapter.json` 的题逐条写了 "section_id": null）
            if not it.get("section_id"):
                it["section_id"] = data.get("section_id") or it["section_id"]
            items.append(it)
    return items


@lru_cache(maxsize=1)
def _section_owner() -> dict[str, str]:
    """知识点 id → 所属章节 id（题库漏写 section_id 时的唯一可靠依据）。"""
    return {n["id"]: n["section_id"] for n in KNOWLEDGE_NODES}


def _section_for(it: dict) -> str:
    """题目的章节归属。

    优先级：题目自己的 section_id（含顶层回填）→ 知识点的所属章节。
    旧版兜底写死了 `or "sec_A_02"` —— 任何漏写 section_id 的新题集都会被
    静默塞进《提纲》那一章（D192 查过：`outline_chapter.json` 顶层本来就写着
    sec_A_02，所以一直没露出来，但兜底本身是随时会踩的地雷）。这里改成按
    知识点归属推断，推不出就直接报错，让内容错误在导入时就暴露。
    """
    sec = it.get("section_id") or _section_owner().get(str(it.get("node_id") or ""))
    if not sec:
        raise ValueError(
            f"题目 {it.get('id')} 既没有 section_id，知识点 {it.get('node_id')} 也不在知识库里")
    return sec


async def seed_all() -> None:
    async with session_scope() as s:
        # 路线
        existing_routes = {r.id for r in (await _all(s, LearningRoute))}
        for r in ROUTES:
            if r["id"] not in existing_routes:
                s.add(LearningRoute(**r))

        # 章节
        existing_secs = {x.id for x in (await _all(s, RouteSection))}
        for sec in SECTIONS:
            if sec["id"] not in existing_secs:
                s.add(RouteSection(
                    id=sec["id"], route_id=sec["route_id"],
                    order_index=sec["order_index"], stage_no=sec["stage_no"],
                    work=sec["work"], title=sec["title"],
                    unlock_threshold=sec.get("unlock_threshold", 0.8),
                    is_foundation=sec.get("is_foundation", False),
                ))

        # 知识点：新增按 id 插入；已有的只同步「内容字段」（定义/名称/权重/锚点）。
        # 只补插不更新会让内容修正永远到不了已有数据库（D181：`革命的实践` 的定义
        # 原先被错写成 `实践` 的复本，老库重启也不会变）。
        existing_nodes = {n.id: n for n in (await _all(s, KnowledgeNode))}
        _defs = _node_definitions()
        for n in KNOWLEDGE_NODES:
            row = existing_nodes.get(n["id"])
            if row is None:
                s.add(KnowledgeNode(
                    id=n["id"], section_id=n["section_id"], name=n["name"],
                    definition=n.get("definition") or _defs.get(n["id"], ""),
                    ability_dim=n["ability_dim"],
                    exam_weight=n["exam_weight"], source_chunk_id=n["source_chunk_id"],
                ))
                continue
            for attr, val in (
                ("name", n["name"]),
                ("definition", n.get("definition") or _defs.get(n["id"], "")),
                ("exam_weight", n["exam_weight"]),
                ("source_chunk_id", n["source_chunk_id"]),
            ):
                if val and getattr(row, attr, None) != val:
                    setattr(row, attr, val)

        # 依赖边（去重）
        existing_edges = {
            (e.node_id, e.prereq_id) for e in (await _all(s, NodePrerequisite))
        }
        for node_id, prereq_id in PREREQUISITES:
            if (node_id, prereq_id) not in existing_edges:
                s.add(NodePrerequisite(node_id=node_id, prereq_id=prereq_id))

        # 题库：新增按 id 插入；已有的按 id 同步内容字段。
        # 题目改过 node_id / 题干 / 选项后，只插不更新的老做法会让旧库里留着
        # 挂错知识点的题（D181 修了 4 处归属 + 3 处沿用错定义的材料）。
        existing_q = {q.id: q for q in (await _all(s, QuizItem))}
        for it in _load_quiz_items():
            row = existing_q.get(it["id"])
            if row is not None:
                _sync_quiz_row(row, it)
                continue
            try:
                sec_id = _section_for(it)
            except ValueError as exc:
                logger.error("题库章节归属无法确定，这题不入库：%s", exc)
                continue
            s.add(QuizItem(
                id=it["id"], section_id=sec_id, node_id=it["node_id"],
                type=it["type"], stem=it["stem"], options=it.get("options", []),
                answer=it.get("answer", ""), explanation=it.get("explanation", ""),
                difficulty=it.get("difficulty", 0.5),
                source_chunk_id=it["source_chunk_id"],
                authority_status=it.get("authority_status", "pending"),
                exempt_marked=it.get("exempt_marked", False),
                trial_only=it.get("trial_only", True),
                subjective=it.get("subjective", False),
            ))
    logger.info("学习闭环内容种子完成")


def _node_definitions() -> dict[str, str]:
    """知识点定义（含 sec_A_02 那 12 个提纲节点从概念表补的定义）。"""
    try:
        from content.chapter_content import nodes_for_section
    except Exception:  # pragma: no cover - 内容层异常不应阻断种子
        return {}
    out: dict[str, str] = {}
    for sec in SECTIONS:
        for n in nodes_for_section(sec["id"]) or []:
            if n.get("definition"):
                out[n["id"]] = n["definition"]
    return out


# 逐字同步的题库字段：内容修正必须追上已有数据库，但不动做题记录。
_QUIZ_SYNC_FIELDS = (
    ("node_id", None), ("section_id", None), ("type", None), ("stem", None),
    ("options", []), ("answer", ""), ("explanation", ""), ("difficulty", 0.5),
    ("source_chunk_id", None), ("authority_status", "pending"),
    ("exempt_marked", False), ("trial_only", True), ("subjective", False),
)


def _sync_quiz_row(row, it: dict) -> None:
    for field, default in _QUIZ_SYNC_FIELDS:
        val = it.get(field, default)
        if val is None:
            continue
        if getattr(row, field, None) != val:
            setattr(row, field, val)


async def _all(s, model):
    if hasattr(s, "execute") and _is_async_session(s):
        res = await s.execute(select(model))
        return res.scalars().all()
    return s.execute(select(model)).scalars().all()


def _is_async_session(s) -> bool:
    try:
        from sqlalchemy.ext.asyncio import AsyncSession
        return isinstance(s, AsyncSession)
    except Exception:
        return False
