"""概念 ↔ 知识点权威映射表（D309 / Phase 1）。

为什么单独建表：概念图谱（`concept_graph.py`）讲概念之间的推导，知识点树
（`knowledge_graph.py`）管学习路径与题库；两张网需要一张显式、可复核的桥。
映射口径与既有 `concept_quiz_service._map()` / 前端 `LocalConcepts.nodeConcepts`
保持同一套「字面三级」：同名 > 原文别名（`ALIASES`）> 名字里含唯一最长概念名；
并列多个概念全保留交给用户选，**绝不按 source_chunk_id 同现猜测**（P1-7：
「社会关系总和」与「直观」共用一段原文，按同现会跳到错概念）。

本表显式列出 123 个知识点（含 27 个空映射，表示「确实对不上」，不是漏写），
由测试钉住：id 全部存在、概念全部存在、无重复、how ∈ name/alias/contains。
改概念/别名/知识点后请重跑 `scripts/export_offline_assets.py` 重新导出，
并更新本表（测试会提示哪些节点与字面规则不一致）。
"""
from __future__ import annotations

HOW_VALUES = ("name", "alias", "contains")

# node_id -> tuple[(concept_id, how), ...]（按字面三级规则，顺序确定）
NODE_CONCEPTS: dict[str, tuple[tuple[str, str], ...]] = {
    "kn_practice": (("C-实践", "name"),),  # 实践
    "kn_object_activity": (("C-对象性活动", "name"),),  # 对象性活动
    "kn_cishixing": (("C-思维的此岸性", "name"),),  # 思维的此岸性
    "kn_rev_practice": (("C-实践", "contains"),),  # 革命的实践
    "kn_secbasis": (("C-世俗基础", "name"),),  # 世俗基础
    "kn_intuition": (("C-直观", "name"),),  # 直观
    "kn_humannature": (("C-人的本质", "name"),),  # 人的本质
    "kn_socialsum": (("C-人的本质", "alias"),),  # 社会关系的总和
    "kn_civilsociety": (("C-市民社会", "name"),),  # 市民社会
    "kn_humansociety": (("C-人类社会", "name"),),  # 人类社会
    "kn_standpoint": (("C-立脚点", "name"),),  # 立脚点
    "kn_changeworld": (("C-改变世界", "name"),),  # 改变世界
    "kn_a00_basic": (),  # 哲学是世界观（字面对不上任何概念）
    "kn_a00_parties": (("C-唯物主义", "contains"), ("C-唯心主义", "contains")),  # 唯物论与唯心论两大阵营
    "kn_a00_agnostic": (),  # 日常感想与完整哲学（字面对不上任何概念）
    "kn_a01_matter": (("C-物质", "contains"), ("C-意识", "contains")),  # 物质与意识
    "kn_a01_contradiction": (("C-对立统一规律", "name"),),  # 对立统一规律
    "kn_a01_practice": (("C-实践", "contains"), ("C-认识", "contains")),  # 实践与认识
    "kn_a03_practice": (("C-实践", "contains"), ("C-认识", "contains")),  # 实践与认识
    "kn_a03_general": (("C-矛盾的普遍性与特殊性", "name"),),  # 矛盾的普遍性与特殊性
    "kn_a03_principal": (("C-矛盾的主要方面", "contains"),),  # 主要矛盾与矛盾的主要方面
    "kn_a04_core": (("C-对立统一规律", "contains"),),  # 对立统一是辩证法的核心
    "kn_a04_unity": (("C-辩证法", "contains"),),  # 辩证法、逻辑、认识论三者一致
    "kn_a04_reflect": (("C-能动的反映论", "name"),),  # 能动的反映论
    "kn_a04_dialectic_logic": (("C-概念", "contains"), ("C-判断", "contains"), ("C-推理", "contains")),  # 概念、判断、推理的辩证运动
    "kn_a04_logic_reflect": (),  # 逻辑形式和逻辑规律是客观世界的反映（字面对不上任何概念）
    "kn_a05_transition": (("C-过渡时期", "name"),),  # 过渡时期
    "kn_a05_twostage": (("C-共产主义", "contains"),),  # 共产主义两个阶段
    "kn_a05_distribution": (("C-按劳分配", "alias"),),  # 按劳与按需分配
    "kn_b00_practice": (("C-实践", "contains"),),  # 实践观点
    "kn_b00_social": (("C-人的本质", "alias"),),  # 社会关系总和
    "kn_b01_theory": (),  # 革命理论的作用（字面对不上任何概念）
    "kn_b01_instill": (("C-灌输论", "name"),),  # 灌输论
    "kn_b01_vanguard": (("C-先锋队", "contains"),),  # 职业革命家组织
    "kn_b02_power": (("C-国家", "contains"),),  # 政权问题
    "kn_b02_smash": (),  # 打碎与重建（字面对不上任何概念）
    "kn_b02_commune": (("C-巴黎公社", "contains"),),  # 巴黎公社经验
    "kn_b03_enemy": (),  # 分清敌友（字面对不上任何概念）
    "kn_b03_method": (("C-阶级", "contains"),),  # 阶级分析方法
    "kn_b03_peasant": (),  # 农民同盟军（字面对不上任何概念）
    "kn_b04_massline": (("C-群众路线", "name"),),  # 群众路线
    "kn_b04_survey": (("C-调查研究", "contains"),),  # 调查研究（领导方法）
    "kn_b04_cadre": (),  # 用人行政（字面对不上任何概念）
    "kn_b05_survey": (),  # 没有调查没有发言权（字面对不上任何概念）
    "kn_b05_antidogma": (("C-本本主义", "contains"),),  # 反对本本主义
    "kn_b05_independent": (),  # 独立自主（字面对不上任何概念）
    "kn_c00_standard": (("C-实践标准", "name"),),  # 实践标准
    "kn_c00_reality": (),  # 从现实关系出发（字面对不上任何概念）
    "kn_c01_transition": (("C-过渡时期", "name"),),  # 过渡时期
    "kn_c01_twostage": (("C-共产主义", "contains"),),  # 共产主义两个阶段
    "kn_c01_distribution": (("C-按劳分配", "alias"),),  # 按劳与按需分配
    "kn_c02_twostep": (("C-新民主主义", "contains"),),  # 中国革命两步走
    "kn_c02_society": (("C-新民主主义", "contains"),),  # 新民主主义社会
    "kn_c02_leadership": (("C-无产阶级", "contains"),),  # 无产阶级领导权
    "kn_c03_nature": (("C-人民民主专政", "name"),),  # 人民民主专政
    "kn_c03_alliance": (("C-工农联盟", "name"),),  # 工农联盟
    "kn_c03_build": (),  # 经济建设任务（字面对不上任何概念）
    "kn_c04_factor": (),  # 调动一切积极因素（字面对不上任何概念）
    "kn_c04_agric": (),  # 农轻重关系（字面对不上任何概念）
    "kn_c04_balance": (),  # 统筹兼顾（字面对不上任何概念）
    "kn_c05_universality": (("C-对立统一规律", "name"),),  # 对立统一规律
    "kn_c05_twokinds": (("C-两类矛盾", "name"),),  # 两类矛盾
    "kn_c05_method": (),  # 不同方法解决（字面对不上任何概念）
    "kn_c05_transform": (("C-矛盾", "contains"),),  # 矛盾转化
    "kn_c05_basesuper": (("C-社会主义社会的基本矛盾", "name"),),  # 社会主义社会的基本矛盾
    "kn_a06_class": (("C-阶级斗争", "contains"),),  # 阶级斗争是历史动力
    "kn_a06_bourgeois": (("C-矛盾", "contains"), ("C-阶级", "contains")),  # 资产阶级历史作用与矛盾
    "kn_a06_mission": (("C-无产阶级", "contains"),),  # 无产阶级历史使命
    "kn_a07_social": (("C-社会存在", "contains"), ("C-社会意识", "contains")),  # 社会存在决定社会意识
    "kn_a07_production": (("C-物质", "contains"),),  # 物质生产是历史前提
    "kn_a07_contradiction": (("C-生产关系", "contains"),),  # 生产力与交往形式的矛盾
    "kn_a08_commodity": (("C-商品", "contains"), ("C-劳动", "contains")),  # 商品二因素与劳动二重性
    "kn_a08_surplus": (("C-剩余价值", "contains"),),  # 剩余价值的生产
    "kn_a08_accumulation": (("C-资本积累", "alias"),),  # 资本主义积累的一般规律
    "kn_a08_method": (),  # 研究方法与叙述方法（字面对不上任何概念）
    "kn_a08_dialectic": (),  # 我的辩证方法与黑格尔截然相反（字面对不上任何概念）
    "kn_a09_smash": (("C-打碎旧国家机器", "name"),),  # 打碎旧国家机器
    "kn_a09_commune": (("C-巴黎公社", "contains"),),  # 巴黎公社：劳动者政治形式
    "kn_a09_state": (("C-阶级", "contains"), ("C-国家", "contains")),  # 国家是阶级压迫工具
    "kn_b06_monopoly": (("C-帝国主义", "contains"),),  # 帝国主义是垄断资本主义
    "kn_b06_five": (("C-帝国主义", "contains"),),  # 帝国主义五大基本特征
    "kn_b06_onesided": (),  # 政治经济发展不平衡规律（字面对不上任何概念）
    "kn_b08_strategy": (),  # 战略与策略的统一（字面对不上任何概念）
    "kn_b08_masses": (),  # 争取群众是胜利根本（字面对不上任何概念）
    "kn_b08_leadership": (("C-阶级", "contains"),),  # 领袖·政党·阶级·群众
    "kn_a11_basicq": (("C-哲学基本问题", "name"),),  # 哲学基本问题
    "kn_a11_half": (("C-唯物主义", "contains"),),  # 费尔巴哈的下半截唯物主义
    "kn_a11_dialectic": (("C-辩证法", "contains"),),  # 黑格尔辩证法的合理内核
    "kn_a12_alienation": (("C-异化劳动", "contains"),),  # 异化劳动四重规定
    "kn_a12_private": (("C-异化劳动", "contains"),),  # 异化劳动与私有财产
    "kn_a12_communism": (("C-共产主义", "contains"),),  # 共产主义是异化的积极扬弃
    "kn_b09_peasant": (),  # 农民问题与贫农先锋（字面对不上任何概念）
    "kn_b09_revolution": (),  # 革命不是请客吃饭（字面对不上任何概念）
    "kn_b09_investigate": (("C-调查研究", "contains"),),  # 调查研究方法
    "kn_b10_shishi": (("C-实事求是", "name"),),  # 实事求是
    "kn_b10_subjectivism": (("C-主观主义", "contains"),),  # 主观主义批判
    "kn_b10_method": (),  # 理论联系实际（字面对不上任何概念）
    "kn_c06_twoprod": (("C-两种生产", "name"),),  # 两种生产
    "kn_c06_origin": (("C-私有制", "contains"),),  # 私有制与阶级的起源
    "kn_c06_state": (("C-国家", "contains"),),  # 国家的起源与消亡
    "kn_c07_service": (),  # 文艺为人民大众（字面对不上任何概念）
    "kn_c07_politics": (),  # 文艺与政治（字面对不上任何概念）
    "kn_c07_popularize": (),  # 普及与提高·两个标准（字面对不上任何概念）
    "kn_a13_worldview": (("C-唯物主义", "contains"),),  # 辩证唯物主义是世界观与方法论
    "kn_a13_dialectics": (("C-辩证法", "contains"),),  # 辩证法四个基本特征
    "kn_a13_materialism": (("C-唯物主义", "contains"),),  # 哲学唯物主义三项特征
    "kn_a13_promotion": (("C-唯物主义", "contains"),),  # 历史唯物主义＝原理的推广
    "kn_a14_unity": (("C-唯物主义", "contains"),),  # 辩证唯物主义与历史唯物主义不可分割
    "kn_a14_mode": (("C-生产方式", "contains"),),  # 生产方式是社会发展的决定力量
    "kn_a14_basesuper": (("C-经济基础", "contains"), ("C-上层建筑", "contains")),  # 经济基础与上层建筑
    "kn_a14_classstate": (("C-阶级", "contains"), ("C-国家", "contains")),  # 阶级与国家
    "kn_a14_masses": (("C-人民群众", "contains"),),  # 人民群众是历史的创造者
    "kn_a15_concept": (("C-概念", "contains"),),  # 概念与范畴
    "kn_a15_judgment": (("C-概念", "contains"), ("C-判断", "contains")),  # 概念结合成判断
    "kn_a15_inference": (("C-推理", "contains"),),  # 推理与前提结论
    "kn_a15_syllogism": (("C-三段论", "contains"),),  # 三段论与前提真假
    "kn_a15_laws": (("C-同一律", "contains"), ("C-矛盾律", "contains"), ("C-排中律", "contains")),  # 同一律、矛盾律、排中律
    "kn_a15_formlogic": (("C-形式逻辑", "contains"),),  # 形式论理学与辩证法论理学
    "kn_a15_limits": (("C-形式逻辑", "contains"),),  # 形式论理学的适用界限
    "kn_a10_essence": (("C-现象与本质", "name"),),  # 现象与本质
    "kn_a10_form": (("C-形式与内容", "name"),),  # 形式与内容
    "kn_a10_necessity": (("C-必然与偶然", "name"),),  # 必然与偶然
    "kn_a10_possibility": (("C-可能性与现实性", "name"),),  # 可能性与现实性
}


def concept_ids_for_node(node_id: str) -> tuple[str, ...]:
    """节点 → 概念 id（去重保序）。"""
    seen: set[str] = set()
    out: list[str] = []
    for cid, _how in NODE_CONCEPTS.get(node_id, ()):
        if cid not in seen:
            seen.add(cid)
            out.append(cid)
    return tuple(out)


def validate_map() -> None:
    """完整性与越界校验；测试与导出脚本共用。"""
    from content import concept_graph as cg
    from content.knowledge_graph import KNOWLEDGE_NODES

    node_ids = {n["id"] for n in KNOWLEDGE_NODES}
    concept_ids = {c["id"] for c in cg.CONCEPTS}
    missing = node_ids - set(NODE_CONCEPTS)
    extra = set(NODE_CONCEPTS) - node_ids
    if missing or extra:
        raise ValueError(f"concept_node_map 节点表不一致: 缺 {sorted(missing)} 多 {sorted(extra)}")
    for nid, hits in NODE_CONCEPTS.items():
        if not isinstance(hits, tuple):
            raise ValueError(f"{nid} 的映射必须是 tuple")
        seen: set[str] = set()
        for cid, how in hits:
            if cid not in concept_ids:
                raise ValueError(f"{nid} 指向不存在的概念 {cid}")
            if how not in HOW_VALUES:
                raise ValueError(f"{nid} 的 how 非法: {how}")
            if cid in seen:
                raise ValueError(f"{nid} 重复映射到概念 {cid}")
            seen.add(cid)


def literal_hits(name: str) -> tuple[tuple[str, str], ...]:
    """按字面三级规则现算某个名字的命中（表生成与一致性测试用）。"""
    from content import concept_graph as cg

    term = name.strip()
    if not term:
        return ()
    direct = cg.by_name(term)
    if direct is not None:
        return ((direct["id"], "name"),)
    by_alias = []
    for c in cg.CONCEPTS:
        if term in cg.ALIASES.get(c["name"], ()):
            by_alias.append((c["id"], "alias"))
    if by_alias:
        return tuple(by_alias)
    best = 0
    hits: list[tuple[str, str]] = []
    for c in cg.CONCEPTS:
        cname = c["name"]
        longest = 0
        for marker in (cname, *cg.ALIASES.get(cname, ())):
            if len(marker) >= 2 and marker in term and len(marker) > longest:
                longest = len(marker)
        if longest == 0:
            continue
        if longest > best:
            best = longest
            hits = []
        if longest == best:
            hits.append((c["id"], "contains"))
    return tuple(hits[:3])
