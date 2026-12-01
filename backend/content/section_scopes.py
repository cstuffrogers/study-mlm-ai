"""章节 → 原著「原文范围」映射（同一部著作被拆成多章学时的切分口径）。

背景（用户实报）：「可以全文放入，学习路径上不是分开两部分来学吗？每个部分对应的
原文也要分开来。」——《大众哲学》整本入库（380 片），但路线上它是两章：
「建坐标系」（第一章 绪论）与「体系化」（唯物论·辩证法·认识论，即第二～四章）。
原先两章的「查看原文」都从全书第一段开始，读的人要自己在 16.6 万字里找本章那部分。

本模块只描述「范围」，不改任何正文：
  · `chapters` 是**原书自带的小节/章标题前缀**（如「第一章」），解析时按分片
    `source_location` 前缀匹配；
  · 解析不出（标题前缀对不上、命中 0 片）就返回 None，调用方退回「整本」——
    宁可多给，不能让「查看原文」变成打不开的死链；
  · 没登记的章节一律整本（多数章节的 local_work 就是那一整份原典）。

为什么用章标题而不是分片 id：分片 id 由分片器生成，改分片参数就会整体位移；
章标题是原文结构，重排后依然对得上。真正的 id 在运行时解析后再给出。

红线：本书单只做「范围」，不做「内容裁剪」——正文一字不删（用户已明确要全文保留）。
"""
from __future__ import annotations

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
}

# 备注：其余「一部著作被多章共用」的情况不在此登记，理由各不同：
#   · 《关于费尔巴哈的提纲》：sec_A_02 / sec_B_00 / sec_C_00 三章读的就该是同样那 11 条
#     （引用区间 0–9 / 0–4 / 1–4 互相重叠），按章切会把它切成碎片；
#   · 《哥达纲领批判》：sec_A_05 与 sec_C_01 的知识点、题库出处完全相同
#     （CH-GDGB-044/049/050/052/085），两章是「同一块原文的两种讲法」，不拆。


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
    rows = [r for r in index if any((r[2] or "").startswith(c) for c in chapters)]
    if not rows:
        return None
    return {
        "label": spec.get("label") or "、".join(chapters),
        "chapters": chapters,
        "first_chunk_id": rows[0][0],
        "last_chunk_id": rows[-1][0],
        "chunk_count": len(rows),
    }
