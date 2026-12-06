"""QuizService — 出题 / 判分 / 错因归类 / 主观题三维批改（Orthodoxy 门禁）

正统性门禁（FR-022/023）：
  - 每题必须带 source_chunk_id；缺则拒绝出题；
  - authority_status=pending 或 trial_only 的题仅作练习，不计入正式掌握度；
  - 错误诊断题的故意错误项 exempt_marked=True，判分时走豁免（不因“提到错误话术”被防偏离误杀）。
"""
from __future__ import annotations

from datetime import datetime
import re

from sqlalchemy import select

from core.config import QUIZ_SIZE_MAX
from services.learning_db import session_scope
from services import mastery_service as ms
from core.verify.triple_check import TripleCheck
from core.guard.orthodoxy import OrthodoxyGuard
from core.llm.router import LLMRouter
from core.grading.rubric import build_rubric_card
from content.knowledge_graph import get_node
from model.models_learning import QuizItem, QuizAttempt, SectionTest, DiagnosticTest

# 立场偏移关键词（用于客观题“选了西马/修正主义话术”判定为 stance_deviation）
_DEVIATION_KEYWORDS = ("市场社会主义", "资产阶级", "宪法爱国", "交往理性", "单向度", "博弈论", "去革命")

# 主观题评分预筛阈值（5 档触发：只模糊区间调 LLM，省成本）
_GRADE_TIER_HIGH = 0.90   # 启发式预分 ≥ 此值视为明显好，不调 LLM
_GRADE_TIER_LOW = 0.40    # 启发式预分 ≤ 此值视为明显差，不调 LLM
_GRADE_MIN_LEN = 10       # 作答最短字数，低于则不调 LLM

_tc = TripleCheck(guard=OrthodoxyGuard())


def _is_async_session(s) -> bool:
    try:
        from sqlalchemy.ext.asyncio import AsyncSession
        return isinstance(s, AsyncSession)
    except Exception:
        return False


async def _exec(s, stmt):
    if _is_async_session(s):
        return await s.execute(stmt)
    return s.execute(stmt)


async def _flush(s):
    if _is_async_session(s):
        await s.flush()
    else:
        s.flush()


class OrthodoxyViolation(Exception):
    pass


async def _items_for_section(section_id: str) -> list[QuizItem]:
    async with session_scope() as s:
        res = await _exec(s, select(QuizItem).where(QuizItem.section_id == section_id))
        return list(res.scalars().all())


# ------------------------------------------------------------ 出题口径（D176）
#
# D169 曾按「易 / 中 / 难 / 拓展」分档出题。用户实报：档与档之间并不是真难，
# 而是**同一个知识点换一种问法**（易＝四段定义里挑一条、中＝给出定义反查概念名、
# 难＝四条配对里找张冠李戴、拓展＝复述/举例），一章只 3 个知识点却出 12 道题，
# 于是同一句定义被问四遍 —— 分档反而成了「重复」的来源。
#
# 现在不再分难度档，改为**一个知识点只出一道**：
#   · 按 node_id 分组，一个知识点一题，题量 = 本章知识点数（上限 QUIZ_SIZE_MAX）；
#   · 同一知识点的多个变体留作重考轮换（最近两次做过的优先避开）；
#   · 一套卷子里最多 1 道应用题 + 1 道费曼题（评分维度互补，也不让人连写两篇）。
CHALLENGE_APPLY = "apply"
CHALLENGE_FEYN = "feyn"

# 客观题内部优先出「直接考表述」的题型，其次推演，最后错误诊断
_TYPE_RANK = {
    "concept_discrimination": 0,
    "text_location": 0,
    "logical_deduction": 1,
    "error_diagnosis": 2,
}


def challenge_kind(it: QuizItem) -> str:
    """拓展题种类：应用题 / 费曼自述题 / 空（客观题）。"""
    if it.type == "application":
        return CHALLENGE_APPLY
    return CHALLENGE_FEYN if it.subjective else ""


def _type_rank(it: QuizItem) -> int:
    if challenge_kind(it):
        return 9  # 客观题永远排在主观/应用题前面
    return _TYPE_RANK.get(it.type, 3)


def _node_key(it: QuizItem) -> str:
    """知识点键：同一 node_id 视为同一知识点（没有 node 时退到题号）。"""
    return (it.node_id or it.id or "").strip()


def _stem_key(it: QuizItem) -> str:
    return "".join((it.stem or "").split())


# 生成式「模板题」的题干句式：四段真实定义里挑出属于「X」的那一条（D176 保留的唯一
# 客观题档，见 content/expand_quiz_bank.py）。它不该被删 —— 知识点没有手写题时还要靠它
# 兜底；但读者连着两次做同一章会撞见同一句式，所以组内排序把它压到最后（D213）。
# 注意别用 ^ 锚定：有两条是带「（社会主义建设视角）」前缀的同一种句式。
_FORMULA_STEM = re.compile(r"关于「.+」，下列说法正确的是？$")


def is_formula_item(it: QuizItem) -> bool:
    """是否为生成式模板题（题干是「关于「X」，下列说法正确的是？」固定句式）。"""
    return bool(_FORMULA_STEM.search((it.stem or "").strip()))


async def _recent_item_ids(user_id: str, section_id: str, last_tests: int = 2) -> set[str]:
    """同一章最近两次做过的题号：重考时优先换一批，不再原样重复（D169）。"""
    async with session_scope() as s:
        res = await _exec(s, select(SectionTest).where(
            SectionTest.user_id == user_id,
            SectionTest.section_id == section_id,
        ).order_by(SectionTest.created_at.desc()).limit(last_tests))
        out: set[str] = set()
        for t in res.scalars().all():
            for iid in (t.item_ids or []):
                out.add(str(iid))
        return out


def _select_items(items: list[QuizItem], exclude_ids: set[str] | None = None,
                  seed: int = 0) -> list[QuizItem]:
    """一个知识点只出一道（D176）。

    旧版按「易/中/难/拓展」名额取题，但题库里同知识点的各档其实只是同一句定义
    换种问法 —— 一章 3 个知识点被问成 12 道题，看上去全是重复。现在：
      ① 按 node_id 分组，**每个知识点只出一道**，题量 = 知识点数（上限 QUIZ_SIZE_MAX）；
      ② 组内优先出客观题（概念辨析 > 逻辑推演 > 错误诊断），`exclude_ids`
         （最近两次做过的题）优先避开，`seed` 让同一组的变体轮换；
      ③ 费曼自述题每卷必出（≥ 2 个知识点时）；知识点 ≥ 6 时再配 1 道应用题，
         两者评分维度互补，均排在卷末。
    """
    import random

    exclude = exclude_ids or set()
    groups: dict[str, list[QuizItem]] = {}
    order: list[str] = []
    seen_stems: set[str] = set()
    for it in items:
        stem = _stem_key(it)
        if stem and stem in seen_stems:
            continue  # 题干完全重复的只留一条
        seen_stems.add(stem)
        key = _node_key(it)
        if key not in groups:
            groups[key] = []
            order.append(key)
        groups[key].append(it)

    nodes = order[:QUIZ_SIZE_MAX]
    rnd = random.Random(seed)

    # 组内排序：手写题优先 → 没做过的在前 → 客观题优先 → 题型优先；同档变体用 seed 轮换。
    # 「手写题优先」必须在 exclude 之前（D213）：同一知识点既有手写题又有模板题时，
    # 宁可重做那道手写题，也不要给用户换一道「关于「X」，下列说法正确的是？」。
    ranked: dict[str, list[QuizItem]] = {}
    for key in nodes:
        cands = list(groups[key])
        rnd.shuffle(cands)
        cands.sort(key=lambda it: (1 if is_formula_item(it) else 0,
                                   1 if it.id in exclude else 0, _type_rank(it)))
        ranked[key] = cands

    # 拓展名额：费曼自述题**每卷必出**（它是「能不能用自己的话讲清」的唯一信号），
    # 知识点够多（≥ 6）时再配一道应用题，两者评分维度互补。
    # 写主观题费时，所以最多就这两道，不因知识点多而线性变多。
    slots: list[str] = []
    if len(nodes) >= 6:
        slots = [CHALLENGE_FEYN, CHALLENGE_APPLY]
    elif len(nodes) >= 2:
        slots = [CHALLENGE_FEYN]

    picked: dict[str, QuizItem] = {}
    for kind in slots:
        for key in rnd.sample(nodes, len(nodes)):
            if key in picked:
                continue
            cand = next((it for it in ranked[key]
                         if challenge_kind(it) == kind and it.id not in exclude), None)
            if cand is not None:
                picked[key] = cand
                break

    for key in nodes:
        if key in picked:
            continue
        cands = ranked[key]
        objective = [it for it in cands if not challenge_kind(it)]
        if objective:
            picked[key] = objective[0]
            continue
        # 这个知识点题库里根本没有客观变体（只有费曼/应用两个变体）：补位时
        # 先选「本章还没用过的种类」，否则会和前面那道费曼撞成两道费曼题
        # （D181：sec_B_02 的「政权问题」就只有 feyn/apply，抽取顺序一变就红）。
        used = {challenge_kind(it) for it in picked.values()}
        free = [it for it in cands if challenge_kind(it) not in used]
        picked[key] = (free or cands)[0]

    chosen = [picked[key] for key in nodes]
    # 客观题在前，拓展题在卷末（稳定排序，组内保持知识点顺序）
    chosen.sort(key=lambda it: 1 if challenge_kind(it) else 0)
    return chosen



def _norm_choice(s: str) -> str:
    """客观题选项归一化：去空白、取首个字母、转大写。"""
    t = (s or "").strip().upper()
    if not t:
        return ""
    return t[0]


def _public_item(it: QuizItem) -> dict:
    """下发题面：不含 answer / explanation / error_category（判分时再返回）"""
    if not it.source_chunk_id:
        raise OrthodoxyViolation(f"题目 {it.id} 缺少溯源 chunk_id，拒绝出题")
    return {
        "id": it.id, "type": it.type, "stem": it.stem, "options": it.options,
        "difficulty": it.difficulty,
        "subjective": it.subjective,
        "application": it.type == "application",
        "source_chunk_id": it.source_chunk_id,
        "authority_status": it.authority_status,
        "exempt_marked": it.exempt_marked,
        "trial_only": _is_trial_only(it),
    }


def _is_official(it: QuizItem) -> bool:
    """是否为已审题（可计入正式掌握度）"""
    return it.authority_status == "reviewed" and not it.trial_only


def _is_trial_only(it: QuizItem) -> bool:
    """待审/试点题：仅练习不计正式掌握度"""
    return bool(it.trial_only) or it.authority_status != "reviewed"


async def start_section_test(user_id: str, section_id: str, route_id: str) -> dict:
    items = await _items_for_section(section_id)
    if not items:
        raise OrthodoxyViolation(f"章节 {section_id} 暂无题库，降级为按段落学习 + 简化测试")
    # 出题口径（D176）：一个知识点只出一道，题量 = 本章知识点数（上限 QUIZ_SIZE_MAX）。
    # 不再按「易/中/难」名额出题 —— 那些档只是同一句定义换种问法。
    excluded = await _recent_item_ids(user_id, section_id)
    # 种子必须**跨进程稳定**：早先用内置 hash()，而 str 的 hash 每个进程随机化，
    # 于是同一章节每次启动选出的题不一样 —— 掌握度在 0.8 阈值上下漂移，
    # 测试偶发红/偶发绿，用户也会觉得「同一章两次考的题差太多」。
    # crc32 与前端 `seedForSection` 一样是内容确定的。
    chosen = _select_items(items, exclude_ids=excluded,
                           seed=_seed_for_section(section_id, len(excluded)))
    public = [_public_item(it) for it in chosen]
    async with session_scope() as s:
        test = SectionTest(user_id=user_id, section_id=section_id, route_id=route_id,
                           item_ids=[it.id for it in chosen], status="in_progress")
        s.add(test)
        await _flush(s)
        test_id = test.id
    return {"test_id": test_id, "section_id": section_id, "items": public}


async def start_retry_test(user_id: str, section_id: str,
                         item_ids: list[str], route_id: str) -> dict:
    """错题重练 / 同类重练（D238）：按指定题号开一张单题量的小卷。

    与 `start_section_test()` 的区别只有一点：**不出新题**，直接用调用方给的题号。
    出题口径不变（无溯源拒出、待审题只练习不计分），所以复用的仍是 `_public_item()`
    与 `submit_test()` —— 重练出来的分数、掌握度回写、错因诊断与章节测试完全同一条流水，
    用户不会看到「重练算分、正式不算」这种两套账。

    题号里有本 section 不存在的（题库改动过、旧机器升级）就跳过；
    一个都不剩才报错 —— 否则界面会开出一张空卷。
    """
    items = await _items_for_section(section_id)
    by_id = {it.id: it for it in items}
    chosen: list[QuizItem] = []
    seen: set[str] = set()
    for iid in item_ids:
        it = by_id.get(iid)
        if it is None or it.id in seen:
            continue
        if not (it.source_chunk_id or "").strip():
            raise OrthodoxyViolation(f"题目 {it.id} 缺少溯源 chunk_id，拒绝出题")
        seen.add(it.id)
        chosen.append(it)
    if not chosen:
        raise OrthodoxyViolation(f"章节 {section_id} 里找不到可重练的题目")
    public = [_public_item(it) for it in chosen]
    async with session_scope() as s:
        test = SectionTest(user_id=user_id, section_id=section_id, route_id=route_id,
                           item_ids=[it.id for it in chosen], status="in_progress")
        s.add(test)
        await _flush(s)
        test_id = test.id
    return {"test_id": test_id, "section_id": section_id, "items": public}


def _classify_error(quiz: QuizItem, chosen_text: str) -> str:
    if any(k in (chosen_text or "") for k in _DEVIATION_KEYWORDS):
        return "stance_deviation"
    if quiz.type in ("concept_discrimination", "error_diagnosis"):
        return "concept_layer_confusion"
    return "real_unknown"


# 错因编码 → 面向学习者的说法。前端也有一份同样的映射（local_quiz.dart），
# 这里返回中文标签，避免把内部编码直接甩给学习者。
ERROR_CATEGORY_LABELS = {
    "real_unknown": "真不会",
    "concept_layer_confusion": "概念层级混淆",
    "stance_deviation": "立场偏移",
    "careless": "粗心",
    "concept_application": "概念运用不准",
    "term_misuse": "术语使用不当",
}

_ERROR_ADVICE = {
    "stance_deviation": "所选说法偏离经典立场（含非正统话语），作答时请使用正统术语与原著原意。",
    "concept_layer_confusion": "本题考概念辨析，把不同层次或相邻概念混在了一起；先分清概念的定义边界，再判断哪一句符合原著。",
    "concept_application": "原理本身说得过去，但扣错了现实对象或条件；先把材料里的关键条件与原理的适用范围对齐。",
    "term_misuse": "术语用得不准：用词偏离经典表述，建议改用原著术语重述一遍论证。",
    "real_unknown": "这一知识点还没有真正掌握：对照解析回看原句，再用自己的话复述一遍原理。",
    "careless": "思路大致对，但选项读漏或看反了；答题时先把每个选项读完再判断。",
}


def _err_label(code: str) -> str:
    code = (code or "").strip()
    return ERROR_CATEGORY_LABELS.get(code, code)


def _err_advice(code: str) -> str:
    return _ERROR_ADVICE.get((code or "").strip(), "")


def _prescreen_subjective(quiz: QuizItem, answer: str) -> dict:
    """5 档预筛：决定是否调 LLM 精评，省成本。

    tier 0: 空/超短作答 → 不调 LLM
    tier 1: stance=block（非豁免）→ 不调 LLM
    tier 2: 启发式预分 >0.90 或 <0.40 → 不调 LLM
    tier 3: 预分 0.40-0.90 → 调 LLM
    """
    ans = (answer or "").strip()
    if len(ans) < _GRADE_MIN_LEN:
        return {"tier": 0, "pre_score": 0.0, "stance_status": "pass",
                "exempt": bool(quiz.exempt_marked), "text_len": len(ans)}
    tc = _tc.check(ans, retrieved_context=quiz.explanation, mode="feynman")
    stance_status = tc["stance"]["status"]
    exempt = bool(quiz.exempt_marked)
    # tier 1: 立场 block（非豁免）→ 不调 LLM
    if stance_status == "block" and not exempt:
        return {"tier": 1, "pre_score": 0.3, "stance_status": stance_status,
                "exempt": exempt, "text_len": len(ans)}
    # 启发式预分（与 _grade_subjective 同口径）
    has_deviation = any(k in ans for k in _DEVIATION_KEYWORDS)
    dev_active = has_deviation and not exempt
    stance_ok = stance_status == "pass" or exempt
    term_status = tc["terminology"]["status"]
    terminology = 1.0 if (stance_ok and term_status == "pass" and not dev_active) else 0.35
    logic = 0.9 if len(ans) >= 20 else 0.5
    if any(x in ans for x in ("因为", "所以", "因此", "只有", "才能")):
        logic = min(1.0, logic + 0.05)
    concept = 1.0 if (not dev_active and (stance_status != "block" or exempt)) else 0.3
    pre_score = round((terminology + logic + concept) / 3, 4)
    if pre_score >= _GRADE_TIER_HIGH or pre_score <= _GRADE_TIER_LOW:
        return {"tier": 2, "pre_score": pre_score, "stance_status": stance_status,
                "exempt": exempt, "text_len": len(ans)}
    return {"tier": 3, "pre_score": pre_score, "stance_status": stance_status,
            "exempt": exempt, "text_len": len(ans)}


def _build_batch_grade_prompt(tasks: list[tuple[str, QuizItem, str, dict]]) -> str:
    """构造批量评分 prompt：多题合并，一次调用返回多题 JSON。

    锚定基准卡（原文+术语+误用+踩分点），LLM 只评语义三维度，立场由系统把关。
    """
    parts = [
        "你是正统马哲体系的阅卷人，对以下多道题的作答逐题评分。",
        "立场红线由系统把关，你只评语义三维度（术语准确度/逻辑自洽/概念层次），不要判断立场。",
        "",
        "【评分 rubric】（每维度 0-1）",
        "1. terminology_orthodoxy：术语准确度，是否准确运用核心术语，有无误用",
        "2. logic_coherence：逻辑自洽，原理—推理—结论链条是否完整",
        "3. concept_layer：概念层次，是否触及概念在体系中的真实含义",
        "",
        "【输出】严格 JSON 数组，每题一个对象，不要其他文字：",
        '[{"item_id":"题号","terminology_orthodoxy":0.0,"logic_coherence":0.0,'
        '"concept_layer":0.0,"score":0.0,"suggestions":["..."],"issues":["..."],"confidence":0.0}]',
        "confidence 是对本评分的把握度（0-1）。",
        "",
        "=" * 40,
    ]
    for qid, q, answer, rubric in tasks:
        parts.append(f"【题目 {qid}】")
        parts.append(f"知识节点：{q.node_id}")
        parts.append(f"题目：{q.stem}")
        parts.append(f"标准解析：{rubric['explanation'] or '（无）'}")
        if rubric["source_text"]:
            parts.append(f"原文分片：{rubric['source_text'][:200]}")
        if rubric["terms"]:
            parts.append(f"核心术语（应准确运用）：{'、'.join(rubric['terms'][:6])}")
        if rubric["misconceptions"]:
            parts.append(f"常见误用（出现扣分）：{'、'.join(rubric['misconceptions'][:4])}")
        if rubric["rubric_points"]:
            parts.append("踩分点清单：")
            for p in rubric["rubric_points"]:
                parts.append(f"  - {p}")
        parts.append(f"【用户作答】{answer}")
        parts.append("")
    return "\n".join(parts)


def _parse_batch_grade_response(text: str, item_ids: list[str]) -> dict[str, dict]:
    """解析批量评分返回的 JSON 数组，按 item_id 映射。失败返回空。"""
    import json as _json
    import re as _re
    results: dict[str, dict] = {}
    if not text:
        return results
    def _try_parse(data):
        if isinstance(data, list):
            for item in data:
                if isinstance(item, dict) and "item_id" in item:
                    results[str(item["item_id"])] = item
    try:
        _try_parse(_json.loads(text))
        if results:
            return results
    except (ValueError, _json.JSONDecodeError):
        pass
    m = _re.search(r"\[[\s\S]*\]", text)
    if m:
        try:
            _try_parse(_json.loads(m.group(0)))
        except (ValueError, _json.JSONDecodeError):
            pass
    return results


def _apply_stance_correction(quiz: QuizItem, answer: str, llm_data: dict) -> dict:
    """维度隔离 + 立场校正 + 术语后置复核。

    LLM 只提供语义三维度，立场由系统校验决定（维度隔离，防立场漂移）。
    防高分洗白：stance=block 时总分封顶 0.35，概念层封顶 0.3。
    术语后置复核：TripleCheck 术语红线判误用时，术语分封顶 0.35。
    """
    def _clamp(v):
        try:
            return max(0.0, min(1.0, float(v)))
        except (TypeError, ValueError):
            return 0.0
    terminology = _clamp(llm_data.get("terminology_orthodoxy"))
    logic = _clamp(llm_data.get("logic_coherence"))
    concept = _clamp(llm_data.get("concept_layer"))
    suggestions = list(llm_data.get("suggestions") or [])
    issues = list(llm_data.get("issues") or [])
    confidence = _clamp(llm_data.get("confidence"))

    # 系统立场校验（维度隔离：立场不采信 LLM）
    tc = _tc.check(answer, retrieved_context=quiz.explanation, mode="feynman")
    stance_status = tc["stance"]["status"]
    exempt = bool(quiz.exempt_marked)
    has_deviation = any(k in (answer or "") for k in _DEVIATION_KEYWORDS)
    dev_active = has_deviation and not exempt

    # 术语后置复核：系统判术语误用或偏离关键词 → 术语分封顶
    if tc["terminology"]["status"] != "pass" or dev_active:
        terminology = min(terminology, 0.35)

    grading_source = "llm"
    # 防高分洗白：stance=block（非豁免）→ 概念层与术语层封顶
    if stance_status == "block" and not exempt:
        concept = min(concept, 0.3)
        terminology = min(terminology, 0.35)
        grading_source = "llm_stance_adjusted"
    # 低置信标记
    if confidence < 0.5:
        grading_source = "llm_low_conf"

    score = round((terminology + logic + concept) / 3, 4)
    return {
        "terminology_orthodoxy": round(terminology, 4),
        "logic_coherence": round(logic, 4),
        "concept_layer": round(concept, 4),
        "suggestions": suggestions or ["表述基本符合要求，可补充一个原文例证"],
        "score": score,
        "stance": "pass" if exempt else ("block" if dev_active else stance_status),
        "issues": issues,
        "confidence": round(confidence, 4),
        "grading_source": grading_source,
    }


def _seed_for_section(section_id: str, excluded_count: int) -> int:
    """章节内乱序种子（与前端 local_quiz.seedForSection 同口径：内容确定）。

    `hash()` 在 Python 里对 str 是**进程级随机化**的（PYTHONHASHSEED），
    拿它当种子会让同一章节每次启动选出不同题集：掌握度在阈值附近抖动、
    测试偶发失败、用户「重考」也拿不到稳定对照。crc32 只依赖内容。
    """
    import zlib

    return zlib.crc32(f"{section_id}:{excluded_count}".encode("utf-8")) % (2 ** 31)


def _grade_subjective(quiz: QuizItem, answer: str) -> dict:
    """三维度批改：术语正统性 / 逻辑自洽 / 概念层次（FR-014），给建议不代写。

    FR-022 豁免：故意错误项（辩难/批判对象，exempt_marked=True）不做偏离惩罚，
    避免因作答中提及错误话术被防偏离引擎误杀，与 _grade_application 对齐。
    """
    tc = _tc.check(answer, retrieved_context=quiz.explanation, mode="feynman")
    stance = tc["stance"]
    term = tc["terminology"]
    # 显式偏离关键词（西马/修正主义话术）——直接拉低术语正统性
    has_deviation = any(k in (answer or "") for k in _DEVIATION_KEYWORDS)
    # 豁免：故意错误项不做偏离惩罚（与 _grade_application 对齐）
    exempt = bool(quiz.exempt_marked)
    dev_active = has_deviation and not exempt
    # 豁免时立场判定视为通过（偏离话术是故意错误项的正常内容）
    stance_ok = stance["status"] == "pass" or exempt
    terminology_orthodoxy = 1.0 if (stance_ok and term["status"] == "pass" and not dev_active) else 0.35
    # 逻辑自洽（启发式：长度与关键词覆盖）
    logic = 0.9 if len(answer.strip()) >= 20 else 0.5
    if any(x in answer for x in ("因为", "所以", "因此", "只有", "才能")):
        logic = min(1.0, logic + 0.05)
    # 概念层次（是否混入近义/错误用法）
    concept_layer = 1.0
    if not exempt and (stance["status"] == "block" or has_deviation):
        concept_layer = 0.3
    # 几乎未作答（极短、无内容）不应靠「术语没写错」白拿高分：
    # 早先一个 "X" 能得 (1.0+0.5+1.0)/3≈0.83，直接被判为答对。
    if len((answer or "").strip()) < 10:
        terminology_orthodoxy = min(terminology_orthodoxy, 0.2)
        logic = min(logic, 0.1)
        concept_layer = min(concept_layer, 0.2)
    suggestions = []
    if terminology_orthodoxy < 0.6:
        suggestions.append("建议使用正统术语，避免西马/修正主义话语（如“市场社会主义”“交往理性”）")
    if logic < 0.7:
        suggestions.append("论证偏简，建议补充“原理—推理—结论”的完整链条")
    if concept_layer < 0.6:
        suggestions.append("存在概念层次混淆，注意区分“实践”与“理论活动”")
    score = round((terminology_orthodoxy + logic + concept_layer) / 3, 4)
    return {
        "terminology_orthodoxy": round(terminology_orthodoxy, 4),
        "logic_coherence": round(logic, 4),
        "concept_layer": round(concept_layer, 4),
        "suggestions": suggestions or ["表述基本符合要求，可补充一个原文例证"],
        "score": score,
        "stance": "pass" if exempt else ("block" if has_deviation else stance["status"]),
    }


def _grade_application(quiz: QuizItem, answer: str) -> dict:
    """应用题/案例题论证评分（P1-②，rubric 三维）：
      structure（结构完整）/ concept_use（概念运用）/ stance（立场正确）。
    给建议不代写；故意错误项 exempt_marked 时不做偏离惩罚。
    """
    from content.concept_keywords import terms_for, misconceptions_for
    ans = (answer or "")
    node = get_node(quiz.node_id)
    node_ids = [quiz.node_id]
    terms = terms_for(node_ids)
    misconceptions = misconceptions_for(node_ids)
    if not terms:
        # 概念词典没覆盖到这条节点时，退回到知识点名/题干里的「引号词」，
        # 否则 concept_use 恒为 0、应用题永远判不及格（D169 新题多为新节点）。
        name = (node or {}).get("name") or ""
        m = re.search(r"「([^」]{2,20})」", quiz.stem or "")
        fallback = name or (m.group(1) if m else "")
        if fallback:
            terms = [fallback]
    # 1) 概念运用：命中核心术语比例
    hit = [t for t in terms if t in ans]
    concept_use = round(min(1.0, len(hit) / max(1, min(3, len(terms)))), 4)
    # 2) 结构：是否给出例证/因果链/结论（启发式）
    structure = 0.5
    if len(ans.strip()) >= 30:
        structure += 0.2
    if any(x in ans for x in ("例如", "比如", "因为", "所以", "因此", "这体现", "这说明", "可见")):
        structure += 0.2
    structure = round(min(1.0, structure), 4)
    # 3) 立场：误用错误话术或防偏离拦截 → 降低
    mis_hit = [m for m in misconceptions if m in ans]
    tc = _tc.check(ans, retrieved_context=quiz.explanation, mode="application")
    has_deviation = any(k in ans for k in _DEVIATION_KEYWORDS)
    if quiz.exempt_marked:
        stance = 1.0
    else:
        stance = 1.0 if (tc["stance"]["status"] == "pass" and not has_deviation and not mis_hit) else 0.3
    suggestions = []
    if concept_use < 0.6:
        suggestions.append("答题较少运用核心概念，建议显式引入：" + "、".join(terms[:4]))
    if structure < 0.7:
        suggestions.append("论证结构偏弱，建议按『原理—结合具体案例—得出结论』展开")
    if stance < 0.6:
        suggestions.append("存在概念误用或立场偏移，注意运用正统术语（避免：" + "、".join(misconceptions[:3]) + "）")
    score = round(0.4 * structure + 0.4 * concept_use + 0.2 * stance, 4)
    return {
        "structure": structure,
        "concept_use": concept_use,
        "stance": stance,
        "matched_terms": hit,
        "suggestions": suggestions or ["论证完整、概念运用准确，可再举一个现实例证升华"],
        "score": score,
    }


async def submit_test(test_id: str, user_id: str, answers: list[dict]) -> dict:
    # 取测试与题目
    async with session_scope() as s:
        res = await _exec(s, select(SectionTest).where(SectionTest.id == test_id))
        test = res.scalars().first()
        if test is None:
            raise ValueError("测试不存在")
        # 幂等保护：同一次测试只能提交一次；重复提交（双击/网络重试）不得再次回写掌握度，
        # 否则会把同一节点的 accuracy 覆盖成新一次作答结果，污染学情（真实缺陷）。
        if test.status == "submitted":
            raise ValueError("该测试已提交，请勿重复提交")
        item_ids = test.item_ids
        res = await _exec(s, select(QuizItem).where(QuizItem.id.in_(item_ids)))
        quiz_map = {q.id: q for q in res.scalars().all()}
        section_id, route_id = test.section_id, test.route_id

    ans_by_id = {a["item_id"]: a for a in answers}

    # 主观题评分：5 档预筛 + 维度隔离 + 批量 LLM（立场由系统，语义由 LLM）
    # 先收集主观题，模糊区间（tier 3）批量调 LLM，其余直接启发式，省成本。
    subjective_grades: dict[str, dict] = {}
    subjective_llm_tasks: list[tuple[str, QuizItem, str, dict]] = []
    router = LLMRouter()
    for qid in item_ids:
        q = quiz_map.get(qid)
        if q is None or not q.subjective:
            continue
        ans_text = ans_by_id.get(qid, {}).get("answer", "")
        ps = _prescreen_subjective(q, ans_text)
        if ps["tier"] == 3:
            rubric = build_rubric_card(
                q.node_id, q.source_chunk_id or "", q.explanation or "")
            subjective_llm_tasks.append((qid, q, ans_text, rubric))
        else:
            fb = _grade_subjective(q, ans_text)
            fb["grading_source"] = "heuristic"
            subjective_grades[qid] = fb
    if subjective_llm_tasks:
        batch_prompt = _build_batch_grade_prompt(subjective_llm_tasks)
        resp = await router.generate(batch_prompt, task="grade", complexity=0.3)
        batch_results = _parse_batch_grade_response(
            resp.text, [t[0] for t in subjective_llm_tasks])
        for qid, q, ans_text, rubric in subjective_llm_tasks:
            if qid in batch_results:
                subjective_grades[qid] = _apply_stance_correction(
                    q, ans_text, batch_results[qid])
            else:
                fb = _grade_subjective(q, ans_text)
                fb["grading_source"] = "heuristic"
                subjective_grades[qid] = fb

    review = []
    node_stats: dict[str, dict] = {}  # node_id -> {correct, total, diff_sum, feynman}
    item_scores = []

    async with session_scope() as s:
        for qid in item_ids:
            q = quiz_map.get(qid)
            if q is None:
                continue
            a = ans_by_id.get(qid, {})
            ans_text = a.get("answer", "")
            official = _is_official(q)
            if q.type == "application":
                fb = _grade_application(q, ans_text)
                score = fb["score"]
                item_scores.append(score)
                st = node_stats.setdefault(q.node_id, {"correct": 0, "total": 0, "diff_sum": 0.0,
                                                       "feynman": None, "official": official})
                st["total"] += 1
                st["diff_sum"] += q.difficulty
                if score >= 0.6:
                    st["correct"] += 1
                err_cat = "" if score >= 0.6 else "concept_application"
                review.append({
                    "item_id": qid, "node_id": q.node_id, "stem": q.stem,
                    "type": q.type, "options": q.options,
                    "is_correct": score >= 0.6, "answer": ans_text,
                    "reference": q.explanation, "explanation": q.explanation,
                    "source_chunk_id": q.source_chunk_id,
                    "application_feedback": fb, "exempt_marked": q.exempt_marked,
                    "error_category": err_cat, "error_label": _err_label(err_cat),
                    "error_reason": _err_advice(err_cat),
                })
                s.add(QuizAttempt(user_id=user_id, quiz_id=qid, test_id=test_id, answer=ans_text,
                                  is_correct=score >= 0.6, score=score, duration_ms=a.get("duration_ms", 0),
                                  error_category="" if score >= 0.6 else "concept_application",
                                  confidence=(a.get("confidence") or ""),
                                  subjective_feedback=fb))
            elif q.subjective:
                fb = subjective_grades.get(qid) or _grade_subjective(q, ans_text)
                score = fb["score"]
                item_scores.append(score)
                st = node_stats.setdefault(q.node_id, {"correct": 0, "total": 0, "diff_sum": 0.0,
                                                       "feynman": None, "official": official})
                st["total"] += 1
                st["diff_sum"] += q.difficulty
                if score >= 0.6:
                    st["correct"] += 1
                st["feynman"] = fb["score"]
                err_cat = "" if score >= 0.6 else "term_misuse"
                review.append({
                    "item_id": qid, "node_id": q.node_id, "stem": q.stem,
                    "type": q.type, "options": q.options,
                    "is_correct": score >= 0.6, "answer": ans_text,
                    "reference": q.explanation, "explanation": q.explanation,
                    "source_chunk_id": q.source_chunk_id,
                    "subjective_feedback": fb, "exempt_marked": q.exempt_marked,
                    "error_category": err_cat, "error_label": _err_label(err_cat),
                    "error_reason": _err_advice(err_cat),
                })
                s.add(QuizAttempt(user_id=user_id, quiz_id=qid, test_id=test_id, answer=ans_text,
                                  is_correct=score >= 0.6, score=score, duration_ms=a.get("duration_ms", 0),
                                  error_category="" if score >= 0.6 else "term_misuse",
                                  confidence=(a.get("confidence") or ""),
                                  subjective_feedback=fb))
            else:
                correct = (_norm_choice(ans_text) == _norm_choice(q.answer))
                chosen_text = ""
                if isinstance(q.options, list):
                    idx = ord(_norm_choice(ans_text) or "@") - 65
                    if 0 <= idx < len(q.options):
                        chosen_text = q.options[idx]
                err_cat = "" if correct else _classify_error(q, chosen_text)
                score = 1.0 if correct else 0.0
                item_scores.append(score)
                st = node_stats.setdefault(q.node_id, {"correct": 0, "total": 0, "diff_sum": 0.0,
                                                       "feynman": None, "official": official})
                st["total"] += 1
                st["diff_sum"] += q.difficulty
                if correct:
                    st["correct"] += 1
                st["official"] = st.get("official", False) and official if st["total"] > 1 else official
                review.append({
                    "item_id": qid, "node_id": q.node_id, "stem": q.stem,
                    "type": q.type, "options": q.options,
                    "is_correct": correct, "answer": q.answer, "answer_key": q.answer,
                    "chosen": chosen_text,
                    "explanation": q.explanation, "source_chunk_id": q.source_chunk_id,
                    "error_category": err_cat, "error_label": _err_label(err_cat),
                    "error_reason": _err_advice(err_cat),
                    "exempt_marked": q.exempt_marked,
                    "trial_only": q.trial_only or q.authority_status != "reviewed",
                })
                s.add(QuizAttempt(user_id=user_id, quiz_id=qid, test_id=test_id, answer=ans_text,
                                  is_correct=correct, score=score, duration_ms=a.get("duration_ms", 0),
                                  error_category=err_cat, confidence=(a.get("confidence") or "")))
        # 在同一（attached）session 内重查并写回，确保 status/submitted_at/total_score 持久化。
        # 原实现在 detached 对象上赋值，导致重复提交无法拦截、成绩不落库。
        res2 = await _exec(s, select(SectionTest).where(SectionTest.id == test_id))
        t2 = res2.scalars().first()
        if t2 is not None:
            t2.status = "submitted"
            t2.submitted_at = datetime.utcnow()
            t2.total_score = round(sum(item_scores) / len(item_scores), 4) if item_scores else 0.0
        await _flush(s)

    # 更新掌握度（仅 official 题计入正式掌握度；trial_only 仅练习）
    mastery_out = []
    for node_id, st in node_stats.items():
        if not st.get("official", False):
            continue
        accuracy = st["correct"] / st["total"] if st["total"] else 0.0
        difficulty = round(st["diff_sum"] / st["total"], 4) if st["total"] else 0.5
        prior = await ms.get_mastery_map(user_id, route_id)
        prior_stability = prior.get(node_id, {}).get("basis", {}).get("stability", 0.0) or 0.0
        stability = min(1.0, max(0.0, prior_stability + (0.3 if accuracy >= 0.999 else -0.1)))
        patch = {"accuracy": round(accuracy, 4), "difficulty": difficulty, "stability": round(stability, 4)}
        if st.get("feynman") is not None:
            patch["feynman"] = st["feynman"]
        dom_err = _dominant_error(review, node_id)
        if dom_err:
            patch["error_category"] = dom_err  # 节点级主导错因，供学情档案/推荐解释使用
        rec = await ms.upsert_mastery(user_id, node_id, route_id, patch, source="quiz", schedule_review=True)
        mastery_out.append({"node_id": node_id, "level": rec["level"], "score": rec["score"],
                            "error_category": dom_err, "section_id": _node_section(node_id)})

    # 元认知校准（P2-④）：自评把握度 vs 实测正确率
    calibration = _compute_calibration(answers, quiz_map, review)

    # 门控
    m_map = await ms.get_mastery_map(user_id, route_id)
    gating = ms.compute_gating(m_map, route_id, section_id)
    # 回填快照
    async with session_scope() as s:
        res = await _exec(s, select(SectionTest).where(SectionTest.id == test_id))
        t = res.scalars().first()
        t.mastery_snapshot = {"mastery": mastery_out, "gating": gating}
        await _flush(s)

    return {"test_id": test_id, "total_score": round(sum(item_scores) / len(item_scores), 4) if item_scores else 0.0,
            "mastery": mastery_out, "review": review, "gating": gating, "calibration": calibration,
            "badges_awarded": await _evaluate_badges(user_id, "quiz_submit")}


async def _evaluate_badges(user_id: str, source_event: str) -> list[dict]:
    """勋章达成检测挂接（spec 001）：评估失败绝不阻断答题主流程。"""
    try:
        from services import badge_service
        return await badge_service.evaluate(user_id, source_event=source_event)
    except Exception as e:  # 勋章是激励反馈，任何异常不得影响答题结果
        import logging
        logging.getLogger(__name__).warning("勋章评估失败（不影响答题结果）: %s", e)
        return []


def _compute_calibration(answers: list[dict], quiz_map: dict, review: list[dict]) -> dict:
    """元认知校准：把每题自评把握度映射为预期正确概率，与实测正确率对比。"""
    from core.config import CALIBRATION_CONFIDENCE_MAP, CALIBRATION_OVERCONFIDENT_GAP
    correct_map = {r["item_id"]: bool(r["is_correct"]) for r in review}
    pairs = []
    for a in answers:
        conf = (a.get("confidence") or "").lower()
        if conf not in CALIBRATION_CONFIDENCE_MAP:
            continue
        qid = a.get("item_id")
        if qid not in correct_map:
            continue
        pairs.append((CALIBRATION_CONFIDENCE_MAP[conf], 1.0 if correct_map[qid] else 0.0))
    if not pairs:
        return {"available": False}
    expected = sum(p[0] for p in pairs) / len(pairs)
    actual = sum(p[1] for p in pairs) / len(pairs)
    gap = expected - actual
    if gap > CALIBRATION_OVERCONFIDENT_GAP:
        verdict, tip = "overconfident", "你对自己的把握偏高，部分『觉得会』的题实际错了；建议对存疑点先自测再下结论。"
    elif gap < -CALIBRATION_OVERCONFIDENT_GAP:
        verdict, tip = "underconfident", "你实际掌握得比自评好，可以更有信心；不必过度复核。"
    else:
        verdict, tip = "calibrated", "自评与实测大体一致，元认知较准确，保持这种『知之为知之』的判断。"
    return {"available": True, "expected": round(expected, 3), "actual": round(actual, 3),
            "gap": round(gap, 3), "verdict": verdict, "tip": tip}


def _dominant_error(review: list[dict], node_id: str) -> str:
    """节点级错因汇总：取该节点错题中出现最多的 error_category（非空）。
    若节点无错题则返回空串。应用/主观题已有专属 error_category（concept_application / term_misuse）。"""
    counts: dict[str, int] = {}
    for r in review:
        cat = (r.get("error_category") or "").strip()
        if not cat:
            continue
        counts[cat] = counts.get(cat, 0) + 1
    if not counts:
        return ""
    return max(counts.items(), key=lambda kv: kv[1])[0]


def _node_section(node_id: str) -> str:
    n = get_node(node_id)
    return n["section_id"] if n else ""


# ---------------- 摸底测 ----------------
async def start_diagnostic(user_id: str, route_id: str) -> dict:
    from content.routes import sections_for_route
    secs = sections_for_route(route_id)
    # 每章一份候选池：
    #  · 只要能点选项的题：应用题/主观题没有选项（走三维 rubric 评分），
    #    塞进摸底测里用户点进去就答不了（D142，与单机版同口径）；
    #  · 按知识点去重，一章同一知识点只留 1 道（不然会抽到同一知识点的三个变体，D176）；
    #  · 一章最多 3 题。
    pools: dict[str, list[QuizItem]] = {}
    for sec in secs:
        its = await _items_for_section(sec["id"])
        its = [it for it in its if len(it.options or []) > 1]
        seen_nodes: set[str] = set()
        pool: list[QuizItem] = []
        for it in its:
            key = _node_key(it)
            if key in seen_nodes:
                continue
            seen_nodes.add(key)
            pool.append(it)
            if len(pool) >= 3:
                break
        if pool:
            pools[sec["id"]] = pool
    if not pools:
        # 无题库：返回空，调用方可选跳过
        return {"diag_id": None, "items": [], "note": "该路线题库建设中，可跳过摸底直接选起点"}
    # D215：先给每章铺上 1 道，再按章序回填第 2、3 道，上限 max(12, 章节数)。
    # 旧口径「每章抽 3 题、累计截断到 12 题」= 12÷3 只有前 4 章进得了卷子，后面章节
    # 一道题都没有 —— 全答对时建议起点恒为第 5 章，与后半条路线的真实水平无关（实跑查证）。
    cap = max(12, len(secs))
    picks: dict[str, list[QuizItem]] = {}
    total = 0
    for round_idx in range(3):
        if total >= cap:
            break
        for sec in secs:
            if total >= cap:
                break
            pool = pools.get(sec["id"]) or []
            if len(pool) <= round_idx:
                continue
            picks.setdefault(sec["id"], []).append(pool[round_idx])
            total += 1
    # 按章序摊平：同一章的题必须连在一起（前后端都有「一章只出现一段连续区间」的门禁）
    items: list[QuizItem] = []
    for sec in secs:
        items.extend(picks.get(sec["id"], []))
    public = [_public_item(it) for it in items]
    from model.models_learning import DiagnosticTest
    async with session_scope() as s:
        diag = DiagnosticTest(user_id=user_id, route_id=route_id, item_ids=[it.id for it in items])
        s.add(diag)
        await _flush(s)
        diag_id = diag.id
    return {"diag_id": diag_id, "items": public}


async def submit_diagnostic(diag_id: str, user_id: str, answers: list[dict]) -> dict:
    from content.routes import sections_for_route
    from core.config import UNLOCK_THRESHOLD
    async with session_scope() as s:
        res = await _exec(s, select(DiagnosticTest).where(DiagnosticTest.id == diag_id))
        diag = res.scalars().first()
        if diag is None:
            raise ValueError(f"诊断测试不存在或已过期: {diag_id}")
        route_id = diag.route_id
        item_ids = diag.item_ids
        res = await _exec(s, select(QuizItem).where(QuizItem.id.in_(item_ids)))
        quiz_map = {q.id: q for q in res.scalars().all()}

    ans_by_id = {a["item_id"]: a.get("answer", "") for a in answers}
    # 按章节统计正确率
    sec_correct: dict[str, list[int]] = {}
    node_correct: dict[str, list[int]] = {}
    for qid, q in quiz_map.items():
        correct = 1 if _norm_choice(ans_by_id.get(qid, "")) == _norm_choice(q.answer) else 0
        sec_correct.setdefault(q.section_id, []).append(correct)
        node_correct.setdefault(q.node_id, []).append(correct)

    secs = sections_for_route(route_id)
    order = []
    skippable = []
    recommended_start = None
    for sec in secs:
        vals = sec_correct.get(sec["id"])
        if vals is None:
            # 无测试数据 → 视为需从该章开始（若尚未确定起点）
            if recommended_start is None:
                recommended_start = sec["id"]
            order.append(sec["id"])
            continue
        avg = sum(vals) / len(vals)
        if avg >= UNLOCK_THRESHOLD:
            skippable.append(sec["id"])
        else:
            if recommended_start is None:
                recommended_start = sec["id"]
            order.append(sec["id"])

    # 需补强知识点
    to_reinforce = []
    for node_id, vals in node_correct.items():
        if sum(vals) / len(vals) < UNLOCK_THRESHOLD:
            from content.knowledge_graph import get_node
            n = get_node(node_id)
            to_reinforce.append({"node_id": node_id, "name": n["name"] if n else node_id,
                                 "reason": "摸底正确率偏低"})

    # 整条路线每一章都达标 → 没有「应从哪一章开始」可说，如实回 null（界面改口「全部达标」）。
    # 以前这里回落到第一章，等于一边说「全都可以跳过」一边让你从第 1 章开始（D215）。
    all_cleared = bool(secs) and not order
    result = {"recommended_start": None if all_cleared else (
                  recommended_start or (secs[0]["id"] if secs else None)),
              "all_cleared": all_cleared,
              "order": order, "skippable": skippable, "to_reinforce": to_reinforce}
    async with session_scope() as s:
        res = await _exec(s, select(DiagnosticTest).where(DiagnosticTest.id == diag_id))
        d = res.scalars().first()
        d.result = result
        await _flush(s)
    return {"diag_id": diag_id, **result}
