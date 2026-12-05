# Tasks：深度学习能力补全包（learning-growth-suite）

> 基于 [spec.md](spec.md)（US1–US6）、[plan.md](plan.md)、[research.md](research.md)、[data-model.md](data-model.md)、[contracts/api.md](contracts/api.md)、[contracts/offline-assets.md](contracts/offline-assets.md)、[quickstart.md](quickstart.md)。
>
> 测试编号约定：`d221` 笔记 / `d222` 概念图谱 / `d223` 学习计划 / `d224` 时间线 / `d225` 搜索 / `d226` 写作。前端 `frontend/test/d221_*_test.dart`，后端 `backend/tests/test_d221_*.py`。

## Phase 1: Setup（共享地基）

- [x] T001 [P] 在 `frontend/lib/offline/local_store_keys.dart` 新增 4 个键常量：`notesIndex='off_notes_index'`、`plans='off_plans'`、`writingDrafts='off_writing_drafts'`、`writingSubmissions='off_writing_submissions'`，并加入文件末尾的「LocalDb 全部文档键，按 flush 顺序」清单；只新增不改名
- [x] T002 [P] 在 `frontend/lib/offline/local_router.dart::_dispatch` 的 switch 新增 5 个路径段：`concepts`、`timeline`、`plans`、`search`、`writing`，各指向新建的占位处理器（返回 `LocalApiException('功能尚未启用')`），保证路径分发不落到 default 的「未知接口」
- [x] T003 [P] 在 `backend/api/legacy/__init__.py` 的 `_LEGACY_ROUTERS` 注册 5 个新三元组（`concept_routes` → `/api/concepts`、`timeline_routes` → `/api/timeline`、`plan_routes` → `/api/plans`、`search_routes` → `/api/search`、`writing_routes` → `/api/writing`），并新建这 5 个路由文件骨架（空 `APIRouter`）
- [x] T004 [P] 在 `scripts/export_offline_assets.py` 顶部固定新增资产名常量（`works_timeline.json`、`search_index.json`、`writing_prompts.json`）与 `plan_templates` 键名，供后续 build 函数与指纹共用；不改动既有资产路径

## Phase 2: Foundational（阻塞型前置）

- [x] T005 [P] 在 `frontend/lib/offline/offline_content.dart` 新增 4 个懒加载访问器：`conceptGraph()`（取 `knowledge.json` 的 `concept_graph`）、`worksTimeline()`、`searchIndex()`、`writingPrompts()`；文件缺失时返回空结构并置 `available=false`，不得抛异常（保证老资产也能启动）
- [x] T006 [P] 在 `scripts/export_offline_assets.py` 扩展 `content_fingerprint()` 的输入：追加 `concept_graph` 摘要、`works_timeline`、`search_index` 摘要、`writing_prompts`、`plan_templates`，确保「内容改了但指纹不变」不可能发生
- [x] T007 [P] 在 `scripts/export_offline_assets.py` 扩展 `assert_reader_copy_clean()` 的扫描范围到新资产字段（`concept_graph.relations[].note/definition`、`works_timeline.works[].summary`、`eras[].evolution_note`、`writing_prompts.prompts[].claim/requirement/reference_points`），复用既有 `_jargon_hits` 判定
- [x] T008 [P] 在 `backend/tests/test_d114_offline_assets_fresh.py` 增加新资产的存在性、内容一致性、体积预算断言（预算见 contracts/offline-assets.md §8）；老资产断言保持不变

## Phase 3: US1 —— 笔记跨著作汇总、导出与原文精确关联（P1）

**目标**：笔记以段落级稳定锚关联原文；可在「我的笔记」跨著作汇总、搜索、跳转；可导出 Markdown；旧数据零丢失。
**独立测试标准**：场景 1、场景 2（quickstart）全通过；旧笔记迁移后条数不变。

- [x] T009 [P] [US1] 在 `frontend/lib/screens/work_reader_screen.dart` 扩展 `_Highlight`：新增 `chunkId`（JSON 键 `k`）、`work`（`w`）、`anchorMissing`（`am`），`toJson`/`fromJson` 逐字段容错（缺字段不得抛异常），并保留既有 `p/i/s/e/c/l/n/t` 语义
- [x] T010 [US1] 在 `work_reader_screen.dart::_annotateSelection()` 保存时写入 `chunkId`（从当前页分片映射取，复用 `offline_content` 的 `_chunkById`/按段落索引）与 `work`；取不到分片时置 `anchorMissing=true` 而非放弃保存
- [x] T011 [P] [US1] 新建 `frontend/lib/offline/local_notes.dart`：提供 `allNotes()`（跨著作汇总，按著作分组、组内时间倒序）、`searchNotes(q)`、`groupIdList()`、`updateIndexOnWrite(work, delta)`、`updateIndexOnDelete(work, delta)`；读 `LocalStoreKeys.notesIndex` + 各著作既有 key，禁止遍历 229 个可能 key
- [x] T012 [US1] 在 `frontend/lib/offline/data_compat.dart` 增加笔记锚点迁移：版本标记幂等；缺 `k` 且 `i != null` 时用 `work + para` 反查 `chunks_index.json` 补全并回写；反查失败置 `anchorMissing=true` 并保留条目；迁移前后条数必须相等（断言）
- [x] T013 [US1] 在 `work_reader_screen.dart` 的笔记增删入口接 T011 的索引维护（写入 +1、删除 -1、归零删条目），保证索引与实际数据一致
- [x] T014 [P] [US1] 新建 `frontend/lib/services/notes_export.dart`：`NotesExportService.exportMarkdown(notes, scope)` 生成 Markdown（著作名 + 段落定位 + 划线原文 + 备注 + 标签，空项省略），经既有 `share_plus` 分享；文案不得含 chunk id/内部路径
- [x] T015 [US1] 新建 `frontend/lib/screens/notes_overview_screen.dart`：分组列表、笔记文本搜索、按著作/标签筛选、点击跳回阅读器对应段落（`anchorMissing` 时按 `page` 降级并提示「定位不可用」）、导出入口（全部/选中）
- [x] T016 [US1] 在首页或功能中心接入「我的笔记」入口（从首页 ≤2 次点击可达，SC-02），并在阅读器「目录·书签·笔记」面板加「查看全部我的笔记」跳转
- [x] T017 [P] [US1] 前端测试 `frontend/test/d221_notes_test.dart`：`chunkId` 正确落盘、旧数据迁移补全、迁移失败保留并降级、跨著作汇总计数与排序、Markdown 导出四要素齐全、条数与选中一致
- [x] T018 [US1] 按 quickstart 场景 1、场景 2 手工验证并修复；确认迁移前后条数守恒

## Phase 4: US2 —— 概念知识图谱可视化（P1）

**目标**：概念之间的思想关系可见、可点、可追溯出处；离线自绘；与知识点依赖图彻底分离。
**独立测试标准**：场景 3、场景 4 全通过；关系边依据出处覆盖率 100%。

- [x] T019 [P] [US2] 新建 `backend/content/concept_graph.py`：`CATEGORIES`、`RELATION_TYPES`、`CONCEPTS`（≥20，字段见 data-model 实体 4，定义取自 `theses_concepts.CONCEPTS`/提纲原文，不自行杜撰）、`CONCEPT_RELATIONS`（≥40，每条含 `source` 依据出处）；提供 `concepts()`、`relations()`、`get_concept(name)`、`neighbors(name)`、`subgraph(names)`
- [x] T020 [P] [US2] 新建 `backend/services/concept_graph_service.py`：`graph()`、`detail(name)`、`search(q)`，纯读无副作用；缺概念时抛可读错误（由路由转 404）
- [x] T021 [US2] 实现 `backend/api/legacy/concept_routes.py`：`GET /api/concepts/graph`、`GET /api/concepts/detail`、`GET /api/concepts/search`（结构严格按 contracts/api.md §1）
- [x] T022 [US2] 在 `scripts/export_offline_assets.py::build_knowledge()` 的 payload 追加 `"concept_graph"` 键（不动其他键、不重排）；导出时断言「边两端存在」「`source` 非空且可解析」「概念数 ≥20、边数 ≥40」，不满足则构建失败
- [x] T023 [P] [US2] 新建 `frontend/lib/offline/local_concept_graph.dart`：从 `offline_content.conceptGraph()` 读取，提供 `graph()`/`detail(name)`/`search(q)`；与 contracts 结构一致
- [x] T024 [US2] 在 `frontend/lib/offline/local_router.dart` 的 `concepts` 分支接 T023（graph / detail / search 三个子路径）
- [x] T025 [P] [US2] 新建 `frontend/lib/widgets/force_graph.dart`：纯 Dart 力导向 Layout（斥力 + 边引力 + 阻尼 + 每帧积分）、`CustomPainter` 绘制（节点按 category 配色；边按 relation_type 映射线型/颜色/箭头）、手势拖拽与缩放、节点点击回调；节点 ≤100 时无掉帧
- [x] T026 [US2] 新建 `frontend/lib/screens/concept_graph_screen.dart`：图谱视图 + 图例（关系类型说明）+ 概念搜索聚焦 + 详情卡（定义/类别/立场层级/关联概念含关系类型文案/依据出处/「在原著中查看」跳阅读器）；窄屏与大字号不溢出
- [x] T027 [US2] 接入入口：阅读器选区面板加「查看概念图谱」、导读页与功能中心加「概念图谱」入口
- [x] T028 [P] [US2] 后端测试 `backend/tests/test_d222_concept_graph.py`：引用完整性（边两端存在）、`source` 非空可解析、`determines` 子图无环、覆盖度门槛（≥20/≥40）、`detail`/`search` 正常与 404 分支
- [x] T029 [P] [US2] 前端测试 `frontend/test/d222_concept_graph_test.dart`：图谱渲染无异常、点击节点出详情、搜索聚焦、力导向布局不溢出（两次 `pump(400ms)`，禁 `pumpAndSettle`）、空资产降级不崩
- [x] T030 [US2] 按 quickstart 场景 3、场景 4 手工验证并修复（含详情卡跳转落点正确）

## Phase 5: US3 —— 学习计划与持续打卡（P2）

**目标**：可选模板创建有期限的计划、逐日打卡、进度随章节完成自动推进、与既有 streak/复习联动且口径唯一。
**独立测试标准**：场景 6、场景 7 全通过；SC-09 口径一致。

- [x] T031 [P] [US3] 新建 `backend/content/learning_plans.py::PLAN_TEMPLATES`（≥3 个模板，周次划分引用既有 `SECTIONS` 章节 id，`route_id` 引用既有 `ROUTES`），提供 `templates()`、`get_template(id)`
- [x] T032 [P] [US3] 新建 `backend/services/learning_plan_service.py`：`create`（含 `active_exists` 冲突语义）、`current`（含 `progress`：overall/week/weeksLeft/streakDays/checkedInToday/reviewDueCount）、`check_in`（同日幂等，复用 `motivation_service._estimate_streak` 的日期分桶）、`section_done`（幂等）、`set_status`（状态机与终态约束）；只允许一个 active
- [x] T033 [US3] 实现 `backend/api/legacy/plan_routes.py`：`GET /templates`、`POST /create`（409 语义）、`GET /current`、`POST /checkin`、`POST /section-done`、`POST /status`（按 contracts/api.md §3）
- [x] T034 [US3] 在 `scripts/export_offline_assets.py::build_meta()` 追加 `plan_templates` 键；导出时断言「章节 id 存在于 `SECTIONS`」「`route_id` 若填必须存在」「每模板 ≥1 周且每周 ≥1 章节」
- [x] T035 [P] [US3] 新建 `frontend/lib/offline/local_plan.dart`：计划实例 CRUD（`LocalStoreKeys.plans`）、状态机（active/paused/completed/abandoned）、打卡与 `_estimate_streak` 的 Dart 同口径复刻（日期分桶用东八区）、`progress` 计算（overall/week/weeksLeft/reviewDueCount 取自既有复习数据源）
- [x] T036 [US3] 在 `frontend/lib/offline/local_router.dart` 的 `plans` 分支接 T035（templates/create/current/checkin/section-done/status），响应结构与 contracts 一致
- [x] T037 [US3] 新建 `frontend/lib/screens/learning_plan_screen.dart`：模板选择 → 创建（≤3 步）→ 计划详情（本周任务、整体/本周进度条、剩余周、打卡按钮与连续天数）、「今日到期复习 N 项」入口、暂停/恢复/放弃
- [x] T038 [US3] 实现章节完成联动：在 `frontend/lib/offline/local_quiz.dart` 章节测验通过处调用 `plans/section-done`（后端对应 `backend/services/quiz_service.py::submit_test` 完成处调 `learning_plan_service.section_done`）
- [x] T039 [US3] 接入入口：首页与学情页加「学习计划」入口；无计划时显示引导空态
- [x] T040 [P] [US3] 后端测试 `backend/tests/test_d223_learning_plan.py`：模板合法性、创建/冲突（409）、周次推进、打卡幂等、断日归零、章节联动、进度计算、状态机与终态
- [x] T041 [P] [US3] 前端测试 `frontend/test/d223_learning_plan_test.dart`：详情渲染、打卡幂等、**streak 用例表与 Python 侧同表对照**（同日多次=1/跨日+1/断日归零/跨零点东八区）、章节联动推进、窄屏不溢出
- [x] T042 [US3] 按 quickstart 场景 6、场景 7 手工验证并修复

## Phase 6: US4 —— 原著时间线与思想史脉络（P2）

**目标**：229 部按年代可浏览（阶段一 ≥30 部），分期带演变说明，年代不确定如实标注。
**独立测试标准**：场景 5 全通过；分期无空缺无重叠。

- [x] T043 [P] [US4] 新建 `backend/content/works_timeline.py`：`ERA_BANDS`（区间无空缺无重叠、每段带 `evolution_note`）、`WORKS_TIMELINE`（阶段一 ≥30 部，含 `year_start/year_end/year_precision/era_id/kind/summary`）、`EVENTS_TIMELINE`（历史事件 + 关联著作）；提供 `eras()`、`works()`、`events()`、`for_work(work)`
- [x] T044 [US4] 实现 `backend/api/legacy/timeline_routes.py`：`GET /api/timeline/works`、`GET /api/timeline/events`（按 contracts/api.md §2）
- [x] T045 [US4] 在 `scripts/export_offline_assets.py` 新增 `build_works_timeline()` 生成 `works_timeline.json`；导出时断言「每条 `work` 存在于 `works_meta()`」「eras 覆盖无空缺无重叠」「覆盖率 ≥30（低于则告警不阻断）」
- [x] T046 [P] [US4] 新建 `frontend/lib/offline/local_timeline.dart`：读 `offline_content.worksTimeline()`，提供 `eras()`/`works()`/`events()`、按分期分组与排序（`unknown` 归入「年代待考」分区）
- [x] T047 [US4] 在 `frontend/lib/offline/local_router.dart` 的 `timeline` 分支接 T046（works / events）
- [x] T048 [US4] 新建 `frontend/lib/screens/timeline_screen.dart`：横向年份时间轴（可滚动）、分期分区与配色、分期演变说明、著作节点（精度文案：exact「1848 年」/approx「约 1848 年」/decade「1840 年代」/unknown「年代待考」）、事件标注与交叉查看、详情卡与「去阅读」跳转
- [x] T049 [US4] 接入入口：书单页与首页加「思想史时间线」入口
- [x] T050 [US4] 分期补全至 229 部（可与 T043 合并迭代；完成时把导出门槛由告警改为阻断）
- [x] T051 [P] [US4] 后端测试 `backend/tests/test_d224_works_timeline.py`：`work` 引用完整性、覆盖率门槛、年份单调性（同作者起止年不矛盾）、eras 无空缺无重叠、`unknown` 不出现在按年排序序列
- [x] T052 [P] [US4] 前端测试 `frontend/test/d224_timeline_test.dart`：渲染无异常、精度文案四档正确、点击跳阅读器、窄屏横向滚动不溢出
- [x] T053 [US4] 按 quickstart 场景 5 手工验证并修复

## Phase 7: US5 —— 全文搜索（P3）

**目标**：离线字面检索全部原著正文的全部出处，带出处与高亮，范围如实告知。
**独立测试标准**：场景 8、场景 9、场景 15 全通过。

- [x] T054 [US5] 在 `scripts/export_offline_assets.py` 新增 `build_search_index()`：1-gram + 2-gram 倒排（`postings`）+ `meta`（chunk → work/section/para/is_primary）→ `search_index.json`；提供 `--search-scope=all_text|primary_text_only` 参数支持降级重建；导出时断言「postings 的 chunk_id ⊆ meta 键集」「meta 键数 == 参与索引分片数」
- [x] T055 [US5] 实测索引体积与内存增量，回填 `research.md` 附录与 `quickstart.md` 表格；若 gzip >12MB 或内存增量 >40MB，改用 `primary_text_only` 重建并把 `scope` 写入资产与对外说明
- [x] T056 [P] [US5] 新建 `frontend/lib/offline/local_search.dart`：索引懒加载（可报告进度）、查询串拆 1/2-gram、命中聚合、排序（2-gram 命中数 × 权重 + 术语命中 + 频次）、`snippet` 生成与 `hitSpans`、按著作筛选、`limit/offset`
- [x] T057 [US5] 在 `frontend/lib/offline/local_router.dart` 的 `search` 分支接 T056（`/search` 与 `/search/status`），响应含 `scope` 且与实际一致；同时实现 `backend/api/legacy/search_routes.py`（`GET /api/search`、`GET /api/search/status`，结构严格按 contracts/api.md §4）
- [x] T058 [US5] 新建 `frontend/lib/screens/search_screen.dart`：搜索框、结果列表（著作/章节/段落 + 高亮上下文）、按著作筛选、排序、空态「没有找到」、首次加载进度提示、页脚展示检索范围（摘自 `scope`）
- [x] T059 [US5] 接入入口：书单页与阅读器顶部加搜索入口
- [x] T060 [US5] 更新 `README.md` 与「关于」页功能说明：移除「无全文搜索」表述，改为如实描述检索范围（SC-13）；同步检查 `frontend/lib/config/changelog.dart` 的相关表述
- [x] T061 [P] [US5] 后端测试 `backend/tests/test_d225_search_index.py`：索引覆盖率、postings 引用完整性、给定词的召回正确（与人工核对集合一致）、排序合理性、空查询与超长查询边界、`scope` 与选集一致
- [x] T062 [P] [US5] 前端测试 `frontend/test/d225_search_test.dart`：结果渲染与高亮、跳转落点含检索词、空结果空态、按著作筛选、索引未就绪时的加载态
- [x] T063 [US5] 按 quickstart 场景 8、场景 9 手工验证并修复

## Phase 8: US6 —— 写作与论证训练（P3）

**目标**：成段论证可提交并得到与主观题同口径的三维评分 + 立场校验；断网本机批改且诚实标识。
**独立测试标准**：场景 10、场景 11、场景 12 全通过；SC-14 口径一致性。

- [x] T064 [P] [US6] 新建 `backend/content/writing_prompts.py::WRITING_PROMPTS`（≥15 题，字段见 data-model 实体 15；`node_ids` 复用 `concept_keywords.CONCEPT_KEYWORDS`；批判对象以 `【批判对象·非借鉴】` 开头），提供 `prompts()`、`get_prompt(id)`
- [x] T065 [P] [US6] 新建 `backend/services/writing_service.py`：`submit()` 依次编排 `_prescreen_subjective` → `_grade_application`/`_grade_subjective` → `TripleCheck` → `build_rubric_card`，**不实现任何评分逻辑**；`history()`、`save_draft()`、`get_draft()`
- [x] T066 [US6] 实现 `backend/api/legacy/writing_routes.py`：`GET /prompts`、`POST /submit`、`GET /history`、`POST|GET /draft`（按 contracts/api.md §5）
- [x] T067 [US6] 在 `scripts/export_offline_assets.py` 新增 `build_writing_prompts()` 生成 `writing_prompts.json`；导出断言「≥15 题」「权重和 ≈1」「`node_ids` 存在」「`critique_objects` 以规定标记开头」「`min_chars ≥ 100`」
- [x] T068 [P] [US6] 新建 `frontend/lib/offline/local_writing.dart`：读 `writingPrompts()`；草稿与历史存 `LocalStoreKeys.writingDrafts/writingSubmissions`；提交评分复刻 `local_quiz.dart` 路径（启发式预分 + 三维 + `local_guard` 立场校验 + 参考要点对照），`engine='local'`
- [x] T069 [US6] 在 `frontend/lib/offline/local_router.dart` 的 `writing` 分支接 T068（prompts/submit/history/draft）
- [x] T070 [US6] 新建 `frontend/lib/screens/writing_screen.dart`：题目列表 → 作答（字数统计、草稿自动保存）→ 提交 → 评分回显（三维 + 立场校验 + 改进建议 + 参考要点对照，复用 `quiz_review_card.dart` 样式）→ 历史版本列表与对比；`engine='local'` 时**强制**显示「本机引擎批改」标识与精度提示
- [x] T071 [US6] 接入入口：功能中心加「写作训练」入口；补全后检查首页功能中心布局在窄屏下不回退
- [x] T072 [P] [US6] 后端测试 `backend/tests/test_d226_writing.py`：提交评分结构、立场校验（偏移样本 `passed=false`）、权重与维度与主观题一致（**同文本两路径对照**，SC-14）、字数不足仍接受、题库合法性、断网路径响应 ≤1 秒（SC-15）
- [x] T073 [P] [US6] 前端测试 `frontend/test/d226_writing_test.dart`：提交与回显、`engine=local` 标识必现（缺失即失败，SC-16）、草稿持久化、历史版本有序、窄屏不溢出
- [x] T074 [US6] 按 quickstart 场景 10、场景 11、场景 12 手工验证并修复

## Phase 9: Polish（收尾与横切）

- [x] T075 扩展 `frontend/test/d219_responsive_screens_test.dart`：页面清单由 17 页扩到 23 页（新增 6 页：「我的笔记」「概念图谱」「思想史时间线」「学习计划」「写作训练」「全文搜索」），4 种组合断言 `takeException()` 为空；保持两次 `pump(400ms)`、禁用 `pumpAndSettle`
- [x] T076 全量回归：`backend/.venv/Scripts/python.exe -m pytest tests/ -q` 全绿；`flutter test` 全绿；`flutter analyze lib test` 零问题
- [x] T077 离线资产最终验收：重跑 `scripts/export_offline_assets.py`，过 `test_d114_offline_assets_fresh.py`；记录新增资产实测体积并回填 `contracts/offline-assets.md §8` 与 `research.md` 附录
- [x] T078 传输层字段一致性检查：逐个新增端点比对 `backend/api/legacy/*_routes.py` 与 `frontend/lib/offline/local_*.dart` 的返回键集合，全部为 `snake_case` 且键集完全相同（差异即缺陷）
- [x] T079 文案诚实性终检：`assert_reader_copy_clean` 覆盖全部新资产通过；README/关于页/更新说明中不存在「承诺没有的功能」与「否认已有的功能」两类表述
- [x] T080 版本发布准备：bump `frontend/pubspec.yaml` 与 `frontend/lib/config/app_meta.dart`（过 `version_sync_test` 门禁），在 `changelog.dart` 补读者可见的更新条目（不得含内部术语）
- [x] T081 按 quickstart 场景 13、场景 14 做离线可用性与既有体验不退化终检
- [x] T082 回写 spec：把 `research.md` 附录实测数字、实际交付的概念/著作覆盖率回填 spec 的 Success Criteria 相关条目，并关闭 `checklists/requirements.md` 中受影响项

## 依赖与执行顺序

```
Phase 1 (T001–T004)  ─┬─> Phase 3 US1 (T009–T018)  ──┐
                      ├─> Phase 4 US2 (T019–T030)  ──┤
Phase 2 (T005–T008)  ─┼─> Phase 5 US3 (T031–T042)  ──┼─> Phase 9 Polish (T075–T081)
                      ├─> Phase 6 US4 (T043–T053)  ──┤
                      ├─> Phase 7 US5 (T054–T063)  ──┤
                      └─> Phase 8 US6 (T064–T074)  ──┘
```

- Phase 1 与 Phase 2 必须先完成（T002 的路由分发骨架、T005 的资产访问器是所有 US 的地基）。
- US1 与 US2 互相独立，可并行（不同文件、不同资产键）。
- US3 依赖 Phase 1/2，与 US1/US2 无文件冲突，可并行。
- US4 与 US3 共享「章节/著作引用」，但数据文件不同，可并行。
- US5 与 US6 独立；US6 依赖既有评分体系（已存在），不依赖 US5。
- **T055（体积实测）是 US5 的决策闸门**：未实测不得进入 T056 之后的实现收尾。

## 并行执行示例

**US1 + US2 并行（两名开发者）**

```
开发者 A：T009 → T010 → T011 → T012 → T013 → T014 → T015 → T016 → T017 → T018
开发者 B：T019 → T020 → T021 → T022 → T023 → T024 → T025 → T026 → T027 → T028 → T029 → T030
```
两者只共享 T001/T005（已完成），文件与资产键无交集。

**US5 内部并行**

```
先做：T054（生成索引）
并列：T055（实测，等待 T054 产出）
随后并行：(T056 前端索引) ∥ (T061 后端测试) ∥ (T060 文档更新)
最后串行：T057 → T058 → T059 → T062 → T063
```

## 独立测试标准（每个 US 可单独验收）

| US | 独立验收方式 | 覆盖的 SC |
|---|---|---|
| US1 | quickstart 场景 1 + 场景 2；`flutter test d221` | SC-01/02/03 |
| US2 | quickstart 场景 3 + 场景 4；`pytest d222` + `flutter test d222` | SC-04/05 |
| US3 | quickstart 场景 6 + 场景 7；`pytest d223` + `flutter test d223` | SC-08/09/10 |
| US4 | quickstart 场景 5；`pytest d224` + `flutter test d224` | SC-06/07 |
| US5 | quickstart 场景 8/9/15；`pytest d225` + `flutter test d225` | SC-11/12/13 |
| US6 | quickstart 场景 10/11/12；`pytest d226` + `flutter test d226` | SC-14/15/16 |

## MVP 范围

**最小可用增量 = US1（T009–T018）**：笔记增强无需新增内容生产、无需新增离线资产、不引入任何新依赖，且直接补上「写了找不回」的真实痛点。可单独发版。

**第二批 = US2（T019–T030）**：定位核心能力，但需概念内容生产（人工），因此单独作为第二批交付。

**建议不要一次并行开工全部六个 US**：US4/US5/US6 都包含大量人工内容生产（年代、题库）或性能实测闸门，与代码工作量不成比例。

## 格式校验

- 全部任务以 `- [x] T0NN` 开头。
- `[P]` 仅标在「不同文件、无未完成依赖」的任务上（如 T019/T020 并行、T009/T011 并行）。
- 用户故事阶段任务均带 `[US1]`–`[US6]` 标签；Phase 1/2/9 不带。
- 每条任务均含明确文件路径或明确产出物。
