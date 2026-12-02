"""D189：延伸阅读的卡片正文不许是「标签」。

背景（一次修了两层）:

1. `_d155_fix_quotes()` 里的 `LABEL_FIXES` 本意是「把概括性说法外面的引号去掉」，
   实现却是 `ext[field] = 标签` —— 直接把一整段说明换成一个三五个字的词
   （「坐标系」「三大规律」「见好就收」「补偿论」「大方针」…）。153 条全部中招，
   读者在延伸阅读卡片上看到的第一行正文就是这么一个词。
   现改为 `_strip_quotes_of()`：只去掉引号，段落的其余文字一字不动。

2. 《论联合政府》在 sec_C_02 / sec_C_03 各推荐一次，同一份节选却写着两套
   互相矛盾的「删掉了哪些章」。现统一为同一段实测描述。

测试守的是结果：卡片上不再出现读不出内容的短标签。
"""
from __future__ import annotations

import ast
import pathlib
import re

from content.reading_extensions import extensions_for
from content.routes import SECTIONS

_HAN = re.compile(r"[\u4e00-\u9fff]")
_PUNCT = re.compile(r"[。？！，；：、—…）」』】]")
_SRC = pathlib.Path(__file__).resolve().parents[1] / "content" / "reading_extensions.py"


def _entries() -> list[tuple[str, dict]]:
    return [(sec["id"], ext) for sec in SECTIONS for ext in extensions_for(sec["id"])]


def _label_fixes() -> dict[tuple[str, str, str], str]:
    """从源码里取出 LABEL_FIXES 表（它是函数局部变量）。"""
    tree = ast.parse(_SRC.read_text(encoding="utf-8"))
    for node in ast.walk(tree):
        if isinstance(node, ast.FunctionDef) and node.name == "_d155_fix_quotes":
            for st in node.body:
                target = getattr(st, "target", None) or (st.targets[0] if getattr(st, "targets", None) else None)
                if getattr(target, "id", "") == "LABEL_FIXES":
                    return ast.literal_eval(st.value)
    raise AssertionError("读不到 LABEL_FIXES，测试与实现脱节了")


def test_intro_is_a_readable_sentence():
    short = [
        (sid, ext["title"][:30], ext["intro"], len(_HAN.findall(ext["intro"])))
        for sid, ext in _entries()
        if len(_HAN.findall(ext.get("intro") or "")) < 15
    ]
    assert not short, "延伸阅读 intro 少于 15 个汉字（卡片正文会显示成一行词）：\n" + "\n".join(
        f"  {s} {t} → {i!r}" for s, t, i, _ in short
    )


def test_intro_is_not_a_dash_joined_tag_list():
    bad = [
        (sid, ext["title"][:30], ext["intro"])
        for sid, ext in _entries()
        if (ext.get("intro") or "").count("—") >= 2 and "：" not in ext["intro"] and "。" not in ext["intro"]
    ]
    assert not bad, f"intro 是破折号串起来的标签：{bad}"


def test_points_are_not_bare_labels():
    bad = [
        (sid, ext["title"][:28], p)
        for sid, ext in _entries()
        for p in (ext.get("points") or [])
        if len(_HAN.findall(p)) < 6 and not _PUNCT.search(p)
    ]
    assert not bad, f"延伸阅读 points 是光秃秃的标签：{bad}"


def test_label_fixes_no_longer_truncate_the_field():
    """回归门禁：LABEL_FIXES 命中的字段，改完之后不许恰好等于那个标签。"""
    entries = _entries()
    bad = []
    for (sid, prefix, field), label in _label_fixes().items():
        hit = next((e for s, e in entries if s == sid and e["title"].startswith(prefix)), None)
        if hit is None:
            continue
        if field == "intro":
            text = hit.get("intro") or ""
        else:
            idx = int(field[len("points[") : -1])
            pts = hit.get("points") or []
            text = pts[idx] if idx < len(pts) else ""
        # 标签本身是完整句子（≥15 汉字）时，去引号后字段与它相同是正确结果
        if len(_HAN.findall(label)) >= 15:
            continue
        if text.strip() == label.strip():
            bad.append((sid, prefix, field, label))
    assert not bad, (
        "LABEL_FIXES 又把整段换成标签了（应只去引号）：\n" + "\n".join(f"  {b}" for b in bad)
    )


def test_intro_is_unique_across_sections():
    seen: dict[str, list[str]] = {}
    for sid, ext in _entries():
        seen.setdefault((ext.get("intro") or "").strip(), []).append(sid)
    dup = {k: v for k, v in seen.items() if len(v) > 1}
    assert not dup, f"延伸阅读 intro 重复：{ {k[:30]: v for k, v in dup.items()} }"


def test_rewritten_intros_say_what_the_text_is_about():
    """抽查原本被砍成标签的条目：恢复后必须说清「这本书讲什么」。"""
    cases = {
        ("sec_A_00", "《马克思主义的三个来源和三个组成部分》"): ("来源", "哲学"),
        ("sec_A_04", "《自然辩证法》［辩证法作为科学］"): ("规律", "自然界"),
        ("sec_C_04", "《法德农民问题》"): ("小农", "暴力"),
        ("sec_A_14", "《马克思主义和语言学问题》"): ("语言", "上层建筑"),
        ("sec_B_09", "《论持久战》"): ("持久战", "游击战"),
    }
    pairs = [(sid, e["title"], e.get("intro") or "") for sid, e in _entries()]
    for (sid, prefix), must in cases.items():
        intro = next((i for s, t, i in pairs if s == sid and t.startswith(prefix)), None)
        assert intro, f"{sid} {prefix} 找不到条目"
        for kw in must:
            assert kw in intro, f"{sid} {prefix} 的 intro 没说到「{kw}」：{intro}"


def test_joint_government_caution_is_consistent():
    """同一份节选在两章被推荐，收录范围的说法必须一致。"""
    cautions = {
        sid: ext.get("caution") or ""
        for sid, ext in _entries()
        if ext["title"].startswith("《论联合政府》")
    }
    assert set(cautions) == {"sec_C_02", "sec_C_03"}, cautions.keys()
    assert len(set(cautions.values())) == 1, "《论联合政府》两章的 caution 说法不一致"
    body = next(iter(cautions.values()))
    for kw in ("43 段", "节选", "毛选版", "一字未改"):
        assert kw in body, f"《论联合政府》的 caution 少了实测信息「{kw}」：{body[:80]}"

_QUOTED = re.compile(r"[「『“]([^」』”]{1,})[」』”]")


def test_how_to_use_has_no_fake_quotes():
    """第三层：`how_to_use` 里的引号也不许冒充原文。

    `intro` / `points` 的假引号清完后，`how_to_use` 一路没人查 —— 实扫 240 条里
    216 处引号包着术语与结构式（「实践—认识—再实践」「手稿 → 本章」「体系收拢」），
    读者照着引号去原文里找，一个字也找不到。现全部去引号，只保留 13 处确实照录
    原文（能在本馆原文里逐字搜到）的引用。守的是「剩下的引号必须够长、像一句话」。
    """
    bad = []
    for sid, ext in _entries():
        for m in _QUOTED.finditer(ext.get("how_to_use") or ""):
            inner = m.group(1)
            if len(_HAN.findall(inner)) < 8 and "、" not in inner:
                bad.append((sid, ext["title"][:24], inner))
    assert not bad, (
        "how_to_use 里还有短引号（多半是术语/公式被加了引号，应去引号）：\n"
        + "\n".join(f"  {s} 《{t}》 「{q}」" for s, t, q in bad)
    )
