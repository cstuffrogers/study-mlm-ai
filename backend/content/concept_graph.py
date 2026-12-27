"""概念关系图 — spec 002 US2（概念知识图谱）

与 `content/knowledge_graph.py` **彻底分离**，两者不共享数据也不互相引用：

- `knowledge_graph.KNOWLEDGE_NODES` 是「章节 → 知识点」的教学索引（用于路线图、
  测验、学情统计），粒度为考点，无概念之间的关系；
- 本模块是「概念 ↔ 概念」的**语义关系图**（决定/派生、对立/批判、等价、从属），
  用于可视化与概念详情页。

**内容红线**：每条关系都必须能落到真实原文出处（`source` 字段为分片 id）。
没有出处的边一律不入库 —— 宁缺毋滥，不做「看起来合理」的推断。

出处口径（`tests/test_d236_concept_graph_provenance.py` 逐条钉住）：

1. `source` 必须是语料里真实存在的分片；
2. 概念节点的 `source_chunk_id` 必须**在文本里真的出现这个概念**（原名或
   `ALIASES` 里的同义表述）——否则详情页会拿一段与概念无关的话当引用；
3. 关系的 `source` 至少覆盖两端之一，优先取**两端同现**的段落；
4. 找不到这样的段落，就删边，不靠「推理上成立」入库。

概念定义（`definition`）为教学口径的规范表述，不是原文引用；原文引用在
`concept_graph_service.detail()` 里**从真实分片文本中截取**，不做改写。
"""
from __future__ import annotations

CATEGORIES: tuple[str, ...] = (
    "唯物论",
    "辩证法",
    "认识论",
    "历史观",
    "政治经济学",
    "科学社会主义",
)

RELATION_TYPES: tuple[dict, ...] = (
    {"type": "determines", "label": "决定/派生"},
    {"type": "opposes", "label": "对立/批判"},
    {"type": "equivalent", "label": "等价/同义"},
    {"type": "form_of", "label": "从属/形式"},
    {"type": "derives", "label": "源出"},
)

# 校核用别名：概念名与原著用词不完全一致的，在核查出处时承认同义表述。
# 不参与前端展示，也不改动概念名（前端文案与教学知识点保持同一口径）。
ALIASES: dict[str, tuple[str, ...]] = {
    "哲学基本问题": ("哲学的重大的基本问题", "思维和存在的关系问题"),
    "唯物主义": ("唯物论",),
    "唯心主义": ("唯心论",),
    "对立统一规律": ("对立统一", "对立面的统一"),
    "矛盾的普遍性与特殊性": ("矛盾的普遍性", "矛盾的特殊性", "普遍性和特殊性"),
    "现象与本质": ("现象和本质", "本质和现象", "假象"),
    "形式与内容": ("形式和内容",),
    "必然与偶然": ("必然性", "偶然性", "必然和偶然"),
    "可能性与现实性": ("可能性", "现实性", "可能和现实"),
    "实践标准": ("实践是检验真理的唯一标准", "检验真理的标准"),
    "思维的此岸性": ("此岸性",),
    "能动的反映论": ("能动的、革命的反映论", "能动的革命的反映论", "革命的反映论"),
    "群众路线": ("从群众中来，到群众中去", "向群众学习"),
    "本本主义": ("教条主义",),
    "人的本质": ("社会关系的总和", "社会关系总和"),
    "资本积累": ("资本主义积累的一般规律", "资本主义积累"),
    "按劳分配": ("按劳与按需分配",),
    "生产关系": ("交往形式",),
    "国家": ("政权",),
    "新民主主义": ("两步走",),
    "对象性活动": ("感性活动", "感性的活动"),
    "世俗基础": ("世俗的基础",),
    "人类社会": ("社会化了的人类", "社会化的人类"),
    "改变世界": ("改造世界",),
    "灌输论": ("灌输",),
    "先锋队": ("职业革命家",),
    "打碎旧国家机器": ("打碎国家机器", "打碎旧的国家机器"),
    "巴黎公社": ("公社",),
    "党的领导": ("共产党的领导", "共产党领导", "工人阶级政党的领导"),
    "国家消亡": ("消亡的国家",),
    "两类矛盾": ("敌我矛盾和人民内部矛盾", "敌我之间和人民内部这两类矛盾"),
    "社会主义社会的基本矛盾": ("社会基本矛盾",),
    "形式逻辑": ("形式论理学",),
}

# 「常见误解」三层数据（D264）。**只做 20 个高频概念**，其余概念不给这块内容——
# 空白比半截强：缺第③层（真实原著引文）的概念，宁可从列表里拿掉。
#
# 口径（tests/test_d264_concept_misconceptions.py 逐条钉住）：
#   ① wrong 是学生容易想歪的话术，教学口径、教材通识级，**绝不写「原著说」**；
#   ② why 用一句话纠正，同样不是原文摘抄；
#   ③ quote 必须能在 `chunk_id` 指向的分片正文里**逐字**找到，且句中出现该概念
#      或其 `ALIASES` 别名——找不到就不入库，不拿相近的句子顶替。
# 界面文案口径：块标题写「常见误解（教学口径，非原著原文）」，引文单独一行标
# 「原著原话」，两句 AI 写的话不许说成原著观点。
MISCONCEPTIONS: dict[str, dict] = {
    # ---------------- 唯物论 ----------------
    "物质": dict(
        wrong="物质就是看得见、摸得着的东西，桌子石头才算；思想、关系这些看不见的不算物质。",
        why="物质指不依赖意识而存在的客观实在——看不见的生产关系、社会关系同样是物质性的。",
        chunk_id="CH-DZJX-036",
        quote="物质是不依赖于意识、精神而独立存在的客观实在。",
    ),
    "意识": dict(
        wrong="意识是脑子里自带的、独立的东西，想什么全凭自己，和外部世界没关系。",
        why="意识是物质世界在人脑中的反映，内容来自外部世界，不是脱离物质的独立本体。",
        chunk_id="CH-DZJX-064",
        quote=(
            "唯心主义完全颠倒了物质和意识的真实关系，它认为意识是第一性的、物质是第二性的，"
            "不是物质产生意识，倒是意识产生了物质；它断言意识是一种不依赖于物质的、独立的本体。"
        ),
    ),
    # ---------------- 认识论 ----------------
    "实践": dict(
        wrong="实践就是个人的亲身体验、生活阅历，跟改造世界没什么关系。",
        why="实践是人改造世界的物质活动，生产、社会政治、科学文化都是实践；个人体验只是其中很小一块。",
        chunk_id="CH-WP-893",
        quote="他们所谓的经验并不是人的社会实践，而是个人体验。",
    ),
    "认识": dict(
        wrong="认识全靠感觉，要么一眼就能看全，要么纯属主观，没有准不准可言。",
        why="认识是客观事物在人脑中的反映，一次只能反映一个方面或一部分，再靠实践一轮轮校正、加深。",
        chunk_id="CH-DZ-105",
        quote="我们的每一次认识，都可以反映外物的一方面或一部分真相。",
    ),
    # ---------------- 辩证法 ----------------
    "矛盾": dict(
        wrong="矛盾就是吵架、意见不合，或者说话前后不一致，总之是坏事，越少越好。",
        why="辩证矛盾是事物内部对立面的又统一又斗争，是事物发展的动力；说话前后不一致是逻辑矛盾，两回事。",
        chunk_id="CH-DJKS-096",
        quote=(
            "没有矛盾就没有运动，社会总是运动发展的，在社会主义时代，矛盾仍然是社会发展的动力，"
            "因为不一致才有团结的任务，才需要为团结而斗争，如果总是十分一致那还有什么必要不断进行团结的工作呢？"
        ),
    ),
    # ---------------- 历史观 ----------------
    "社会存在": dict(
        wrong="社会存在就是社会风气、大家的想法和普遍共识。",
        why="社会存在指物质的社会关系与物质生活过程，社会意识由它决定，不能倒过来。",
        chunk_id="CH-DZJX-273",
        quote="不是人们的意识决定人们的存在，相反，是人们的社会存在决定人们的意识。",
    ),
    "人的本质": dict(
        wrong="人的本质是天生的、固定不变的本性，比如「人都是自私的」这一条就够用。",
        why="人的本质在其现实性上是一切社会关系的总和，会随社会关系变化，不是天生不变的抽象物。",
        chunk_id="CH-MLTH-013",
        quote="但是，人的本质并不是单个人所固有的抽象物，实际上，它是一切社会关系的总和。",
    ),
    "阶级": dict(
        wrong="阶级就是按收入高低、贫富差距划分的人群。",
        why="阶级按对生产资料的占有关系划分，是在一定生产关系中处于不同地位、能占有他人劳动的社会集团。",
        chunk_id="CH-DZJX-337",
        quote=(
            "所谓阶级，就是这样一些集团，由于它们在一定社会经济结构中所处的地位不同，"
            "其中一个集团能够占有另一个集团的劳动。"
        ),
    ),
    "国家": dict(
        wrong="国家是全民协商出来的公共机构，为所有人一视同仁地服务，谁上来都一样。",
        why="国家是阶级矛盾不可调和时的产物，是维护一个阶级统治另一个阶级的机关，不是从社会外部强加的。",
        chunk_id="CH-JT-178",
        quote="可见，国家决不是从外部强加于社会的一种力量。",
    ),
    # ---------------- 政治经济学 ----------------
    "生产力": dict(
        wrong="生产力就是钱多、设备好、资源足，人多力量大。",
        why="生产力是改造自然的能力，劳动者在其中起主导作用；只有物的要素、没人去用，就还不成其为生产力。",
        chunk_id="CH-DZJX-282",
        quote="劳动者是生产力中起主导作用的要素。",
    ),
    "生产关系": dict(
        wrong="生产关系就是单位里的上下级关系、人情关系。",
        why="生产关系是生产中结成的不以人的意志为转移的物质关系，核心是生产资料所有制。",
        chunk_id="CH-DZJX-037",
        quote="生产关系是一种不由人们自由选择、不依人们的意志为转移的物质关系。",
    ),
    "经济基础": dict(
        wrong="经济基础就是一个国家的经济实力，钱多、增长快，基础就牢。",
        why="经济基础是占统治地位的生产关系的总和；经济实力只是它的结果之一，不是它本身。",
        chunk_id="CH-DZJX-310",
        quote="一定社会的生产关系的各个方面的总和，构成该社会的经济基础。",
    ),
    "上层建筑": dict(
        wrong="上层建筑只是经济基础的影子，经济一变它就跟着变，自己起不了什么作用。",
        why="上层建筑由经济基础产生，但它会反过来为维护或改变基础起作用，不是消极中立的。",
        chunk_id="CH-YYX-007",
        quote=(
            "其次，上层建筑是由基础产生的，但这决不是说，上层建筑只是反映基础，它是消极的、中立的，"
            "对自己基础的命运、对阶级的命运、对制度的性质是漠不关心的。"
        ),
    ),
    "商品": dict(
        wrong="商品就是能卖钱的东西，自家做的、自家的劳动力都算。",
        why="商品是用来交换的劳动产品，同时具有使用价值和价值；自己用掉的产品只有使用价值，不是商品。",
        chunk_id="CH-ZBL-043",
        quote="谁用自己的产品来满足自己的需要，他生产的就只是使用价值，而不是商品。",
    ),
    "剩余价值": dict(
        wrong="剩余价值就是老板低买高卖赚的差价，是在买卖流通里挣出来的。",
        why="剩余价值不会从等价交换里产生，它来自生产过程中工人创造、被无偿占有的那部分价值。",
        chunk_id="CH-DG-546",
        quote="所以，剩余价值决不会从等价物中产生；因而也不是起源于流通；它必须从资本的生产过程本身中产生。",
    ),
    "资本积累": dict(
        wrong="资本积累就是老板会攒钱，把赚到的钱存起来就是积累。",
        why="资本积累是把剩余价值再转化成资本、扩大生产规模，跟个人存钱不是一回事。",
        chunk_id="CH-KCJX-842",
        quote="剩余价值当作资本使用，也就是剩余价值还原为资本，这称为资本积累",
    ),
    "帝国主义": dict(
        wrong="帝国主义就是一个国家爱打仗、爱扩张，全看领导人脾气大不大。",
        why="帝国主义是资本主义的垄断阶段，特征是垄断组织、资本输出和瓜分世界，不只是对外政策。",
        chunk_id="CH-DGFL-006",
        quote=(
            "帝国主义的特点恰恰不是工业资本的统治，而是金融资本的统治，"
            "恰恰不单是力图兼并农业国，而是力图兼并一切国家。"
        ),
    ),
    # ---------------- 科学社会主义 ----------------
    "无产阶级专政": dict(
        wrong="无产阶级专政就是一个阶级对所有人实行独裁，谁不听话就镇压。",
        why="无产阶级专政是工人阶级领导的国家政权，对人民实行民主，只对少数剥削者实行专政。",
        chunk_id="CH-GJGM-331",
        quote=(
            "无产阶级专政，向共产主义过渡的时期，将第一次提供人民享受的、大多数人享受的民主，"
            "同时对少数人即剥削者实行必要的镇压。"
        ),
    ),
    "群众路线": dict(
        wrong="群众路线就是多听群众意见，大家说什么就照什么办。",
        why="群众路线是从群众中集中起来、再回到群众中坚持下去，还要坚持真理、修正错误，不是照单全收。",
        chunk_id="CH-JQDC-003",
        quote="我们下去调查要坚守毛泽东同志的三条原则：从群众中来，到群众中去；集中起来，坚持下去；坚持真理，修正错误。",
    ),
    "实事求是": dict(
        wrong="实事求是就是做人老实、说话不夸张，是一种性格。",
        why="实事求是是从实际出发、从事实里找出事物自身的规律，是认识路线和工作方法，不只是态度。",
        chunk_id="CH-DZ-135",
        quote=(
            "要从中国的革命事实中找出中国革命的规律，而不是简单的把外国书本上的理论搬来中国乱用，"
            "这叫做“实事求是”的态度。"
        ),
    ),
}

# camp：primary = 马克思主义自身范畴；criticized = 【批判对象·非借鉴】
# （界面必须带此标记，避免把被批判的立场当成结论学走）
_CONCEPTS: tuple[dict, ...] = (
    # ---------------- 唯物论 ----------------
    dict(
        id="C-物质",
        name="物质",
        definition="不依赖于人的意识而存在、并能为人的意识所反映的客观实在；世界的本原是物质。",
        category="唯物论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-348",
    ),
    dict(
        id="C-意识",
        name="意识",
        definition="人脑的机能，是客观世界的主观映象；由物质决定，又对物质具有能动的反作用。",
        category="唯物论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-041",
    ),
    dict(
        id="C-哲学基本问题",
        name="哲学基本问题",
        definition="思维与存在的关系问题；其第一方面是二者何者为本原，第二方面是思维能否认识现实世界。",
        category="唯物论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-FEBH-025",
    ),
    dict(
        id="C-唯物主义",
        name="唯物主义",
        definition="主张物质第一性、意识第二性的哲学路线，在历史领域贯彻到底即历史唯物主义。",
        category="唯物论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-SDL-013",
    ),
    dict(
        id="C-唯心主义",
        name="唯心主义",
        definition="主张意识第一性、物质第二性的哲学路线；把观念、精神当作世界的本原。",
        category="唯物论",
        camp="criticized",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-041",
    ),
    # ---------------- 辩证法 ----------------
    dict(
        id="C-辩证法",
        name="辩证法",
        definition="关于自然、社会和思维运动一般规律的科学，本质上是批判的、革命的；与形而上学相对立。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-SDL-004",
    ),
    dict(
        id="C-对立统一规律",
        name="对立统一规律",
        definition="矛盾双方既对立又统一、并在一定条件下相互转化，是辩证法的核心与根本规律。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZXBJ-150",
    ),
    dict(
        id="C-矛盾",
        name="矛盾",
        definition="事物内部诸要素之间既对立又统一的关系；同一性是相对的，斗争性是绝对的。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-LM-015",
    ),
    dict(
        id="C-矛盾的普遍性与特殊性",
        name="矛盾的普遍性与特殊性",
        definition="矛盾无处不在、无时不有；具体事物的矛盾各有其特点。特殊性是认识事物、解决问题的依据。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-MDL-045",
    ),
    dict(
        id="C-主要矛盾",
        name="主要矛盾",
        definition="在复杂事物的多个矛盾中居于支配地位、决定事物性质的矛盾；其另一方面是矛盾的主要方面。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-MDL-056",
    ),
        dict(
        id="C-矛盾的主要方面",
        name="矛盾的主要方面",
        definition="矛盾双方中取得支配地位、决定事物性质的一方；与矛盾的次要方面相互转化。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-129",
    ),
    dict(
        id="C-现象与本质",
        name="现象与本质",
        definition="外表上变化不定的形状是现象，内部的一定的关系和作用是本质；"
                   "现象包括与本质相反的假象，都是本质的表现。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-333",
    ),
    dict(
        id="C-形式与内容",
        name="形式与内容",
        definition="变化发展的全部过程是内容，内容本身的结构状态是形式；内容处于优越地位、"
                   "起决定作用，形式对内容有促进或阻碍的反作用。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-332",
    ),
    dict(
        id="C-必然与偶然",
        name="必然与偶然",
        definition="事物按规律变化有一种一定不移的性质，这就是必然性；"
                   "不是一定非出现不可的事件是偶然性，必然性要通过无数偶然性贯彻自己。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-193",
    ),
    dict(
        id="C-可能性与现实性",
        name="可能性与现实性",
        definition="事物的出现只在一定情形下会成为事实，这就是可能性；"
                   "实在的可能性在一定条件下转为现实性，人的主观努力是重要条件。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-193",
    ),
    dict(
        id="C-两类矛盾",
        name="两类矛盾",
        definition="社会主义社会里性质完全不同的两类社会矛盾：敌我之间的矛盾与人民内部的矛盾；"
                   "性质不同，解决的方法也不同。",
        category="辩证法",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-LM-004",
    ),
    dict(
        id="C-形而上学",
        name="形而上学",
        definition="用孤立、静止、片面的观点看世界的思维方式；否认事物的联系、发展与内部矛盾。",
        category="辩证法",
        camp="criticized",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-024",
    ),

# ---------------- 认识论 ----------------
    dict(
        id="C-实践",
        name="实践",
        definition="人改造客观世界的感性的、对象性的物质活动；是认识的基础、动力、检验标准和目的。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-MLTH-002",
    ),
    dict(
        id="C-认识",
        name="认识",
        definition="主体对客体的能动反映；从感性认识上升到理性认识，再回到实践接受检验。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-127",
    ),
    dict(
        id="C-能动的反映论",
        name="能动的反映论",
        definition="认识是主体在实践基础上对客体的能动反映：既不是直观的映照，也不是主观自生。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-208",
    ),
    dict(
        id="C-实践标准",
        name="实践标准",
        definition="真理的检验标准只能是社会实践；离开实践去争论思维的真理性是经院哲学的问题。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-251",
    ),
    dict(
        id="C-思维的此岸性",
        name="思维的此岸性",
        definition="思维不超出现实可达的范围、能在实践中被检验和实现的性质；与不可知论的彼岸性相对。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-MLTH-004",
    ),
    dict(
        id="C-直观",
        name="直观",
        definition="把认识理解为对对象的被动观照、把人理解为环境产物的立场，脱离实践与主体活动。",
        category="认识论",
        camp="criticized",
        authority_score=1.0,
        source_chunk_id="CH-MLTH-002",
    ),
    dict(
        id="C-对象性活动",
        name="对象性活动",
        definition="人把自己的活动当作客观的、感性的活动来理解；不是对对象的被动直观，而是主体改造对象的活动。",
        category="认识论",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-MLTH-002",
    ),
    dict(
        id="C-改变世界",
        name="改变世界",
        definition="以实践活动改造现存世界，而不只是解释世界；是马克思主义哲学的根本指向。",
        category="认识论",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-MLTH-024",
    ),
    dict(
        id="C-调查研究",
        name="调查研究",
        definition="从实际情况出发、系统搜集并分析材料的工作方法；是形成判断和决定的前提。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-178",
    ),
    dict(
        id="C-实事求是",
        name="实事求是",
        definition="从客观存在的事实出发，引出其固有的规律，作为行动的向导；与主观主义相对立。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GZ-013",
    ),
    dict(
        id="C-群众路线",
        name="群众路线",
        definition="一切为了群众、一切依靠群众，从群众中来、到群众中去；是认识与实践相统一的领导方法。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-230",
    ),
    dict(
        id="C-本本主义",
        name="本本主义",
        definition="把书本结论当作现成答案、脱离实际情况的教条主义倾向。",
        category="认识论",
        camp="criticized",
        authority_score=1.0,
        source_chunk_id="CH-FDBB-001",
    ),
    dict(
        id="C-主观主义",
        name="主观主义",
        definition="从主观愿望或抽象原则出发而不从实际出发的思想方法，表现为教条主义与经验主义。",
        category="认识论",
        camp="criticized",
        authority_score=1.0,
        source_chunk_id="CH-GZ-001",
    ),
    # ---------------- 历史观 ----------------
    dict(
        id="C-社会存在",
        name="社会存在",
        definition="社会生活的物质方面，首先是物质生产及在其中形成的社会关系，决定社会意识。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZZJJX-005",
    ),
    dict(
        id="C-社会意识",
        name="社会意识",
        definition="社会存在的反映，包括政治法律思想、道德、艺术、宗教、哲学等，具有相对独立性。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZZJJX-005",
    ),
    dict(
        id="C-生产力",
        name="生产力",
        definition="人类改造自然、获取物质生活资料的实际能力，由劳动者、劳动资料与劳动对象构成。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DYZT-040",
    ),
    dict(
        id="C-生产关系",
        name="生产关系",
        definition="人们在生产过程中结成的社会关系，以生产资料所有制为基础，由生产力所决定并反作用于生产力。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZZJJX-005",
    ),
    dict(
        id="C-经济基础",
        name="经济基础",
        definition="由社会一定发展阶段的生产力所决定的生产关系的总和，是上层建筑赖以建立的基础。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-037",
    ),
    dict(
        id="C-上层建筑",
        name="上层建筑",
        definition="建立在经济基础之上的政治法律制度及其设施与社会意识形态；由经济基础决定又反作用于它。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-269",
    ),
    dict(
        id="C-生产方式",
        name="生产方式",
        definition="生产力与生产关系的统一，是社会发展的决定力量，制约着整个社会生活与精神生活。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-269",
    ),
    dict(
        id="C-阶级",
        name="阶级",
        definition="在生产关系中处于不同地位的社会集团，其中一个集团能够占有另一个集团的劳动。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-325",
    ),
    dict(
        id="C-阶级斗争",
        name="阶级斗争",
        definition="阶级社会发展的直接动力；集中表现为夺取政权与变革生产关系的斗争。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-XY-205",
    ),
    dict(
        id="C-人民群众",
        name="人民群众",
        definition="推动社会历史发展的决定性力量，是物质财富与精神财富的创造者。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-024",
    ),
    dict(
        id="C-人的本质",
        name="人的本质",
        definition="在其现实性上是一切社会关系的总和；不是单个人所固有的抽象物。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-MLTH-014",
    ),
    dict(
        id="C-世俗基础",
        name="世俗基础",
        definition="宗教世界所由产生的现实世界（世俗家庭与世俗社会）；它的自我分裂与自我矛盾只能从它自身去说明。",
        category="历史观",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-MLTH-009",
    ),
    dict(
        id="C-市民社会",
        name="市民社会",
        definition="一定社会发展阶段上的物质交往关系总和，是旧唯物主义观察社会的立脚点。",
        category="历史观",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-MLTH-020",
    ),
    dict(
        id="C-人类社会",
        name="人类社会",
        definition="社会化了的人类，即新唯物主义的立脚点；把个人看作社会关系的承担者。",
        category="历史观",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-MLTH-022",
    ),
    dict(
        id="C-立脚点",
        name="立脚点",
        definition="观察和解释世界的出发点（立场）；旧唯物主义停在市民社会，新唯物主义站在人类社会。",
        category="历史观",
        camp="primary",
        authority_score=0.85,
        source_chunk_id="CH-MLTH-022",
    ),
    dict(
        id="C-国家",
        name="国家",
        definition="阶级矛盾不可调和的产物与表现，是阶级压迫的工具；将随阶级的消亡而消亡。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GJGM-012",
    ),
    dict(
        id="C-社会革命",
        name="社会革命",
        definition="先进阶级推翻反动阶级统治、变革社会制度的斗争，是阶级矛盾激化的产物，不是请客吃饭。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-364",
    ),
    dict(
        id="C-异化劳动",
        name="异化劳动",
        definition="劳动产品与劳动者相异己的四重规定：产品异化、劳动过程异化、人的类本质异化、人与人相异化。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-SG-193",
    ),
    dict(
        id="C-私有制",
        name="私有制",
        definition="生产资料归私人占有的形式；异化劳动与私有财产互为因果，是阶级对立的经济根源。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-XY-067",
    ),
    dict(
        id="C-两种生产",
        name="两种生产",
        definition="恩格斯说的历史决定性因素的两种生产：生活资料（食物、衣服、住房及工具）的生产"
                   "与人自身的生产（种的蕃衍）；社会制度受这两种生产及其发展阶段的制约。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-JT-002",
    ),
    dict(
        id="C-社会主义社会的基本矛盾",
        name="社会主义社会的基本矛盾",
        definition="社会主义社会中生产关系与生产力之间、上层建筑与经济基础之间的矛盾；"
                   "它不是对抗性矛盾，可以经过社会主义制度本身不断得到解决。",
        category="历史观",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-145",
    ),
    # ---------------- 政治经济学 ----------------
    dict(
        id="C-商品",
        name="商品",
        definition="用来交换的劳动产品，具有使用价值与价值二因素，根源在于生产它的劳动二重性。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZBL-804",
    ),
    dict(
        id="C-剩余价值",
        name="剩余价值",
        definition="雇佣工人所创造的、被资本家无偿占有的超过劳动力价值的价值；是资本增殖的秘密。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZBL-365",
    ),
    dict(
        id="C-资本积累",
        name="资本积累",
        definition="剩余价值转化为资本、资本规模不断扩大的过程；其一般规律是财富积累与贫困积累的两极。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZBL-553",
    ),
    dict(
        id="C-垄断",
        name="垄断",
        definition="生产与资本集中到一定程度形成的少数大企业控制生产和市场的状态，是帝国主义的经济基础。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DGZY-148",
    ),
    dict(
        id="C-帝国主义",
        name="帝国主义",
        definition="资本主义的垄断阶段，具有垄断、金融资本统治、资本输出、瓜分世界与列强重新瓜分等基本特征。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DGZY-194",
    ),
    dict(
        id="C-过渡时期",
        name="过渡时期",
        definition="从资本主义社会到共产主义社会之间的革命转变时期，其国家只能是无产阶级的革命专政。",
        # D275：它原本挂在政治经济学下，但它仅有的两条关系（无产阶级专政、共产主义）
        # 都在科学社会主义，单分类视图里永远是个孤点。定义本身就是国家学说口径，
        # 归到科学社会主义后政经、科社两个分类各自内部都连通了。
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GDGB-088",
    ),
    dict(
        id="C-按劳分配",
        name="按劳分配",
        definition="共产主义第一阶段（社会主义）的分配原则：以劳动为尺度分配消费资料，尚存事实上的不平等。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-301",
    ),
    # D275：政经原来只有 7 个概念、类内 3 条边（用户实报「知识点有点分散」），
    # 缺「劳动—价值—货币—资本—劳动力」这条主链。下面 9 个概念只收原著里真讲过、
    # 且能与既有概念同句对上出处的；每条定义是教学口径，不是原文引用。
    dict(
        id="C-劳动",
        name="劳动",
        definition="人通过有目的的社会性活动改变自然物质形态、创造使用价值的过程；是价值与剩余价值的唯一源泉。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-KCJX-1000",
    ),
    dict(
        id="C-价值",
        name="价值",
        definition="凝结在商品中的无差别的一般人类劳动，其量由社会必要劳动时间决定，体现商品生产者之间的社会关系。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DG-159",
    ),
    dict(
        id="C-使用价值",
        name="使用价值",
        definition="商品能够满足人的需要的属性，由商品的自然属性决定，是价值与交换价值的物质承担者。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-SYZ-1032",
    ),
    dict(
        id="C-货币",
        name="货币",
        definition="从商品世界中分离出来固定充当一般等价物的特殊商品，是商品交换发展的产物。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DG-117",
    ),
    dict(
        id="C-资本",
        name="资本",
        definition="能够带来剩余价值的价值，体现资本家与雇佣工人之间的剥削关系；按循环形式分为产业资本、商业资本、借贷资本等。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DG-528",
    ),
    dict(
        id="C-劳动力",
        name="劳动力",
        definition="人的劳动能力，即体力和智力的总和；在资本主义条件下成为买卖的商品，其使用能创造出大于自身价值的价值。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-FDL2-040",
    ),
    dict(
        id="C-金融资本",
        name="金融资本",
        definition="垄断的银行资本与工业资本融合而成的资本形态，在此基础上形成金融寡头，是帝国主义的基本特征之一。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DGZY-195",
    ),
    dict(
        id="C-资本输出",
        name="资本输出",
        definition="垄断资本主义阶段以攫取高额利润为目的向国外输出资本的形态，与商品输出并列为帝国主义的基本特征。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DGZY-222",
    ),
    dict(
        id="C-经济危机",
        name="经济危机",
        definition="资本主义生产相对过剩的周期性危机，根源在于生产社会化与生产资料私人占有之间的矛盾。",
        category="政治经济学",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-AEFT-003",
    ),
    # ---------------- 科学社会主义 ----------------
    dict(
        id="C-无产阶级",
        name="无产阶级",
        definition="不占有生产资料、靠出卖劳动力为生的雇佣劳动者阶级；资本主义的掘墓人与社会主义的建设者。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-XY-028",
    ),
    dict(
        id="C-无产阶级专政",
        name="无产阶级专政",
        definition="无产阶级通过国家政权对资产阶级实行统治并领导全体劳动群众走向社会主义的国家形式。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZJX-348",
    ),
    dict(
        id="C-人民民主专政",
        name="人民民主专政",
        definition="对人民实行民主、对反动派实行专政的国家制度，实质是无产阶级专政在中国的具体形式。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-RMZ-010",
    ),
    dict(
        id="C-工农联盟",
        name="工农联盟",
        definition="工人阶级与农民阶级在共同利益基础上的政治联盟，是无产阶级领导权得以实现的基础。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-RMZ-034",
    ),
    dict(
        id="C-新民主主义",
        name="新民主主义",
        definition="无产阶级领导的、人民大众的、反帝反封建反官僚资本的社会形态，是走向社会主义的必经阶段。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-XMZ-118",
    ),
    dict(
        id="C-打碎旧国家机器",
        name="打碎旧国家机器",
        definition="无产阶级革命不能简单掌握现成的国家机器，而必须打碎它并以新的国家形式代替。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GJGM-445",
    ),
    dict(
        id="C-巴黎公社",
        name="巴黎公社",
        definition="1871 年巴黎工人建立的政权，是历史上第一次无产阶级掌握政权的尝试，提供了打碎旧机器后的政治形式。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-FLNZ-107",
    ),
    dict(
        id="C-灌输论",
        name="灌输论",
        definition="社会主义意识不能在工人运动中自发产生，须由先锋队从外部灌输到工人运动中去。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZMB-088",
    ),
    dict(
        id="C-先锋队",
        name="先锋队",
        definition="由职业革命家组成的、以科学理论武装的政党，是阶级意识与阶级斗争的组织形式。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-ZMB-060",
    ),
    dict(
        id="C-共产主义",
        name="共产主义",
        definition="消灭私有制与阶级、人的自由而全面的发展得以实现的社会形态；是异化劳动的积极扬弃。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GDGB-106",
    ),
    # D275：科社原来只有「革命/专政」一段，缺「改造—建设—领导」这一段和国家的去向。
    dict(
        id="C-社会主义改造",
        name="社会主义改造",
        definition="过渡时期对农业、手工业和资本主义工商业的生产资料所有制改造，把私有制转变为社会主义公有制。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-LM-019",
    ),
    dict(
        id="C-社会主义建设",
        name="社会主义建设",
        definition="社会主义制度建立后以经济建设为中心、逐步实现工业化和现代化的过程，在共产党领导下依靠人民群众进行。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-LM-009",
    ),
    dict(
        id="C-党的领导",
        name="党的领导",
        definition="工人阶级先锋队（共产党）对革命和建设事业的领导，是社会主义事业取得胜利的根本保证。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-LLN-292",
    ),
    dict(
        id="C-国家消亡",
        name="国家消亡",
        definition="国家随阶级的废除而自行消亡的过程，是共产主义实现后的结果，不是人为地在一天之内废除国家。",
        category="科学社会主义",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-GJGM-291",
    ),
    # D297：形式逻辑基础进入概念图谱。认识论补「概念—判断—推理—三段论」，
    # 辩证法补形式论理学的三条思想定律及其与辩证法论理学的从属关系。
    dict(
        id="C-概念",
        name="概念",
        definition="把性质相同而表面不同的事物分门别类地概括起来、给每一类别一个名字的思想形式；包括范围最广的概念叫范畴。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-271",
    ),
    dict(
        id="C-判断",
        name="判断",
        definition="由概念与概念结合而成的思想形式，用来说明事物是什么或不是什么。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-275",
    ),
    dict(
        id="C-推理",
        name="推理",
        definition="由许多判断结合起来形成一连串思想活动、并由此得出新判断的思想形式。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-276",
    ),
    dict(
        id="C-三段论",
        name="三段论",
        definition="由大前提、小前提和结论三句话构成的推理最简单形式。",
        category="认识论",
        camp="primary",
        authority_score=1.0,
        source_chunk_id="CH-DZ-283",
    ),
    dict(
        id="C-同一律",
        name="同一律",
        definition="形式论理学的思想定律之一，公式是甲是甲、甲等于甲，要求在同一条件下保持思想的同一。",
        category="辩证法",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-DZ-294",
    ),
    dict(
        id="C-矛盾律",
        name="矛盾律",
        definition="形式论理学的思想定律之一，公式是甲不是非甲，要求思想不自相矛盾，但它把对立绝对化了。",
        category="辩证法",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-DZ-294",
    ),
    dict(
        id="C-排中律",
        name="排中律",
        definition="形式论理学的思想定律之一，公式是甲是乙或者非乙，不能同时是乙又是非乙，不容许骑墙。",
        category="辩证法",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-DZ-294",
    ),
    dict(
        id="C-形式逻辑",
        name="形式逻辑",
        definition="研究思维形式及其规律、把同一与对立绝对化的逻辑学说；《大众哲学》称形式论理学，只反映思想活动的一小部分规律，只能包括在辩证法论理学里应用。",
        category="辩证法",
        camp="primary",
        authority_score=0.9,
        source_chunk_id="CH-DZ-304",
    ),
)

# (from, to, type, note, source)。source = 该关系在原著中被表述的分片 id。
_RELATIONS: tuple[tuple, ...] = (
    # 唯物论
    ("C-物质", "C-意识", "determines", "物质决定意识，意识是物质的反映", "CH-DZJX-041"),
    ("C-意识", "C-物质", "derives", "意识的能动作用以物质为前提，不能脱离物质", "CH-DZJX-041"),
    ("C-唯物主义", "C-哲学基本问题", "form_of", "唯物主义是哲学基本问题第一方面的唯物回答", "CH-DZJX-003"),
    ("C-唯心主义", "C-哲学基本问题", "form_of", "唯心主义是同一问题的相反回答", "CH-DZJX-003"),
    ("C-唯物主义", "C-唯心主义", "opposes", "两大阵营在何者第一性上根本对立", "CH-DZ-032"),
    # 两大阵营各自的「第一性」对象（补漏）：只把唯物/唯心连到「哲学基本问题」，
    # 物质与意识就成了一座孤岛，从「物质」出发永远走不到「唯物主义」。
    # 出处都是原著里同句讲了这两端的段落：
    #   CH-DZJX-003「唯物主义的路线和唯心主义的路线…把物质看做第一性的东西」；
    #   CH-WP-076「唯心主义（它认为精神、意识、感觉是第一性的）」；
    #   CH-DZJX-062「唯心主义完全颠倒了物质和意识的真实关系」。
    ("C-唯物主义", "C-物质", "derives",
     "唯物主义把物质看作第一性的东西、世界的本质，物质不依赖于意识而存在", "CH-DZJX-003"),
    ("C-唯心主义", "C-意识", "derives",
     "唯心主义认为精神、意识、感觉是第一性的，物质是第二性的", "CH-WP-049"),
    ("C-唯心主义", "C-物质", "opposes",
     "唯心主义颠倒物质和意识的真实关系，断言意识是不依赖于物质的独立本体", "CH-DZJX-062"),
    # 辩证法
    ("C-对立统一规律", "C-辩证法", "form_of", "对立统一是辩证法的核心规律", "CH-ZXBJ-150"),
    ("C-辩证法", "C-形而上学", "opposes", "辩证法与形而上学在世界是否联系、是否发展上根本对立", "CH-DZJX-024"),
    ("C-矛盾", "C-对立统一规律", "form_of", "矛盾是这一规律的对象化表述", "CH-LM-015"),
    ("C-矛盾的普遍性与特殊性", "C-矛盾", "form_of", "普遍性与特殊性是矛盾的两种属性", "CH-MDL-043"),
    ("C-主要矛盾", "C-矛盾", "form_of", "主要矛盾是矛盾体系中居于支配地位、决定事物性质的特殊情形", "CH-MDL-049"),
    ("C-主要矛盾", "C-矛盾的主要方面", "derives", "抓主要矛盾要同时抓住矛盾的主要方面", "CH-DZJX-129"),
    ("C-矛盾的主要方面", "C-矛盾", "form_of", "矛盾的主要方面是矛盾双方中取得支配地位的一方", "CH-DZJX-129"),
    ("C-现象与本质", "C-辩证法", "form_of", "本质和现象是唯物辩证法的基本范畴", "CH-DZJX-083"),
    ("C-形式与内容", "C-辩证法", "form_of", "形式和内容是唯物辩证法的基本范畴", "CH-DZJX-091"),
    ("C-必然与偶然", "C-辩证法", "form_of", "必然和偶然是唯物辩证法的基本范畴", "CH-DZJX-089"),
    ("C-可能性与现实性", "C-辩证法", "form_of", "可能和现实是唯物辩证法的基本范畴", "CH-DZJX-170"),
    ("C-现象与本质", "C-形式与内容", "derives",
     "形式与内容是现象与本质这对范畴的展开：现实是事物的现象和本质、形式和内容的统一", "CH-DZJX-192"),
    ("C-可能性与现实性", "C-对立统一规律", "form_of",
     "可能性和现实性这对范畴是对立统一规律的更进一步的具体化", "CH-DZJX-192"),
    ("C-必然与偶然", "C-可能性与现实性", "determines",
     "现实之所以成为现实，由其内部的规律性、必然性决定，细节受偶然性影响", "CH-DZJX-193"),
    # 认识论
    ("C-实践", "C-认识", "determines", "实践决定认识：是认识的来源、动力、标准与目的", "CH-DZ-127"),
    ("C-认识", "C-实践", "derives", "认识回到实践接受检验并指导实践", "CH-DZ-127"),
    ("C-实践", "C-实践标准", "determines", "实践是检验真理的唯一标准", "CH-DZJX-250"),
    ("C-实践标准", "C-思维的此岸性", "determines",
     "实践是检验真理的标准，思维的现实性（此岸性）由实践的检验来规定", "CH-WP-332"),
    ("C-思维的此岸性", "C-实践", "derives",
     "人应该在实践中证明自己思维的真理性，即自己思维的现实性和力量，亦即自己思维的此岸性", "CH-WP-227"),
    ("C-认识", "C-矛盾的普遍性与特殊性", "derives",
     "不认识矛盾的普遍性，就无从发现事物运动发展的普遍的原因或普遍的根据", "CH-MDL-026"),
    ("C-直观", "C-实践", "opposes", "直观脱离对象性活动，把认识当作被动观照", "CH-MLTH-002"),
    ("C-能动的反映论", "C-直观", "opposes", "能动反映论反对直观的、被动的反映观", "CH-DZJX-208"),
    ("C-能动的反映论", "C-实践", "derives", "能动性来自实践基础上主体的对象性活动", "CH-DZJX-208"),
    ("C-调查研究", "C-实践", "form_of", "调查研究是实践观点在领导工作中的具体化", "CH-DZJX-091"),
    ("C-实事求是", "C-调查研究", "derives", "实事求是以系统的调查研究为前提", "CH-JQDC-001"),
    ("C-群众路线", "C-人民群众", "derives", "一切为了群众、一切依靠群众，建立在人民群众是历史创造者的原理之上", "CH-DZJX-444"),
    ("C-群众路线", "C-认识", "derives", "从群众中来、到群众中去就是马克思主义的认识论", "CH-DZJX-230"),
    ("C-本本主义", "C-实事求是", "opposes", "本本主义以书本代替实际，背离实事求是", "CH-DZ-135"),
    ("C-主观主义", "C-实事求是", "opposes",
     "在人们的思想方法方面，实事求是和主观主义是对立的", "CH-SSWJ-059"),
    ("C-本本主义", "C-主观主义", "form_of", "教条主义是主观主义的一种表现", "CH-SJL-001"),
    # 历史观
    ("C-社会存在", "C-社会意识", "determines", "社会存在决定社会意识", "CH-ZZJJX-005"),
    ("C-社会意识", "C-社会存在", "derives", "社会意识具有相对独立性并反作用于社会存在", "CH-MDL-066"),
    ("C-生产力", "C-生产关系", "determines", "生产力决定生产关系", "CH-DZJX-275"),
    ("C-生产关系", "C-生产力", "derives", "生产关系反作用于生产力", "CH-DZJX-305"),
    ("C-生产关系", "C-经济基础", "equivalent", "占统治地位的生产关系总和即经济基础", "CH-DZJX-299"),
    ("C-经济基础", "C-上层建筑", "determines", "经济基础决定上层建筑", "CH-DZJX-269"),
    ("C-上层建筑", "C-经济基础", "derives", "上层建筑反作用于经济基础", "CH-DZJX-269"),
    ("C-生产方式", "C-生产力", "form_of", "生产方式以生产力为其物质内容", "CH-DZJX-215"),
    ("C-生产方式", "C-生产关系", "form_of", "生产方式以生产关系为其社会形式", "CH-DZJX-273"),
    ("C-生产方式", "C-社会存在", "determines",
     "物质生活的生产方式制约着整个社会生活、政治生活和精神生活的过程", "CH-DZJX-269"),
    ("C-阶级", "C-生产关系", "derives", "阶级划分的根据在生产关系中的地位", "CH-DZJX-325"),
    ("C-阶级斗争", "C-阶级", "derives", "阶级斗争是阶级之间利益对立的展开", "CH-XY-013"),
    ("C-阶级斗争", "C-社会革命", "determines", "阶级斗争集中表现为社会革命", "CH-DZJX-364"),
    ("C-社会革命", "C-国家", "derives", "革命的核心问题是国家政权问题", "CH-DZJX-349"),
    ("C-国家", "C-阶级", "derives", "国家是阶级矛盾不可调和的产物", "CH-GJGM-012"),
    ("C-人民群众", "C-阶级斗争", "form_of", "人民群众是阶级斗争与历史创造的主体承担者", "CH-DZJX-351"),
    ("C-人的本质", "C-生产关系", "derives", "人的本质由社会关系（首先是生产关系）总和规定", "CH-MLTH-014"),
    ("C-异化劳动", "C-私有制", "determines", "异化劳动产生私有财产，二者互为因果", "CH-MES-010"),
    ("C-异化劳动", "C-人的本质", "opposes", "异化劳动使人的本质同人相异化", "CH-SG-195"),
    ("C-私有制", "C-阶级", "determines", "私有制是阶级对立的经济根源", "CH-XY-054"),
    # 政治经济学
    ("C-商品", "C-生产关系", "derives", "商品是特定生产关系下的劳动产品形式", "CH-ZBL-125"),
    ("C-剩余价值", "C-商品", "derives", "剩余价值在生产与交换商品的过程中形成", "CH-ZBL-959"),
    ("C-资本积累", "C-剩余价值", "derives", "剩余价值转化为资本即积累", "CH-ZBL-977"),
    ("C-资本积累", "C-无产阶级", "derives", "资本积累意味着无产阶级人数的增加", "CH-KCJX-1000"),
    ("C-帝国主义", "C-垄断", "form_of", "垄断是帝国主义的经济实质", "CH-DGZY-221"),
    ("C-帝国主义", "C-阶级斗争", "derives", "帝国主义使阶级矛盾与民族矛盾尖锐化", "CH-LSS-077"),
    # 科学社会主义
    ("C-无产阶级", "C-阶级", "form_of", "无产阶级是近代阶级结构中的一方", "CH-XY-099"),
    ("C-无产阶级", "C-剩余价值", "derives", "无产阶级的地位由雇佣劳动与剩余价值关系规定", "CH-MES-071"),
    ("C-灌输论", "C-先锋队", "derives", "灌输须由先锋队来承担", "CH-ZMB-162"),
    ("C-灌输论", "C-无产阶级", "derives", "社会主义意识须从外部灌输给无产阶级", "CH-ZMB-088"),
    ("C-先锋队", "C-无产阶级", "form_of", "先锋队是无产阶级阶级意识与斗争的组织形式", "CH-LSS-063"),
    ("C-打碎旧国家机器", "C-国家", "derives", "国家的阶级性质决定了必须打碎旧机器", "CH-GJGM-387"),
    ("C-巴黎公社", "C-打碎旧国家机器", "derives", "公社提供了打碎旧机器后的政治形式", "CH-GJGM-445"),
    ("C-巴黎公社", "C-国家", "derives", "公社实际解决了国家政权机关如何由社会收回的问题", "CH-GJGM-278"),
    ("C-无产阶级专政", "C-过渡时期", "form_of", "过渡时期的国家只能是无产阶级的革命专政", "CH-SJJJ-430"),
    ("C-无产阶级专政", "C-国家", "form_of", "无产阶级专政是国家的最后形态之一", "CH-DZJX-348"),
    ("C-无产阶级专政", "C-无产阶级", "form_of",
     "无产阶级专政是说政权已被革命的无产阶级获得，是无产阶级掌握政权的国家形式", "CH-ZGCD-013"),
    ("C-人民民主专政", "C-无产阶级专政", "equivalent", "人民民主专政实质上是无产阶级专政的具体形式", "CH-ZYMS-001"),
    ("C-人民民主专政", "C-国家", "form_of", "人民民主专政是我国的国体，属于国家制度", "CH-DZJX-390"),
    ("C-无产阶级专政", "C-工农联盟", "derives", "工农联盟是无产阶级专政的阶级基础", "CH-LSS-042"),
    ("C-工农联盟", "C-人民群众", "form_of", "工农联盟是人民群众主体部分的联合", "CH-DZJX-393"),
    ("C-新民主主义", "C-人民群众", "derives", "新民主主义是人民大众反帝反封建反官僚资本的革命", "CH-DZJX-380"),
    ("C-新民主主义", "C-共产主义", "derives", "新民主主义社会必将转变为社会主义、共产主义社会", "CH-DZ-238"),
    ("C-共产主义", "C-私有制", "opposes", "共产主义是私有制的积极扬弃", "CH-YZB-059"),
    ("C-共产主义", "C-异化劳动", "opposes", "共产主义是异化劳动的积极扬弃", "CH-MES-010"),
    ("C-按劳分配", "C-共产主义", "form_of", "按劳分配是共产主义第一阶段的分配原则", "CH-DZJX-283"),
    ("C-按劳分配", "C-生产关系", "form_of", "按劳分配是生产关系中产品分配形式的一种", "CH-DZJX-273"),
    ("C-过渡时期", "C-共产主义", "derives", "过渡时期通向共产主义的更高阶段", "CH-GDGB-088"),
    # 《关于费尔巴哈的提纲》（D269）：6 个真范畴各连两条边，出处都取提纲原文
    ("C-对象性活动", "C-实践", "equivalent", "把人的活动当作客观的、感性的活动去理解，就是当作实践去理解", "CH-MLTH-002"),
    ("C-对象性活动", "C-直观", "opposes", "感性不是被动直观，而是实践的、人类感性的活动", "CH-MLTH-002"),
    ("C-世俗基础", "C-实践", "derives", "世俗基础自身要在实践中被革命化地改造", "CH-MLTH-004"),
    ("C-矛盾", "C-世俗基础", "derives", "世俗基础的自我分裂与自我矛盾只能用矛盾来说明", "CH-MLTH-009"),
    ("C-市民社会", "C-人类社会", "opposes", "旧唯物主义的立脚点是市民社会，新唯物主义的立脚点是人类社会", "CH-MLTH-020"),
    ("C-市民社会", "C-人的本质", "derives", "市民社会里的物质交往关系构成人的现实本质", "CH-DYZT-055"),
    ("C-市民社会", "C-立脚点", "determines", "旧唯物主义把立脚点放在市民社会", "CH-MLTH-020"),
    ("C-人类社会", "C-立脚点", "determines", "新唯物主义把立脚点放在人类社会或社会化了的人类", "CH-MLTH-022"),
    ("C-实践", "C-改变世界", "determines", "实践就是改变世界，问题在于改变世界", "CH-DZJX-024"),
    ("C-改变世界", "C-认识", "opposes", "哲学家只是用不同方式解释世界，问题在于改变世界", "CH-DZJX-002"),
    # D272 全节点审计（65 个概念逐个过）补漏：只收「原文同句讲了这两端、且现有五种
    # 关系类型贴得上」的边；讲得通但类型对不上的（如「唯物主义」与「辩证法」、
    # 「无产阶级」与「阶级斗争」）不打补丁 —— 前者靠说明迁就会污染图例含义。
    #
    # 1) 唯物论的范畴在历史领域的层级形态：物质/意识 分别具体化为 社会存在/社会意识。
    #    缺这一层，唯物论那 5 个概念自成一座岛，从「社会存在」走不到「物质」。
    #    CH-DZJX-260「社会存在最基本的是物质资料的生产方式，而社会意识本身只是这个社会存在的反映」
    ("C-社会存在", "C-物质", "form_of",
     "社会存在是物质范畴在社会历史领域的形态：社会生活的物质方面，最基本的是物质资料的生产方式",
     "CH-DZJX-260"),
    ("C-社会意识", "C-意识", "form_of",
     "社会意识是意识的社会形式，是社会存在的反映", "CH-DZJX-260"),
    # 2) 社会意识形态是上层建筑的一部分（上层建筑的定义里就含这一项）。
    #    CH-KEMK-019「有法律的和政治的上层建筑竖立其上并有一定的社会意识形式与之相适应」
    ("C-社会意识", "C-上层建筑", "form_of",
     "社会意识形态是上层建筑的组成部分，与经济基础相适应", "CH-KEMK-019"),
    # 3) 认识论与两大阵营的接口：主观主义就是唯心主义在认识路线上的表现。
    #    CH-WP-367「因果性问题上的主观主义路线就是哲学唯心主义」
    ("C-主观主义", "C-唯心主义", "form_of",
     "主观主义是唯心主义在认识路线上的表现", "CH-WP-904"),
    # 4) 辩证法与形而上学的分歧落在「承认不承认矛盾」上 —— 形而上学此前只连了辩证法一条边。
    #    CH-DZJX-092「承认不承认矛盾是事物发展的动力，这是唯物辩证法和形而上学的根本分歧」
    ("C-形而上学", "C-矛盾", "opposes",
     "形而上学不揭露矛盾而要掩盖矛盾，辩证法以矛盾为研究对象", "CH-DZJX-092"),
    # 5) 政治经济学缺的上游环节：生产力 → 私有制；商品生产 → 资本主义生产方式。
    #    CH-YYL-320「生产力的发展导致私有制的出现」
    ("C-生产力", "C-私有制", "determines", "生产力的发展导致私有制的出现", "CH-YYL-329"),
    #    CH-ZBL-464「商品生产和商品流通是资本主义生产方式的一般前提」
    ("C-生产方式", "C-商品", "derives",
     "资本主义生产方式以商品生产和商品流通为一般前提", "CH-ZBL-804"),
    # 6) 科学社会主义的三条性质判定。
    #    CH-KCJJ-046「巴黎公社是无产阶级专政」——公社此前连不到无产阶级专政，也连不到无产阶级。
    ("C-巴黎公社", "C-无产阶级专政", "form_of",
     "巴黎公社是无产阶级专政的第一次尝试与一种形式", "CH-KCJJ-027"),
    #    CH-XFCA-006「无产阶级领导的、以工农联盟为基础的人民民主专政」
    ("C-人民民主专政", "C-工农联盟", "derives", "人民民主专政以工农联盟为基础", "CH-XFCA-006"),
    #    CH-LTYX-017「新民主主义革命的敌人是帝国主义、封建势力」
    ("C-新民主主义", "C-帝国主义", "opposes", "新民主主义革命的敌人是帝国主义", "CH-LTYX-019"),
    # D275 政治经济学 / 科学社会主义 主链（用户实报：这两个分类的知识点散、类内
    # 连不起来）。规则同前：只收「原文这句话确实讲了这两端」的边，出处取双端同现
    # 的分片；定义是教学口径，边注只说原文讲了什么。
    #
    # —— 政治经济学：劳动 → 商品 → 价值/使用价值 → 货币，劳动 → 剩余价值 → 资本；
    # CH-KCJX-014「商品是一种劳动产品……使劳动产品成为商品的，是它的社会特点」
    ("C-商品", "C-劳动", "derives", "商品是用于交换的劳动产品，商品形式由社会特点而非自然特点造成",
     "CH-KCJX-014"),
    # CH-DG-154「决定价值的，不是体现在产品中的劳动时间，而是现在必要的劳动时间」
    ("C-价值", "C-劳动", "derives", "价值量由生产它的社会必要劳动时间决定，而非个别劳动耗费",
     "CH-DG-154"),
    # CH-DG-159「由劳动时间决定的商品价值，只是商品的平均价值」
    ("C-价值", "C-商品", "form_of", "价值是商品的社会属性，与使用价值共同构成商品的两个因素",
     "CH-DG-159"),
    # CH-SYZ-707「劳动产品……作为一个……可让渡出去的使用价值存在……是商品」
    ("C-使用价值", "C-商品", "form_of", "使用价值是商品的自然属性，是商品交换价值的承担者",
     "CH-SYZ-915"),
    # CH-DG-117「金属货币不是同其他商品一样的商品，而是交换工具」
    ("C-货币", "C-商品", "derives", "货币从商品世界中分离出来充当一般等价物与交换工具",
     "CH-DG-117"),
    # CH-DG-528「资本是从生产中作为剩余价值产生出来的」
    ("C-资本", "C-剩余价值", "derives", "资本以剩余价值为内容与目的，是从生产中产生出来的剩余价值",
     "CH-DG-528"),
    # CH-GZJG-078「剩余劳动将体现在剩余价值和剩余产品上面」
    ("C-剩余价值", "C-劳动力", "derives", "剩余价值来自劳动力使用所创造的、超过劳动力自身价值的价值",
     "CH-GZJG-078"),
    # CH-FDL-041「劳动力作为商品在商品市场上所具有的全部价值」
    ("C-劳动力", "C-商品", "form_of", "劳动力在资本主义条件下成为在市场上买卖的商品",
     "CH-FDL2-040"),
    # CH-DZJX-291「按劳动的质量和数量来分配」
    ("C-按劳分配", "C-劳动", "derives", "按劳分配以劳动为唯一尺度，多劳多得、少劳少得",
     "CH-DZJX-291"),
    # CH-DGZY-195「帝国主义是发展到垄断组织和金融资本的统治已经确立……这一阶段的资本主义」
    ("C-金融资本", "C-帝国主义", "form_of", "金融资本的统治确立是帝国主义五个基本特征之一",
     "CH-DGZY-195"),
    # CH-DGZY-222「帝国主义最重要的经济基础之一——资本输出」
    ("C-帝国主义", "C-资本输出", "derives", "资本输出是帝国主义最重要的经济基础之一，也是其寄生性的来源",
     "CH-DGZY-222"),
    # CH-AEFT-251「经济危机是商品生产发展到一定阶段时必然时时发生的」
    ("C-经济危机", "C-商品", "derives", "经济危机是商品生产发展到一定阶段的必然产物",
     "CH-AEFT-003"),
    # —— 科学社会主义：改造 → 专政，建设 → 党的领导，国家的去向；
    # CH-NYHZ-017「建立了以工人阶级为首的人民民主专政，也就一定能够领导全国人民……
    # 基本上完成……社会主义改造」
    ("C-社会主义改造", "C-人民民主专政", "derives", "人民民主专政的建立是完成社会主义改造的前提与保证",
     "CH-NYHZ-017"),
    # CH-LM-003「我国的六亿人民正在工人阶级和共产党的领导下，团结一致地进行着伟大的社会主义建设」
    ("C-社会主义建设", "C-党的领导", "derives", "社会主义建设在工人阶级和共产党的领导下进行",
     "CH-LM-060"),
    # CH-LLN-062「工人阶级的先锋队即工人阶级政党的领导作用」
    ("C-党的领导", "C-先锋队", "equivalent", "党的领导就是工人阶级先锋队（工人阶级政党）的领导作用",
     "CH-LLN-066"),
    # CH-GJGM-204「国家会随着阶级的废除而废除……关于‘国家消亡’的论述」
    ("C-国家消亡", "C-国家", "derives", "国家消亡指国家随阶级废除而自行消亡，不是一天之内人为废除",
     "CH-GJGM-204"),
    ("C-国家消亡", "C-阶级", "derives", "国家随阶级的废除而废除，这是国家消亡的根据",
     "CH-GJGM-204"),
    # 第二轮：上面 9 个新概念里 8 个只连一条边，图上还是「挂在那里」。只补原文
    # 真把两端写在同一句里的第二条边，不加推理边。
    # CH-DG-611「产品作为使用价值同作为价值的自身相矛盾」——商品二因素的对立
    ("C-使用价值", "C-价值", "opposes", "使用价值与价值在商品中相互矛盾：一方是自然属性，一方是社会属性",
     "CH-DG-611"),
    # CH-DG-049「比如资本，如果没有雇佣劳动、价值、货币、价格等等，它就什么也不是」
    ("C-资本", "C-货币", "derives", "资本以货币等形式为存在条件，脱离这些形式就什么也不是",
     "CH-DG-049"),
    # CH-SJJJ-171「金融资本……以经济上自给自足作为加强各自资本家集团垄断地位的手段」
    ("C-金融资本", "C-垄断", "derives", "金融资本以垄断地位为手段与目标，是垄断资本主义下的资本形态",
     "CH-SJJJ-353"),
    # CH-SJJJ-246「资本输出不过是大国的垄断企业对新的投资范围的攫取和垄断化」
    ("C-资本输出", "C-垄断", "derives", "资本输出是大国垄断企业对新投资范围的攫取与垄断化",
     "CH-SJJJ-079"),
    # CH-LM-003「我国的六亿人民……团结一致地进行着伟大的社会主义建设」
    ("C-社会主义建设", "C-人民群众", "derives", "社会主义建设依靠亿万人民群众，人民是建设的主体",
     "CH-LM-009"),
    # CH-LM-018「上层建筑……对于我国社会主义改造的胜利……是和社会主义的经济基础即社会主义的
    # 生产关系相适应的」
    ("C-社会主义改造", "C-生产关系", "determines", "社会主义改造建立起社会主义的生产关系，上层建筑与之相适应",
     "CH-LM-018"),
    # 第三轮：补「分类内部连不起来」——政治经济学里 {垄断,金融资本,资本输出,帝国主义}
    # 自成一块，科学社会主义里 {共产主义,新民主主义} 和 国家消亡 各自悬空。
    # 仍然只收原文把两端写进同一句的边。
    # CH-SG-332「货币作为现存的和起作用的价值概念把一切事物都混淆了」
    ("C-货币", "C-价值", "derives", "货币是价值的现存形式，价值是货币所代表的社会内容",
     "CH-SG-332"),
    # CH-DG-904「货币财富……借助于一方去购买另一方（活的劳动力）」
    ("C-资本", "C-劳动力", "derives", "资本以购买活的劳动力为存在前提，没有劳动力就无所谓资本",
     "CH-DG-904"),
    # CH-ZBL-222「我们把劳动力或劳动能力，理解为……每当人生产某种使用价值时就运用的体力和智力的总和」
    ("C-劳动力", "C-使用价值", "determines", "劳动力是生产使用价值的体力和智力总和，使用价值由它创造",
     "CH-ZBL-222"),
    # CH-SJJJ-049「资本流动（资本输出）及其形式」
    ("C-资本输出", "C-资本", "derives", "资本输出是资本越过国界的流动形式，属于资本的一种运动形态",
     "CH-SJJJ-133"),
    # CH-LNYJ-003「由于社会主义建设的成就，已经为过渡到更高的发展阶段——共产主义创造了物质的和精神的前提」
    ("C-共产主义", "C-社会主义建设", "derives", "共产主义以社会主义建设的成就为前提，是更高的发展阶段",
     "CH-LNYJ-003"),
    # CH-RMZ-018「在工人阶级和共产党的领导之下稳步地……由新民主主义社会进到社会主义社会和共产主义社会」
    ("C-新民主主义", "C-党的领导", "derives", "新民主主义的前途由工人阶级和共产党的领导保证，离开领导就走不到社会主义",
     "CH-RMZ-018"),
    # CH-GJGM-068「无产阶级所需要的只是逐渐消亡的国家，即组织得能立刻开始消亡而且不能不消亡的国家」
    ("C-国家消亡", "C-无产阶级", "derives", "无产阶级所需要的国家是组织得能立刻开始消亡的国家，消亡从无产阶级国家开始",
     "CH-GJGM-068"),
    # —— D276 复检补边（10 条节点 + 概念之间的明确关系句）：审计脚本把 84 个未上图
    # 教学知识点过了一遍，其中 3 个能过出处红线（概念名真出现在自己的分片里）且能
    # 和既有概念同句对上；另 7 条是既有概念之间「最短路径 ≥3 跳、却有明确关系句」的对子。
    # CH-LM-003「在我们的面前有两类社会矛盾……这是性质完全不同的两类矛盾。」
    ("C-两类矛盾", "C-矛盾", "form_of", "两类矛盾是社会主义条件下两类性质不同的社会矛盾",
     "CH-LM-004"),
    # CH-JT-002「一定历史时代……社会制度，受着两种生产的制约」
    ("C-两种生产", "C-人类社会", "determines", "社会制度受两种生产及其发展阶段的制约",
     "CH-JT-002"),
    # CH-LM-017「在社会主义社会中，基本的矛盾仍然是生产关系和生产力之间的矛盾，
    # 上层建筑和经济基础之间的矛盾。」
    ("C-社会主义社会的基本矛盾", "C-矛盾", "form_of",
     "社会主义社会的基本矛盾即生产关系与生产力、上层建筑与经济基础之间的矛盾",
     "CH-LM-002"),
    # CH-LM-017 同一句还讲了基本矛盾的构成（生产关系与生产力、上层建筑与经济基础）
    ("C-社会主义社会的基本矛盾", "C-生产关系", "derives",
     "基本矛盾的内容就是生产关系与生产力、上层建筑与经济基础又相适应又相矛盾",
     "CH-LM-018"),
    # CH-ZBL-183「我把这个增殖额或超过原价值的余额叫做剩余价值。」
    ("C-剩余价值", "C-价值", "derives", "剩余价值是超过原价值的余额，即价值的一部分",
     "CH-ZBL-183"),
    # CH-DZJX-286「生产资料日益集中于一小撮大资本家的手中，终于形成了垄断资本。」
    ("C-垄断", "C-资本", "derives", "垄断由资本集中形成，是资本发展到一定阶段的产物",
     "CH-DZJX-286"),
    # CH-GJGM-347「国家消亡……它的长短将取决于共产主义高级阶段的发展速度」
    ("C-共产主义", "C-国家消亡", "determines", "国家消亡进程的长短取决于共产主义阶段的发展",
     "CH-GJGM-347"),
    # CH-DZJX-431「人民群众是社会发展的决定力量……对于人类社会的一切时代是普遍适用的」
    ("C-人民群众", "C-人类社会", "determines", "人民群众是人类社会发展的决定力量",
     "CH-DZJX-431"),
    # CH-WP-318「如果把实践标准作为认识论的基础，那么我们就必然得出唯物主义」
    ("C-实践标准", "C-认识", "determines", "实践标准是认识论的基础，认识的对错要靠它检验",
     "CH-WP-318"),
    # CH-ZBL-283「劳动力的使用就是劳动本身。」
    ("C-劳动", "C-劳动力", "derives", "劳动是劳动力的使用（支出），劳动力是它的来源",
     "CH-ZBL-283"),
    # CH-FLNZ-100「现代工业的进步促使资本和劳动之间的阶级对立更为发展、扩大和深化。」
    ("C-资本", "C-劳动", "opposes", "资本与劳动之间是阶级对立（剥削与被剥削）的关系",
     "CH-FLNZ-100"),
    # —— D297 形式逻辑基础：概念、判断、推理、三段论与三条思想定律。
    # CH-DZ-276「思想反映世界，就是用概念、判断和推理的方法」「我们的理性认识，有推理的能力」
    ("C-概念", "C-认识", "form_of", "概念是认识的一种思想形式，思想反映世界用概念、判断和推理的方法",
     "CH-DZ-276"),
    # CH-DZ-275「概念与概念结合，就成为判断」
    ("C-判断", "C-概念", "derives", "判断由概念与概念结合而成",
     "CH-DZ-275"),
    # CH-DZ-275「许多判断结合，就成为推理」
    ("C-推理", "C-判断", "derives", "推理由许多判断结合起来形成一连串思想活动并得出新判断",
     "CH-DZ-275"),
    # CH-DZ-283「这是推理最简单形式，在论理学上叫做三段论法」
    ("C-三段论", "C-推理", "form_of", "三段论是大前提、小前提、结论三句话构成的推理最简单形式",
     "CH-DZ-283"),
    # CH-DZ-294「这三条思想定律的名字，就叫做同一律、矛盾律和排中律」
    ("C-同一律", "C-形式逻辑", "form_of", "同一律是形式论理学规定的三条思想定律之一",
     "CH-DZ-294"),
    ("C-矛盾律", "C-形式逻辑", "form_of", "矛盾律是形式论理学规定的三条思想定律之一",
     "CH-DZ-294"),
    ("C-排中律", "C-形式逻辑", "form_of", "排中律是形式论理学规定的三条思想定律之一",
     "CH-DZ-294"),
    # CH-DZ-304「形式论理学是低级的思想方法，只能把它包括在辩证法里应用，不能有单独地盘」
    ("C-形式逻辑", "C-辩证法", "form_of", "形式论理学只能包括在辩证法里应用，不能有单独地盘",
     "CH-DZ-304"),
)


def _relation_dicts() -> tuple[dict, ...]:
    label = {t["type"]: t["label"] for t in RELATION_TYPES}
    out = []
    for frm, to, rtype, note, source in _RELATIONS:
        out.append(
            {
                "from": frm,
                "to": to,
                "type": rtype,
                "label": label.get(rtype, rtype),
                "note": note,
                "source": source,
            }
        )
    return tuple(out)


CONCEPTS: tuple[dict, ...] = _CONCEPTS
RELATIONS: tuple[dict, ...] = _relation_dicts()

_BY_ID = {c["id"]: c for c in CONCEPTS}
_BY_NAME = {c["name"]: c for c in CONCEPTS}


def concept_names() -> tuple[str, ...]:
    return tuple(c["name"] for c in CONCEPTS)


def misconceptions_of(name: str) -> dict | None:
    """「常见误解」三层数据（D264）；只有 20 个高频概念有，其余返回 None。"""
    m = MISCONCEPTIONS.get((name or "").strip())
    return dict(m) if m else None


def concept_with_misconceptions(c: dict) -> dict:
    """导出/接口共用：概念字典带上 misconceptions（没有就不加这个键）。"""
    out = dict(c)
    m = misconceptions_of(c.get("name", ""))
    if m:
        out["misconceptions"] = m
    return out


def by_id(cid: str) -> dict | None:
    return _BY_ID.get(cid)


def by_name(name: str) -> dict | None:
    return _BY_NAME.get((name or "").strip())


def neighbors(cid: str) -> list[dict]:
    """双向邻居：出边与入边都算，类型与说明按边本身的语义给出。"""
    out = []
    for r in RELATIONS:
        if r["from"] == cid:
            other = by_id(r["to"])
            if other:
                out.append(
                    {
                        "id": other["id"],
                        "name": other["name"],
                        "category": other["category"],
                        "type": r["type"],
                        "label": r["label"],
                        "note": r["note"],
                        "direction": "out",
                        "source": r["source"],
                    }
                )
        elif r["to"] == cid:
            other = by_id(r["from"])
            if other:
                out.append(
                    {
                        "id": other["id"],
                        "name": other["name"],
                        "category": other["category"],
                        "type": r["type"],
                        "label": r["label"],
                        "note": r["note"],
                        "direction": "in",
                        "source": r["source"],
                    }
                )
    return out


def graph() -> dict:
    return {
        "concepts": [concept_with_misconceptions(c) for c in CONCEPTS],
        "relations": [dict(r) for r in RELATIONS],
        "categories": list(CATEGORIES),
        "relation_types": [dict(t) for t in RELATION_TYPES],
    }


def search(q: str) -> list[dict]:
    term = (q or "").strip()
    if not term:
        return []
    exact, prefix, contains, by_alias = [], [], [], []
    for c in CONCEPTS:
        name = c["name"]
        row = {"id": c["id"], "name": name, "category": c["category"]}
        if name == term:
            exact.append(row)
        elif name.startswith(term):
            prefix.append(row)
        elif term in name or term in c["definition"]:
            contains.append(row)
        elif term in c["category"] or any(
            term in a for a in ALIASES.get(name, ())
        ):
            by_alias.append(row)
    return exact + prefix + contains + by_alias
