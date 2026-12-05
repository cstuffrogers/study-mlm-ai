# Research：深度学习能力补全包

以下 12 项决策对应 plan.md 的 D1–D10 与两项补充决策（D11/D12）。每项按 Decision / Rationale / Alternatives considered 记录，并给出落地位置。

---

## D1：双实现模式（后端对等实现 + 前端本地实现）

- **Decision**：每个用户故事同时产出两套实现：①后端内容层与服务层 + `backend/api/legacy/` 路由（供 pytest 与将来恢复服务端模式）；②前端 `frontend/lib/offline/local_*.dart` + `local_router.dart` 分发（真实生效路径）。两者的响应结构与业务规则必须一致。
- **Rationale**：现状已如此——`api_client.dart` 全部走 `LocalRouter`，后端学习域路由只在 `LEGACY_ROUTERS=1` 时挂载。若只写后端，用户用不到；若只写前端，则丢失可测试的业务规则与文档化契约。spec 001（勋章系统）已验证该模式可行（`badge_routes.py` + `local_badge.dart` 并存）。
- **Alternatives considered**：只写前端（规则无法在 Python 侧回归测试，内容层校验缺失）；只写后端并恢复服务端模式（违背单机优先的产品前提，且用户装的是 APK 无后端）。

## D2：笔记的稳定锚点是分片标识，页码只作显示

- **Decision**：`_Highlight` 增加 `chunkId`（必填，新数据）与 `work`（冗余，便于跨著作汇总免回查）。`page/para` 保留：`para` 作为旧数据回退与人工可读定位，`page` 仅用于显示与「定位不可用」时的降级跳转。
- **Rationale**：页码随字号/屏宽变化（D199 已把锚点从页码迁到段落，同一坑不再踩一遍）；`chunkId` 是内容层不可变主键，唯一能在任意渲染参数下复原到同一段落，也是复习、搜索、笔记汇总共同需要的键。
- **Alternatives considered**：继续用 `work+para`（可行但跨层消费要反复回查 `chunks_index.json`，且段落序号在同名章节重排时会漂移）；用文本哈希（同段落小改即失配）。

## D3：旧笔记迁移策略——补字段、不清空、可降级

- **Decision**：启动时若检测到某著作的旧划线数据缺 `chunkId`，用 `work + para` 在 `chunks_index.json`（段落→分片）反查补全，并回写；反查失败则该条 `chunkId` 留空并置 `anchorMissing=true`，界面降级为按 `page` 跳转，列表中标「定位不可用」，**不删除、不隐藏**。迁移在 `data_compat.dart` 中实现，带版本号与幂等标记。
- **Rationale**：笔记是本机唯一副本（`allowBackup=false`），任何「清洗式迁移」都可能造成不可逆数据损失；已有教训是 `_Highlight.fromJson` 逐字段容错（缺字段曾导致整份划线消失）。降级而非丢弃，把不确定性暴露给用户而不是替用户删数据。
- **Alternatives considered**：迁移失败即跳过该条（会丢数据）；迁移失败整份重建（灾难性）；不迁移、新笔记才带 `chunkId`（旧笔记永远无法汇总，违背 SC-01）。

## D4：笔记全局索引（避免遍历全部著作 key）

- **Decision**：`LocalStoreKeys` 新增 `notesIndex`，结构为 `{work: {count, lastUpdated}}`（只记「哪些著作有笔记」与计数），在写入/删除笔记时增量更新。总览页据此按需加载各著作的笔记明细。
- **Rationale**：笔记按著作名分 key 存储（每个著作一个 key）。若总览页要遍历全部 229 个可能 key，`SharedPreferences` 全量读取会明显拖慢启动与页面打开（SC-02 要求 1000 条笔记下 ≤1 秒）。索引把「有无」与「明细」解耦。
- **Alternatives considered**：把全部笔记集中到一个 key（单 key 体积膨胀，读写成本与写冲突更高，且破坏既有按著作隔离的结构，迁移风险大）；遍历全部 key（每次打开都全量扫描，随笔记增长线性劣化）。

## D5：概念关系图与知识点依赖图彻底分离

- **Decision**：新建 `backend/content/concept_graph.py`，含 `CONCEPTS`（概念节点，可复用/扩展 `theses_concepts.CONCEPTS` 的字段并补 `category`/`camp`）与 `CONCEPT_RELATIONS`（关系边：`from`/`to`/`relation_type`/`note`/`source`）。`knowledge_graph.py` 保持不变，继续只表达学习顺序依赖。两者不共享表、不共享 id 空间、不互相 import。
- **Rationale**：语义完全不同——知识点依赖回答「学这个之前要先学什么」，概念关系回答「这个概念在与哪些概念对抗/支撑/等价」。混用会让 DAG 校验（无环）错误地约束概念关系（概念关系天然允许环，如 A 决定 B、B 反作用于 A）。D188 的 `shared_nodes` 教训表明，把两种语义塞进同一结构会引发连锁错误。
- **Alternatives considered**：扩展 `knowledge_graph.py` 加关系边（污染 DAG 语义，阻塞/掌握计算可能受影响）；直接启用 Neo4j（已从 docker-compose 移除，与单机离线目标冲突）。

## D6：概念关系必须带依据出处，缺失即不入库

- **Decision**：`CONCEPT_RELATIONS` 每条强制含 `source`（原著 `chunk_id`、教材条目或提纲段落 id）。后端测试断言：每条边 `source` 非空且可解析；边两端概念均存在；`DETERMINES` 子图无环。前端详情卡展示「依据」并提供原文跳转。
- **Rationale**：概念关系是「事实性内容」，错了会直接污染学习者的认知框架，比缺功能更严重。带出处既能让用户核验，也能在内容评审时定位问题。项目既有红线（不伪造原文、可追溯）在此直接适用。
- **Alternatives considered**：关系不标出处（内容无法核验，评审不可行）；自动从共现统计推断关系（共现≠思想关系，会产生大量伪关系，违背 FR-04「不做自动生成」）。

## D7：图谱渲染用 Flutter 自绘力导向，不引第三方图库

- **Decision**：`ConceptGraphScreen` 用 `CustomPainter` + `AnimationController` 实现力导向布局（节点斥力、边弹簧引力、速度阻尼、每帧积分），手势用 `GestureDetector`/`InteractiveViewer` 做拖拽与缩放；节点/边配色来自主题，关系类型映射线型（实线箭头=决定、红色虚线=对立、绿色点线=等价、灰色细线=从属）。
- **Rationale**：项目长期原则是不引第三方 SDK（离线包体、可控性、无遥测）；节点 ≤100 时纯 Dart 力导向完全够用；自绘能精确控制视觉编码与无障碍语义。已有先例：勋章动画自绘（spec 001 D7）。
- **Alternatives considered**：`graph_view_flutter` 等库（多一个依赖、包体增大、样式受限于库）；WebView 内嵌 D3/ECharts（离线资产增大、与原生交互割裂、Web 端与 APK 行为不一致）；预计算固定坐标（无交互感，无法应对节点增删）。

## D8：年代元数据带精度档位，不确定如实标注

- **Decision**：`content/works_timeline.py` 每部著作含 `work/author/year_start/year_end/year_precision/era/kind/summary/related_events`。`year_precision ∈ {exact, approx, decade, unknown}`。前端 `exact` 显示「1848 年」，`approx` 显示「约 1848 年」，`decade` 显示「1840 年代」，`unknown` 显示「年代待考」并排除在年份排序之外（归入「年代待考」分区）。
- **Rationale**：229 部著作中确有一批复刻/转述/讲话记录难以定年。硬填一个确切年份是伪造事实，违背内容红线；三档标注既保住可用性又不撒谎。
- **Alternatives considered**：全部填确切年（大量伪造）；只收录能确定年代的著作（时间线出现空洞，与「229 部按年代排列」的目标不符）；用起始年单一字段（无法表达跨年写作的手稿/书信）。

## D9：计划打卡复用既有连续天数函数，Dart 侧同口径复刻

- **Decision**：后端 `learning_plan_service.check_in` 调用 `motivation_service._estimate_streak` 的同一套日期分桶逻辑（东八区，D199 已修）；前端 `local_plan.dart` 复刻同一函数并在测试中用与 Python 侧相同的用例表校验（同日多次=1、跨日+1、断日归零）。
- **Rationale**：SC-09 要求两个数值在同一时刻完全相同。任何「各算各的」实现都会在时区边界、跨零点、补卡等场景分叉。项目已有教训：连续天数曾因 UTC 分桶在东八区算错（D199）。
- **Alternatives considered**：计划自己存一份 streak（两套数必然对不上）；只显示系统 streak、计划页不显示（信息缺失，用户无法确认今日是否计入）。

## D10：全文搜索用 1-gram + 2-gram 倒排，构建期生成

- **Decision**：`scripts/export_offline_assets.py::build_search_index()` 对每个分片文本抽取全部 1-gram 与 2-gram，写 `{"postings": {term: [chunk_id...]}, "meta": {chunk_id: {work, section, para}}}` 到 `search_index.json`。查询时把查询串拆 1/2-gram，取 2-gram 命中交集（不足则并集），排序 = 2-gram 命中数 × 权重 + 术语命中 + 频次。前端首次进入时加载索引到内存并显示进度。
- **Rationale**：中文无空格，通用做法是 n-gram；2-gram 精度足够，1-gram 兜底单字查询。不引入 jieba 等分词库（Python 侧可用但 Dart 侧无对等实现，会造成在线/离线行为分叉）。索引在构建期生成，运行时零计算，符合单机低功耗。
- **Alternatives considered**：jieba 分词（Dart 侧需复刻词典与算法，几十 MB，得不偿失）；SQLite FTS5（需额外平台插件，且现有数据是 JSON 资产）；只做 1-gram（噪声极大，单字命中数爆炸）。

## D11：搜索索引的体积预算与降级线

- **Decision**：先按全量 22330 分片生成并**实测** `search_index.json` 体积与加载后内存增量，把实测数字写进 `research.md` 附录与资产说明。阈值：gzip 后 > 12MB 或加载后内存增量 > 40MB 时，降级为仅索引 `is_primary_text=true` 的分片（正典正文层），并在 README/关于页如实写明检索范围。
- **Rationale**：索引体积是唯一无法在设计阶段确定的量（依赖文本熵）。预设阈值 + 实测 + 显式降级，比「先承诺全量、不行再说」诚实。降级必须落在内容生产侧（构建脚本参数），而不是运行时偷偷少返回结果。
- **Alternatives considered**：不设阈值（可能出现 60MB 资产拖垮低端机安装包）；运行时按需流式扫描分片不建索引（每次查询数百毫秒到数秒，违背 SC-12）。

## D12：写作训练只做编排，不实现第二套评分

- **Decision**：`backend/services/writing_service.py::submit()` 依次调用：`quiz_service._prescreen_subjective`（启发式预筛）→ `_grade_application`/`_grade_subjective`（rubric 三维 + LLM）→ `TripleCheck`（立场校验）→ `rubric.build_rubric_card`（参考要点对照），把结果拼装为写作批改结构。前端 `local_writing.dart` 复刻 `local_quiz.dart` 的同口径路径（启发式 + 三维 + `local_guard`），并在 UI 强制显示「本机引擎批改」。
- **Rationale**：SC-14 要求同一文本在两条路径下结论一致，唯一可靠做法是**共用同一份实现**。若写作另写评分，必然随时间漂移，出现「同一段话在测验里 80 分、在写作里 60 分」的荒谬结果。
- **Alternatives considered**：为写作独立设计四维 rubric（更贴合写作，但与既有主观题冲突，违背 FR-15）；只做 LLM 评分（断网不可用，违背 FR-17）。

---

## 附录：待实测数据（实现时回填）

| 指标 | 阈值 | 实测 | 结论 |
|---|---|---|---|
| `search_index.json` gzip 体积（全量） | ≤12MB | 待测 | 待定 |
| 搜索索引加载后内存增量 | ≤40MB | 待测 | 待定 |
| 概念图谱 100 节点首帧渲染耗时 | ≤1.5s | 待测 | 待定 |
| 笔记总览 1000 条打开耗时 | ≤1s | 待测 | 待定 |

> 实测方法见 [quickstart.md](quickstart.md) 对应场景；结果回填本表并同步 plan.md 的风险章节。
