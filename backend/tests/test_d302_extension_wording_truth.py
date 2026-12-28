"""D302：延伸阅读范围说明与实际馆藏对齐（第 2 批 6–10 万字条目）。

只改说明、不硬切正文：
  1. 《家庭、私有制和国家的起源》：馆藏本身含 1884/1891 序言 + 第一、二、九章，
     标题须标「节选」并说明未收第三至八章；
  2. 《思想起源论》：馆藏为梅林代序 + 前三章，标题须标「节选」，读法不得再指向
     未收的『善』章（馆内只有『抽象思想』『正义』两章）；
  3. 《论列宁主义基础》：全文九章，how_to_use 不得写「八章」并漏掉第九章工作作风；
  4. 《反杜林论》哲学篇两处挂载：都须说明未收第二编政治经济学、第三编社会主义。
"""
from __future__ import annotations

from content.reading_extensions import extensions_for


def _find(sid: str, title_kw: str) -> dict:
    for it in extensions_for(sid):
        if title_kw in it.get("title", ""):
            return it
    raise AssertionError(f"{sid} 缺条目：{title_kw}")


def test_family_origin_discloses_selected_scope():
    it = _find("sec_A_14", "家庭、私有制和国家的起源")
    assert "节选" in it["title"], it["title"]
    caution = it.get("caution", "")
    assert "第一、二、九章" in caution, caution
    assert "未收第三至八章" in caution, caution
    assert "一字未改" in caution, caution


def test_thought_origin_discloses_selected_scope_and_advice():
    it = _find("sec_A_14", "思想起源论")
    assert "节选" in it["title"], it["title"]
    caution = it.get("caution", "")
    assert "抽象思想" in caution and "正义" in caution, caution
    assert "『善』" not in caution, "馆藏未收『善』章，读法不得指向它"


def test_leninism_basis_lists_all_nine_chapters():
    it = _find("sec_B_01", "论列宁主义基础")
    how = it.get("how_to_use", "")
    assert "九章" in how and "八章" not in how, how
    assert "工作作风" in how, how
    assert "全文" in it["title"] or "全文" in it.get("caution", "")


def test_anti_duhring_philosophy_both_note_excluded_parts():
    for sid in ("sec_A_01", "sec_A_11"):
        caution = _find(sid, "《反杜林论》哲学篇").get("caution", "")
        assert "未收" in caution and "第二编政治经济学" in caution and "第三编社会主义" in caution, (
            sid, caution
        )


def test_visible_extension_copy_has_no_internal_paths():
    """读者可见文案不得出现内部路径（如 sources/...、备份目录）。"""
    from content.routes import SECTIONS
    from content.source_links import extensions_payload

    for sec in SECTIONS:
        for e in extensions_payload(sec["id"]):
            fields = [e.get("title"), e.get("author"), e.get("intro"),
                      e.get("how_to_use"), e.get("caution")]
            fields += list(e.get("points") or [])
            scope = e.get("scope")
            if scope:
                fields.append(scope.get("label"))
            hay = "\n".join(str(x) for x in fields if x)
            assert "sources/" not in hay and "_backup" not in hay, (
                f"{sec['id']} 《{e.get('title')}》含内部路径"
            )
