"""写作训练题库 — spec 002 US6

每道题都是「有材料的论证题」：给出一个论点（claim）与必须走完的论证环节
（required_moves），由学习者自己组织论证。**题面不含范文、不含结论段落**，
`reference_points` 只作评分对照要点，绝不当参考答案展示。

内容口径：
- 涉及与正统表述对立的立场，一律列进 `critique_objects`，标注前缀
  【批判对象·非借鉴】—— 学习者的任务是**辨析**它错在哪，不是拿它当结论。
- `node_ids` 只能填 `knowledge_graph.KNOWLEDGE_NODES` 里真实存在的知识点，
  它决定评分时取哪组核心术语（复用 `concept_keywords`）。
"""
from __future__ import annotations

CRITIQUE_PREFIX = "【批判对象·非借鉴】"

PROMPTS: tuple[dict, ...] = (
    dict(
        id="wr_practice_criterion",
        key_terms=["实践", "真理性", "检验", "直观", "对象性"],
        title="实践标准为什么不是「理论问题」",
        claim="「人的思维是否具有客观的真理性，这不是一个理论的问题，而是一个实践的问题。」",
        requirement=(
            "围绕这句判断写一篇不少于 400 字的短论：先说明旧唯物主义为什么停在直观上，"
            "再说明实践凭什么能充当检验标准，最后用一个具体事例走完「原理—事例—结论」。"
        ),
        required_moves=[
            "指出旧唯物主义把认识停留在直观、把真理当成理论内部的对照",
            "说明实践是主观见之于客观的活动，因而能检验认识是否符合对象",
            "举一个具体事例，说明认识在实践中被修正或被证实的过程",
            "给出结论：离开实践讨论真理性会落入什么困境",
        ],
        min_chars=400,
        reference_points=[
            "直观唯物主义的缺陷在于只从客体方面理解对象，未从主体方面、实践方面理解",
            "实践检验的是认识与对象的一致性，不是「多数人同意」或「有用即真」",
            "事例须体现「预期—行动—结果—修正」的完整链条",
            "结论应落到：实践标准的确定性与不确定性（相对性与绝对性）",
        ],
        stance_points=[
            "不得把「有用即真理」等同于实践标准",
            "不得把实践理解为纯粹的主观活动或个人体验",
        ],
        critique_objects=[],
        node_ids=["kn_practice", "kn_cishixing", "kn_a01_practice"],
    ),
    dict(
        id="wr_human_essence",
        key_terms=["人的本质", "社会关系", "总和", "抽象", "现实性"],
        title="反驳「抽象的人性论」",
        claim="「人的本质不是单个人所固有的抽象物，在其现实性上，它是一切社会关系的总和。」",
        requirement=(
            "写一篇不少于 450 字的辨析：先用三层理由说明为什么不能把人的本质理解为"
            "固定不变的抽象属性，再说明这一判断如何解释历史中「人」的变化，"
            "最后指出抽象人性论在现实判断上会带来什么后果。"
        ),
        required_moves=[
            "拆开「抽象的人」这一预设：它把历史中的人当成超历史的标本",
            "说明社会关系的总和如何随生产方式变化，从而改变人的现实规定",
            "用历史或现实中的一个对照（同一类人在不同社会关系中的不同处境）作例证",
            "指出抽象人性论在解释现实问题时的失效之处",
        ],
        min_chars=450,
        reference_points=[
            "费尔巴哈把人的本质理解为「类」、理解为内在的、无声的普遍性",
            "社会关系总和不是各种关系的简单相加，而是以生产关系为基础的整体",
            "结论应避免把「社会关系总和」读成宿命论：人也在改变关系",
            "抽象人性论的后果：把历史差异自然化，从而无法解释也不去改变现实",
        ],
        stance_points=[
            "不得把「社会关系总和」理解为否定人的能动性",
            "不得用「人性本善/本恶」这类超历史命题替代分析",
        ],
        critique_objects=["抽象的人性论", "把人的本质理解为固定不变的类属性"],
        node_ids=["kn_humannature", "kn_socialsum", "kn_b00_social"],
    ),
    dict(
        id="wr_commodity_duality",
        key_terms=["使用价值", "价值", "具体劳动", "抽象劳动", "社会必要劳动时间"],
        title="商品二因素与劳动二重性",
        claim="商品是使用价值与价值的统一，生产商品的劳动是具体劳动与抽象劳动的统一。",
        requirement=(
            "写一篇不少于 400 字的说明文：先区分使用价值与价值各自回答什么问题，"
            "再说明具体劳动与抽象劳动如何分别形成这两者，"
            "最后解释为什么「劳动二重性」是理解剩余价值的前提。"
        ),
        required_moves=[
            "说明使用价值是质的规定（有用性），价值是量的规定（社会必要劳动时间）",
            "说明具体劳动创造使用价值、抽象劳动形成价值",
            "指出二者是同一劳动的两个方面，不是两次劳动",
            "过渡到剩余价值：只有区分二者，才能说明价值增殖发生在其一之上",
        ],
        min_chars=400,
        reference_points=[
            "使用价值是商品的物质承担者，但不是价值的来源",
            "价值量由社会必要劳动时间决定，个别劳动时间不直接决定价值量",
            "劳动二重性是「理解政治经济学的枢纽」",
            "把二者说成两种并列的劳动，是最常见的误读",
        ],
        stance_points=[
            "不得把价值理解为商品固有的自然属性",
            "不得用「供求决定价值」替代劳动价值论",
        ],
        critique_objects=["效用价值论", "供求决定价值论"],
        node_ids=["kn_a08_commodity", "kn_a08_surplus"],
    ),
    dict(
        id="wr_surplus_source",
        key_terms=["剩余价值", "劳动力", "必要劳动时间", "剩余劳动时间", "工作日"],
        title="剩余价值从何而来：工作日长度的争论",
        claim="剩余价值不来自流通，而来自生产过程中对劳动力使用价值的消费。",
        requirement=(
            "写一篇不少于 450 字的论证：先排除「贱买贵卖」和「流通中产生价值」两种解释，"
            "再说明劳动力成为商品的两个条件，接着用必要劳动时间与剩余劳动时间的划分"
            "解释剩余价值如何产生，最后说明工作日长度为什么成为斗争焦点。"
        ),
        required_moves=[
            "排除流通领域产生剩余价值的可能（等价交换不增殖，不等价交换只转移价值）",
            "说明劳动力成为商品的条件：人身自由 + 丧失生产资料",
            "区分必要劳动时间与剩余劳动时间，说明剩余价值的来源",
            "说明工作日长度与剥削程度的关系（绝对剩余价值）",
        ],
        min_chars=450,
        reference_points=[
            "劳动力商品的特殊性：其使用价值本身能创造出大于自身价值的价值",
            "剩余价值率 = 剩余劳动时间 / 必要劳动时间",
            "工作日长度的斗争是绝对剩余价值生产的直接表现",
            "把剩余价值归因于「资本家的节欲」或「经营才能」是最常见的辩护",
        ],
        stance_points=[
            "不得把剩余价值解释为流通中的加价或欺诈",
            "不得把剩余价值与利润混为一谈（后者是转化形式）",
        ],
        critique_objects=[CRITIQUE_PREFIX + "「节欲论」：把资本增殖归于资本家的自我节制"],
        node_ids=["kn_a08_surplus", "kn_a08_commodity", "kn_a08_accumulation"],
    ),
    dict(
        id="wr_state_class",
        key_terms=["国家", "阶级矛盾", "专政", "国家机器", "常备军"],
        title="国家是「超阶级的调和者」吗",
        claim="国家是阶级矛盾不可调和的产物和表现。",
        requirement=(
            "写一篇不少于 450 字的辨析：先说明国家产生的条件，再说明为什么国家不是"
            "站在阶级之上的中立仲裁者，接着辨析「国家是调和阶级矛盾的机关」这一说法，"
            "最后说明打碎旧国家机器的主张与这一判断的关系。"
        ),
        required_moves=[
            "说明国家产生于阶级对立且社会又无法自行消解这种对立的时候",
            "说明常备军、警察、官僚机构与国家权力的关系",
            "指出「调和」说法的错误：缓和冲突不等于取消阶级对立",
            "落到打碎旧国家机器：为什么不能简单接过旧机器",
        ],
        min_chars=450,
        reference_points=[
            "国家是表面上凌驾于社会之上的力量，其存在前提是阶级对立",
            "调和论的实际效果是让被压迫阶级接受现有秩序",
            "巴黎公社的经验：打碎旧国家机器与无产阶级专政的形式问题",
            "国家的消亡以阶级对立的消失为前提，不是被「废除」",
        ],
        stance_points=[
            "不得把国家说成超阶级的中立仲裁者",
            "不得用「国家能力」替代阶级分析",
        ],
        critique_objects=[CRITIQUE_PREFIX + "超阶级国家观（国家作为中立的调和者）"],
        node_ids=["kn_a09_state", "kn_a09_smash", "kn_c06_state"],
    ),
    dict(
        id="wr_two_kinds",
        key_terms=["人民内部矛盾", "敌我矛盾", "专政", "民主", "转化"],
        title="两类矛盾怎么分：一个现实判断",
        claim="社会主义社会存在敌我矛盾与人民内部矛盾两类性质不同的矛盾，处理方法也不同。",
        requirement=(
            "写一篇不少于 450 字的判断练习：先给出区分的标准，再举一个现实中可能"
            "被混淆的情形并说明如何判断，最后说明为什么把人民内部矛盾当作敌我矛盾"
            "处理会造成损害。"
        ),
        required_moves=[
            "给出区分标准：矛盾双方的利益关系与政权性质",
            "说明处理方式：专政的方法与民主的、说服教育的方法",
            "举一个容易混淆的现实情形，并说明判断依据",
            "说明混淆两类矛盾的政治后果",
        ],
        min_chars=450,
        reference_points=[
            "区分标准不是「吵得凶不凶」，而是矛盾双方在根本利益上是否对立",
            "人民内部矛盾用民主的、讨论的、批评与自我批评的方法解决",
            "混淆两类矛盾会扩大打击面、损害党群关系",
            "两类矛盾在一定条件下可以转化",
        ],
        stance_points=[
            "不得把人民内部矛盾上升为敌我矛盾",
            "不得否认敌我矛盾的客观存在",
        ],
        critique_objects=[],
        node_ids=["kn_c05_twokinds", "kn_c05_transform", "kn_c03_nature"],
    ),
)

_BY_ID = {p["id"]: p for p in PROMPTS}


def prompt_list() -> list[dict]:
    return [
        {
            "id": p["id"],
            "title": p["title"],
            "claim": p["claim"],
            "requirement": p["requirement"],
            "required_moves": list(p["required_moves"]),
            "min_chars": p["min_chars"],
            "reference_points": list(p["reference_points"]),
            "stance_points": list(p["stance_points"]),
            "critique_objects": [
                c if c.startswith(CRITIQUE_PREFIX) else CRITIQUE_PREFIX + c
                for c in p["critique_objects"]
            ],
            "node_ids": list(p["node_ids"]),
            "key_terms": list(p["key_terms"]),
        }
        for p in PROMPTS
    ]


def prompt_by_id(pid: str) -> dict | None:
    p = _BY_ID.get(pid or "")
    if p is None:
        return None
    for row in prompt_list():
        if row["id"] == p["id"]:
            return row
    return None
