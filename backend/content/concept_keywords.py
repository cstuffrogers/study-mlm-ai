"""概念关键词表 — 应用/案例题论证评分（P1-②）与错因归类复用。

每个知识节点给出「必须出现的核心术语」与「常见错误表述」，
用于应用题的『概念运用』维度与主观题的正统性判定。术语均取自提纲原文/权威注解。
"""
from __future__ import annotations

# node_id -> {"terms": [必含核心术语], "misconceptions": [常见错误话术]}
CONCEPT_KEYWORDS: dict[str, dict] = {
    "kn_practice": {
        "terms": ["实践", "感性", "对象性", "物质活动", "改造"],
        "misconceptions": ["道德践履", "内心修养", "纯粹理论", "主观精神"],
    },
    "kn_object_activity": {
        "terms": ["对象性活动", "主体", "客体的", "感性的人的活动"],
        "misconceptions": ["直观", "被动反映", "抽象思维"],
    },
    "kn_cishixing": {
        "terms": ["此岸性", "实践", "检验", "真理性", "现实性"],
        "misconceptions": ["经院哲学", "纯理论争论", "离开实践"],
    },
    "kn_rev_practice": {
        "terms": ["革命的实践", "环境", "改变", "自我改变"],
        "misconceptions": ["环境决定论", "教育万能", "英雄史观"],
    },
    "kn_secbasis": {
        "terms": ["世俗基础", "自我分裂", "自我矛盾", "宗教世界"],
        "misconceptions": ["归结为世俗", "停留于解释"],
    },
    "kn_intuition": {
        "terms": ["直观", "实践", "感性活动"],
        "misconceptions": ["抽象思维", "纯直观"],
    },
    "kn_humannature": {
        "terms": ["人的本质", "社会关系", "总和", "现实性"],
        "misconceptions": ["抽象人性", "类本质", "孤立个人"],
    },
    "kn_socialsum": {
        "terms": ["社会关系的总和", "人的本质", "一定社会形式"],
        "misconceptions": ["抽象物", "固有属性", "自然联系"],
    },
    "kn_civilsociety": {
        "terms": ["市民社会", "立脚点", "旧唯物主义"],
        "misconceptions": ["抽象社会", "单个人直观"],
    },
    "kn_humansociety": {
        "terms": ["人类社会", "社会的人类", "社会化了的人类", "立脚点"],
        "misconceptions": ["市民社会", "孤立个人"],
    },
    "kn_standpoint": {
        "terms": ["立脚点", "市民社会", "人的社会"],
        "misconceptions": ["抽象个人", "自然状态"],
    },
    # 《资本论》第一卷（sec_A_08）——应用题判分的概念运用维度
    "kn_a08_commodity": {
        "terms": ["使用价值", "价值", "具体劳动", "抽象劳动", "社会必要劳动时间"],
        "misconceptions": ["价值由效用决定", "价值由供求决定", "劳动本身即价值"],
    },
    "kn_a08_surplus": {
        "terms": ["剩余价值", "必要劳动时间", "剩余劳动时间", "相对剩余价值", "劳动生产力", "机器", "协作", "分工"],
        "misconceptions": ["机器创造价值", "机器是剩余价值的源泉", "利润来自流通", "反对技术进步", "工资是劳动的完整报酬"],
    },
    "kn_a08_accumulation": {
        "terms": ["资本积累", "剩余价值资本化", "资本有机构成", "相对过剩人口", "两极分化", "剥夺者被剥夺"],
        "misconceptions": ["积累使全体成员共同富裕", "资本积累提高工人工资是规律", "人口过剩是自然规律"],
    },
    "kn_changeworld": {
        "terms": ["改变世界", "解释世界", "实践"],
        "misconceptions": ["仅解释世界", "理论至上"],
    },
    # D313：补齐 27 个未映射概念图谱的知识点术语（原导出只覆盖 96/123 个节点，
    # 这 27 个节点在对话证据层只能靠节点名逐字命中）。术语取自节点名/提纲定义，
    # 误解话术用于陈述句里的常见错误表述识别；不新增概念映射，仍保持 27 个空映射。
    "kn_a00_basic": {
        "terms": ["哲学是世界观", "世界观", "根本看法", "根本认识", "思想方法"],
        "misconceptions": ["哲学只是世界观", "哲学是具体知识"],
    },
    "kn_a00_agnostic": {
        "terms": ["日常感想", "完整哲学", "片断含糊", "成体系", "总规律"],
        "misconceptions": ["日常感想就是哲学", "哲学是零散感想"],
    },
    "kn_a04_logic_reflect": {
        "terms": ["逻辑形式", "逻辑规律", "客观世界的反映", "客观世界", "思维中的反映"],
        "misconceptions": ["逻辑是主观自生的", "逻辑形式是纯主观的"],
    },
    "kn_b01_theory": {
        "terms": ["革命理论", "没有革命的理论", "革命的运动", "理论作用"],
        "misconceptions": ["理论无用", "革命运动不需要理论"],
    },
    "kn_b02_smash": {
        "terms": ["打碎与重建", "旧官僚军事机器", "打碎旧官僚军事机器", "打碎旧国家机器", "新型国家"],
        "misconceptions": ["旧国家机器可以直接沿用", "只需改良旧机器"],
    },
    "kn_b03_enemy": {
        "terms": ["分清敌友", "谁是我们的敌人", "谁是我们的朋友", "革命的首要问题", "首要问题"],
        "misconceptions": ["敌友不分", "革命不需要分清敌友"],
    },
    "kn_b03_peasant": {
        "terms": ["农民同盟军", "贫农", "半无产阶级", "农民问题", "同盟军"],
        "misconceptions": ["农民不是同盟军", "农民落后不值得依靠"],
    },
    "kn_b04_cadre": {
        "terms": ["用人行政", "选拔干部", "提出任务", "检查落实", "领导者任务"],
        "misconceptions": ["领导者不需要选拔干部", "领导就是发号施令"],
    },
    "kn_b05_survey": {
        "terms": ["没有调查没有发言权", "没有调查就没有发言权", "没有调查", "调查情况", "结论产生于调查", "不作调查"],
        "misconceptions": ["没有调查也能发言", "结论产生于调查之前"],
    },
    "kn_b05_independent": {
        "terms": ["独立自主", "中国同志了解中国情况", "独立自主解决", "本国问题"],
        "misconceptions": ["照搬外国经验", "依赖外国指导"],
    },
    "kn_c00_reality": {
        "terms": ["从现实关系出发", "现实社会关系", "现实关系", "实事求是"],
        "misconceptions": ["从抽象原则出发", "从主观愿望出发"],
    },
    "kn_c03_build": {
        "terms": ["经济建设任务", "经济建设", "政权巩固", "经济建设相结合"],
        "misconceptions": ["只搞政治不搞经济", "经济建设可以推迟"],
    },
    "kn_c04_factor": {
        "terms": ["调动一切积极因素", "积极因素", "社会主义事业服务", "基本方针"],
        "misconceptions": ["不需要调动一切积极因素", "积极因素可有可无"],
    },
    "kn_c04_agric": {
        "terms": ["农轻重关系", "农业", "轻工业", "重工业", "多发展农业", "基础更加稳固"],
        "misconceptions": ["只发展重工业", "重工业优先就是牺牲农业"],
    },
    "kn_c04_balance": {
        "terms": ["统筹兼顾", "三者利益", "国家集体个人", "兼顾国家", "集体和个人"],
        "misconceptions": ["只顾一头", "只兼顾国家利益"],
    },
    "kn_c05_method": {
        "terms": ["不同方法解决", "敌我矛盾", "人民内部矛盾", "专政", "民主方法"],
        "misconceptions": ["用专政解决人民内部矛盾", "用民主方法解决敌我矛盾"],
    },
    "kn_a08_method": {
        "terms": ["研究方法", "叙述方法", "充分占有材料", "分析材料", "内在联系", "现实运动"],
        "misconceptions": ["研究方法就是叙述方法", "叙述可以脱离现实运动"],
    },
    "kn_a08_dialectic": {
        "terms": ["辩证方法", "黑格尔", "倒立", "合理内核", "神秘外壳", "批判的和革命的"],
        "misconceptions": ["黑格尔辩证法可以直接照搬", "辩证法只是解释世界"],
    },
    "kn_b06_onesided": {
        "terms": ["政治经济发展不平衡规律", "发展不平衡", "跳跃式", "不平衡规律", "根本条件"],
        "misconceptions": ["资本主义发展是平衡的", "各国发展是齐头并进的"],
    },
    "kn_b08_strategy": {
        "terms": ["战略与策略的统一", "战略", "策略", "斗争手段", "斗争形式", "策略适应形式"],
        "misconceptions": ["策略一成不变", "只讲原则不讲策略"],
    },
    "kn_b08_masses": {
        "terms": ["争取群众", "胜利根本", "先锋队", "议会", "工会", "自我孤立"],
        "misconceptions": ["先锋队可以脱离群众", "争取群众不重要"],
    },
    "kn_b09_peasant": {
        "terms": ["农民问题", "贫农", "革命先锋", "基本问题", "贫农先锋"],
        "misconceptions": ["农民问题不是中国革命的基本问题", "贫农不是革命先锋"],
    },
    "kn_b09_revolution": {
        "terms": ["革命不是请客吃饭", "请客吃饭", "暴烈行动", "温良恭俭让", "一个阶级推翻一个阶级"],
        "misconceptions": ["革命可以温良恭俭让", "革命不需要暴力"],
    },
    "kn_b10_method": {
        "terms": ["理论联系实际", "学习的目的全在于应用", "有的放矢", "目的全在于应用"],
        "misconceptions": ["理论脱离实际", "为学习而学习"],
    },
    "kn_c07_service": {
        "terms": ["文艺为人民大众", "为人民大众", "工农兵", "文艺服务", "为工农兵服务"],
        "misconceptions": ["文艺为少数人服务", "文艺不必为工农兵服务"],
    },
    "kn_c07_politics": {
        "terms": ["文艺与政治", "文艺从属于政治", "反作用于政治", "从属于政治"],
        "misconceptions": ["文艺与政治无关", "文艺完全脱离政治"],
    },
    "kn_c07_popularize": {
        "terms": ["普及与提高", "普及", "提高", "政治标准", "艺术标准", "两个标准"],
        "misconceptions": ["普及与提高是对立的", "只讲艺术标准不讲政治标准"],
    },
}


def terms_for(node_ids: list[str]) -> list[str]:
    out: list[str] = []
    for nid in node_ids:
        out.extend(CONCEPT_KEYWORDS.get(nid, {}).get("terms", []))
    # 去重保序
    seen = set()
    res = []
    for t in out:
        if t not in seen:
            seen.add(t)
            res.append(t)
    return res


def misconceptions_for(node_ids: list[str]) -> list[str]:
    out: list[str] = []
    for nid in node_ids:
        out.extend(CONCEPT_KEYWORDS.get(nid, {}).get("misconceptions", []))
    return out
