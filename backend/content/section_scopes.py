"""章节 → 原著「原文范围」映射（同一部著作被拆成多章学时的切分口径）。

背景（用户实报）：「可以全文放入，学习路径上不是分开两部分来学吗？每个部分对应的
原文也要分开来。」——《大众哲学》整本入库（408 片），但路线上它是两章：
「建坐标系」（第一章 绪论）与「体系化」（唯物论·辩证法·认识论，即第二～四章）。
原先两章的「查看原文」都从全书第一段开始，读的人要自己在 16.6 万字里找本章那部分。

本模块只描述「范围」，不改任何正文：
  · `chapters` 是**原书自带的小节/章标题前缀**（如「第一章」，也可细到
    「第五章 思想和范畴 十八」这样的节前缀），解析时按分片 `source_location`
    前缀匹配；`include_chapter_heading` 为真时把该章章标题片一并算入范围；
  · 解析不出（标题前缀对不上、命中 0 片）就返回 None，调用方退回「整本」——
    宁可多给，不能让「查看原文」变成打不开的死链；
  · 没登记的章节一律整本（多数章节的 local_work 就是那一整份原典）。

为什么用章标题而不是分片 id：分片 id 由分片器生成，改分片参数就会整体位移；
章标题是原文结构，重排后依然对得上。真正的 id 在运行时解析后再给出。

红线：本书单只做「范围」，不做「内容裁剪」——正文一字不删（用户已明确要全文保留）。
"""
from __future__ import annotations

import re

# section_id -> {work: 必须与 local_work 一致, chapters: [章标题前缀], label: 给读者看的范围名}
#
# 《大众哲学》的边界不是「一章一切」：sec_A_00「建坐标系」的知识点
# 「唯物论与唯心论两大阵营」锚在第二章 CH-DZ-032，所以第一章 + 第二章归它；
# sec_A_01「体系化」的锚点全在第三章（认识论）与第四章（基本规律）。
# 范围必须覆盖本章所有锚点/题库出处，否则「查看原文」会跳到范围外的分片。
SECTION_SCOPES: dict[str, dict] = {
    "sec_A_00": {
        "work": "大众哲学",
        "chapters": ["第一章", "第二章"],
        "label": "第一章 绪论 ～ 第二章 唯心论、二元论和唯物论",
    },
    "sec_A_01": {
        "work": "大众哲学",
        "chapters": ["第三章", "第四章"],
        "label": "第三章 辩证法唯物论的认识论 ～ 第四章 唯物辩证法的基本规律",
    },
    # D206：艾思奇教科书 468 片＝上篇辩证唯物主义（第一～九章）+ 下篇历史唯物主义
    # （第十～十六章）。sec_A_14 的导读明说「本章取其后半（第十至十六章）」，五个
    # 知识点的锚点（CH-DZJX-251～426）也全在这七章内；整本给入口会把读者丢回上篇。
    "sec_A_14": {
        "work": "辩证唯物主义历史唯物主义（艾思奇）",
        "chapters": ["第十章", "第十一章", "第十二章", "第十三章",
                     "第十四章", "第十五章", "第十六章"],
        "label": "第十章 历史唯物主义和历史唯心主义的根本对立 ～ 第十六章 人民群众和个人在历史上的作用",
        "partial": True,
        "why": "全书 468 片，本章只读下篇（第十～十六章）做历史唯物主义收口，导读已写明",
    },
    # D266：第五章「思想和范畴」（142 片 / 5.2 万字，全书最长的一章）原先不在任何
    # 章节任务里；D297 起把开头的十八、十九两节拆给 sec_A_15（讲概念、判断、推理
    # 与形式论理学），sec_A_10 只保留第二十至二十四节讲各对范畴。两段按原书节标题
    # 前缀解析；sec_A_15 另把第五章章标题片（CH-DZ-267）一并纳入，避免入口落在
    # 节标题片上。
    "sec_A_10": {
        "work": "大众哲学",
        "chapters": ["第五章 思想和范畴 二十", "第五章 思想和范畴 二十一",
                     "第五章 思想和范畴 二十二", "第五章 思想和范畴 二十三",
                     "第五章 思想和范畴 二十四"],
        "label": "第五章 思想和范畴 二十 ～ 二十四",
    },
    "sec_A_15": {
        "work": "大众哲学",
        "chapters": ["第五章 思想和范畴 十八", "第五章 思想和范畴 十九"],
        "include_chapter_heading": True,
        "label": "第五章 思想和范畴 十八 ～ 十九",
    },
    # D208：《国家与革命》458 片带六章标题，本章三处锚点（CH-GJGM-015/121/183）
    # 全在前三章，导读的「打碎与重建」又收到第五章（国家消亡的经济基础），
    # 只把第六章「马克思主义被机会主义者庸俗化」留给范围外——那一章讲考茨基，
    # 与本章「组织夺权」无关（source_note：「本章侧重组织行动」）。
    "sec_B_02": {
        "work": "国家与革命",
        "chapters": ["第一章", "第二章", "第三章", "第四章", "第五章"],
        "label": "第一章 阶级社会和国家 ～ 第五章 国家消亡的经济基础",
        "partial": True,
        "why": "全书六章 458 片，本章读前五章（国家学说、打碎旧机器、巴黎公社、恩格斯补充、"
                "国家消亡），第六章批判机会主义不属于夺权线索",
    },
}

# 延伸阅读条目的节选（D297 补）：按 (section_id, 条目标题) 登记首尾分片 id。
# 《哲学笔记》是结集，分片 source_location 只有「第 N 段」没有章标题；条目标题点名
# 其中一篇时，标题解析不出范围，前端就会打开 300 段整本。这里只给延伸阅读入口用，
# 不改 SECTION_SCOPES（章节范围仍由章标题解析），也不进条目数据本身。
EXTENSION_EXCERPTS: dict[tuple[str, str], dict] = {
    ("sec_A_15", "《哲学笔记》黑格尔《逻辑学》摘要（概念、判断、推理）"): {
        "label": "概念、判断、推理（概念论·主观性）",
        "first_chunk_id": "CH-ZXBJ-097",
        "last_chunk_id": "CH-ZXBJ-104",
    },
    ("sec_A_15", "《哲学笔记》黑格尔《逻辑学》摘要（同一律、矛盾与充足理由律）"): {
        "label": "同一、矛盾与根据（同一律、矛盾律、充足理由律）",
        "first_chunk_id": "CH-ZXBJ-053",
        "last_chunk_id": "CH-ZXBJ-063",
    },
    # D300：其余体量过大的延伸阅读，按条目导读写明的读法收敛到首尾分片区间。
    # 这些著作的分片 source_location 没有可解析的章标题（或同名章标题冲突、
    # 或区间跨过不相邻的篇目），只能由条目显式给 id 区间；正文一字不改。
    ("sec_A_08", "《资本论》第一卷「第二版跋」（1873）"): {
        "label": "《资本论》第一卷第二版跋（含卷末注释）",
        "first_chunk_id": "CH-ZBL-1300",
        "last_chunk_id": "CH-ZBL-1332",
    },
    ("sec_A_08", "《1857-1858 年经济学手稿》（《大纲》）节选"): {
        "label": "导言·政治经济学的方法 ～ 货币章·三大形态与个人全面发展",
        "first_chunk_id": "CH-DG-048",
        "last_chunk_id": "CH-DG-243",
    },
    ("sec_B_08", "《怎么办？》第一章、第二章（批评自由与自觉性）"): {
        "label": "第一章 教条主义和“批评自由” ～ 第二章 群众的自发性和社会民主党的自觉性",
        "first_chunk_id": "CH-ZMB-001",
        "last_chunk_id": "CH-ZMB-114",
    },
    ("sec_B_08", "《中国职工运动简史》第七章「京汉路大罢工——“二七”惨杀」（1930）"): {
        "label": "第七章 京汉路大罢工——“二七”惨杀（含原著附录章程）",
        "first_chunk_id": "CH-ZGYD-045",
        "last_chunk_id": "CH-ZGYD-119",
    },
    ("sec_A_00", "《路德维希·费尔巴哈和德国古典哲学的终结》第二章（哲学的基本问题）（1886）"): {
        "label": "第二章 哲学的基本问题",
        "first_chunk_id": "CH-FEBH-025",
        "last_chunk_id": "CH-FEBH-048",
    },
    ("sec_C_01", "《读苏联〈政治经济学教科书〉的谈话》（节选·关于社会主义商品生产与价值规律部分）"): {
        "label": "第十九节 两种所有制与商品生产 ～ 第四十五节 价值规律与计划工作",
        "first_chunk_id": "CH-DJKS-075",
        "last_chunk_id": "CH-DJKS-200",
    },
    ("sec_A_13", "《辩证唯物主义 历史唯物主义》"): {
        "label": "第一篇 第四章 对立统一规律",
        "first_chunk_id": "CH-DZJX-082",
        "last_chunk_id": "CH-DZJX-124",
    },
    ("sec_A_10", "《哲学笔记》"): {
        "label": "黑格尔《逻辑学》摘要：存在论 ～ 本质论（范畴、同一律、可能性与必然性）",
        "first_chunk_id": "CH-ZXBJ-005",
        "last_chunk_id": "CH-ZXBJ-080",
    },
    ("sec_A_04", "《唯物主义和经验批判主义》"): {
        "label": "第二章 经验批判主义的认识论和辩证唯物主义的认识论（二）",
        "first_chunk_id": "CH-WP-205",
        "last_chunk_id": "CH-WP-332",
    },
    ("sec_B_00", "《唯物主义和经验批判主义》"): {
        "label": "第二章 实践标准与认识的客观性（节选）",
        "first_chunk_id": "CH-WP-322",
        "last_chunk_id": "CH-WP-332",
    },
    # D301：第 1 批大体量延伸阅读收敛（只收敛经典原著；第二国际/历史文献不扩读）。
    # 标题按章号解析出的 label 会带原书标题的怪标点（「第十一章。协 作」、
    # 「第十三章 机器和大工业。1—5」）；这里显式给分片区间与干净的读者可见标签。
    ("sec_A_08", "《资本论》第一卷 第十一至十三章：协作／分工和工场手工业／机器和大工业"): {
        "label": "第十一章 协作 ～ 第十三章 机器和大工业",
        "first_chunk_id": "CH-ZBL-475",
        "last_chunk_id": "CH-ZBL-868",
    },
    ("sec_A_08", "《资本论》第二卷"): {
        "label": "第一篇 资本形态变化及其循环 ～ 第二篇 资本周转",
        "first_chunk_id": "CH-ZBL2-090",
        "last_chunk_id": "CH-ZBL2-587",
    },
    ("sec_A_08", "《资本论》第三卷"): {
        "label": "第一篇 剩余价值转化为利润和剩余价值率转化为利润率",
        "first_chunk_id": "CH-ZBL3-063",
        "last_chunk_id": "CH-ZBL3-241",
    },
    ("sec_A_08", "《剩余价值理论》（《资本论》第四卷 节选）"): {
        "label": "第四章 关于生产劳动和非生产劳动的理论（含章末注释）",
        "first_chunk_id": "CH-SYZ-181",
        "last_chunk_id": "CH-SYZ-778",
    },
    ("sec_A_14", "《论一元论历史观的发展》"): {
        "label": "第五章 现代唯物主义",
        "first_chunk_id": "CH-YYL-151",
        "last_chunk_id": "CH-YYL-497",
    },
}

# 备注：其余「一部著作被多章共用」的情况不在此登记，理由各不同：
#   · 《关于费尔巴哈的提纲》：sec_A_02 / sec_B_00 / sec_C_00 三章读的就该是同样那 11 条
#     （引用区间 0–9 / 0–4 / 1–4 互相重叠），按章切会把它切成碎片；
#   · 《哥达纲领批判》：sec_A_05 与 sec_C_01 的知识点、题库出处完全相同
#     （CH-GDGB-044/049/050/052/085），两章是「同一块原文的两种讲法」，不拆。
#
# D208：为什么 32 章里只有 4 本著作能登记范围（`.local/audit_d208_scope.txt` 实测）——
#   带章标题的只有《大众哲学》408 片、《资本论（第一卷节选）》1332 片、
#   《辩证唯物主义历史唯物主义》468 片、《国家与革命》458 片；其余章节的著作分片
#   `source_location` 全是「第N段」，正文里没有可依据的章结构（《共产党宣言》是
#   「一、资产者和无产者」体例，《德意志意识形态》是片段笔记体），按「章标题前缀」
#   无从解析。要修只能改分片器的章识别再重排全库 22374 片 id，锚点/题库/拓展出处
#   会整体位移——那是另一件工程，不在「登记范围」这层能做的事里。
#   《资本论（第一卷节选）》也带章标题，但它的三处锚点起于全书第一段（第一章 商品），
#   登记后入口位置不变、只能砍掉末尾 11%（第二十四章 原始积累）——零收益且藏书，故不登记。


# ── D184：延伸阅读条目「只读第 X 章」──────────────────────────────────
#
# 条目名里常常直接写着读哪几章（「《国家与革命》第五章」「《资本论》第一卷
# 第十一至十三章」），但点「阅读原文」打开的是整本（458 / 1332 片），读者要自己
# 在几十万字里找。这里把条目标题里的章号解析成原书章标题前缀，再按分片
# `source_location` 裁出区间——不动正文，解析不出就退回整本。

_CN_NUM = "零〇一二三四五六七八九十百两"
_DIGIT = {"零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
          "五": 5, "六": 6, "七": 7, "八": 8, "九": 9}
_INTRO_HINTS = ("序言", "序", "导言", "跋", "前言")
_RANGE = re.compile(rf"第([{_CN_NUM}0-9]+)\s*[至到—－-]\s*第?([{_CN_NUM}0-9]+)\s*章")
_LIST = re.compile(rf"第([{_CN_NUM}0-9]+)\s*[、，,]\s*([{_CN_NUM}0-9]+)\s*章")
_SINGLE = re.compile(rf"第([{_CN_NUM}0-9]+)\s*章")
# 命中区间超过全书的这个比例就不算「范围」（等于整本，白折腾还多一个分支）。
_SCOPE_MAX_RATIO = 0.9


def _cn_to_int(s: str) -> int | None:
    if s.isdigit():
        return int(s)
    if "十" not in s:
        return _DIGIT.get(s)
    a, _, b = s.partition("十")
    tens = _DIGIT.get(a, 1) if a else 1
    ones = _DIGIT.get(b, 0) if b else 0
    return tens * 10 + ones


def _int_to_cn(n: int) -> str:
    names = "零一二三四五六七八九"
    if n < 10:
        return names[n]
    if n < 20:
        return "十" + (names[n % 10] if n % 10 else "")
    return names[n // 10] + "十" + (names[n % 10] if n % 10 else "")


def title_chapters(title: str) -> list[str]:
    """从条目标题里抠出章标题前缀（`第十一至十三章` → 第十一章/第十二章/第十三章）。"""
    t = title or ""
    out: list[str] = []
    for m in _RANGE.finditer(t):
        a, b = _cn_to_int(m.group(1)), _cn_to_int(m.group(2))
        if a is None or b is None or b < a or b - a > 30:
            continue
        out += [f"第{_int_to_cn(i)}章" for i in range(a, b + 1)]
    for m in _LIST.finditer(t):
        out += [f"第{m.group(1)}章", f"第{m.group(2)}章"]
    for m in _SINGLE.finditer(t):
        out.append(f"第{m.group(1)}章")
    if any(h in t for h in _INTRO_HINTS):
        out.append("__intro__")  # 序言/导言/跋：范围从第一片起
    return list(dict.fromkeys(out))


def resolve_title_scope(title: str, work: str, index) -> dict | None:
    """条目标题 → 真实分片区间；解析不出/等于整本返回 None。

    index 同 `resolve_scope`：`_work_index(work)`，第 0 位分片 id、第 2 位出处。
    """
    chapters = title_chapters(title)
    if not chapters or not index:
        return None
    want_intro = "__intro__" in chapters
    prefixes = [c for c in chapters if c != "__intro__"]
    pos = [i for i, r in enumerate(index)
           if any((r[2] or "").startswith(p) for p in prefixes)]
    if not pos:
        return None
    # 同名章标题出现两次（如「第七章 京汉路大罢工」与后面附录的「第七章 附则」）：
    # 不猜。裁错了比不裁更糟，退回整本 + 定位提示。
    runs: list[list[int]] = [[pos[0]]]
    for i in pos[1:]:
        (runs[-1].append(i) if i == runs[-1][-1] + 1 else runs.append([i]))
    if len(runs) > 1:
        return None
    run = runs[0]
    if want_intro and run[0] > 0:
        run = list(range(0, run[0])) + run  # 序言/导言在第一章之前
    if len(run) > max(1, int(len(index) * _SCOPE_MAX_RATIO)):
        return None  # 基本就是整本，不做范围
    rows = [index[i] for i in run]
    heads = [re.sub(r"\s*第\d+段$", "", (r[2] or "")).strip() for r in rows]
    label = "、".join(dict.fromkeys(h for h in heads if h)) or "、".join(prefixes)
    if want_intro:
        label = "序言、" + label
    return {
        "label": label,
        # 章标题前缀供前端按 source_location 裁；同时给首尾 id（序言段无章标题，
        # 只能靠区间覆盖）。两者不一致时前端优先用 id 区间。
        "chapters": prefixes,
        "first_chunk_id": rows[0][0],
        "last_chunk_id": rows[-1][0],
        "chunk_count": len(rows),
        "work": work,
    }


def resolve_excerpt_scope(excerpt: dict | None, work: str, index) -> dict | None:
    """条目手写的节选范围 → 真实分片区间。

    《哲学笔记》这类结集的分片 `source_location` 只有「第 N 段」，没有可解析的
    章标题；条目标题点名其中一篇（如《逻辑学》摘要）时，可在条目里用
    `excerpt` 直接给首尾分片 id。范围必须落在本书内、不等于整本，否则返回
    None，调用方继续退回标题解析或整本。
    """
    if not isinstance(excerpt, dict) or not index:
        return None
    if (excerpt.get("work") or "").strip() not in ("", work):
        return None
    first = (excerpt.get("first_chunk_id") or "").strip()
    last = (excerpt.get("last_chunk_id") or "").strip()
    if not first or not last:
        return None
    ids = [r[0] for r in index]
    if first not in ids or last not in ids:
        return None
    a, b = ids.index(first), ids.index(last)
    if b < a:
        return None
    count = b - a + 1
    if count >= len(ids):
        return None
    return {
        "label": (excerpt.get("label") or "").strip() or first,
        "chapters": [],
        "first_chunk_id": first,
        "last_chunk_id": last,
        "chunk_count": count,
        "work": work,
    }


def scope_spec(section_id: str, work: str) -> dict | None:
    """取本章登记的原文范围规格；著作对不上就当没登记。"""
    spec = SECTION_SCOPES.get((section_id or "").strip())
    if not spec:
        return None
    if (spec.get("work") or "") != (work or "").strip():
        return None
    return spec


def resolve_scope(section_id: str, work: str, index) -> dict | None:
    """把范围规格解析成真实分片区间。

    index 是 `source_links._work_index(work)` 的返回：每行前两位是分片 id 与出处，
    第三位是 `source_location`（形如「第一章 绪论 第3段」）。

    返回 {label, chapters, first_chunk_id, last_chunk_id, chunk_count}；
    解析不出返回 None（调用方退回整本）。
    """
    spec = scope_spec(section_id, work)
    if not spec or not index:
        return None
    chapters = [c for c in (spec.get("chapters") or []) if c]
    if not chapters:
        return None
    hit_i = [i for i, r in enumerate(index)
             if any((r[2] or "").startswith(c) for c in chapters)]
    if not hit_i:
        return None
    if spec.get("include_chapter_heading") and hit_i[0] > 0:
        prev = index[hit_i[0] - 1]
        head_token = chapters[0].split()[0]
        if (prev[2] or "").startswith(head_token):
            hit_i.insert(0, hit_i[0] - 1)
    rows = [index[i] for i in hit_i]
    if not rows:
        return None
    return {
        "label": spec.get("label") or "、".join(chapters),
        "chapters": chapters,
        "first_chunk_id": rows[0][0],
        "last_chunk_id": rows[-1][0],
        "chunk_count": len(rows),
    }
