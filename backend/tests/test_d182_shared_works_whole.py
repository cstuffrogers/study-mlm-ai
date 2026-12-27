"""D182 门禁：「拆不拆原文范围」的结论要落成断言，不能只写在文档里。

两件事一起钉：

① 《大众哲学》**保持全书**（D94 / D182 决定 A）。它是本书单唯一的入门教科书，
   第五章「思想和范畴」虽然暂时没有知识点引用，但范畴（现象与本质、形式与内容、
   规律与因果、偶然必然与自由、可能性与现实性）是导读里讲「体系化」时的底料，
   裁掉的收益（省 5.2 万字）远小于代价（以后要讲范畴就得再把书补回来）。
   本文件同时钉住 5 个章标题 + 24 个小节标题**逐条在文本里**——历史上 D181
   审计一度以为「第四、五、八节标题缺失」，逐行核对后确认 24 节全在，
   是审计脚本的正则误判。所以这里把标题清单写进门禁，避免下次再靠肉眼判断。

② 《哥达纲领批判》**不拆范围**（D182 决定 B）。sec_A_05 与 sec_C_01 两章的知识点
   与题库出处完全相同（CH-GDGB-044/049/050/052/085），且 049/050/085 分属原文
   「一」「四」两节 —— 按章切会让这些锚点落到范围外，`查看原文` 找不到 focus
   分片就会静默退回上次进度（表现为「点了没反应」）。不拆反坏，故整本。
"""
from __future__ import annotations

import re
from pathlib import Path

import pytest

from content.routes import get_section
from content.section_scopes import SECTION_SCOPES, resolve_scope
from content.source_links import _work_index, chapter_source
from services import content_provider

TEXTS = Path(__file__).resolve().parents[2] / "sources" / "texts"

DZ = "大众哲学"
GDGB = "哥达纲领批判"
DZJX = "辩证唯物主义历史唯物主义（艾思奇）"

DZ_CHAPTERS = [
    "第一章 绪论",
    "第二章 唯心论、二元论和唯物论",
    "第三章 辩证法唯物论的认识论",
    "第四章 唯物辩证法的基本规律",
    "第五章 思想和范畴",
]

# 24 个小节标题：照原文首行逐字抄录（含全角空格与「——」写法），不做任何改写。
DZ_SECTIONS = [
    "一 哲学并不神秘 ——哲学与日常生活的关系",
    "二 果树林里找桃树 ——哲学是什么？",
    "三 两军对战 ——哲学的两大类别",
    "四 一块招牌上的种种花样 ——主观唯心论和客观唯心论",
    "五 从“乡下姑娘学打扮”说起 ——二元论、机械唯物论",
    "六 不如意和碰钉子 ——辩证唯物论",
    "七 用照相作比喻 ——反映论",
    "八 卓别麟和希特勒的分别 ——感性认识与理性认识的矛盾",
    "九 原来是一家人 ——感性认识与理性认识的关系",
    "十 由胡桃说起 ——认识和实践",
    "十一 是爷老子还是豺狼 ——真理论",
    "十二 天晓得 ——立场、观点和方法",
    "十三 无风不起浪 ——事物的有机联系的规律",
    "十四 不是变戏法 ——事物自己运动发展的规律",
    "十五 追论雷峰塔的倒塌 ——质和量互相转变的规律",
    "十六 岳飞是怎样死的 ——矛盾统一的规律",
    "十七 没有了 ——否定之否定的规律",
    "十八 再谈一次卖樱桃的事 ——思想的秘密",
    "十九 青年就是青年 ——形式论理学和辩证法",
    "二十 七十二变 ——现象和本质",
    "二十一 “谈虎色变” ——形式和内容",
    "二十二 规规矩矩 ——规律与因果",
    "二十三 在劫者难逃 ——偶然、必然与自由",
    "二十四 猫是为吃老鼠而生的 ——目的性、可能性与现实性",
]


def _chunks(work: str) -> list[dict]:
    return content_provider.reading_chunks(work)


def _text_of(work: str) -> str:
    return "\n".join(c["text"] for c in _chunks(work))


def _raw_txt() -> str:
    """原文本体：标题行在分片时会被当作 chapter_hint 剔除，只能从文件核对。"""
    path = TEXTS / "0-大众哲学.txt"
    if not path.exists():  # 无正文时由 conftest.py 自动跳过
        pytest.skip("缺少 sources/texts/0-大众哲学.txt")
    return path.read_text(encoding="utf-8")


def test_dazhongzhexue_keeps_all_five_chapters():
    """五个章标题一个不少（裁章节会先丢标题，丢掉就说明动了范围）。"""
    text = _raw_txt()
    missing = [c for c in DZ_CHAPTERS if c not in text]
    assert missing == [], f"《大众哲学》缺章标题：{missing}"


def test_dazhongzhexue_keeps_all_twentyfour_sections():
    """24 个小节标题逐条在位（D181 审计误报的「缺四、五、八」在此终案）。"""
    text = _raw_txt()
    missing = [s for s in DZ_SECTIONS if s not in text]
    assert missing == [], f"《大众哲学》缺小节标题：{missing}"
    assert len(DZ_SECTIONS) == 24


def test_dazhongzhexue_chapter_five_is_still_readable():
    """第五章「思想和范畴」142 片整段留在库内，不因拆分学习章节被裁掉。"""
    ch5 = [c for c in _chunks(DZ)
           if (c.get("source_location") or "").startswith("第五章")]
    assert len(ch5) == 142
    assert ch5[0]["id"] == "CH-DZ-267"
    assert ch5[-1]["id"] == "CH-DZ-408"


def test_dazhongzhexue_chunk_totals_unchanged():
    """分片总数与字数：408 片 / 165,452 字符（历史上写成 398 / 390 都出现过）。

    D217 之后比此前少 285 个着重号空格（见 content/text_normalize.py）；
    标题行独立成片后又多出 28 片标题与 215 个标题字符，总数 408 片。
    """
    chunks = _chunks(DZ)
    assert len(chunks) == 408
    assert sum(len(c["text"]) for c in chunks) == 165452


def test_gotha_programme_is_kept_whole():
    """《哥达纲领批判》115 片整本保留：书信+序言 001–012、正文 013–105、注释 106–115。"""
    chunks = _chunks(GDGB)
    assert len(chunks) == 115
    assert chunks[0]["id"] == "CH-GDGB-001"
    assert chunks[-1]["id"] == "CH-GDGB-115"


@pytest.mark.parametrize("chunk_id", ["CH-GDGB-044", "CH-GDGB-049", "CH-GDGB-050",
                                      "CH-GDGB-052", "CH-GDGB-085"])
def test_gotha_anchor_chunks_still_exist(chunk_id):
    """两章共用的锚点必须真实存在，否则拆不拆都是死链。"""
    ids = {c["id"] for c in _chunks(GDGB)}
    assert chunk_id in ids


def test_gotha_programme_is_not_split_by_chapter():
    """不登记范围：两章引用同一块原文，按章切会把 049/050/085 切到范围外。"""
    assert "sec_A_05" not in SECTION_SCOPES
    assert "sec_C_01" not in SECTION_SCOPES
    for sid in ("sec_A_05", "sec_C_01"):
        assert chapter_source(get_section(sid), sid).get("scope") is None


def test_theses_are_not_split_by_chapter():
    """《提纲》三章读的就是同样那 11 条，也不登记范围。"""
    for sid in ("sec_A_02", "sec_B_00", "sec_C_00"):
        assert sid not in SECTION_SCOPES


def test_only_declared_works_register_a_scope():
    """登记面收窄：只允许这六章带范围（D206 艾思奇下篇、D208 国家与革命前五章、
    D266/D297 大众哲学第五章拆为 sec_A_15 与 sec_A_10）。"""
    assert set(SECTION_SCOPES) == {"sec_A_00", "sec_A_01", "sec_A_10", "sec_A_14",
                                   "sec_A_15", "sec_B_02"}
    by_sid = {sid: spec["work"] for sid, spec in SECTION_SCOPES.items()}
    assert by_sid == {"sec_A_00": DZ, "sec_A_01": DZ, "sec_A_10": DZ, "sec_A_14": DZJX,
                      "sec_A_15": DZ, "sec_B_02": "国家与革命"}


def test_each_registered_scope_covers_all_its_anchors():
    """D206：登记了范围就必须盖住本章所有知识点锚点，不能把锚点切到范围外。"""
    from content.knowledge_graph import nodes_by_section

    bad: list[str] = []
    for sid, spec in SECTION_SCOPES.items():
        work = spec["work"]
        scope = resolve_scope(sid, work, _work_index(work))
        assert scope, f"{sid} 登记了范围却解析不出"
        ids = {c["id"] for c in _chunks(work)}
        assert scope["first_chunk_id"] in ids and scope["last_chunk_id"] in ids
        lo = scope["first_chunk_id"]
        hi = scope["last_chunk_id"]
        order = [c["id"] for c in _chunks(work)]
        inside = set(order[order.index(lo): order.index(hi) + 1])
        for n in nodes_by_section(sid):
            if n.get("source_chunk_id") and n["source_chunk_id"] not in inside:
                bad.append(f"{sid}:{n['id']}@{n['source_chunk_id']}")
    assert not bad, "范围切到了锚点之外：\n" + "\n".join(bad)


def test_scope_resolution_covers_real_chunks_only():
    """范围里的首尾分片必须真的能在阅读器里取到（不是隐藏层 / 合成层）。"""
    ids = {c["id"] for c in _chunks(DZ)}
    for sid in ("sec_A_00", "sec_A_01"):
        scope = resolve_scope(sid, DZ, _work_index(DZ))
        assert scope is not None
        assert scope["first_chunk_id"] in ids
        assert scope["last_chunk_id"] in ids
        assert re.fullmatch(r"CH-DZ-\d{3}", scope["first_chunk_id"])
