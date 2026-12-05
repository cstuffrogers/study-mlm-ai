# 数据模型：深度学习能力补全包

> 存储分三类：**随包资产**（构建期生成，只读，指纹门禁）、**本机用户数据**（`LocalDb` / `SharedPreferences`，写入即用户唯一副本）、**后端表**（仅测试与将来服务端模式）。
> 用户数据一律不得进入随包资产。

---

## 一、笔记与批注（US1）

### 实体 1：HighlightNote（扩展既有 `_Highlight`）

存储：本机，按著作名分 key（既有 `_kHighlights` 命名规则），键名登记于 `local_store_keys.dart`。

| 字段 | JSON 键 | 类型 | 说明 | 校验 |
|---|---|---|---|---|
| page | `p` | int | 页码（仅显示/降级跳转） | ≥0 |
| para | `i` | int? | 段落序号（旧数据回退锚） | ≥0 或 null |
| start | `s` | int | 选区内起始偏移 | ≥0 |
| end | `e` | int | 选区内结束偏移 | > start |
| color | `c` | int | 颜色索引 | 0..n |
| label | `l` | str | 标签 | 可空 |
| note | `n` | str | 笔记正文 | 可空 |
| createdAt | `t` | int | 创建时间（毫秒） | >0 |
| **chunkId** | `k` | str | 【新增】段落级稳定锚（分片 id） | 新数据必填；旧数据迁移后可为空并置 `anchorMissing` |
| **work** | `w` | str | 【新增】著作名（冗余，免回查） | 非空 |
| **anchorMissing** | `am` | bool | 【新增】迁移未补全锚点 | 缺省 false |

**迁移规则**（`data_compat.dart`）：
1. 版本标记 `notesAnchorVersion`，幂等，避免重复迁移。
2. 缺 `k` 且 `i != null` → 用 `work + para` 在 `chunks_index.json` 反查补 `k`；成功则回写。
3. 反查失败 → `am=true`，**保留该条**，UI 标「定位不可用」并按 `p` 跳转。
4. 迁移前后条数必须相等（回归测试断言 point count preserved）。

### 实体 2：NotesIndex（笔记全局索引）

存储：本机，`LocalStoreKeys.notesIndex`（新增键，只许新增，不许改既有键名）。

```json
{ "version": 1, "works": { "<work>": { "count": 3, "last_updated": 1730000000000 } } }
```

- 写入/删除笔记时增量维护；`count` 归零时删除该著作条目。
- 用途：总览页只加载「有笔记」的著作，避免遍历 229 个 key（SC-02）。

### 实体 3：NoteExportJob（导出任务，瞬时，不持久化）

| 字段 | 说明 |
|---|---|
| scope | `all` / `selected` |
| workFilter | 可选著作筛选 |
| format | 固定 `markdown` |
| output | 文本内容 → 系统分享渠道 |

Markdown 模板（每条笔记）：

```markdown
## <著作名> · 第<para+1>段
> <划线原文>

<备注>

标签：<label>
```

规则：无备注省略该行；无标签省略该行；文案不得出现 chunk id / 内部路径。

---

## 二、概念图谱（US2）

### 实体 4：ConceptNode

存储：随包资产 `knowledge.json` 的 `concept_graph.concepts`（由 `backend/content/concept_graph.py` 生成）。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| id | str | 概念标识（如 `C-实践`，沿用 `theses_concepts.CONCEPTS` 的 id 风格） | 全局唯一 |
| name | str | 展示名 | 非空 |
| definition | str | 定义（取自提纲/教材，非自撰） | 非空 |
| category | enum | 唯物论 / 辩证法 / 认识论 / 历史观 / 政治经济学 / 科学社会主义 | 必属枚举 |
| camp | enum | `primary`（正典）/ `reference`（借鉴）/ `critique`（批判对象） | 必属枚举 |
| authority_score | float | 权威度 0..1 | 0..1 |
| source_ids | list[str] | 出处分片/提纲段落 id 列表 | ≥1 |

### 实体 5：ConceptRelation

存储：同上 `concept_graph.relations`。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| from | str | 起点概念 id | 必须存在于 concepts |
| to | str | 终点概念 id | 必须存在于 concepts |
| relation_type | enum | `determines` / `opposes` / `equivalent` / `form_of` / `derives` | 必属枚举 |
| note | str | 关系说明（一句话，读者可见） | 非空 |
| **source** | str | 依据出处（分片 id / 教材条目 id） | **非空且可解析**（无出处不入库） |

**不变式**（后端测试强制）：
- 边两端概念均存在（引用完整性）。
- `source` 非空且可解析到实际内容条目。
- `determines` 子图无环（其余关系类型允许环）。
- 概念数与边数满足阶段一门槛：`≥20` / `≥40`。

### 实体 6：ConceptGraph（聚合视图，不持久化）

由 `concept_graph_service` 或前端 `local_concept_graph.dart` 在内存中派生：`{concepts, relations, categories, relationTypes, neighbors(name), subgraph(names)}`。

---

## 三、著作年代档案（US4）

### 实体 7：WorkTimelineEntry

存储：随包资产 `works_timeline.json`（由 `backend/content/works_timeline.py` 生成）。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| work | str | 著作名（与 `works_meta()` 的 `work` 一致） | 必须能在 `works_meta()` 中找到 |
| author | str | 作者 | 可空（未标注） |
| year_start | int | 起始年 | 可为负（公元前） |
| year_end | int? | 结束年（跨年写作） | ≥ year_start |
| year_precision | enum | `exact` / `approx` / `decade` / `unknown` | 必属枚举 |
| era_id | str? | 所属分期 | `unknown` 时可为空，需归入「年代待考」分区 |
| kind | enum | 专著 / 手稿 / 书信 / 讲话 / 文章 / 提纲 / 批注 | 必属枚举 |
| summary | str | 一句话内容摘要（不得冒充原文） | 非空 |
| related_events | list[str] | 关联事件 id | 引用完整性 |

**覆盖率门槛**：阶段一 ≥30 部；终态 229 部。`year_precision != exact` 的条目必须在前端显示「约」/「年代」/「待考」。

### 实体 8：EraBand

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| id | str | 分期 id | 唯一 |
| label | str | 分期名（如「1840s 马克思恩格斯」） | 非空 |
| year_from / year_to | int | 年代范围 | from ≤ to |
| evolution_note | str | 该分期思想演变说明 | 非空 |
| color_key | str | 配色键（主题色板） | 合法键 |

**不变式**：所有 era 的 `[year_from, year_to]` 并集覆盖时间轴所示范围，且互不重叠（SC-07）。

### 实体 9：TimelineEvent

| 字段 | 类型 | 说明 |
|---|---|---|
| id | str | 事件 id |
| year | int | 年份 |
| title | str | 事件名（如「《共产党宣言》发表」） |
| description | str | 说明 |
| related_works | list[str] | 关联著作 |

---

## 四、学习计划（US3）

### 实体 10：PlanTemplate（随包）

存储：随包资产（并入 `meta.json` 的 `plan_templates`，或独立 `plan_templates.json`）。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| id | str | 模板 id | 唯一 |
| title | str | 标题（如「《资本论》第一卷 4 周精读」） | 非空 |
| weeks | list[list[str]] | 周次 → 该周章节 id 列表 | 章节 id 必须存在于既有 `SECTIONS` |
| est_duration | str | 预计总时长 | 非空 |
| route_id | str? | 关联路线（可选） | 若填则须存在 |

### 实体 11：LearningPlan（本机用户数据）

存储：`LocalStoreKeys.plans`（新增键）。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| planId | str | 实例 id（时间戳+模板 id） | 唯一 |
| templateId | str | 来源模板 | 须存在于模板集 |
| title | str | 标题快照（模板改版不影响历史计划） | 非空 |
| startDate | str | 开始日期（`yyyy-MM-dd`，东八区） | 合法日期 |
| currentWeek | int | 当前周（1 起） | 1..weeks.length |
| completedSections | list[str] | 已完成章节 id | 子集于模板章节 |
| checkIns | list[CheckIn] | 打卡记录 | 同日去重 |
| status | enum | `active` / `paused` / `completed` / `abandoned` | 必属枚举 |
| abandonedAt / completedAt | int? | 状态时间戳 | 与状态一致 |

**状态转移**：

```
active ──(用户暂停)──> paused ──(用户恢复)──> active
active ──(全部章节完成)──> completed
active/paused ──(用户放弃)──> abandoned   （终态，打卡记录保留可查）
```

**约束**：同一时刻仅一个 `active` 主计划；创建新主计划须显式确认并把旧的置 `paused`。

### 实体 12：CheckIn

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| date | str | 日期（东八区 `yyyy-MM-dd`） | 合法 |
| ts | int | 打卡时刻 | >0 |
| streakAtCheckIn | int | 打卡时的连续天数 | ≥1，且与系统 streak 同口径 |

**不变式**：同一 `date` 至多一条；`streakAtCheckIn` 必须由与 `motivation_service._estimate_streak` 相同的分桶规则得出（SC-09）。

---

## 五、全文搜索（US5）

### 实体 13：SearchIndex（随包）

存储：随包资产 `search_index.json`。

```json
{
  "version": 1,
  "meta": {
    "<chunk_id>": {"w": "<work>", "s": "<section_id>", "i": <para>, "p": <is_primary_text>}
  },
  "postings": {
    "<term(1或2字符)>": [<chunk_id>, ...]
  }
}
```

| 校验 | 说明 |
|---|---|
| postings 值中的 chunk_id 必须都在 `meta` 中 | 引用完整性 |
| `meta` 覆盖的 chunk 数必须等于参与索引的分片数 | 覆盖率（SC-11） |
| 索引范围（全量 / 仅正典）必须与实际一致 | SC-13，且写入 `manifest.json` 便于门禁比对 |

### 实体 14：SearchResult（派生，不持久化）

| 字段 | 说明 |
|---|---|
| chunkId | 分片 id |
| work / section / para | 出处定位 |
| snippet | 上下文片段（命中词前后各约 30 字） |
| hitSpans | 命中位置区间（用于高亮） |
| score | 排序分（2-gram 命中数 × 权重 + 术语命中 + 频次） |

---

## 六、写作训练（US6）

### 实体 15：WritingPrompt（随包）

存储：随包资产 `writing_prompts.json`（由 `backend/content/writing_prompts.py` 生成）。

| 字段 | 类型 | 说明 | 校验 |
|---|---|---|---|
| id | str | 题目标识 | 唯一 |
| title | str | 标题 | 非空 |
| claim | str | 论点/材料 | 非空 |
| requirement | str | 写作要求 | 非空 |
| required_moves | list[str] | 必须涉及的论证环节 | ≥2 |
| min_chars | int | 字数下限 | ≥100 |
| reference_points | list[str] | 参考要点 | ≥2 |
| dimension_weights | dict | 三维权重（论点/论据/推导） | 和 ≈1 |
| stance_points | list[str] | 立场校验要点 | ≥1 |
| critique_objects | list[str] | 批判对象（须标 `【批判对象·非借鉴】`） | 若有则必须标注 |
| node_ids | list[str] | 关联知识点（复用 `concept_keywords` 的 terms/misconceptions） | 若填则须存在 |

### 实体 16：WritingDraft（本机用户数据）

存储：`LocalStoreKeys.writingDrafts`（新增键），`{promptId: {text, updatedAt}}`。

### 实体 17：WritingSubmission（本机用户数据）

存储：`LocalStoreKeys.writingSubmissions`（新增键），`{promptId: [submission...]}`。

| 字段 | 类型 | 说明 |
|---|---|---|
| id | str | 提交 id |
| promptId | str | 题目 |
| text | str | 提交文本 |
| version | int | 版本号（同一题目递增） |
| createdAt | int | 提交时刻 |
| scores | dict | `{argument: {score, max, comment}, evidence: {...}, reasoning: {...}}` |
| stance | dict | `{passed, issues[], guidance}` |
| suggestions | list[str] | 改进建议 |
| referenceMatch | list[dict] | 参考要点对照（`{point, hit: bool}`） |
| engine | enum | `remote` / `local`（**诚实标识来源**） |

**不变式**：`scores` 的维度集合、权重、判定逻辑必须与既有主观题一致（SC-14）；`engine=local` 时 UI 必须显示「本机引擎批改」（SC-16）。

---

## 七、存储键登记（必须同步 `local_store_keys.dart`）

| 常量名 | 值 | 用途 | 备注 |
|---|---|---|---|
| `notesIndex` | `off_notes_index` | 笔记全局索引 | 新增 |
| `plans` | `off_plans` | 学习计划实例 | 新增 |
| `writingDrafts` | `off_writing_drafts` | 写作草稿 | 新增 |
| `writingSubmissions` | `off_writing_submissions` | 写作提交历史 | 新增 |

规则：**只许新增键，不许重命名既有键**；每个新键必须有对应迁移/容错读取与回归测试。
