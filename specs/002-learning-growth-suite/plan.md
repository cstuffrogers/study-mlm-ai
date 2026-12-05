---
feature: learning-growth-suite
spec_version: 1.0
plan_version: 1.0
created: 2026-12-05
status: draft
---

# 实施计划：深度学习能力补全包（learning-growth-suite）

> 项目本地 `.specify/` 未提供 plan 模板与 setup 脚本（无 `.specify/scripts/`、无 `.specify/templates/`），本计划沿用 spec-kit 标准结构，写法与 `specs/001-achievement-badge-system/plan.md` 保持一致。

## Technical Context

### 现有技术栈

- 后端：Python + FastAPI / uvicorn；SQLAlchemy 2.0 async + asyncpg；pytest（`backend/.venv/Scripts/python.exe -m pytest tests/ -q`）。
- 前端：Flutter / Dart；`provider`、`shared_preferences`、`web_socket_channel`（已不再连 WS）、`flutter_markdown`、`flutter_tts`、`package_info_plus`、`path_provider`。**无 Node 工具链。**
- 构建：APK universal release；Flutter Web 静态；`scripts/serve_frontend.py` 本地无缓存托管。

### 决定架构走向的关键事实（已核实）

1. **App 已全本地化**：`frontend/lib/services/api_client.dart` 把 `/api/*` 全部交给 `frontend/lib/offline/local_router.dart` 本机分发（按路径首段 switch：routes / chunks / guide / quiz / mastery / recommendation / review / motivation / analytics / dialogue / sync / profile / llm-config / badges / auth）。
2. **后端学习域路由是 legacy**：全部在 `backend/api/legacy/`，仅在 `LEGACY_ROUTERS=1` 或测试（`backend/conftest.py`）时挂载；运行中的服务只挂 `/api/tts/speak`。因此**本功能的用户可用性不依赖后端**。
3. **离线资产是单一事实来源**：`frontend/assets/offline/`（24MB）含 `meta.json`、`knowledge.json`、`chunks_index.json`、`chunks/w*.json`、`sections/`、`work_sections.json`、`quiz.json`、`manifest.json`；由 `scripts/export_offline_assets.py` 生成，`backend/tests/test_d114_offline_assets_fresh.py` 做指纹门禁。
4. **笔记已存在**：`frontend/lib/screens/work_reader_screen.dart::_Highlight`（字段 `p`（页）/`i`（段）/`s`/`e`/`c`/`l`/`n`/`t`），按著作名分 key 持久化（键名登记于 `frontend/lib/offline/local_store_keys.dart`，迁移在 `data_compat.dart`）。
5. **知识点依赖图 ≠ 概念关系图**：`backend/content/knowledge_graph.py` 只有 12 个知识点的 `KNOWLEDGE_NODES` + `PREREQUISITES`（学习顺序 DAG）；概念本体在 `backend/content/theses_concepts.py::CONCEPTS`（id/name/canonical_definition/source_id/authority_score…）；术语与谬误在 `backend/content/concept_keywords.py::CONCEPT_KEYWORDS`。三者都不含概念间关系边。
6. **著作元数据无年代**：`backend/services/content_provider.py::works_meta()` 返回 `work/author/chunk_count/first_chunk_id/is_book`，无年份字段。
7. **打卡底座已存在**：`backend/services/motivation_service.py::_estimate_streak`（东八区分桶已修）+ `motivation_state()` 的 `streak_days`；勋章在 `badge_service`。**不得新造第二套连续天数。**
8. **主观题评分底座已存在**：`quiz_service._prescreen_subjective` / `_grade_subjective` / `_grade_application`、`core/grading/rubric.py::build_rubric_card`、`core/verify/triple_check.py::TripleCheck`；前端复刻在 `frontend/lib/offline/local_quiz.dart`。
9. **检索层是规则召回**：`backend/core/rag/retriever.py` + `concept_dict.py` + `filter.py`（pgvector 已移除）。字面全文检索是缺口。
10. **分片字段**：`id / layer / source / source_location / paragraph_id / text / orthodoxy_tag / authority_score / logical_type / concept_mentions / book_author / is_primary_text`（22330 片）。

### 复用与新增一览

| 能力 | 复用的既有设施 | 新增 |
|---|---|---|
| US1 笔记 | `_Highlight`、`LocalStoreKeys`、`data_compat`、`chunks_index` | 段落级稳定锚 `chunkId` 字段、笔记全局索引 key、`NotesOverviewScreen`、导出服务 |
| US2 概念图谱 | `theses_concepts.CONCEPTS`、`concept_keywords`、`chunks/w*.json` 定位 | `content/concept_graph.py`（概念+关系边）、`concept_graph_service`、`local_concept_graph.dart`、`ConceptGraphScreen`（自绘力导向） |
| US3 计划打卡 | `routes.py::SECTIONS`、`_estimate_streak`、`badge_service`、`LocalDb.progress/mastery` | `content/learning_plans.py`、`local_plan.dart`、`LearningPlanScreen`、模板入离线资产 |
| US4 时间线 | `works_meta()`、`routes.py` | `content/works_timeline.py`、`works_timeline.json`、`local_timeline.dart`、`TimelineScreen` |
| US5 搜索 | `chunks_index.json`、`chunks/w*.json`、`is_primary_text` | `build_search_index()`、`search_index.json`、`local_search.dart`、`SearchScreen` |
| US6 写作 | `_grade_application`/`_grade_subjective`/`rubric`/`triple_check`、`local_quiz.dart`、`local_guard.dart` | `content/writing_prompts.py`、`writing_service`、`writing_prompts.json`、`local_writing.dart`、`WritingScreen` |

## Constitution Check

项目本地无 `.specify/memory/constitution.md`，以项目既有红线与工程门禁为准（非协商项）：

| 门槛 | 本计划如何满足 | 结论 |
|---|---|---|
| 单机离线可用（FR-17） | 六项能力均在 `local_router.dart` 内实现本地分发；数据走 `assets/offline/`；智能能力走 Dart 复刻 | ✅ |
| 内容红线：不伪造原文；导读≠正文；批判对象标 `【批判对象·非借鉴】` | 概念关系带依据出处；写作题库沿用地题库标注规范；搜索只返回原文分片 | ✅ |
| 读者可见文案不含内部路径/id/开发术语 | 复用 `export_offline_assets.py::assert_reader_copy_clean` 与 `_jargon_hits` 扫描新文案 | ✅ |
| 不承诺产品没有的能力 | 全文搜索上线**必须**同步移除 README「无全文搜索」表述（FR-13/SC-13） | ✅（列为显式任务） |
| 前端底栏高度不随功能开关变化 | 新增页面均为独立路由页，不改底栏 | ✅ |
| 后端测试全绿 | 每个 US 含后端测试任务（US1 例外：笔记是纯本机用户数据，按 contracts/api.md §6 不设服务端端点，因此只有前端测试） | ✅ |
| 前端测试 + analyze 全绿 | 每个 US 含前端测试任务 | ✅ |
| 离线资产指纹门禁 | 每个改动内容层的 US 都含「重跑导出 + 过 `test_d114`」任务 | ✅ |
| 窄屏/大字号门禁（D219 模式） | 5 个新增页面全部纳入 `d219_responsive_screens_test.dart` 扩展（用两次 `pump(400ms)`，禁 `pumpAndSettle`） | ✅ |
| dart 文件不带 BOM、不用 `Set-Content -Encoding UTF8` | 写入方式约束（见 tasks 收尾任务） | ✅ |
| 不新增第三方在线 SDK | 图谱自绘、搜索自建索引、判分 Dart 复刻 | ✅ |

**Gate 结论**：无违规，无需豁免说明。

## Phase 0：Research（摘要）

完整记录见 [research.md](research.md)。核心决策速览：

- **D1 双实现模式**：每个 US 都同时产出「后端服务/内容层（供测试与未来服务端模式）」与「前端本地实现（真实生效路径）」，与 spec 001 勋章系统的做法一致。
- **D2 笔记锚点**：以 `chunkId`（段落级）为稳定锚，`page/para` 退化为显示与旧数据回退；旧数据迁移用 `work + para` 回查 `chunks_index.json`。
- **D3 概念图谱分离**：新建 `concept_graph.py`，与 `knowledge_graph.py` 不混用；关系边必须带 `source`（依据出处），无出处不入库。
- **D4 图谱渲染**：Flutter `CustomPainter` 自绘力导向（斥力+引力+阻尼），不引入图库。
- **D5 年代元数据**：`works_timeline.py` 带 `year_precision`（exact/approx/decade），前端按精度显示「约」。
- **D6 计划与打卡同源**：计划打卡直接复用 `_estimate_streak` 的时间分桶口径，前端用同一函数（Dart 复刻）计算，禁止第二套。
- **D7 搜索索引**：构建期 1-gram + 2-gram 倒排，term → 分片 id 列表；查询拆 2-gram 取交集/并集，按命中数 + `concept_mentions` 排序；超预算降级为仅 `is_primary_text=true`。
- **D8 写作批改单一口径**：`writing_service` 直接调用既有 `_grade_application`/`_grade_subjective` 与 `triple_check`，不写第二套 rubric。
- **D9 断网批改诚实标识**：Dart 复刻 `_prescreen_subjective` 启发式，UI 强制显示「本机引擎批改」。
- **D10 离线资产新增文件**：`knowledge.json` 增 `concept_graph` 键；新增 `works_timeline.json`、`search_index.json`、`writing_prompts.json`；计划模板并入 `meta.json`（或 `sections/` 同级新文件），全部纳入 manifest 指纹。

## Phase 1：Data Model 与 Contracts

- 实体与字段见 [data-model.md](data-model.md)。
- REST + 离线资产契约见 [contracts/](contracts/)：
  - [contracts/api.md](contracts/api.md) —— 5 组新增后端端点（concepts / timeline / plans / search / writing）与 `LocalRouter` 对等分发约定（笔记无端点，见其 §6）。
  - [contracts/offline-assets.md](contracts/offline-assets.md) —— 4 个新增/扩展离线资产的结构与指纹要求。
- 验证指南见 [quickstart.md](quickstart.md)。

## 实施阶段与顺序

| 批次 | 内容 | 依赖 | 预计 |
|---|---|---|---|
| 批次一 | US1 笔记增强 → US2 概念图谱 | 无 / 概念内容生产 | S + M-L |
| 批次二 | US3 计划打卡 → US4 时间线 | 年代元数据生产 | M + M |
| 批次三 | US5 全文搜索 → US6 写作训练 | 索引体积实测 / 评分复刻 | M + L |

任务分解见 [tasks.md](tasks.md)。每批次结束时跑一次全量门禁（后端 pytest + 前端 test/analyze + 离线指纹）。

## 风险与缓解

1. **概念关系内容生产**（最高风险）：关系错误会直接误导学习者。缓解：阶段一只做 20 概念 / 40 边，每条必须带依据出处；后端测试强制「边两端存在 + 有 source + DETERMINES 子图无环」。
2. **年代准确性**：229 部逐一核对成本高且易错。缓解：先覆盖三路线相关著作；引入 `year_precision` 三档，不确定就标「约」，绝不伪装确切。
3. **搜索索引体积**：2-gram 全量可能 8–15MB。缓解：先实测；超预算降级正典正文层；台账式记录实测数字，并在对外说明中如实写明范围。
4. **判分口径漂移**：写作若另写一套 rubric，会与主观题产生矛盾结论。缓解：`writing_service` 只做编排、不实现评分；加「同一文本两条路径结果一致」的测试（SC-14）。
5. **笔记迁移丢数据**：这是用户唯一副本的数据。缓解：迁移只补字段不清空；逐字段容错（沿用 `_Highlight.fromJson` 风格）；补全失败降级不丢弃；迁移前写回归测试。
6. **底栏/布局回归**：新增 5 页需纳入 D219 窄屏门禁，避免小屏溢出。
7. **README 承诺一致性**：全文搜索上线后必须更新对外说明，否则构成「承诺产品没有的能力」的反向违规（声称没有实际有的功能，同样误导）。

## 备注

- 项目无 `CLAUDE.md`，spec-kit 的 agent 上下文更新步骤（`<!-- SPECKIT START -->` 区间）跳过；若后续创建该文件，需写入本计划路径。
- 本计划的 2 项早先 `[NEEDS CLARIFICATION]` 已在实现的 spec 澄清会话中收敛（六项全部纳入范围、写作断网批改可接受且必须诚实标识），计划按该结论推进。
