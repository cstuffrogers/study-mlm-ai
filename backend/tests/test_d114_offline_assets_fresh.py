"""D114 门禁：单机版离线资产必须与当前内容层同步。

背景（真实故障）：D103–D110 陆续把原著库从 90 部扩到 122 部，但没人重跑
`scripts/export_offline_assets.py`，`frontend/assets/offline/meta.json` 一直停在
2026-11-13 的 78 部 —— App 里「共 78 部著作」，新增的 46 部（《反杜林论》
《唯物主义和经验批判主义》《国家与革命》等）根本搜不到、读不到。

因此导出脚本在 manifest 里写了 `fingerprint`（著作名集合 + 分片总数的 sha1 前 12 位），
这里重算一遍比对：不一致就说明「内容层改了但资产没重新导出」。
"""
from __future__ import annotations

import importlib.util
import json
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "frontend" / "assets" / "offline" / "manifest.json"
EXPORTER = ROOT / "scripts" / "export_offline_assets.py"

FIX_HINT = (
    "离线资产已过期：请重跑 `python scripts/export_offline_assets.py`，"
    "否则单机版 App 里看不到新入库的原著（只会在后端 API 里可见）。"
)


def _load_exporter():
    spec = importlib.util.spec_from_file_location("export_offline_assets", EXPORTER)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@pytest.fixture(scope="module")
def manifest() -> dict:
    if not MANIFEST.exists():
        pytest.skip("离线资产尚未生成（首次开发环境可跳过）")
    return json.loads(MANIFEST.read_text(encoding="utf-8"))


def test_fixture_is_loaded(manifest: dict) -> None:
    assert manifest["fingerprint"], "manifest 缺 fingerprint 字段，请重跑导出脚本"


def test_offline_assets_match_content(manifest: dict) -> None:
    exporter = _load_exporter()
    meta = exporter.build_meta()
    expected = exporter.content_fingerprint(meta)
    assert manifest["fingerprint"] == expected, (
        f"{FIX_HINT}\n"
        f"  manifest: works={manifest['works']} chunks={manifest['chunks']} "
        f"fp={manifest['fingerprint']}\n"
        f"  当前内容: works={len(meta['works'])} chunks={meta['chunk_count']} fp={expected}"
    )


def test_offline_works_cover_all_books(manifest: dict) -> None:
    """双重保险：著作数量也得对上（防止有人手工改了 fingerprint 却没导出）。"""
    from content.book_chunks import BOOKS

    meta = json.loads((ROOT / "frontend" / "assets" / "offline" / "meta.json").read_text(encoding="utf-8"))
    exported = {str(w.get("work")) for w in meta["works"]}
    registered = {b["work"] for b in BOOKS}
    missing = sorted(registered - exported)
    assert not missing, f"{FIX_HINT}\n  资产缺少 {len(missing)} 部：{missing[:8]}"
    assert manifest["works"] == len(exported)


def test_work_sections_index_covers_routes(manifest: dict) -> None:
    """反向索引（书 → 章节）必须覆盖全部著作，且章节都真实存在。

    App 的阅读器用它在书里回答「这本书该在哪一章学」；
    索引缺书 → 那部书进来就看不到任何路径。
    """
    from content.book_chunks import BOOKS
    from content.routes import SECTIONS

    index_path = ROOT / "frontend" / "assets" / "offline" / "work_sections.json"
    assert index_path.exists(), f"{FIX_HINT}\n  缺少 work_sections.json（书 → 章节反向索引）"

    index = json.loads(index_path.read_text(encoding="utf-8"))
    books = {b["work"] for b in BOOKS}
    section_ids = {s["id"] for s in SECTIONS}

    assert set(index) == books, (
        f"{FIX_HINT}\n  索引缺 {len(books - set(index))} 部：{sorted(books - set(index))[:6]}\n"
        f"  索引多 {len(set(index) - books)} 部：{sorted(set(index) - books)[:6]}"
    )
    for work, rows in index.items():
        assert rows, f"{work} 在索引里是空列表"
        for r in rows:
            assert r["section_id"] in section_ids, f"{work} 指向不存在的章节 {r['section_id']}"
            assert r["kind"] in ("main", "ext"), f"{work} 出现未知类型 {r['kind']}"
            assert r["section_title"], f"{work} 的章节标题为空"


# ---------------------------------------------------------------- 成长套件资产
# spec 002 新增四类随包资产：概念图谱 / 思想史时间线 / 全文检索 / 计划模板 / 写作题库。
# 它们同样受「内容层改了必须重新导出」约束，而且比 meta.json 更容易悄悄失配：
# 概念图谱的边指向分片 id、计划模板指向章节 id、写作题指向知识点 id ——
# 任何一处改名字，App 里就是一个死链或一个永远打不开的详情页。


def _asset(name: str) -> dict:
    path = ROOT / "frontend" / "assets" / "offline" / name
    assert path.exists(), f"{FIX_HINT}\n  缺少 {name}"
    return json.loads(path.read_text(encoding="utf-8"))


def test_concept_graph_edges_have_real_sources() -> None:
    """红线：每条关系都要能落到真实分片，概念 id 唯一、camp 只有两种。"""
    from content.book_chunks import all_book_chunks

    data = _asset("concepts.json")
    chunk_ids = {c["id"] for c in all_book_chunks()}
    concepts = data["concepts"]
    ids = [c["id"] for c in concepts]
    assert len(ids) == len(set(ids)), "概念 id 有重复"
    known_cats = {c["label"] if isinstance(c, dict) else c for c in data["categories"]}
    known_rel = {r["type"] for r in data["relation_types"]}
    by_id = {c["id"]: c for c in concepts}
    for c in concepts:
        assert c["camp"] in ("primary", "criticized"), f"{c['id']} camp 非法"
        assert c["category"] in known_cats, f"{c['id']} 分类 {c['category']} 不在分类表里"
        assert c["definition"].strip(), f"{c['id']} 缺定义"
        assert c["source_chunk_id"] in chunk_ids, f"{c['id']} 出处 {c['source_chunk_id']} 不存在"
    for r in data["relations"]:
        assert r["from"] in by_id and r["to"] in by_id, f"边端点不存在：{r}"
        assert r["from"] != r["to"], f"自环边：{r}"
        assert r["type"] in known_rel, f"未知关系类型 {r['type']}"
        assert r["source"] in chunk_ids, f"边 {r['from']}→{r['to']} 的出处 {r['source']} 不存在"


def test_works_timeline_covers_every_work() -> None:
    """229 部全量覆盖；有年代的必须落在它声明的年代带内，绝不越带。"""
    meta = _asset("meta.json")
    data = _asset("works_timeline.json")
    works = {w["work"] for w in meta["works"]}
    rows = {w["work"] for w in data["works"]}
    assert rows == works, (
        f"{FIX_HINT}\n  时间线缺 {len(works - rows)} 部：{sorted(works - rows)[:6]}\n"
        f"  时间线多 {len(rows - works)} 部：{sorted(rows - works)[:6]}"
    )
    eras = {e["id"]: e for e in data["eras"]}
    for e in data["eras"]:
        assert e["year_from"] <= e["year_to"], f"年代带 {e['id']} 起止颠倒"
    for w in data["works"]:
        assert w["precision"] in ("exact", "approx", "decade", "unknown")
        if w["precision"] == "unknown":
            assert w["year_start"] is None and w["era_id"] is None, f"{w['work']} 未考却带年代"
            continue
        era = eras.get(w["era_id"] or "")
        assert era, f"{w['work']} 的年代带 {w['era_id']} 不存在"
        assert era["year_from"] <= w["year_start"] <= era["year_to"], (
            f"{w['work']} 年份 {w['year_start']} 不在 {w['era_id']} 区间内")
    assert data["unknown_era_count"] == sum(
        1 for w in data["works"] if w["precision"] == "unknown")


def test_search_index_matches_corpus() -> None:
    """索引条数、定位表条数、语料分段数三者必须一致，否则偏移全错位。"""
    data = _asset("search_index.json")
    rows = data["chunks"]
    assert data["mode"] == "blob", f"未知检索模式 {data['mode']}"
    assert data["scope"] in ("all_text", "primary_text_only")
    assert data["indexed_chunks"] == len(rows), "indexed_chunks 与定位表长度不一致"
    corpus_path = ROOT / "frontend" / "assets" / "offline" / "search_corpus.txt"
    assert corpus_path.exists(), f"{FIX_HINT}\n  缺少 search_corpus.txt"
    corpus = corpus_path.read_text(encoding="utf-8")
    assert corpus.count(chr(1)) + 1 == len(rows), (
        f"语料分段数 {corpus.count(chr(1)) + 1} 与定位表 {len(rows)} 不一致")
    ids = [r[2] for r in rows]
    assert len(ids) == len(set(ids)), "定位表里 chunk_id 有重复"
    works = data["works"]
    assert all(0 <= r[0] < len(works) for r in rows), "定位表著作下标越界"
    assert all(r[1] and r[2] for r in rows), "定位表存在空出处或空 chunk_id"


def test_plan_templates_reference_real_sections() -> None:
    from content.routes import SECTIONS

    data = _asset("plan_templates.json")
    ids = {s["id"] for s in SECTIONS}
    titles = {s["id"]: s["title"] for s in SECTIONS}
    seen = set()
    for t in data["items"]:
        assert t["id"] not in seen, f"模板 id 重复 {t['id']}"
        seen.add(t["id"])
        assert t["title"].strip() and t["est_duration"].strip()
        assert t["weeks"], f"{t['id']} 没有周次"
        for wk in t["weeks"]:
            assert wk, f"{t['id']} 出现空周"
            for sid in wk:
                assert sid in ids, f"{t['id']} 指向不存在的章节 {sid}"
                assert titles[sid], f"{sid} 没有标题"
        assert t["section_count"] == sum(len(w) for w in t["weeks"])


def test_writing_prompts_are_well_formed() -> None:
    from content.knowledge_graph import KNOWLEDGE_NODES

    data = _asset("writing_prompts.json")
    node_ids = {n["id"] for n in KNOWLEDGE_NODES}
    weights = data["dimension_weights"]
    assert abs(sum(weights.values()) - 1.0) < 1e-6, f"三维权重之和应为 1：{weights}"
    assert set(weights) == {"structure", "concept_use", "stance"}, (
        "维度必须与既有主观题批改一致（SC-14）")
    assert data["min_chars_hard"] >= 60
    for p in data["items"]:
        assert p["title"].strip() and p["claim"].strip() and p["requirement"].strip()
        assert len(p["required_moves"]) >= 2, f"{p['id']} 论证环节不足"
        assert len(p["reference_points"]) >= 2, f"{p['id']} 参考要点不足"
        assert len(p["stance_points"]) >= 1, f"{p['id']} 缺立场校验要点"
        assert p["min_chars"] >= 100, f"{p['id']} 字数下限过低"
        for c in p["critique_objects"]:
            assert c.startswith("【批判对象·非借鉴】"), f"{p['id']} 批判对象未标注：{c}"
        assert len(p["key_terms"]) >= 3, f"{p['id']} 关键术语不足"
        for nid in p["node_ids"]:
            assert nid in node_ids, f"{p['id']} 关联了不存在的知识点 {nid}"
    # 现有知识点目录只覆盖《关于费尔巴哈的提纲》，其余题目允许不挂节点，
    # 但不能整份题库一个节点都没有（那样术语提示会全退化成 key_terms）。
    assert any(p["node_ids"] for p in data["items"]), "没有一道题挂到知识点节点"
