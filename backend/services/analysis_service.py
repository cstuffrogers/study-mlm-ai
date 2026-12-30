"""对话证据云端分析（D310 / Phase 2）。

定位：只做「批量抽取 + 归并 + 根因定位」的确定性计算，不保存原始对话，
也不把用户消息交给第三方模型。后续接入 LLM worker 时仍须走这里的证据分级
与置信度口径——服务端只返回带 quote / dialogue_id / message_seq 的可审计
证据，**不去改写客户端本地掌握度**（由客户端拿到 updates 后自行决定合并）。

口径与单机 `frontend/lib/offline/local_evidence.dart` 保持一致：
  · 只分析用户自己输入的消息（role == 'user'），不分析选中原文与 AI 回答；
  · 概念/知识点只认名称、别名、术语逐字出现，命中 0 个不硬凑；
  · 常见错误话术只在陈述句里算 misconception，提问/引号/否定不算；
  · 正向证据须来自至少 2 段不同对话才归并，上限 0.5（单靠对话不到 proficient）。
"""
from __future__ import annotations

import re
from datetime import datetime, timezone

from content import concept_graph as cg
from content.concept_keywords import CONCEPT_KEYWORDS
from content.concept_node_map import NODE_CONCEPTS
from content.knowledge_graph import KNOWLEDGE_NODES, get_node
from content.routes import sections_for_route
from services.mastery_service import compute_score, level_from_score
from services.root_cause_service import diagnose

MAX_CONCEPTS = 6
MAX_NODES = 6
MAX_QUOTE = 120
MAX_DIALOGUES = 200
MAX_MESSAGES_PER_DIALOGUE = 500
MAX_MESSAGE_CHARS = 4000
MIN_DIALOGUES = 2

LEVEL_EXPOSURE = "exposure"
LEVEL_RECOGNITION = "recognition"
LEVEL_APPLICATION = "application"
LEVEL_MISCONCEPTION = "misconception"
LEVEL_INTENSITY = {
    LEVEL_EXPOSURE: 0.15,
    LEVEL_RECOGNITION: 0.35,
    LEVEL_APPLICATION: 0.5,
    LEVEL_MISCONCEPTION: 0.5,
}

_QUESTION_RE = re.compile(
    r"[?？]|吗|呢|为什么|为何|什么|怎么|怎样|如何|哪些|哪个|哪里|是否|能否|可否|"
    r"是不是|能不能|可不可以|请问|请解释|请说明"
)
_EXAMPLE_RE = re.compile(r"比如|例如|举个例子|举例来说|好比|就像|拿.{1,12}来说|以.{1,12}为例")
_PARAPHRASE_RE = re.compile(r"就是|是指|意思是|换句话说|也就是说|我的理解|所谓|本质上|因为")
_ASSERT_RE = re.compile(
    r"我认为|我觉得|其实就是|也就是说|我的理解|本质上是|本质是|说到底|无非是|就是|意味着"
)
_QUOTE_RE = re.compile(r'[“"「『][^”"」』]{0,80}[”"」』]')
_NEG_BEFORE_RE = re.compile(r"不|非|没有|并非|不是|反对|批判|错在|区别于|不同于")
_NEG_AFTER_RE = re.compile(r"错误|不对|错的|不成立|是错的")

_INDEX: dict | None = None


def _index() -> dict:
    """惰性构建节点术语表与概念索引（进程内缓存，内容常量只读）。"""
    global _INDEX
    if _INDEX is not None:
        return _INDEX
    by_cid = {c["id"]: c for c in cg.CONCEPTS}
    terms = {nid: dict(v) for nid, v in CONCEPT_KEYWORDS.items()}
    for nid, hits in NODE_CONCEPTS.items():
        if not hits:
            continue
        row = terms.setdefault(nid, {"terms": [], "misconceptions": []})
        row["terms"] = list(row.get("terms") or [])
        for cid, _how in hits:
            concept = by_cid.get(cid)
            if not concept:
                continue
            for t in (concept["name"], *cg.ALIASES.get(concept["name"], ())):
                if t and t not in row["terms"]:
                    row["terms"].append(t)
        row.setdefault("misconceptions", [])
    concepts = []
    for c in cg.CONCEPTS:
        names = [c["name"], *cg.ALIASES.get(c["name"], ())]
        names = sorted({n for n in names if n and len(n) >= 2}, key=lambda x: -len(x))
        concepts.append((c["id"], c["name"], tuple(names)))
    _INDEX = {
        "terms": terms,
        "concepts": concepts,
        "node_order": {n["id"]: i for i, n in enumerate(KNOWLEDGE_NODES)},
    }
    return _INDEX


def _concepts_in_text(text: str) -> list[dict]:
    hits = []
    for cid, cname, names in _index()["concepts"]:
        if any(n in text for n in names):
            hits.append({"id": cid, "name": cname})
    hits.sort(key=lambda h: (-len(h["name"]), h["name"]))
    return hits[:MAX_CONCEPTS]


def _match_nodes(raw: str, stripped: str) -> list[dict]:
    out = []
    for n in KNOWLEDGE_NODES:
        nid = n["id"]
        name = n["name"].strip()
        if not name:
            continue
        kw = _index()["terms"].get(nid, {})
        terms = [str(t).strip() for t in kw.get("terms", []) if len(str(t).strip()) >= 2]
        name_hit = len(name) >= 2 and name in raw
        hits = []
        for term in terms:
            if term in raw and term not in hits:
                hits.append(term)
        score = 3.0 if name_hit else 0.0
        for term in hits:
            score += 2.0 if len(term) >= 4 else (1.5 if len(term) == 3 else 1.0)
        strong = name_hit or any(len(t) >= 4 for t in hits) or len(hits) >= 2
        if not strong:
            continue
        mcs = []
        for mc in kw.get("misconceptions", []):
            p = str(mc).strip()
            if len(p) < 2:
                continue
            idx = stripped.find(p)
            if idx < 0:
                continue
            pre = stripped[max(0, idx - 4):idx]
            after = stripped[idx + len(p):idx + len(p) + 6]
            if _NEG_BEFORE_RE.search(pre) or _NEG_AFTER_RE.search(after):
                continue
            mcs.append(p)
        out.append(
            {
                "id": nid,
                "name": name,
                "score": score,
                "name_hit": name_hit,
                "hits": hits,
                "misconceptions": mcs,
            }
        )
    out.sort(key=lambda x: (-x["score"], x["id"]))
    return out[:MAX_NODES]


def _has_paraphrase_node(nodes: list[dict]) -> bool:
    return any(n["name_hit"] or len(n["hits"]) >= 2 for n in nodes)


def _stability_seed(score: float) -> float:
    if score < 0.2:
        return 0.1
    if score < 0.45:
        return 0.3
    if score < 0.7:
        return 0.5
    if score < 0.85:
        return 0.7
    return 0.9


_PII_EMAIL = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
_PII_URL = re.compile(r"https?://[^\s，。；、）)】\]>]+", re.IGNORECASE)
_PII_PHONE = re.compile(r"(?<!\d)1[3-9]\d{9}(?!\d)")
_PII_ID = re.compile(r"(?<!\d)\d{17}[\dXx](?!\d)")


def _mask_pii(text: str) -> str:
    """回传 quote 前再脱敏一次：客户端会上传脱敏文本，服务端也不回显可识别信息。"""
    t = _PII_EMAIL.sub("[邮箱]", text)
    t = _PII_URL.sub("[链接]", t)
    t = _PII_ID.sub("[证件号]", t)
    t = _PII_PHONE.sub("[手机号]", t)
    return t


def _quote_of(content: str) -> str:
    t = re.sub(r"\s+", " ", _mask_pii(content)).strip()
    return t if len(t) <= MAX_QUOTE else t[:MAX_QUOTE] + "…"


def analyze_message(content: str, mode: str = "chat") -> dict:
    """分析一条用户消息；返回 shape 与单机 LocalEvidence.analyze 一致。"""
    raw = (content or "").strip()
    if not raw:
        return {"concepts": [], "nodes": [], "matches": [], "level": ""}
    concepts = _concepts_in_text(raw)
    stripped = _QUOTE_RE.sub(" ", raw)
    nodes = _match_nodes(raw, stripped)
    if not nodes and not concepts:
        return {"concepts": [], "nodes": [], "matches": [], "level": ""}
    is_question = mode == "dig" or bool(_QUESTION_RE.search(raw))
    has_mc_node = any(n["misconceptions"] for n in nodes)
    if not is_question and has_mc_node and _ASSERT_RE.search(stripped):
        level = LEVEL_MISCONCEPTION
    elif _EXAMPLE_RE.search(raw):
        level = LEVEL_APPLICATION
    elif _PARAPHRASE_RE.search(stripped) and _has_paraphrase_node(nodes):
        level = LEVEL_RECOGNITION
    else:
        level = LEVEL_EXPOSURE
    matches = []
    for n in nodes:
        node_level = level
        direction = "neutral"
        if level == LEVEL_MISCONCEPTION:
            has_mc = bool(n["misconceptions"])
            node_level = LEVEL_MISCONCEPTION if has_mc else LEVEL_EXPOSURE
            direction = "negative" if has_mc else "neutral"
        elif level in (LEVEL_RECOGNITION, LEVEL_APPLICATION):
            direction = "positive"
        matches.append(
            {
                "node_id": n["id"],
                "node_name": n["name"],
                "level": node_level,
                "direction": direction,
                "intensity": LEVEL_INTENSITY.get(node_level, LEVEL_INTENSITY[LEVEL_EXPOSURE]),
            }
        )
    return {
        "concepts": concepts,
        "nodes": [{"id": n["id"], "name": n["name"]} for n in nodes],
        "matches": matches,
        "level": level,
    }


def _clamp_dialogues(dialogues: list[dict] | None) -> list[dict]:
    out = []
    for d in (dialogues or [])[:MAX_DIALOGUES]:
        if not isinstance(d, dict):
            continue
        did = str(d.get("id") or "").strip()[:100]
        messages = d.get("messages") if isinstance(d.get("messages"), list) else []
        clean_msgs = []
        for seq, m in enumerate(messages[:MAX_MESSAGES_PER_DIALOGUE]):
            if not isinstance(m, dict):
                continue
            if str(m.get("role") or "") != "user":
                continue
            clean_msgs.append(
                {
                    "seq": seq,
                    "content": str(m.get("content") or "")[:MAX_MESSAGE_CHARS],
                    "created_at": str(m.get("created_at") or "")[:40],
                    "mode": str(m.get("mode") or "chat")[:20],
                }
            )
        out.append({"id": did, "messages": clean_msgs})
    return out


def _clean_mastery(raw: dict | None) -> dict[str, dict]:
    out: dict[str, dict] = {}
    if not isinstance(raw, dict):
        return out
    for nid, rec in list(raw.items())[:500]:
        if get_node(str(nid)) is None or not isinstance(rec, dict):
            continue
        basis = {}
        if isinstance(rec.get("basis"), dict):
            for k, v in rec["basis"].items():
                if k in ("accuracy", "difficulty", "stability", "dialogue", "feynman"):
                    try:
                        basis[k] = max(0.0, min(1.0, float(v)))
                    except (TypeError, ValueError):
                        pass
        score = rec.get("score", 0.0)
        try:
            score = max(0.0, min(1.0, float(score)))
        except (TypeError, ValueError):
            score = 0.0
        out[str(nid)] = {
            "node_id": str(nid),
            "score": round(score, 4),
            "level": str(rec.get("level") or level_from_score(score, basis)),
            "basis": basis,
        }
    return out


def analyze_dialogues(
    dialogues: list[dict] | None,
    mastery: dict | None = None,
    route_id: str = "route_A",
) -> dict:
    """批量对话分析：证据抽取 → 对话证据归并 → 薄弱根因与下一步建议。"""
    clean = _clamp_dialogues(dialogues)
    signals: list[dict] = []
    dialogue_summaries = []
    concept_counts: dict[str, dict] = {}
    for d in clean:
        did = d["id"]
        user_n = 0
        msg_summaries = []
        for m in d["messages"]:
            user_n += 1
            a = analyze_message(m["content"], mode=m["mode"] or "chat")
            concepts = a["concepts"]
            nodes = a["nodes"]
            for c in concepts:
                row = concept_counts.setdefault(
                    c["id"], {"id": c["id"], "name": c["name"], "count": 0, "dialogues": set()}
                )
                row["count"] += 1
                if did:
                    row["dialogues"].add(did)
            quote = _quote_of(m["content"])
            for mt in a["matches"]:
                signals.append(
                    {
                        "node_id": mt["node_id"],
                        "node_name": mt["node_name"],
                        "signal_type": "dialogue",
                        "level": mt["level"],
                        "intensity": mt["intensity"],
                        "direction": mt["direction"],
                        "source": "dialogue",
                        "dialogue_id": did,
                        "message_seq": m["seq"],
                        "quote": quote,
                        "created_at": m["created_at"]
                        or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    }
                )
            if concepts or nodes:
                msg_summaries.append(
                    {
                        "seq": m["seq"],
                        "level": a["level"],
                        "concepts": [c["id"] for c in concepts],
                        "nodes": [n["id"] for n in nodes],
                    }
                )
        dialogue_summaries.append(
            {"id": did, "user_messages": user_n, "tagged_messages": msg_summaries}
        )

    # 只升不降：沿用客户端传来的掌握度快照做基线，归并正向对话证据。
    merged = _clean_mastery(mastery)
    grouped: dict[str, list[dict]] = {}
    for s in signals:
        if s["direction"] != "positive":
            continue
        if s["level"] not in (LEVEL_RECOGNITION, LEVEL_APPLICATION):
            continue
        grouped.setdefault(s["node_id"], []).append(s)
    updates = []
    for nid, items in sorted(grouped.items()):
        dids = {s["dialogue_id"] for s in items if s["dialogue_id"]}
        if len(dids) < MIN_DIALOGUES:
            continue
        avg = sum(float(s["intensity"]) for s in items) / len(items)
        value = round(min(0.5, max(0.0, 0.12 * len(dids) + 0.35 * avg)), 4)
        rec = merged.setdefault(
            nid,
            {
                "node_id": nid,
                "score": 0.0,
                "level": "unseen",
                "basis": {},
            },
        )
        basis = dict(rec.get("basis") or {})
        old_value = float(basis.get("dialogue", 0.0) or 0.0)
        if value <= old_value + 1e-9:
            continue
        old_score = float(rec.get("score", 0.0) or 0.0)
        old_level = str(rec.get("level") or "unseen")
        basis["dialogue"] = value
        if basis.get("stability") is None:
            basis["stability"] = _stability_seed(compute_score(basis))
        score = compute_score(basis)
        rec["basis"] = basis
        rec["score"] = score
        rec["level"] = level_from_score(score, basis)
        updates.append(
            {
                "node_id": nid,
                "node_name": (get_node(nid) or {}).get("name", nid),
                "dialogue": value,
                "score_before": round(old_score, 4),
                "score_after": score,
                "level_before": old_level,
                "level_after": rec["level"],
                "dialogues": len(dids),
                "quotes": [
                    {
                        "dialogue_id": s["dialogue_id"],
                        "message_seq": s["message_seq"],
                        "quote": s["quote"],
                    }
                    for s in items[:3]
                ],
            }
        )

    # 根因与下一步：先看已评估但未达标的节点；没有薄弱点则按路线找第一个未达标节点。
    route_sections = sections_for_route(route_id) if route_id else []
    route_node_ids = []
    for sec in route_sections:
        for n in KNOWLEDGE_NODES:
            if n["section_id"] == sec["id"]:
                route_node_ids.append(n["id"])
    mcs = {
        s["node_id"]
        for s in signals
        if s["direction"] == "negative" and s["level"] == LEVEL_MISCONCEPTION
    }
    weak = [
        nid
        for nid in route_node_ids
        if nid in merged and float(merged[nid].get("score", 0.0) or 0.0) < 0.8
    ]
    root = diagnose(merged, weak, threshold=0.8, misconception_ids=mcs) if weak else None
    next_node = None
    if root is not None:
        node = get_node(root["node_id"]) or {}
        why = (
            "这段对话里出现常见误解，建议先做一个验证题"
            if root["kind"] == "misconception"
            else "这是更基础的未达标前置，建议先补强"
        )
        next_node = {
            "node_id": root["node_id"],
            "name": root.get("name", ""),
            "section_id": node.get("section_id", ""),
            "kind": root["kind"],
            "reason": why,
        }
    else:
        for nid in route_node_ids:
            score = float((merged.get(nid) or {}).get("score", 0.0) or 0.0)
            if score < 0.8:
                node = get_node(nid) or {}
                next_node = {
                    "node_id": nid,
                    "name": node.get("name", nid),
                    "section_id": node.get("section_id", ""),
                    "kind": "unseen" if nid not in merged else "weak",
                    "reason": "建议从这一节开始继续学习",
                }
                break

    tags = len(signals)
    evidence_confidence = round(min(0.95, tags / (tags + 4.0)), 4) if tags else 0.0
    concepts_out = [
        {
            "id": row["id"],
            "name": row["name"],
            "count": row["count"],
            "dialogues": len(row["dialogues"]),
        }
        for row in concept_counts.values()
    ]
    concepts_out.sort(key=lambda x: (-x["count"], x["id"]))
    return {
        "route_id": route_id,
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "summary": {
            "dialogues": len(clean),
            "user_messages": sum(d["user_messages"] for d in dialogue_summaries),
            "tagged_messages": sum(len(d["tagged_messages"]) for d in dialogue_summaries),
            "evidence_count": len(signals),
            "concept_count": len(concepts_out),
            "node_count": len(grouped) + len({s["node_id"] for s in signals if s["direction"] != "positive"}),
            "updated_nodes": len(updates),
            "confidence": evidence_confidence,
        },
        "concepts": concepts_out,
        "dialogues": dialogue_summaries,
        "evidence": signals[:1000],
        "updates": updates,
        "mastery": merged,
        "root_cause": root,
        "next_step": next_node,
    }


def validate_limit(dialogues: list | None, mastery: dict | None) -> None:
    if len(dialogues or []) > MAX_DIALOGUES:
        raise ValueError(f"对话数量超过上限（{MAX_DIALOGUES}）")
    if len(mastery or {}) > 500:
        raise ValueError("知识点掌握度条目过多")
