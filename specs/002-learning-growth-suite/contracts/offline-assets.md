# 契约：离线资产（随包数据）

> 全部由 `scripts/export_offline_assets.py` 在构建期生成，落盘至 `frontend/assets/offline/`。
> `backend/tests/test_d114_offline_assets_fresh.py` 做指纹门禁：内容层或导出脚本改动后未重跑导出 → 测试失败。
> 当前资产总量 24MB；本功能新增资产须受体积预算约束（见文末）。

---

## 1. 现有资产结构（不改动，仅供参照）

| 文件 | 内容 |
|---|---|
| `manifest.json` | 指纹与文件清单（`content_fingerprint(meta)` 派生） |
| `meta.json` | 路线、章节、著作清单、配置等 |
| `knowledge.json` | `concepts` / `node_terms` / `questions` / `shared_nodes` / `theses` / `guard` / `config` |
| `chunks_index.json` | chunk → 著作 / 著作 → 文件 的索引 |
| `chunks/w*.json` | 按著作分文件的分片正文 |
| `sections/` | 章节内容分片 |
| `work_sections.json` | 著作 → 章节映射 |
| `quiz.json` | 题库 |

---

## 2. 变更 1：`knowledge.json` 新增 `concept_graph` 键（US2）

在既有 `payload` 中追加一个键，其余键不动（**不得重排、不得改名**，`build_knowledge()` 的既有消费者按名取值）：

```json
{
  "concept_graph": {
    "concepts": [
      {"id": "C-实践", "name": "实践", "definition": "...", "category": "认识论",
       "camp": "primary", "authority_score": 1.0, "source_ids": ["..."]}
    ],
    "relations": [
      {"from": "C-实践", "to": "C-认识", "relation_type": "determines",
       "note": "实践决定认识", "source": "..."}
    ],
    "categories": ["唯物论", "辩证法", "认识论", "历史观", "政治经济学", "科学社会主义"],
    "relation_types": [{"type": "determines", "label": "决定/派生"}]
  }
}
```

- 生成源：`backend/content/concept_graph.py`（`CONCEPTS` / `CONCEPT_RELATIONS` / `CATEGORIES` / `RELATION_TYPES`）。
- 校验：导出时断言「边两端存在」「`source` 非空」「概念数 ≥20、边数 ≥40」（低于门槛直接构建失败，防止半成品发布）。
- 前端消费：`frontend/lib/offline/offline_content.dart` 增加 `conceptGraph()` 访问器（懒加载，与 `knowledge` 同生命周期）。

---

## 3. 变更 2：新增 `works_timeline.json`（US4）

独立文件（不塞进 `meta.json`，避免增大启动即读的 meta 体积）。

```json
{
  "version": 1,
  "eras": [{"id": "era_1840s", "label": "1840s 马克思恩格斯", "year_from": 1840, "year_to": 1849,
            "evolution_note": "...", "color_key": "ochre"}],
  "works": [{"work": "共产党宣言", "author": "马克思、恩格斯", "year_start": 1848, "year_end": 1848,
             "year_precision": "exact", "era_id": "era_1840s", "kind": "文章", "summary": "...",
             "related_events": ["ev_cm1848"]}],
  "events": [{"id": "ev_cm1848", "year": 1848, "title": "《共产党宣言》发表",
              "description": "...", "related_works": ["共产党宣言"]}]
}
```

- 生成源：`backend/content/works_timeline.py`。
- 校验：①每条 `work` 必须能在 `works_meta()` 中找到（防拼写错导致跳转失效）；②`eras` 区间并集覆盖、互不重叠；③`year_precision != exact` 的条目必须在 `summary` 之外不强加确切年份文案（文案检查）。
- 覆盖率门槛：阶段一 ≥30 部；低于 30 构建告警不阻断（内容持续补全），终态提高到 229 并改为阻断。
- 前端消费：`offline_content.dart::worksTimeline()`。

---

## 4. 变更 3：新增 `search_index.json`（US5）

**体积最大、风险最高**，单独约定生成与降级规则。

```json
{
  "version": 1,
  "scope": "all_text",
  "meta": {"<chunk_id>": {"w": "<work>", "s": "<section_id>", "i": 7, "p": true}},
  "postings": {"实践": [12345, 12346], "实": [12345, 12346, 20001]}
}
```

生成规则（`build_search_index()`）：

1. 遍历参与索引的分片（`scope=all_text` 时取全部分片；降级时仅 `is_primary_text=true`）。
2. 文本按字符切分，抽取全部 1-gram 与 2-gram（剔除空白与标点；保留数字与中文）。
3. `postings[term]` 为出现该 term 的 chunk_id 列表（去重、升序，便于压缩）。
4. `meta` 覆盖参与索引的全部 chunk。
5. 以 `.json` 或 `.json.gz` 落盘（按体积选择；若用 gz，前端需支持解压，需评估 Flutter 侧解码成本）。
   - **Web 形态约束**：`flutter build web` 下 `dart:io` 的 `GZipCodec` 不可用，因此若选择 `.json.gz`，必须使用纯 Dart 的 inflate 实现（`archive` 包或自实现），否则 Web 版搜索直接不可用。**默认选择未压缩 `.json`**，仅在体积超预算且已解决跨端解压后才改用 gz。

**降级线（D11）**：

| 指标 | 阈值 | 超限动作 |
|---|---|---|
| gzip 后体积 | > 12MB | 降级 `scope=primary_text_only` 并重建 |
| 前端加载后内存增量 | > 40MB | 同上 |

降级后**必须**同步更新 `README.md`/关于页的功能说明，写明「仅在原著正文层检索」，不得声称全量（SC-13）。

**校验**：`postings` 值中的 chunk_id ⊆ `meta` 键集；`meta` 键数 == 参与索引的分片数；`scope` 与实际选集一致。

---

## 5. 变更 4：新增 `writing_prompts.json`（US6）

```json
{
  "version": 1,
  "prompts": [{
    "id": "wp_001", "title": "...", "claim": "...", "requirement": "...",
    "required_moves": ["...", "..."], "min_chars": 300,
    "reference_points": ["...", "..."],
    "dimension_weights": {"argument": 0.35, "evidence": 0.35, "reasoning": 0.30},
    "stance_points": ["..."],
    "critique_objects": ["【批判对象·非借鉴】..."],
    "node_ids": ["kn_practice"]
  }]
}
```

- 生成源：`backend/content/writing_prompts.py`。
- 校验：①题数 ≥15（阶段一门槛，低于则构建失败）；②`dimension_weights` 和为 1（±0.01）；③`node_ids` 必须存在于 `CONCEPT_KEYWORDS`；④`critique_objects` 非空项必须以 `【批判对象·非借鉴】` 开头；⑤`min_chars ≥ 100`。
- 前端消费：`offline_content.dart::writingPrompts()`。

---

## 6. 变更 5：计划模板（US3）

并入 `meta.json` 的新键 `plan_templates`（体积极小，且计划页进入前 `meta` 已加载，无额外 IO）。

```json
"plan_templates": [{"id": "tpl_capital_v1_4w", "title": "...", "route_id": "route_B",
                    "est_duration": "约 4 周", "weeks": [["sec_B_00", "sec_B_06"], ["sec_B_01"]]}]
```

- 生成源：`backend/content/learning_plans.py::PLAN_TEMPLATES`。
- 校验：①`weeks` 中每个章节 id 必须存在于 `SECTIONS`（防模板引用不存在的章节）；②`route_id` 若填必须存在于 `ROUTES`；③每个模板至少 1 周且每周至少 1 章节。

---

## 7. 指纹与门禁

- `manifest.json` 的 fingerprint 由 `content_fingerprint(meta)` 派生；新增文件必须纳入指纹计算输入，否则「内容改了但指纹没变」→ 门禁失效。
- 因此 `export_offline_assets.py` 的指纹输入需追加：`concept_graph` 摘要、`works_timeline` 内容、`search_index` 内容摘要、`writing_prompts` 内容、`plan_templates`。
- `test_d114_offline_assets_fresh.py` 需扩展：新增资产存在性 + 与当前内容层一致 + 体积在预算内。

## 8. 体积预算

| 资产 | 预算 | 处理 |
|---|---|---|
| `knowledge.json` 增量（concept_graph） | ≤ 200KB | 超限说明概念/边过多或文案过长，压缩说明字段 |
| `works_timeline.json` | ≤ 300KB | 229 部 × 摘要，正常在 100KB 量级 |
| `search_index.json` | ≤ 12MB（gzip） | 超限触发降级（见 §4） |
| `writing_prompts.json` | ≤ 100KB | 30 题量级远低于预算 |
| 新资产合计 | ≤ 13MB | 安装包当前约 67MB APK；增量需在发版说明中记录 |

> 实测数字回填至 `research.md` 附录表格。

## 9. 读者可见文案检查

`export_offline_assets.py::assert_reader_copy_clean(payloads)` 的扫描范围必须扩展到全部新资产（`concept_graph` 的 `note`/`definition`、`works_timeline` 的 `summary`/`evolution_note`、`writing_prompts` 的 `claim`/`requirement`/`reference_points`），确保不出现内部路径、chunk id、开发术语。
