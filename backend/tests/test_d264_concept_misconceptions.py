"""D264：概念详情「常见误解」三层数据（B3）的出处与口径门禁。

钉五件事：

1. 范围 = 20 个高频概念，且都是真实存在的概念名（不多做、不写错名）；
2. 三层齐全：①`wrong` 误解话术 ②`why` 一句话纠正 ③`chunk_id` + `quote` 原著引文；
3. 引文**逐字**出现在该分片正文里，并且句中出现这个概念（原名或原文别名）——
   找不到就不许入库，绝不拿相近句子顶替；
4. 前两层是教学口径，**不许写成原著观点**（「原著说 / 原文说 / 某某说」一律禁止），
   引文里也不许夹带内部编码；
5. 导出资产与后端接口同口径：`concepts.json` 里带 misconceptions 的条目数与内容
   一致，`detail()` 有数据才带这个键。
"""
from __future__ import annotations

import json
from pathlib import Path

import pytest

from content import concept_graph as cg
from content.book_chunks import all_book_chunks
from services import concept_graph_service

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "frontend" / "assets" / "offline" / "concepts.json"

EXPECTED = {
    "物质", "意识", "实践", "认识", "矛盾", "社会存在", "人的本质", "阶级", "国家",
    "生产力", "生产关系", "经济基础", "上层建筑", "商品", "剩余价值", "资本积累",
    "帝国主义", "无产阶级专政", "群众路线", "实事求是",
}

FORBIDDEN_ATTRIBUTIONS = ("原著说", "原文说", "书上说", "马克思说", "恩格斯说", "列宁说",
                          "毛泽东说", "斯大林说")


@pytest.fixture(scope="module")
def chunks():
    return {c["id"]: c for c in all_book_chunks()}


def test_scope_is_exactly_the_twenty_concepts():
    assert set(cg.MISCONCEPTIONS) == EXPECTED
    names = {c["name"] for c in cg.CONCEPTS}
    assert set(cg.MISCONCEPTIONS) <= names, "有概念名写错了"


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_three_layers_complete(name):
    m = cg.MISCONCEPTIONS[name]
    assert set(m) == {"wrong", "why", "chunk_id", "quote"}
    assert m["wrong"].strip(), "①误解话术不能空"
    assert m["why"].strip(), "②纠正句不能空"
    assert m["chunk_id"].strip(), "③必须给出真实分片"
    assert m["quote"].strip(), "③必须给出原著原话"


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_quote_is_verbatim_from_that_chunk(name, chunks):
    m = cg.MISCONCEPTIONS[name]
    chunk = chunks.get(m["chunk_id"])
    assert chunk is not None, f"{name} 的 chunk_id 不是真实分片"
    text = chunk.get("text") or ""
    assert m["quote"] in text, f"{name} 的引文在该分片里找不到逐字一致的句子"


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_quote_mentions_the_concept(name):
    m = cg.MISCONCEPTIONS[name]
    terms = (name, *cg.ALIASES.get(name, ()))
    assert any(t in m["quote"] for t in terms), (
        f"{name} 的引文句里没提到这个概念，读者点开会觉得跑题"
    )


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_text_layers_never_claim_to_be_the_original(name):
    m = cg.MISCONCEPTIONS[name]
    for layer in ("wrong", "why"):
        for bad in FORBIDDEN_ATTRIBUTIONS:
            assert bad not in m[layer], f"{name} 的 {layer} 写成了原著观点：{bad}"


@pytest.mark.parametrize("name", sorted(EXPECTED))
def test_quote_carries_no_internal_codes(name):
    m = cg.MISCONCEPTIONS[name]
    assert "CH-" not in m["quote"]
    assert "chunk" not in m["quote"].lower()


def test_concepts_without_data_carry_no_key():
    plain = cg.concept_with_misconceptions(cg.by_name("对立统一规律"))
    assert "misconceptions" not in plain
    with_data = cg.concept_with_misconceptions(cg.by_name("实践"))
    assert with_data["misconceptions"]["chunk_id"] == "CH-WP-879"


def test_exported_assets_match_backend():
    payload = json.loads(ASSETS.read_text(encoding="utf-8"))
    rows = [c for c in payload["concepts"] if "misconceptions" in c]
    assert len(rows) == len(EXPECTED)
    assert {c["name"] for c in rows} == EXPECTED
    for row in rows:
        assert row["misconceptions"] == cg.MISCONCEPTIONS[row["name"]]
    # 没有数据的 35 个概念不许出现空壳字段
    for c in payload["concepts"]:
        if c["name"] not in EXPECTED:
            assert "misconceptions" not in c


def test_detail_exposes_misconceptions():
    detail = concept_graph_service.detail("实践")
    assert detail is not None
    m = detail["concept"]["misconceptions"]
    assert m["chunk_id"] == "CH-WP-879"
    assert m["quote"].strip()
    plain = concept_graph_service.detail("对立统一规律")
    assert plain is not None
    assert "misconceptions" not in plain["concept"]
