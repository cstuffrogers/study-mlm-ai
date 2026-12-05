"""写作训练服务 — spec 002 US6

**只编排，不重写评分**（D12 / SC-14）：三维度评分直接复用既有主观题批改
`quiz_service._grade_application`（结构 0.4 / 概念运用 0.4 / 立场 0.2），
立场校验复用 `TripleCheck`，再用 `build_rubric_card` 取该题知识点的
核心术语与常见误用作为对照——这样「同一段文字在写作页和在章节测试页
拿到的分数一致」，用户不会看到两套标准。

`engine` 诚实标识：后端这条链路全程本地规则（无 LLM），所以恒为 `local`。
App 侧 `local_writing.dart` 用同一套启发式复刻，界面上必须写「本机引擎批改」。
"""
from __future__ import annotations

from datetime import datetime

from content import writing_prompts as wp
from content.knowledge_graph import get_node
from core.grading.rubric import build_rubric_card
from core.verify.triple_check import TripleCheck
from content.concept_keywords import terms_for
from core.guard.orthodoxy import OrthodoxyGuard
from model.models_learning import QuizItem
from services.quiz_service import _grade_application

DIMENSION_WEIGHTS = {"structure": 0.4, "concept_use": 0.4, "stance": 0.2}
DIMENSION_LABELS = {
    "structure": "论证结构",
    "concept_use": "概念运用",
    "stance": "立场准确",
}
MIN_CHARS_HARD = 60

_tc = TripleCheck(guard=OrthodoxyGuard())

# user_id -> {prompt_id: {"drafts": [...], "submissions": [...]}}
_STORE: dict[str, dict] = {}


def _user(user_id: str) -> dict:
    return _STORE.setdefault(user_id or "demo_user", {})


def reset_for_tests() -> None:
    _STORE.clear()


def prompts() -> dict:
    items = wp.prompt_list()
    return {
        "items": items,
        "total": len(items),
        "dimension_weights": dict(DIMENSION_WEIGHTS),
        "dimension_labels": dict(DIMENSION_LABELS),
    }


def _pseudo_quiz(prompt: dict) -> QuizItem:
    node_ids = prompt.get("node_ids") or []
    context = "；".join(prompt.get("reference_points") or [])
    return QuizItem(
        id=f"writing_{prompt['id']}",
        section_id="",
        node_id=node_ids[0] if node_ids else "",
        type="subjective",
        stem=prompt.get("title") or "",
        options=[],
        answer="",
        explanation=context,
        difficulty=0.6,
        source_chunk_id="",
        exempt_marked=False,
        subjective=True,
    )


def _reference_match(prompt: dict, text: str) -> list[dict]:
    """参考要点对照：把要点切成 6 字片段，命中 ≥2 片即视为「已涉及」。

    这是粗糙但可解释的口径 —— 只用来提示「哪条要点还没谈到」，
    不参与分数计算（分数只来自 _grade_application），避免两套评分打架。
    """
    out = []
    for point in prompt.get("reference_points") or []:
        grams = [point[i:i + 6] for i in range(0, max(1, len(point) - 5))]
        hits = sum(1 for g in grams if g and g in text)
        out.append({"point": point, "hit": hits >= 2})
    return out


def _expand_terms(prompt: dict) -> list[str]:
    names = []
    for nid in prompt.get("node_ids") or []:
        node = get_node(nid)
        if node:
            names.append(node.get("name") or "")
    return [n for n in names if n]


def _concept_terms(prompt: dict) -> list[str]:
    """核心术语来源：知识点术语 ∪ 题目关键术语（去重、保序）。

    `_grade_application` 只认 `concept_keywords` 里的术语，而写作题库里有几个
    节点（国家、两类矛盾）在词典里没登记 term —— 那样用户写对了也拿 0 分。
    这里只**扩术语来源**，命中比例公式（min(1, 命中数 / min(3, 术语数))）不换。
    """
    out: list[str] = []
    for nid in prompt.get("node_ids") or []:
        out.extend(terms_for([nid]))
    out.extend(prompt.get("key_terms") or [])
    seen: set[str] = set()
    uniq = []
    for t in out:
        t = (t or "").strip()
        if t and t not in seen:
            seen.add(t)
            uniq.append(t)
    return uniq


def grade(prompt: dict, text: str) -> dict:
    quiz = _pseudo_quiz(prompt)
    graded = _grade_application(quiz, text)
    terms = _concept_terms(prompt)
    if terms:
        hit = [t for t in terms if t in text]
        graded["concept_use"] = round(min(1.0, len(hit) / max(1, min(3, len(terms)))), 4)
        graded["matched_terms"] = hit
    tc = _tc.check(text, retrieved_context=quiz.explanation, mode="application")
    stance = tc["stance"]
    issues = []
    if stance.get("status") == "block":
        issues.extend((stance.get("detail") or [])[:5])
    for issue in (tc.get("terminology") or {}).get("issues") or []:
        issues.append(f"术语红线：{issue.get('term')} 不应写成 {issue.get('forbidden_use')}")
    passed = stance.get("status") != "block" and not issues
    scores = {}
    for key, weight in DIMENSION_WEIGHTS.items():
        val = float(graded.get(key) or 0.0)
        scores[key] = {
            "score": round(val, 4),
            "max": 1.0,
            "weight": weight,
            "comment": graded.get("suggestions", [None])[0] if val < 0.7 else "",
        }
    total = round(sum(scores[k]["score"] * w for k, w in DIMENSION_WEIGHTS.items()), 4)
    return {
        "scores": scores,
        "total": total,
        "stance": {
            "passed": passed,
            "issues": issues,
            "guidance": "" if passed else "存在立场或术语问题：请用正统术语重述你的论证，"
                                           "若在辨析错误说法，请明确标注那是批判对象。",
        },
        "suggestions": graded.get("suggestions") or [],
        "matched_terms": graded.get("matched_terms") or [],
        "reference_match": _reference_match(prompt, text),
        "engine": "local",
    }


def submit(user_id: str, prompt_id: str, text: str) -> dict:
    prompt = wp.prompt_by_id(prompt_id)
    if prompt is None:
        return {"error": "prompt_not_found", "detail": "未找到该题目"}
    body = (text or "").strip()
    if len(body) < MIN_CHARS_HARD:
        return {"error": "too_short", "detail": f"至少写到 {MIN_CHARS_HARD} 字再提交批改"}
    result = grade(prompt, body)
    u = _user(user_id)
    bucket = u.setdefault(prompt_id, {"drafts": [], "submissions": []})
    version = len(bucket["submissions"]) + 1
    submission = {
        "id": f"{int(datetime.utcnow().timestamp() * 1000)}_{prompt_id}_v{version}",
        "prompt_id": prompt_id,
        "text": body,
        "version": version,
        "created_at": int(datetime.utcnow().timestamp() * 1000),
        "chars": len(body),
        **result,
    }
    bucket["submissions"].append(submission)
    return {"submission": submission, "prompt": prompt}


def draft(user_id: str, prompt_id: str) -> dict:
    bucket = _user(user_id).get(prompt_id or "")
    if not bucket or not bucket.get("drafts"):
        return {"prompt_id": prompt_id, "text": "", "updated_at": 0}
    d = bucket["drafts"][-1]
    return {"prompt_id": prompt_id, "text": d["text"], "updated_at": d["updated_at"]}


def save_draft(user_id: str, prompt_id: str, text: str) -> dict:
    if wp.prompt_by_id(prompt_id) is None:
        return {"error": "prompt_not_found", "detail": "未找到该题目"}
    bucket = _user(user_id).setdefault(prompt_id, {"drafts": [], "submissions": []})
    ts = int(datetime.utcnow().timestamp() * 1000)
    bucket["drafts"].append({"text": text or "", "updated_at": ts})
    return {"ok": True, "prompt_id": prompt_id, "updated_at": ts}


def history(user_id: str, prompt_id: str) -> dict:
    bucket = _user(user_id).get(prompt_id or "") or {}
    rows = list(bucket.get("submissions") or [])
    rows.sort(key=lambda r: r["created_at"])
    return {"prompt_id": prompt_id, "items": rows, "total": len(rows)}


def stats(user_id: str) -> dict:
    u = _user(user_id)
    subs = [s for bucket in u.values() for s in bucket.get("submissions") or []]
    by_prompt = {pid: len(b.get("submissions") or []) for pid, b in u.items()}
    return {
        "prompts": len(wp.PROMPTS),
        "submissions": len(subs),
        "by_prompt": by_prompt,
        "avg_total": round(sum(s["total"] for s in subs) / len(subs), 4) if subs else 0.0,
    }


def rubric_for(prompt_id: str) -> dict:
    prompt = wp.prompt_by_id(prompt_id)
    if prompt is None:
        return {"error": "prompt_not_found", "detail": "未找到该题目"}
    node_ids = prompt.get("node_ids") or []
    card = build_rubric_card(node_ids[0] if node_ids else "", "", "") if node_ids else {}
    # 节点术语查不到时（术语词典没登记该节点）退回题目自带的关键术语，
    # 免得评分卡提示区空着。
    terms = list(card.get("terms") or []) or list(prompt.get("key_terms") or [])
    return {
        "prompt_id": prompt_id,
        "terms": terms,
        "misconceptions": card.get("misconceptions") or [],
        "terms_by_node": {nid: _expand_terms({"node_ids": [nid]}) for nid in node_ids},
    }
