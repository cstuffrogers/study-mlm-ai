"""D214 门禁：题库可考性 / 章节归属 / 经典条目必须能读到原文。

D214 体检（.local/audit_d205_report.md 第 15 节）查出三处静态看结构看不出来、
读者真会撞上的问题，这里各钉一条：

  ① `kn_b02_power`（政权问题，sec_B_02）**一道客观题都没有** —— 108 个知识点里
     唯一例外，检验只能靠费曼题。D213 的门禁口径是「已有客观题的节点至少一道
     手写题」，这个节点被整条跳过。现在补了 `q_b02_power_core`，口径也扩成
     「每个知识点至少一道客观题」。
  ② `outline_chapter.json` 里 15 道题的 `section_id` 键整个缺失，只靠顶层
     `section_id` 回填活着。补值后 `local_mastery._rotateBySection()` 不再把
     它们聚成一个空桶；回填逻辑本身不能就此失去守护 → 下面用构造数据守它。
     顺带钉住「答题/复盘只认题目自己的 section_id」这个前提。
  ③ 243 条延伸阅读里 `classic` 档本该是「能在本机打开原文」的一档，却有 1 条
     （普列汉诺夫《唯物主义史论丛》1896，镜像只有图像 PDF）没有 `local_work`，
     读者看到「经典原文」标签却打不开。已改档为 historical；这里钉住
     「classic ⇒ 必须有馆内正文」。
"""
from __future__ import annotations

import json
from pathlib import Path

import pytest

from content.knowledge_graph import KNOWLEDGE_NODES, get_node
from content.reading_extensions import READING_EXTENSIONS
from services import learning_bootstrap

ROOT = Path(__file__).resolve().parents[2]
BANK = ROOT / "backend" / "content" / "quiz_bank"

# 不计入「客观题」的题型：主观自述与应用题按三维度人工/模型评分
_SUBJECTIVE_TYPES = {"application"}


def _bank() -> list[dict]:
    out: list[dict] = []
    for p in sorted(BANK.glob("*.json")):
        for it in json.loads(p.read_text(encoding="utf-8")).get("items", []):
            it["_file"] = p.name
            out.append(it)
    return out


def _is_objective(it: dict) -> bool:
    return (not it.get("subjective")) and it.get("type") not in _SUBJECTIVE_TYPES \
        and len(it.get("options") or []) == 4


# --------------------------------------------------------------- ① 可考性
def test_every_knowledge_node_has_an_objective_item():
    """108 个知识点逐个都要有可判分的客观题（D214 前 kn_b02_power 是唯一例外）。"""
    see: dict[str, str] = {}
    for it in _bank():
        nid = it.get("node_id") or ""
        if nid and _is_objective(it) and it.get("answer") in list("ABCD"):
            see[nid] = it["id"]
    missing = [n["id"] for n in KNOWLEDGE_NODES if n["id"] not in see]
    assert not missing, f"这些知识点没有一道客观题，只能靠主观题检验：{missing}"


def test_power_question_is_asked_objectively():
    """政权问题这道补的客观题：锚自己节点的分片、四选项互不重复、答案在选项内。"""
    items = [it for it in _bank() if it.get("node_id") == "kn_b02_power"]
    objs = [it for it in items if _is_objective(it)]
    assert len(objs) == 1, [it["id"] for it in objs]
    it = objs[0]
    node = get_node("kn_b02_power")
    assert it["id"] == "q_b02_power_core"
    assert it["section_id"] == node["section_id"] == "sec_B_02"
    assert it["source_chunk_id"] == node["source_chunk_id"] == "CH-GJGM-015"
    assert len(set(it["options"])) == 4, it["options"]
    assert it["answer"] in "ABCD"
    # 干扰项必须是真的常见误解，不是「以上都对/其余三项都错」这类套话
    joined = "".join(it["options"])
    for trap in ("以上", "其余", "都正确", "都不对"):
        assert trap not in joined, f"套话选项：{trap}"
    assert not any(q in it["stem"] + joined + it["explanation"] for q in ("「", "」", "『", "』"))


# --------------------------------------------------------- ② 章节归属
def test_every_quiz_item_declares_its_section():
    """每题自带 section_id，且与所属知识点的章节一致（不再靠顶层回填活着）。"""
    bad = []
    for it in _bank():
        sid = it.get("section_id")
        if not sid:
            bad.append(f"{it['_file']}/{it['id']}: 缺 section_id")
            continue
        node = get_node(it.get("node_id") or "")
        if node and node["section_id"] != sid:
            bad.append(f"{it['_file']}/{it['id']}: {sid} ≠ 知识点所属 {node['section_id']}")
    assert not bad, "题库章节归属异常:\n" + "\n".join(bad)


def test_top_level_section_id_backfill_still_works(tmp_path, monkeypatch):
    """顶层 section_id 回填（含「键存在但值为 null」）不能被悄悄删掉。

    补值后真实题库里已经没有这种题了，所以用构造出来的文件守：
    `learning_bootstrap._load_quiz_items()` 一旦只认题内值，这里立刻红。
    """
    payload = {
        "section_id": "sec_A_02",
        "items": [
            {"id": "q_no_key", "node_id": "kn_practice", "type": "concept_discrimination"},
            {"id": "q_null", "node_id": "kn_practice", "section_id": None, "type": "concept_discrimination"},
            {"id": "q_own", "node_id": "kn_practice", "section_id": "sec_B_02", "type": "concept_discrimination"},
            {"id": "q_elsewhere", "node_id": "kn_b02_power", "type": "concept_discrimination"},
        ],
    }
    (tmp_path / "fake_bank.json").write_text(
        json.dumps(payload, ensure_ascii=False), encoding="utf-8")
    monkeypatch.setattr(learning_bootstrap, "_QUIZ_DIR", str(tmp_path))
    loaded = {it["id"]: it["section_id"] for it in learning_bootstrap._load_quiz_items()}
    assert loaded["q_no_key"] == "sec_A_02", "顶层 section_id 没回填"
    assert loaded["q_null"] == "sec_A_02", "键存在值为 null 时也要回填"
    assert loaded["q_own"] == "sec_B_02", "题内自己的值优先，不能被顶层覆盖"
    assert loaded["q_elsewhere"] == "sec_A_02", "回填只看顶层，不猜知识点"
    # 双双缺失 → 导入就该报错，不能静默塞进《提纲》章（D192 的老坑）
    with pytest.raises(ValueError):
        learning_bootstrap._section_for({"id": "q_broken", "node_id": "kn_not_exist"})


def test_offline_quiz_assets_bucket_by_section():
    """单机版导出资产按章节分好桶，每题都带能对上的 section_id。"""
    p = ROOT / "frontend" / "assets" / "offline" / "quiz.json"
    if not p.exists():
        pytest.skip("离线资产未导出")
    sections = json.loads(p.read_text(encoding="utf-8"))["sections"]
    assert "" not in sections, "有空章节键（轮转时会聚成一个空桶）"
    total = 0
    for sid, items in sections.items():
        for it in items:
            assert it.get("section_id") == sid, f"{sid}/{it.get('id')} 归错了桶"
            total += 1
    assert total >= 400, f"离线题库题量异常：{total}"


# ------------------------------------------------- ③ 经典条目必须有正文
def test_classic_extensions_all_have_local_text():
    """`classic` 档 = 读者能点开原文的经典；只有导读、打不开的必须另归一档。"""
    bad = []
    for sid, items in READING_EXTENSIONS.items():
        for it in items:
            if it["kind"] == "classic" and not it.get("local_work"):
                bad.append(f"{sid}/《{it['title']}》")
    assert not bad, (
        "这些条目标着经典原文，却没有馆内正文（读者点不开）：\n" + "\n".join(bad))


def test_no_text_entries_do_not_promise_a_full_text():
    """无馆内正文的条目：不得暗示「能打开这篇的原文」，且不得承诺全文。

    这些条目按设计就是导读 / 历史经验 / 当事人回忆（枚钢宪法、薄一波回忆录、
    《唯物主义史论丛》均无可靠文本层），它们可以有 value，但不能给读者一个
    点不开的预期。
    """
    from content.book_chunks import available_works

    works = set(available_works())
    bad = []
    for sid, items in READING_EXTENSIONS.items():
        for it in items:
            lw = it.get("local_work")
            if lw:
                if lw not in works:
                    bad.append(f"{sid}/《{it['title']}》的 local_work={lw} 不在已入库分片中")
                continue
            if it["kind"] == "classic":
                bad.append(f"{sid}/《{it['title']}》无正文却标 classic")
            blob = it["how_to_use"] + it["intro"]
            for word in ("点开原文", "打开原文", "阅读全文", "全文照录", "读全文"):
                if word in blob:
                    bad.append(f"{sid}/《{it['title']}》无馆内正文，却写了「{word}」")
    assert not bad, "无正文条目的措辞与事实不符:\n" + "\n".join(bad)
