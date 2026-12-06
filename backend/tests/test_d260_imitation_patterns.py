"""D260：学着怎么说（A3）的句式数据门禁。

钉住：
  1. 每个句式都必须有**真实**例句：`chunk_id` 能在分片库里找到，且例句原文就在该分片里；
  2. 例句长度在 18–120 字之间，不带 `【】`、网址、省略号、脚注标记；
  3. 一部著作只出一句（避免八句全来自同一本书）；
  4. 骨架标记必须按**顺序**真的出现在例句里（骨架是检索条件，不是改写）。
"""

from content import book_chunks, imitation_patterns


def test_patterns_all_have_real_example():
    items = imitation_patterns.pattern_list()
    assert len(items) == 8, [i["id"] for i in items]
    chunks = {c["id"]: c for c in book_chunks.all_book_chunks()}
    for it in items:
        assert it["id"].startswith("pat_"), it["id"]
        assert it["name"] and it["tip"] and it["task"]
        assert it["skeleton"], it["id"]
        cid = it["chunk_id"]
        assert cid in chunks, f"{it['id']} 的 chunk_id 不存在: {cid}"
        text = chunks[cid]["text"]
        assert it["example"] in text, f"{it['id']} 的例句不是该分片原文"
        assert 18 <= len(it["example"]) <= 120, (it["id"], len(it["example"]))
        assert it["work"] and it["section"]
        assert chunks[cid]["source"].strip() == it["work"].strip() or it["work"].strip() in chunks[cid]["source"]


def test_patterns_skip_forbidden_text():
    items = imitation_patterns.pattern_list()
    for it in items:
        ex = it["example"]
        for bad in imitation_patterns.FORBIDDEN:
            assert bad not in ex, (it["id"], bad)
        assert not imitation_patterns._FOOTNOTE.search(ex), (it["id"], ex)


def test_patterns_one_work_per_pattern():
    items = imitation_patterns.pattern_list()
    works = [i["work"] for i in items]
    assert len(set(works)) == len(works), works


def test_skeleton_marks_in_order():
    items = imitation_patterns.pattern_list()
    for it in items:
        pos = 0
        for mark in it["skeleton"]:
            idx = it["example"].find(mark, pos)
            assert idx >= 0, f"{it['id']} 的骨架「{mark}」没按顺序出现在例句里"
            pos = idx + len(mark)
