# 接口契约：深度学习能力补全包

> **双实现约定**：以下每个端点都必须存在两份实现，响应结构完全一致：
> ①后端 `backend/api/legacy/<name>_routes.py`（默认不挂载，`LEGACY_ROUTERS=1` 或 pytest 时启用）；
> ②前端 `frontend/lib/offline/local_<name>.dart`，由 `local_router.dart::_dispatch` 按路径首段分发（**App 实际走这条**）。
> 任何一侧缺失或结构不一致，视为该 US 未完成。

通用约定：

- **字段命名一律 `snake_case`**（与既有 `motivation_service`、`badge_routes` 等返回一致；前端 `local_*` 侧也照抄同一份 JSON 结构，不在传输层做驼峰转换）。
- 用户标识：`user_id`，缺省 `demo_user`（与既有端点一致）。
- 错误：`{"detail": "<读者可见文案>"}`；本机实现抛 `LocalApiException`（沿用既有类型）。
- 时间：日期一律东八区 `yyyy-MM-dd`；时间戳毫秒。
- 读者可见文案不得含内部路径、chunk id、开发术语（复用 `assert_reader_copy_clean` 的同口径检查）。

---

## 1. 概念图谱（US2） —— 新增路径段 `concepts`

### GET `/api/concepts/graph`

返回完整概念图谱（前端首次进入加载）。

```json
{
  "concepts": [
    {"id": "C-实践", "name": "实践", "definition": "...", "category": "认识论", "camp": "primary", "authority_score": 1.0}
  ],
  "relations": [
    {"from": "C-实践", "to": "C-认识", "type": "determines", "note": "实践决定认识", "source": "chunk_id_or_thesis_id"}
  ],
  "categories": ["唯物论", "辩证法", "认识论", "历史观", "政治经济学", "科学社会主义"],
  "relation_types": [
    {"type": "determines", "label": "决定/派生"},
    {"type": "opposes", "label": "对立/批判"},
    {"type": "equivalent", "label": "等价/同义"},
    {"type": "form_of", "label": "从属/形式"},
    {"type": "derives", "label": "源出"}
  ]
}
```

### GET `/api/concepts/detail?name=<概念名>`

有「常见误解」数据的 20 个高频概念会在 `concept` 里多一个 `misconceptions`
（`wrong` 误解话术 / `why` 一句话纠正 / `chunk_id` + `quote` 原著原话）；
其余概念**不带这个键**（不返回空壳）。`quote` 必须能在 `chunk_id` 指向的分片正文里逐字找到。

```json
{
  "concept": {"id": "C-生产力", "name": "生产力", "definition": "...", "category": "历史观", "camp": "primary", "authority_score": 1.0},
  "neighbors": [
    {"id": "C-生产关系", "name": "生产关系", "type": "determines", "label": "决定/派生", "note": "...", "source": "..."}
  ],
  "sources": [
    {"chunk_id": "...", "quote": "...", "locator": {"work": "...", "section": "...", "para": 3}}
  ]
}
```

`404` 时 `{"detail": "未找到该概念"}`。

### GET `/api/concepts/search?q=<关键词>`

```json
{"items": [{"id": "C-实践", "name": "实践", "category": "认识论"}]}
```

匹配规则：概念名精确 > 前缀 > 包含；空 `q` 返回空列表（不报错）。

---

## 2. 原著时间线（US4） —— 新增路径段 `timeline`

### GET `/api/timeline/works`

```json
{
  "eras": [
    {"id": "era_1840s", "label": "1840s 马克思恩格斯", "year_from": 1840, "year_to": 1849,
     "evolution_note": "...", "color_key": "ochre"}
  ],
  "works": [
    {"work": "共产党宣言", "author": "马克思、恩格斯", "year_start": 1848, "year_end": 1848,
     "precision": "exact", "era_id": "era_1840s", "kind": "文章", "summary": "..."}
  ],
  "events": [
    {"id": "ev_cm1848", "year": 1848, "title": "《共产党宣言》发表", "description": "...", "related_works": ["共产党宣言"]}
  ],
  "unknown_era_count": 0
}
```

`precision != "exact"` 时前端必须按精度显示（`approx` →「约 1848 年」，`decade` →「1840 年代」，`unknown` →「年代待考」）。

### GET `/api/timeline/events`

同上 `events` 数组单独取（事件详情/交叉查看用）。

---

## 3. 学习计划（US3） —— 新增路径段 `plans`

### GET `/api/plans/templates`

```json
{"items": [{"id": "tpl_capital_v1_4w", "title": "《资本论》第一卷 4 周精读", "route_id": "route_B", "est_duration": "约 4 周", "weeks": [["sec_B_00", "sec_B_06"], ["sec_B_01"]]}]}
```

### POST `/api/plans/create`

请求：`{"user_id": "demo_user", "template_id": "tpl_capital_v1_4w", "start_date": "2026-12-05", "replace_active": false}`

```json
{"plan": {"plan_id": "...", "template_id": "...", "title": "...", "start_date": "2026-12-05", "current_week": 1, "status": "active", "completed_sections": [], "check_ins": []}}
```

`replace_active=false` 且已存在 active 计划时返回 `409` + `{"detail": "已有一个进行中的计划，是否替换？", "code": "active_exists"}`。

### GET `/api/plans/current`

```json
{
  "plan": {"plan_id": "...", "template_id": "...", "title": "...", "start_date": "2026-12-05", "current_week": 1, "status": "active", "completed_sections": ["sec_B_00"], "check_ins": []},
  "progress": {"overall_done": 1, "overall_total": 8, "week_done": 1, "week_total": 2, "weeks_left": 3, "streak_days": 5, "checked_in_today": true, "review_due_count": 4},
  "week_sections": [{"section_id": "sec_B_00", "title": "...", "done": true}]
}
```

`streak_days` 必须与 `/api/motivation` 返回的 `streak_days` 数值一致（SC-09）。

### POST `/api/plans/checkin`

请求：`{"user_id": "...", "plan_id": "...", "date": "2026-12-05"}`

```json
{"ok": true, "already_checked_in": false, "streak_days": 6,
 "plan": {"plan_id": "...", "check_ins": [{"date": "2026-12-05", "streak_at_check_in": 6}]}}
```

同日重复：`already_checked_in=true`，`streak_days` 不变（幂等）。

### POST `/api/plans/section-done`

请求：`{"user_id": "...", "plan_id": "...", "section_id": "sec_B_00"}`

由章节测验通过事件自动驱动；返回更新后的 `progress` 与 `plan`。重复调用幂等。

### POST `/api/plans/status`

请求：`{"user_id": "...", "plan_id": "...", "status": "paused" | "active" | "abandoned"}`

返回 `{"ok": true, "plan": {...}}`。`abandoned` 为终态，`check_ins` 保留。

---

## 4. 全文搜索（US5） —— 新增路径段 `search`

### GET `/api/search?q=<查询>&work=<可选著作>&limit=50&offset=0`

```json
{
  "query": "异化",
  "total": 37,
  "scope": "all_text",
  "items": [
    {"chunk_id": "...", "work": "1844年经济学哲学手稿", "section": "sec_A_02", "para": 7,
     "snippet": "……劳动所生产的对象，即劳动的产品，作为一种异己的存在物……",
     "hit_spans": [[6, 8]], "score": 12.5}
  ]
}
```

- `scope` 取值 `all_text` 或 `primary_text_only`，**必须与实际索引范围一致**（SC-13），前端在搜索页脚如实展示。
- 查询串为空：返回 `{"query": "", "total": 0, "items": []}`（不报错）。
- 无命中：`total=0`，`items=[]`（前端显示空态）。
- `q` 长度 > 50 截断；`limit` 上限 200。

### GET `/api/search/status`

```json
{"ready": true, "indexed_chunks": 22330, "scope": "all_text", "build_version": "<manifest fingerprint>"}
```

供前端显示加载进度与范围说明。

---

## 5. 写作训练（US6） —— 新增路径段 `writing`

### GET `/api/writing/prompts`

```json
{"items": [{"id": "wp_001", "title": "...", "claim": "...", "requirement": "...",
  "required_moves": ["..."], "min_chars": 300, "reference_points": ["..."],
  "dimension_weights": {"argument": 0.35, "evidence": 0.35, "reasoning": 0.30}}]}
```

### POST `/api/writing/submit`

请求：`{"user_id": "...", "prompt_id": "wp_001", "text": "..."}`

```json
{
  "submission": {
    "id": "...", "prompt_id": "wp_001", "version": 2, "created_at": 1730000000000,
    "scores": {
      "argument":  {"score": 7, "max": 10, "comment": "论点明确，但未点明'最终决定力量'的限定"},
      "evidence":  {"score": 5, "max": 10, "comment": "论据偏举例，缺少原著与历史事实支撑"},
      "reasoning": {"score": 6, "max": 10, "comment": "推导链在第 2 环断裂"}
    },
    "stance": {"passed": false, "issues": [{"quote": "...", "reason": "..."}], "guidance": "..."},
    "suggestions": ["..."],
    "reference_match": [{"point": "...", "hit": true}],
    "engine": "remote"
  }
}
```

- `engine` 取值 `remote`（联网大模型）或 `local`（本机引擎）。`local` 时前端**必须**显示「本机引擎批改」标识（SC-16）。
- 字数不足 `min_chars`：仍接受提交，但在 `suggestions` 中提示（不拒绝，避免断网时无法练习）。
- 评分维度与权重必须与既有主观题一致（SC-14）。

### GET `/api/writing/history?prompt_id=<id>`

```json
{"items": [{"id": "...", "version": 1, "created_at": 0, "scores": {}, "engine": "local"}]}
```

### POST `/api/writing/draft`

请求：`{"user_id": "...", "prompt_id": "...", "text": "..."}` → `{"ok": true, "saved_at": 1730000000000}`

### GET `/api/writing/draft?prompt_id=<id>`

```json
{"prompt_id": "...", "text": "...", "updated_at": 0}
```

---

## 6. 笔记（US1） —— 无新增 REST 端点

笔记是本机用户数据，**不设计服务端端点**（既有架构如此，且跨设备同步不在本规格范围）。

跨著作汇总与导出全部在前端完成：

- `NotesOverviewScreen` 读 `LocalStoreKeys.notesIndex` + 各著作 key；
- 导出由 `NotesExportService` 生成 Markdown，经系统分享渠道输出。

唯一需要「数据侧」支持的是：`chunks_index.json` 提供 `work + para → chunk_id` 反查（既有资产已具备），供迁移使用。

> 说明：前端本机存储（`LocalDb` / `SharedPreferences`）内的 JSON 沿用 Dart 侧既有驼峰风格（如 `checkIns`），与上表传输层字段是两套命名空间，**不做互相映射的强制要求**；但 `local_*` 模块对外返回的 Map 必须与上表一致（这是 `LocalRouter` 的契约面）。
