
# 正统马哲深度学习系统 <img width="30" height="30" alt="icon-1024" src="https://github.com/user-attachments/assets/6b927710-56ee-42c2-a5e1-6b5d78c9176d" />

> MVP：学习者阅读《关于费尔巴哈的提纲》11 条，选中文本唤起 AI 五模式会话，防偏离三重机制守门，溯源卡片可查——端到端闭环跑通且不偏离正统立场。

> ## ⚠️ 关于仓库里的原著正文
>
> 本仓库**包含 229 部中文马列原著全文**。它们的**著作权不属于本项目**，
> 而归各作者、译者与出版者所有。
>
> **必须知道的一点：毛泽东 48 部、周恩来 27 部共 75 部作品的著作权
> 至 2026-12-31 尚未届满**；其余 154 部作者已过保护期。
>
> 逐部的作者卒日、保护期届满日期、转录来源、用途限制与权利人异议处理方式，
> 全部写在 **[CONTENT-NOTICE.md](CONTENT-NOTICE.md)**。那是本项目对正文的
> 唯一权威说明，请在使用或再分发前读一遍。
>
> 本项目不主张对正文的任何权利，也无法就正文向任何人授权。
> 收到权利人的有效通知后，承诺七日内移除相关文件。

## 状态

| Phase | 内容 | 状态 |
|-------|------|------|
| 1 | 工程骨架（FastAPI + Flutter + docker-compose） | ✓ |
| 2 | RAG 检索 + 防偏离核心（OrthodoxyGuard + 五层过滤） | ✓（规则召回；pgvector/Neo4j 已随 docker-compose 精简移除） |
| 3 | Prompt 渲染 + LLM 4 级路由 + 辩难豁免 + 双轨制 + 三重校验 | ✓（Mock LLM 默认；配 key 走真实国产模型） |
| 4 | 内容生产（《提纲》11 条 + 12 概念锚点 + 40 苏格拉底问题） | ✓ |
| 5 | Flutter 前端（三层阅读器 + 五模式会话浮层 + 溯源卡片 + 辩难豁免视觉） | ✓ |
| 6 | 测试门禁（SC-001/003/004/007） | ✓（规则版基线；BERT 待训练） |
| 7 | MVP 交付（docker-compose 一键启动 + README + 验收） | ✓ |
| 8 | 三路线学习闭环（feature 002：选路线→摸底测→学一章→章测掌握度→学情档案→推荐） | ✓（P0 提纲单章闭环；134 后端测试全绿） |
| 9 | 学习科学深化（间隔复习 FSRS-lite / 应用论证题型 / 元认知校准 / 推荐联动复习） | ✓（复习+应用+校准全覆盖，140 后端 + 11 前端测试全绿） |
| 10 | 学习分析 & 交错练习（交错复习队列 / 校准聚合 / 学习健康度看板） | ✓（140 后端 + 13 前端测试全绿） |
| 11 | 动机/挫折调节 + FSRS 参数拟合（分级鼓励/里程碑/easy-win；真实复习日志校准 GAIN/REGRESS） | ✓（145 后端 + 13 前端测试全绿） |
| 12 | 内容覆盖 & 工程收口（题库覆盖 12 知识点 / 章节内交错 / 主导错因回填 / 默认用户统一 / lint 清零） | ✓（149 后端 + 13 前端；flutter analyze 零问题） |
| 13 | 正确性 & 路径可用性（提交幂等/状态持久化 / 答案归一化 / 无题库章完成判定解锁 / 前端联动） | ✓（153 后端 + 13 前端；flutter analyze 零问题；无训练/无蒸馏） |
| 14 | 安全硬化（review 驱动：CORS 白名单 / `.gitignore`+`.env.example` / docker 口令变量化） | ✓（review Score 33→100；cors_check PASS） |
| 15 | 前端美化 & 动效（统一设计系统 / 渐变 hero / 入场动效 / 动画进度环·条形 / 数字滚动 / 光斑背景 / 卡片式全站改造） | ✓（flutter analyze 零问题 + 13 前端测试全绿 + web 构建通过） |
| 16 | 单机安卓版（无后端）：把 backend 的业务逻辑编译成 Dart，数据在构建期导出为 assets | ✓（`唯物马哲精读-单机安卓版.apk` 67MB；65 前端测试全绿；flutter analyze 零问题） |
| 17 | 单机版可选接入在线大模型（功能中心填自己的 API Key，OpenAI 兼容；断网自动回落本机引擎） | ✓（凭证只存本机、GET 只回掩码、输出仍过立场层） |
| 18 | 「多余部分」清理：分片 60 字下限合并 + 选集目录剔除检索索引 | ✓（分片 28,660→23,041、短碎片 20%→0.33%、检索 1400ms→668ms、基准 top1/top3 16/19 不变；692 后端测试全绿） |
| 19 | 合法合规加固（隐私政策/用户协议/免责声明/版权说明 + release 签名 + 立场守门误杀修复 + 后端加固） | ✓（新增「法律与隐私」页与 `NOTICE.md`；release keystore 替换 debug 签名；删「资产阶级」等误判词并加自指批判语境豁免；docker 端口绑回环 + 启动期安全告警；后端 696 全绿、前端 119 全绿） |
| 20 | 首页改「选学习路线」+ 朗读自动停止 + 大模型页收敛（D142） | ✓（首页三张路线卡直达章节地图，头部=功能中心/LLM 配置/学习分析/使用说明；朗读随页面切换与退后台自动停；大模型配置页删掉重复的「本机数据」卡片；前端 288 项测试全绿、`flutter analyze` 零 error/warning） |
| 21 | 单机版「重新摸底测」不再点进去是空的（D142b） | ✓（单机 `LocalQuiz.startDiagnostic/submitDiagnostic` 补齐：按章节顺序每章抽 3 题、上限 12 题，全部带溯源锚点；判分与后端同口径逐章正确率 ≥0.8 判可跳过、起点=第一张未达标/无数据的章；两侧都**只出选项 ≥2 的题**（应用题/主观题没有选项，塞进摸底测就答不了）；结果页显示「阶段N · 标题」不再甩 `sec_A_03`；前端 297 项、后端 781 passed 全绿） |
| 22 | 「打开 GitHub / 下载最新安卓版」点了没反应 + 功能中心「语音包设置」+ 首页品牌标题改「唯物 / 马哲精读」+ 功能中心删「学习路线」（D143） | ✓（根因：`open_url.dart` 的非 Web 分支是**空实现**，原生端根本没有外链能力 → 换 `url_launcher`，manifest 补 Android 11+ 的 `VIEW`+`https` 声明；语音包设置页列本机已装中文语音、4 种风格预设（温柔女声/广播员男声/甜美女声/高亢有力的男声）+ 自然默认，试听与朗读同一条通道；首页标题从一行「马列毛思想AI伴读」改成两行「唯物」/「马哲精读」（白字 + 金色下划线/小方章，`GradientHeader` 新增 `titleWidget`+`titleHeight` 预留高度）；功能中心删掉重复的「学习路线」入口；`build.gradle.kts` 加阿里云 maven 镜像——本机直连 dl.google.com 被重置，APK 构建原本崩在 `mergeReleaseNativeLibs`；多音色再补一层：Web 端四档分别对接后端微软神经语音晓晓/晓伊/云扬/云健（请求带 voice 参数），安卓端按关键词去已装系统语音包里找对应音色、找不到就只做音调语速近似，页面如实写明「App 不内置语音包」；安卓端补上「男声/女声」标签（读引擎 features 的 gender，读不到就标未知，不按名字猜）+ 放宽语音包语言过滤（原来只认 zh|cmn|yue，有的引擎报 und/zh-Hans 会整张表空掉）；前端 341 项全绿） |
| 23 | 对话模式改版 + 选区浮框加「普通对话」+ 正文可复现门禁修复（D155/D156） | ✓（`ChatMode` 改为 `chat/explain/dig/debate/connect`：**删掉应试模式**（本机引擎里它只是「辩难+编题」的拼装）、普通对话成为对话框默认；模式只在**选中原文后浮出的小面板**里选一次，进对话框后固定普通对话、不可切换 —— 任何面板都遍历 `kSelectionModes`（禁 `ChatMode.values`）；只有「追问」把问题抛回给用户，其余模式（含普通对话）把话说完整即停，消除「四种模式结尾都追加追问、读起来一样」的问题；选区面板增至**五枚 chip**（普通对话排第一）：点它就是「带着这句原文直接问」，选中的文字作为 `selected_text` 一起进提示词（后端 `renderer` 对所有模式都注入「选中原文片段」），本机引擎在 chat 分支先逐字回显「你选的这句」；`prompt_engineering.yaml` 的 `test:` → `chat:`（2.2.0，chat 指令补「有选区就以选区为中心作答」）、后端 `protocol.mode` 默认值、`dialogue_service.q_by_mode`、`end_to_end_demo.py` 同步；另把 2026-11-20「全面排查错别字」的 44 处替换**回灌进抽取脚本** `scripts/import_mirror.py` 的 `fix_typos()`（接入 `build`/`apply_trim`/`append_ba`/`insert_sc`），197 部 SPECS 重新逐字节复现现库，D102/D103/D104/D105/D127 五道「正文可复现」门禁 8 个红用例全绿（备份目录不动，比对侧先过 `fix_typos`）；前端 607 项、后端 829 passed + 2 xfailed 全绿） |
| 24 | 复习卡「点了没反应」修复 + 「普通对话」改名「对话」+ 删输入框胶囊（D160） | ✓（根因：`ReviewItem.kind` 把两类条目混在一张卡里 —— `due`（真到期，看 `retention<0.9`/`next_review_at`）与 `interleave`（交错巩固，引擎**不看到期**，只要 `score>=0.6` 就补进池，池恒满 8 条）；交错条目永远不会因自评离开队列 → 「还记得」点了像没反应；到期条目自评后 `next_review_at` 立刻推后、本条本该消失，但既无提示、`route_map._onReview` 又用 `catch (_) {}` 吞错 → 像被卡片吞掉。`ReviewCard` 重写为 StatefulWidget 并按 `kind` 分两张清单：「到期复习」给「还记得(1.0)/忘了(0.2)」，成功后本地移出 + SnackBar 告知下次复习（明天 / N 天后 / M 月 D 日）；`applied:false` 保留条目并显示 `reason`，抛异常提示「记录失败」；「建议巩固」只给「去做混合练习」（跳该知识点章节），不再对未被提问的东西要自评；标题徽标「到期 N 项」只数 `kind=='due'`，交错另记「建议巩固 M 项」；`onReview` 签名改为返回 `Map`；`ChatMode.chat.label` 由「普通对话」改为「对话」（唯一来源 `models/message.dart`），连带 `inputHint`/`askPrompt`/选区 chip/提示词「【本模式】对话」同步；`floating_chat.dart` 删除输入区左侧的 `_modeTag()` 胶囊（含 Tooltip 与 `SizedBox`），输入区只剩「输入框 + 发送」；使用说明补第十节「到期复习 / 建议巩固」两张清单怎么用；新增 `test/review_card_actions_test.dart` 7 条门禁（计数只数 due / 交错无自评 / 还记得移出+下次时间 / 忘了回写 0.2 / `applied:false` 保留+原因 / 抛异常提示 / 全清后收起）；前端 **614** 项、后端 829 passed + 2 xfailed 全绿） |
| 25 | 选中原文点「对话」不再替用户发问（D161） | ✓（旧行为：点「对话」直接 `send('这段在说什么？')`，用户还没输入提示词消息已经发出去；新增 `ChatService.stageSelection/clearStagedSelection` —— 只把选中原文挂起，`send()` 在显式 `selectedText` 为空时合并挂起内容并在发出后立即清空（一条提问只带一次选区）；`work_reader_screen._ask` 与 `chapter_guide_screen._askWith` 的 `ChatMode.chat` 分支改为「挂起 + 打开浮窗」不发问，其余四枚模式仍一点即发；`FloatingChat` 新增 `stagedSelection`/`onClearStaged`，输入框上方显示「已带入你选的原句，输入问题后一起发送」并可点 × 取消，输入提示改为「就你选的那句提问…」；使用说明第三节/第四节同步改写；新增 `test/chat_stage_selection_test.dart` 10 条（挂起不发问 / 输入后合并 / 显式选区不被覆盖 / 取消后不带 / 提示条显隐与 × / 两处 `_ask` 源码分支门禁）；前端 **624** 项全绿、`flutter analyze` 零问题；后端未改动 829 passed + 2 xfailed） |
| 26 | 巩固条目跳章节测试而非导读页（D162） | ✓（旧行为：`route_map._practice` 推 `ChapterGuideScreen`，点「去做练习」落到只读导读页；改为直接推 `ChapterTestScreen`（章节测试本身按知识点 `interleaveItems` 交错排题，正好对上「巩固」语义），返回 `true` 时同时 `_reload()` 与 `_loadDue()` 刷新队列；`review_card` 按钮改名「去做巩固题」、条目说明改「已掌握、不到期；进本章测试做几道题巩固」、组标题「建议巩固 · 不到期，做几道巩固题即可」；使用说明第十节同步；新增 `test/review_practice_jump_test.dart` 3 条源码门禁；前端 **627** 项全绿） |
| 27 | 逐题解析补齐题目/我的答案/正确答案 + 申诉按钮不再「点了没反应」（D166/D167） | ✓（用户实报①「逐题解析只有解析」②「点申诉没反应」。① `chapter_test` 的 `_buildReviewCard` 只渲染 explanation/错因/溯源，而后端 `quiz_service.submit` 与 `LocalQuiz.submit` 早已同构回 `stem`/`options`/`answer_key`/`chosen` —— 抽出 `widgets/quiz_review_card.dart`（`QuizReviewCard`）按「题号+题型+对错 → 题干 → 我的答案 → 正确答案 → 评分反馈 → 解析/参考答案 → 错因 → 溯源」渲染，错因回推 5 个私有 helper 一并搬过去；客观题只报**选项正文**不报字母（作答时选项被 `choice_shuffle` 乱序过，报原始字母会出现「我选 A 怎么显示 C」），未选写「未作答」；主观题凭反馈体标「主观复述/应用论证」（题库里主观题挂在 `error_diagnosis` 题型下，直摆题型名会错位）、解析改标「参考答案」。② 申诉原先 `_api.appeal()` 一调了事——不收理由、不看回执、不提示，本机侧也只往 `LocalDb.tests[tid].appeals` 记一笔，既不改分也无复核台：新增 `widgets/quiz_appeal_dialog.dart`（弹窗明写「本机只记录、不会自动改分」+ 引导先点溯源核原文 + 可选填理由 + 失败不关框就地报错），提交后卡片换「已申诉 · 待复核」、`LocalInsight.appeal` 改为同题去重（`appeal_id` 一题一条对齐后端）并强制回 `status/message`，`LocalQuiz.history` 行补 `appealed`/`appeal_reason` 让错题本标出申诉理由；后端 `/api/quiz/appeal` 补齐 `message` 并注明「不重判、不落库」；新增 `test/quiz_review_card_test.dart` 4 条、`test/quiz_appeal_test.dart` 6 条；前端 **637** 项全绿、`flutter analyze` 零问题；后端 `pytest -k quiz` 26 passed） |
| 28 | 勋章达成动画重做：正中爆开烟花 + 勋章从无到有弹出，一次拿几枚显示几枚（D168） | ✓（用户实报「得到勋章弹出的界面有问题」） | 旧版是「礼物盒掀盖 + 一枚勋章」，且 `badge_screen._load` 只把 `unseenAwards.first` 传进动画、其余静默标记已读 —— 一次拿多枚永远只看得到第一枚。新版 `BadgeGiftOpen` 换成 「一个 340×330 的舞台」：`_FireworksPainter` 自绘三簇烟花（中心 + 左上 + 右三处、各自 delay/span/半径/配色，扩散圆环 + 拖尾粒子 + 爆心白光，progress 用 `easeOutCubic`、粒子角度与速度在 `initState` 一次算好避免抖动）；勋章改 `_Medal`（金盘 + 专属图标 + 小字名），按数量分档 118/92/74/62/54 px、Wrap 自动换行（超多枚时 `SingleChildScrollView` 兜底），每枚用 `Interval(0.22+i*0.055, +0.34)` 的 `Curves.elasticOut` 做 `scale 0→1` 过冲弹出 + `Opacity` 渐显（真·从无到有）；标题单枚显示勋章名+描述、多枚显示「一次获得 N 枚勋章」+ 名称串。同时修 `_c.status` 变化不重建导致「收下勋章」按钮不出现（`addStatusListener` 触发 `setState`）；`badge_screen` 改为整批传入、关掉动画后整批 `markRead`。新增 `test/d168_badge_fireworks_test.dart` 8 条（多枚全显示 / 开场 opacity=0 / 单枚 / 空列表兜底 / 烟花 CustomPaint / 12 枚小屏不溢出 / 源码门禁两条）；前端 **645** 全绿、analyze 零问题） |
| 29 | 章节测试按「易 / 中 / 难 / 拓展」分层出题 + 清除重复题（D169） | ✓（用户实报「题目重复太多、根本没有易中难三个层次」） | 旧题库由固定模板生成（`关于「X」，下列说法正确的是？` 等四套句式），选项是「与其他概念混淆」「应当完整把握」这类不看知识点也能选对的套话，答案恒为 A —— 于是每道题看起来都一样。重写 `backend/content/expand_quiz_bank.py`：① 干扰项改用**其它知识点的真实定义**（同章 → 同路线 → 全书逐级扩池），`crc32` 种子确定性打乱选项位置（答案字母不再恒为 A）；② 四档按认知层次重排 —— 易 0.30「这条表述说的是哪个概念」/中 0.50「给一段表述认出概念名」/难 0.70「四个定义里有一对概念名标错，找出它」（`error_diagnosis` + `exempt_marked`，含刻意错配故豁免立场守门）/ 拓展 0.70「案例应用题（`application`，走 rubric 三维评分）」+「费曼自述题（`error_diagnosis`+`subjective`，走三维度批改）」；③ `quiz_service` 侧新增 `band_of`/`band_quota`（12 题 → 易 4/中 4/难 2/拓展 2）、`_select_items`（同题干归一化去重 + 档内未做过的优先 + 种子乱序，重考换一批）与 `_order_by_tier`（易→中→难→拓展，档内 `_interleave_items` 按知识点轮转）；拓展档「应用—费曼」交替排位，保证每卷各一题；④ `_recent_item_ids` 让同章重考优先避开最近两次做过的题；⑤ 单机侧 `frontend/lib/offline/local_quiz.dart` 同口径复刻（含 `difficulty_band` 下发、`recentItemIds`/`seedForSection`），`QuizItem.band` 供界面用；⑥ 清掉题库 9 组重复题（同知识点挂两章、模板化题干成对），题库 427 → **524 道**；⑦ 修「应用题怎么写都不及格」—— 概念词典没覆盖的新节点 `concept_use` 恒为 0，改为退回按知识点名/题干引号词计分（前后端同改）。界面：`chapter_test` 每题右上角加 易/中/难/拓展 徽标、卷首加「本套 N 题 · 由易到难」+ 各档题数摘要。新增 `backend/tests/test_d169_quiz_tiers.py`（15 条）+ `frontend/test/d169_quiz_tiers_test.dart`（10 条）；前端 **655** 全绿、`flutter analyze` 零问题、后端 **844 passed + 2 xfailed**） |
| 30 | 收下勋章后首页红点不消失、点开重复弹获得页面（D170） | ✓（用户实报「已经点击获得勋章了，还是显示数字，点击又弹出获得页面，要 2 到 3 次数字才消失」） | 根因两条叠加：① `ApiClient.post('/api/badges/read')` 的失效前缀清单里**没有 `/api/badges`**，`GET /api/badges/unseen` 的 30s 短缓存照旧命中 —— 收下勋章的 30s 内仍判「未查看」，红点不消、动画再弹一遍，TTL 到期（约 30s，正好点两三次）才突然正常；② 首页勋章入口在**进入**勋章页之前刷红点数量、返回后不刷。修法：`post` 增 `invalidatePrefix('/api/badges')`；`BadgeApi.mine/unseen` 增 `fresh` 参数绕过短缓存，勋章页与首页都用 `fresh: true`；首页 `onTap` 改 `await _push(BadgeScreen()) → await _loadUnseenBadges()`；勋章页把原本并发的 `mine`+`unseen` 改成**先 mine（内部懒评估会落盘新授予）再 unseen**，否则刚达成的勋章要下次进页面才弹。新增 `test/d170_badge_unseen_after_read_test.dart` 7 条（已读后 unseen 立刻归零 / read_flag 落盘且 mine.read=true / 连读三次仍为空 / 再进页面不弹 / 三条源码门禁）；前端 **663** 全绿、`flutter analyze` 零问题） |
| 31 | 防偏离从「关键词命中」升到「主张归属 + 整体判读」（D171） | ✓（用户实报「不能只靠关键词就拦截了，应该是整体的回答符不符合马列毛思想。要是指出反面例子，不就被拦截了？」） | 体检数据（改前）：涉及批判对象术语的教学式回答 8 条 → **7 条被整段拦掉**；真正的偏离断言 7 条 → **0 条拦得住**；单机版拿输出侧规则审**用户提问** 13 条 → 4 条被拒答；ML 分类器 317 条合成样本置信度 0.53~0.71 ≈ 抛硬币，不能当仲裁。改三层：① **疑点召回**（句子级，`core/guard/orthodoxy.py`）—— 新增 8 条断言级规则（剩余价值不存在 / 资本主义永恒 / 阶级斗争过时 / 技术·文化决定论 / 放弃党的领导 / 解构正统 / 话语建构现实 / 运动就是一切）；② **主张归属** —— 每处命中逐句判 `citation`（引号内 / 有引述框架「有人说、所谓、在他看来」/ 同句有转折纠偏「是错误的、应当批判」/ 输入侧用户在提问）/ `neutral`（批判对象术语的定义·比较·教学式使用）/ `deviation`（作者自己下结论），只对 `deviation` 拦；`critical_object_unwrapped` 从拦截项降级为**标注**（一个术语不再能整段 block，这是「过严」的主因）；③ **整体精判** —— 新建 `core/guard/judge.py`（`StanceJudge`：结构化 JSON、先分 assertion/quotation/rebuttal/example 只判 assertion、256 条缓存、连败 3 次熔断 300s、`STANCE_JUDGE=0` 可关、**任何失败一律 `unavailable` → 标注不拦**），只在规则层有 `annotations` 时调用，正常回答不付成本。动作由二值改四值：`pass` / `annotate`（照常展示 + 标黄）/ `strip`（未实现）/ `block`；④ 单机侧 `local_guard.dart` 同口径复刻（`contextMode: input\|output`、`_assessOccurrence`、`GuardResult.notes`），`local_dialogue` 修掉「拿输出侧规则审用户提问」（P0-1 根因），`stance_notes` 透到界面新增 `StanceNoteChip`（默认一行「立场待核 N 处」，点开看理由，**不拦正文**）；⑤ 补题/评分侧踏坑：出题种子 `hash()` 在 Python 里对 str 是**进程级随机化**的，同一章每次启动选出不同题集 → 掌握度在 0.8 阈值上下抖、测试偶发红，改 `crc32`（`_seed_for_section`）后稳定。新增 `backend/tests/test_d171_holistic_stance.py`（81 条：30+ 正例必放行 / 30 条负例 ≥90% 拦、单条 100% / 11 条用户提问必放行 / judge 5 条）+ `frontend/test/d171_holistic_stance_test.dart`（9 条）；后端 **925 passed + 2 xfailed**、前端 **671** 全绿、`flutter analyze lib` 零问题） |
| 32 | 章节测试取消「易 / 中 / 难」分档，改为一个知识点只出一道（D176） | ✓（用户实报「所谓不同难度实际上就换了一种表述而已」） | D169 的分档名不副实：题库里 `_easy`/`_med`/`_hard` 共用同一张「概念—定义」对照表 —— 易档从四段定义里挑一条、中档给定义反查概念名、难档四条「定义—概念名」配对找张冠李戴，**同一句定义被问三遍**，88 个知识点连题干模板都一样；一章本来只有 3 个知识点，却被问成 12 道题。改法：① 删掉 `band_of`/`band_quota`/`_order_by_tier`/`_interleave_items` 与 `difficulty_band` 下发字段，`_select_items` 改按 `node_id` 分组**每知识点只出一道**（题量=知识点数、上限 `QUIZ_SIZE_MAX`），组内按「没做过的优先 → 客观题优先 → 题型优先」排序，`seed` 让同档变体轮换；② **费曼自述题每卷必出**（≥2 知识点时），知识点 ≥6 时再配一道应用题，客观题在前、拓展题排卷末；③ 摸底测 `start_diagnostic` 同样按节点去重（原来 `its[:3]` 会抽同节点 3 个变体）；④ 生成器 `expand_quiz_bank.py` 只产 `gen_easy`/`gen_feyn`/`gen_apply`（删 `gen_med`/`gen_hard`），`concept_pool` 按定义去重（「实践」与「革命的实践」定义完全相同会导致干扰项不足）；⑤ 题库 524 → **392 道**（删 139 道模板变体 + 补 7 道缺口），118 个知识点零裸奔；⑥ 单机侧 `local_quiz` 同口径复刻（删分档逻辑与 `interleaveItems`），`QuizItem.band` 字段移除，`chapter_test` 卷首改「本套 N 题 · 每个知识点一道」、每题难度徽标去除；⑦ 黄金样本重新生成（`difficulty_band` 与两条 error_breakdown 分类随题目减少而消失）。新增 `backend/tests/test_d176_quiz_one_per_node.py`（17 条）+ `frontend/test/d176_quiz_one_per_node_test.dart`（13 条），删 `test_d169_quiz_tiers.py` / `d169_quiz_tiers_test.dart`；后端 **927 passed + 2 xfailed**、前端 **679** 全绿、`flutter analyze lib` 零问题） |
| 33 | 密钥不再有写死的默认值（D177，review 工作流 insecure-defaults 的整改） | ✓（`claude-scene start review` 扫出 16 处候选，逐条证伪后只有 1 处是真缺陷） | 真缺陷只有一条：`SECRET_KEY` 兜底值是公开串 `change-me-in-production` —— 等于没有密钥，谁都能照默认值伪造 JWT，服务一旦离开回环地址就是真漏洞。修法**不是**「未设就报错」（那会打断一键安装 / 本地开发 / 测试）：① 未设置或留空 → 每次启动 `secrets.token_urlsafe(32)` 随机生成（默认值不再是弱口令，代价只是重启后旧 token 失效 —— 本项目无登录页、固定 `demo_user`，用户侧无感）；② 显式设成弱值/短于 32 字节 → 仍只告警不阻断，告警文案给出两条改法；③ `CORS_ORIGINS=*` 时强制关闭 `allow_credentials`（浏览器规范本也不许并存），告警同步改写；④ `backend/.env` 与 `.env.example` 的 SECRET_KEY 改为留空并说明口径。其余候选判定为设计内或误报：数据库/Neo4j 默认口令（docker-compose 已绑 127.0.0.1，只告警）、`AUTO_CREATE_TABLES`/`ENABLE_SEMANTIC_CACHE`（功能开关）、`retriever` 的 md5（非密码学用途）、`serve_frontend` 绑 0.0.0.0（静态站，无凭证）。新增 `backend/tests/test_d177_secure_defaults.py`（8 条，含子进程探测「两个进程拿到的密钥不同」与源码层禁止字面量默认值）；后端 **935 passed + 2 xfailed**） |
| 34 | 深度学习能力补全包（spec 002，六功能一次性交付）：读书笔记跨著作汇总与导出 / 概念知识图谱 / 思想史脉络（原著时间线）/ 学习计划与持续打卡 / 全文搜索 / 写作与论证训练 | ✓ **v1.6.1+80 已发布**（spec 002 九文件 + T001–T082 全部完成：后端 5 组 legacy 路由与服务 + 4 类随包资产（导出脚本扩展），单机版 6 个新页面全部离线可用；新增前端 d221–d226 六组门禁、后端 d114 指纹扩展，前端 **1080 项**全绿、后端 **2213 passed + 2 xfailed**；`flutter analyze lib test` 零问题；review 修复搜索路由路径对齐契约 `/api/search`） |
| 35 | 读书笔记选择性导出 + 点笔记回原文标出那一段 + 对话历史可续聊 + 概念图谱可缩放 | ✓ **v1.6.2+81 已发布**（用户实报四条：① 笔记导出只有全量 → `LocalNotes.exportMarkdown({work, rows})` 加 `rows` 只导选中项，新增 `exportSelectedFileName(count,[now])`（旧 `exportFileName` 签名与全量行为不变），`notes_screen` 加多选（按钮 + 长按入多选 + 全选/取消全选 + 副标题「已选 N 条」）；② 点笔记能跳原文但看不出是哪一段 → 复用 `focusChunkId → focusPara` 定位链，给焦点段落加淡金底色（只加 `BoxDecoration` 不加 padding/border，分页不跑偏）+「已定位到这条笔记所在的段落」提示；③ 对话历史只能回看 → `dialogue_history_screen` 加底部输入条接同一段会话（ChatService → 本机引擎，回答同段落盘），并修 `ChatService.connect()` 丢 `source_chunks` 导致旧气泡「相关原文」入口全消失；④ 概念图谱标签糊成一片 → 画布交给 `InteractiveViewer`（0.6–3.0×）+ 右下角 缩小/放大/适应屏幕 + 缩放百分比，标签改「按重要度依次放、放不下先不画」（节点照旧全画、点节点仍看详情）。新增门禁 d227（选导 + 多选 UI）/ d228（续聊不另起会话 + 历史分片 id 带回）/ d229（焦点高亮 + 最后一段也能定位）/ d230（缩放上限 + 换筛选复位），前端 **1093 项**全绿、`flutter analyze lib test` 零问题） |
| 36 | 概念图谱知识点不再挤在一起（重排布局算法） | ✓ **v1.6.3+82 已发布**（用户实报：政治经济学、科学社会主义分类下知识点叠成一团、连线看不清。根因：旧布局把节点全放在半径 ~42px 的圆环上，53 节点周长仅 ~266px、平均间距 5px，孤立节点斥力不足挤成一团。重写 `_layout()`：初始位置改网格铺开 + 斥力加倍（`k²×2.0/d`）+ 居中引力 + 迭代 600 次 + 归一化后做最小间距 32px 硬性推开兜底（推开目标 32.5px 留浮点余量，最多 100 轮逐对推开）。保持确定性（固定种子 LCG 扰动），同数据每次布局一致。新增门禁 d231（全图/政治经济学/科学社会主义三视图任意两节点圆心间距 ≥ 32px），前端 **1096 项**全绿、`flutter analyze lib test` 零问题） |
| 37 | 概念图谱节点进一步调小、点与点间距进一步拉大；笔记页点笔记从下往上弹出原文那一段 | ✓ **v1.6.4+83 已发布**（用户实报两条：① 图谱节点偏大、点与点太近、仍挤看不清 → 节点半径由 9~16px 缩到 6~10px（直径 12~20px），虚线外圈与标签位置同步内收；最小间距由 32px 拉到 44px（推开目标 44.5px 留浮点余量）；归一化留白收窄（pad 46/34→36/28）让图铺满更多；居中引力 0.01→0.03 让分布更均匀，推开后不再等比缩放回压（改为纯居中），避免缩放把已拉开的间距又压回去；d231 门禁间距升到 44px 并新增画布边界断言（节点不溢出画布）；② 笔记页点笔记直接跳阅读器、还得自己找是哪一段 → `notes_screen` 的 `onTap` 改为 `_openNote()`，用 `showModalBottomSheet` 自下往上弹出新增 `widgets/note_quote_sheet.dart`：按 `chunk_id + para` 走既有 `LocalNotes.paragraphText` 链路取回当初标记的原文段落（金色左边条 + 淡金色底），同时展示自己的笔记与标注词；保留「去原文阅读」为次级操作（跳转后阅读器照旧标出那一段）；无 `chunk_id` 的旧笔记弹层显示「没有记下原文出处」且不给跳转；多选状态下点笔记仍是勾选、不弹层；新增门禁 d232（弹层出现/原文可见/跳转定位/无出处兜底/多选不弹），前端 **1100 项**全绿、`flutter analyze lib test` 零问题） |
| 38 | 更新后大模型配置不再丢失（三份副本 + 启动自动恢复）；旧笔记缺出处时按段落推算补出原文；概念图谱按分类聚拢、全图间距再拉大 | ✓ **v1.6.5+84 已发布**（用户实报四条：① 「每次更新应用后 AI 配置总丢失」→ 前两份副本（`settings.llm_config` 与独立小键 `off_llm_config_shadow`）同住 SharedPreferences 一个存储后端，一起出问题就一起没 → `LlmConfigStore` 新增**第三份独立文件副本** `llm_config.json`（App 支持目录，Web 跳过；保存/清空「三写三清」），启动的 `ensureShadow` 改成「主存储 → 独立小键 → 文件副本」逐级自愈、救回即回写上两层，`restoredFromFileCopy` 让配置页明说「已自动恢复，不用重填」；副本读写失败一律忽略（拿不到目录、磁盘满都不影响保存与页面打开）；② 旧笔记点开只提示「没有记下原文出处」→ `LocalNotes.allNotes()` 后补 `_backfillChunkIds()`，有段落下标却缺 `chunk_id` 时按整本分片表补回并标 `chunk_id_inferred=true`，`NoteQuoteSheet` 加「按当时的段落下标推算」说明（金色左边条 + 提示行），旧数据看得到真原文又不冒充精确出处；③ 全图间距再拉大、④ 分类视图簇内收拢：`_layout()` 改为按分类环形锚点吸住（`ringR=min(w,h)×0.30`）+ 两档最小间距（同簇 48px / 异簇 86px）+ 推开后夹回画布再补轮 + 单分类等比缩放上限 56px（原 110px 被实报「散太开」）；实测 390×523 画布 53 节点：簇内最小 47.9px、簇间最小 85.9px、0 节点出界、单分类「辩证法」由 110.1px 收到 56.0px；门禁 d231 换口径（同簇 ≥46px、异簇 > 同簇×1.4、单分类 ≤62px、节点不出画布），新增 d233（补出处 + 弹层推算说明）/ d234（文件副本落盘、整份本机数据被清也能救回、主动清空不复活、目录不可用不影响保存）；前端 **1107 项**全绿、`flutter analyze lib test` 零问题） |
| 39 | 读书笔记可搜索、可单条/批量删除；概念图谱原文出处逐条核对修正（53 概念→55、64 关系→73） | ✓ **v1.6.6+85 已发布**（用户实报「读书笔记里新增的笔记看不到」→ 根因是阅读器把标签/笔记同时写进笔记与标色两份记录、而标签字段名不同（`g` / `l`），`LocalNotes.allNotes()` 旧实现只读其中一份 → 改为两种记录都收、按「著作+段落+标签+文字」指纹去重（成对时留带原文位置的那条）、纯标色无文字的不进列表；同时笔记页新增搜索（内容/标签/书名，可叠加按书过滤）与删除（行内单条 + 多选批量，配对删除后重建索引，单条确认框用单数文案）；**概念图谱深度审计**另起一条：结构健康（无悬空/自环/重复/孤立），但 23 个概念名在其出处分片里根本不出现、64 条关系里两端同现仅 11 条（如「国家→阶级」引了讲布朗基派纪律的段落）、17 条边两端都不出现 → 16 个概念换出处、43 条关系换出处、4 条换取向（主要矛盾→矛盾 / 群众路线→人民群众 / 新民主主义→人民群众、共产主义）、删 1 条无出处边（垄断→资本积累）、补 2 节点（矛盾的主要方面、形而上学·criticized）与 10 条两端同现的边；新增 `ALIASES` 别名表（15 条，承认原著「能动的革命的反映论」这类同义表述，随离线资产导出、前后端引用都按别名找原句）；新增出处门禁 `test_d236_concept_graph_provenance.py`（7 例）与 `d236_concept_quote_alias_test.dart`（4 例，逐字比对引用确为原文子串）；审计结论见 `docs/概念图谱审计报告.md`；后端 **2220 passed / 2 xfailed**、前端 **1116 项**全绿、`flutter analyze lib test` 零问题） |
| 40 | 学习闭环补全（A/B 两组 8 项）：学习日历与热力图 + 学习周报导出 / 每日一学 / 概念词典 / 记忆抽认卡 / 同主题并读 / 自定义计划（选著作勾章节自动排周）/ 错题「明天再考我」+ 错题一键记成笔记 | ✓ **v1.7.0+88 已发布**（盘点见 `docs/功能补充候选2.md`：A 档 = 数据已算出来但没有入口，B 档 = 用既有语料按真实出处拼。实现上**没有新增后端路由、也没有新造数据源** —— 8 项全部落在 `frontend/lib/offline/local_{calendar,daily,cloze,theme,report,retry_queue}.dart` 与本机已有数据上，单机版照旧不联网可用：① 学习日历把 `LocalDb.tests` 的交卷、掌握度的复习、笔记的创建、计划的打卡四类活动按本地日聚合，色阶以窗口内最大值定档（`1 + ((n-1)*(levelMax-1)) ~/ (maxCount-1)`，旧式 `~/ maxCount` 顶档永远差一档，本轮修掉），负荷只数**已排下次复习时间**的知识点，没排的宁可不画；② 周报的每个数都取自学情/复习/计划三页同一来源（`LocalInsight.motivation()`），连续天数与学情页逐位相同，导出 Markdown 里路线写中文名、不暴露 `route_A`，分享面板不可用时退化为纯文本；③ 每日一学用 **FNV-1a 固定算术**把日期变成种子抽摘句与题目（`Random(seed)` 跨 SDK 版本实现会变），同一天重开同一条，跳过主观题与试做题；④ 概念词典的搜索直接复用图谱内检索的档位（名字全等 → 前缀 → 包含 → 别名/分类/定义），详情里的别名取 `LocalConcepts.aliasesOf()`、原文出处逐条来自真实分片；⑤ 抽认卡只挖**概念名或原文别名真出现在句子里**的那一处，找不到整张卡不出（宁可空着不编），挖的是原文用词时页面明说；⑥ 同主题并读**不许叫「对照译本 / 对照原文」**（没做逐句对齐，写成对照属夸大），只列真实段落、每段可跳回原文；⑦ 自定义计划与模板计划共用 `_install()` 落库，去重保序、不排空周、不重复章节、`perWeek` 夹到 1–14，填了考试日期就走 `squeezeWeeks`；⑧ 「明天再考我」存 `LocalDb.settings['retry_queue']`（不新开存储键，同题只更新到期日、上限 200），重练完必须 `removeAll` 出队，记成笔记走新增的 `LocalNotes.addNote()`、没有真实分片锚点就明确拒绝。门禁：`d250`–`d254` 五组前端测试 70 条 + `d219` 窄屏门禁扩到 **30 页 × 4 组合 = 120 条**（顺手修掉学习日历日期行、抽认卡进度行在 320dp + 1.5 倍字号下的横向溢出，抽认卡/自定义计划里 `ListTile` 套带底色 `DecoratedBox` 的 assert 改成 `Material` 包一层）；前端 **1258** 全绿、后端 **2243 passed + 2 xfailed**、`flutter analyze lib test` 零问题） |
| 41 | 「今日」页收敛：去掉每日一学与记忆抽认卡，概念图谱并入概念词典（D255） | ✓ **v1.7.1+89 已发布**（用户实报「今日复习 / 每日一学 / 抗遗忘 三个功能重复」→ 逐条核实后结论是**机制不重复、入口与命名重复**：到期队列一份、显示面五处（首页条 / 路线图复习卡 / 今日复习页 / 学习日历 / 学习分析），三种叫法，首页还并排三条「今天」横条。修法只动界面层、不动数据与算法、不新增存储键：① 到期队列的渲染只留「今日」页（`ReviewScreen` 直接嵌 `ReviewCard`，不再自绘一套行样式，也不再与路线图各自维护 `_done` 状态）；② 首页三条合并成一条「今日 · 复习 N 项 · 错题 N 道 · 计划待打卡」，三处都 `fresh: true` 读（旧版首页吃 `ApiClient` 30s TTL 缓存，自评完回首页数字还是旧的）；③ 路线图复习卡降级为一行 `_TodayNudge`，自评统一到「今日」页；④ 「今日」页新增两块：错题重练（`LocalRetryQueue`，题目级，**不与 SRS 队列混池**）与计划待打卡（`DailyReminder.checkinPending()` 只看打卡、不受复习优先级影响，可「今天不再提醒」）；⑤ 删掉「每日一学」（`daily_screen`/`local_daily`）与「记忆抽认卡」（`cloze_screen`/`local_cloze`）——前者与「今日」页在「今天做什么」上重合，后者只练概念名与原文用词对应、与词典与并读重复；⑥ 「概念图谱」撤掉功能中心入口，收进概念词典：`_graphLink()` 一行「打开概念图谱」+ 顶栏图标 + 每条详情原有「在图谱里定位」。门禁：`d237` 重写为「今日」页三块 + 首页单条 + 功能中心无旧入口（10 条），`d251` 拆成词典专用并新增「能从这一页进图谱」，「d253」只留并读，`d219` 屏表去掉两屏；`ReviewCard` 标题「该复习了 · 抗遗忘」→「到期复习」、组标题「自评完立刻排下次时间」，`guide_dialog` 使用指引同步改口径；前端 **1242** 全绿、`flutter analyze lib test` 零问题、后端 **2243 passed + 2 xfailed**） |
| 42 | 全文搜索整体下线：入口、离线检索资产、本机路由、后端 route/service 一并移除；写作页论据核对改指「原著浏览」（D256） | ✓ **v1.7.2+90 已发布**（用户实报「全文搜索功能也不要了」→ 全面下线，不留半拆状态。**为什么下线**：全书 22,374 段的正文字面检索，用户的真实找法几乎都是「这段在讲什么概念」，而这件事已由**概念词典**（按名字/原文别名/分类/定义，档位与图谱内检索同一套）和**同主题并读**（同一主题在几部著作里的段落并列）承担；再留一条「自己猜关键词 → 扫命中列表 → 点进段落」的路径，只是把一次点击变成三步。检索资产本身也有代价：`search_corpus.txt` 16.9 MB（U+0001 拼接的整库正文）+ `search_index.json` 1.1 MB 定位表 —— 安装包（压缩后）多出约 6 MB，离线包资产从 42.5 MB 降到 **24.5 MB**（APK 90.3 MB → **84.0 MB**）。**删了什么**：`frontend/lib/screens/search_screen.dart`、`frontend/lib/offline/local_search.dart`、`backend/api/legacy/search_routes.py`、`backend/services/search_service.py`、`frontend/test/d225_search_test.dart`；功能中心条目由 20 项收到 **18 项**；`local_router.dart` 去掉 `case 'search'` 与 `_search()`（**概念词典自己的 `/api/concepts/search` 保留**，命名撞车但语义独立）；`offline_content.dart` 删掉 `ensureSearchIndex()` / `searchCorpus` / `searchChunkRows` / `searchWorks` / `searchMatchRules` 与 reset 项；`legacy/__init__.py` 摘掉 search 注册；`scripts/export_offline_assets.py` 删掉 `build_search()`（资产从 12 项减到 11 项、manifest 不再列 `bytes.search`）。**改为怎么做**：写作训练论据卡的「出处不明的判断请先核对原文 **去检索**」→「**去原著浏览**」，点开 `SourceBrowserScreen`（原著目录 → 阅读器），不再指向已撤掉的检索页。**门禁**：新增 `frontend/test/d256_search_removed_test.dart`（10 条：入口数 = 18 且仍含「原著浏览」/ `lib` 内零处 `SearchScreen`、`LocalSearch` / 路由不再有 `_search` 但仍保留 `LocalConcepts.search` / 写作页改写 / 资产文件不存在 + manifest 无 `search` 分项且总字节 < 26 MB / 导出脚本不再生成检索资产 / 后端文件与注册表清空）；`d185` 的更新日志断言改为「最新一版必须写明全文搜索下线，且任何条目都不许承诺『阅读器内搜索』」（历史条目保留，那是当时的事实）；`d219` 屏表去掉搜索页（**27 屏 × 4 组合**）；`d114` 删除 `test_search_index_matches_corpus`。后端 **2242 passed / 2 xfailed**、前端 **1237 项**全绿、`flutter analyze lib test` 零问题；离线资产重导出 231 works / 22,374 chunks / 总 **24.5 MB**） |

| 43 | 第三轮特色功能 A 档全做：概念的年代（同主题并读按年代切）/ 这句在哪本书里（「今日」页末尾的出处小游戏）/ 学着怎么说（写作页的句式仿写）/ 学习年报（学情页「这一年」）；首页「今天」条常驻（D257–D260） | ✓ **v1.7.3+91 已发布**（盘点见 `docs/特色功能候选3.md`：五环节已齐，缺的是**时间维度 / 归属感 / 表达迁移 / 长期证据**四件，四条都不新增功能中心入口（仍是 18 项）、不联网、不排名。① **D257 今日条常驻**：以前只有「有到期项」才冒出这一条，新用户与当天做完的人都找不到今日页 → `HomeScreen` 无条件渲染 `_TodayBar`，`_summary` 在无待办时如实写「今天没有待办」（渲染为「今日 · 今天没有待办」）。② **D258 A1 概念的年代**：同一份并读结果换排法、零新增路由与存储键——`LocalTheme.byEra()` 把真实段落按十年桶排开（`_dated()`），标题只说「提到它的原话」不说「定义演变」，`works_timeline` 的 `precision` 如实显示（`exact`「1844 年」/`approx`「约 1852 年」/`decade`「19 世纪 40 年代」），未登记年代的著作单列「年代待考」、不硬塞年份；`theme_reading_screen` 页顶加「按著作 / 按年代」分段控件。③ **D259 A2 这句在哪本书里**：`local_origin_quiz.dart` + `origin_quiz_screen.dart`，十句原著原话猜出处，干扰项按「同 `era_id` + 同 `kind` → 同十年 → 任意有年代著作」三级放宽，**`precision=unknown` 的著作不当选项**、同一轮一部著作只出一题、凑不齐 4 选项就少出题（不硬编）；抽句必须真实分片原文、12–40 字、按 `。！？` 切、含 `【】http www. ……` 不抽；成绩存 `settings['origin_quiz']`；入口挂「今日」页末尾、不新增第 19 个条目。④ **D260 A3 学着怎么说**：新增 `backend/content/imitation_patterns.py`（8 个句式：`pat_not_but`/`pat_if_then`/`pat_only`/`pat_because`/`pat_two_sides`/`pat_define`/`pat_instead`/`pat_so`，例句全部是本机真实一句、带 `chunk_id`/著作/段落、`used_works` 保证**一部著作只出一句**，实测 8/8 跨 8 部不同著作）+ 导出 `imitation_patterns.json`（4,656 B）+ `local_imitation.dart`（骨架按顺序匹配、三项 check、`kind:'imitate'` 复用 `writingSubmissions` 不新开键、`minChars=30`/`maxConcepts=5`）+ `imitation_screen.dart`（练习页点得回原文），入口插在写作页 `_intro()` 与首题之间；反馈**只说「结构对齐 N / M」、绝不换算百分制**，明说「结构练习，不评思想深度」。⑤ **D260 A4 学习年报**：`LocalCalendar` 周数上限 26 → **53 周**（热力图默认仍 12 周）并补 `timestampOf()` 公共时间戳解析；`local_year_review.dart` 的每个数都同源（天数/连击取 `studyCalendar` 日格、正确率取 `attemptsForRoute` 窗口内、笔记取 `allNotes()`、掌握取 `LocalInsight.overview()`），**活跃不足 7 天 `available=false`**、界面直说还差几天不造空报表；`year_review_screen.dart` 印章用 `CustomPainter` 自绘（双圈 + 年份，纯装饰不承载数字）、可导出文字版；入口挂学情页「这一年」卡（`_yearReviewCard()` 在 FSRS 拟合与数据管理之间）。⑥ **顺手修掉的旧账**：删 `test/d253_cloze_theme_test.dart`（D255 删了 `local_cloze`/`cloze_screen`，测试文件漏删，`flutter analyze` 一直是红的）；`d185` 门禁改为「按下线那一版 1.7.2 定位」而不再要求每个新版本都念一遍下线公告；`d237` 的「没有到期的东西时首页不加条」改为断言「今日 · 今天没有待办」。**门禁**：前端 **1257 项**全绿、`flutter analyze lib test` 零问题、后端 **2246 passed + 2 xfailed**；`d219` 窄屏门禁扩到 **30 屏 × 4 组合 = 120 条**（新增学着怎么说/这句在哪本书里/学习年报，首次跑即 0 溢出）；新增 `test/d260_imitation_year_test.dart` 8 条与 `backend/tests/test_d260_imitation_patterns.py` 4 条（例句必须逐字存在于其 `chunk_id` 分片、骨架标记按顺序出现、一部著作只出一句）；离线资产重导出 **231 works / 22,374 chunks**、manifest 新增 `imitation_patterns`（24,526,042 → **24,530,698 B**，仍 < 26 MB 门禁）；APK **84,339,619 B**；GitHub Release `471281232`、gh-pages `695530f`、线上 `version.json` = 1.7.3 / 91） |
| 44 | 第三轮特色功能 B 档三项（B1/B2/B3）+ D261 导读直达图谱：① **D261 章节导读「图谱」按钮**：`本章知识点` 每行行尾加一枚「图谱」按钮，按**字面**从硬到软把知识点对到核心概念（同名 > 原文别名 > 名字里含概念名/别名取最长标记），对不上就不显示按钮、并列多条弹小表让用户选，**不做同现匹配、不按 `source_chunk_id` 猜**；点中直达 `ConceptGraphScreen(initialFocusName:)` 并放大 1.6× 定位（实测 108 条教学点中 71 条可对上、37 条无按钮）。② **D262 B2 阅读器「关于这本书」**：点顶部书名弹层看写作年代 + 「同期在写什么」（同一 `era_id` 年代带的其它著作，按年代距离→同年份→书名排序取前 3，点开直接读）+ 「同期发生了什么」；**不放底栏**（底栏高度一变就触发整本重新分页）；年代一律如实、`precision=unknown` 只写「年代待考」不推定，底部明写这一条；`LocalTimeline` 补 `eventRowsOfWork`/`eraOfWork`/`contemporariesOfWork`。③ **D263 B1 学情看板「分类掌握」**：六分类（唯物论/辩证法/认识论/历史观/政治经济学/科学社会主义）各一段三段条；**按知识点（108 条）算、不按概念算**，同一知识点对上多个概念只取 `nodeConcepts()` 第一个，对不上概念的 37 条如实报 `unmapped`，三档只在五级掌握度上归并、**不改写分数**；概念资产读取独立成 `_loadCategories()` 不进主 `_load()` await 链（否则加载圈不停、`pumpAndSettle` 超时）。④ **D264 B3 概念详情「常见误解」**：`concept_graph.py::MISCONCEPTIONS` 给 **20 个高频概念**各写三层——①误解话术 ②一句话纠正（前两层是教学口径，绝不写「原著说」）③`chunk_id` + 原著原话（逐字取自真实分片、句中出现概念名或别名、可点回原文）；`concept_with_misconceptions()` 供 `concepts.json` 与 `/api/concepts/detail` 同口径；前端共用 `ConceptMisconceptionBlock`，块标题写明「教学口径，非原著原文」、引文另起一行标「原著原话」，其余 35 个概念不显示这一块（不给空壳）。**门禁**：前端 **1288 项**全绿、`flutter analyze lib test` 零问题、后端 **2350 passed + 2 xfailed**；新增 `test/d261_chapter_node_graph_test.dart`(10)、`test/d262_about_work_test.dart`(9)、`test/d263_category_mastery_test.dart`(7)、`test/d264_concept_misconception_test.dart`(5)、`backend/tests/test_d264_concept_misconceptions.py`(104)；离线资产重导出 **231 works / 22,374 chunks**、manifest 总字节 24,530,698 → **24,538,953 B**（仍 < 26 MB）。**功能中心仍 18 项**（三处都长在已有页面里）。**v1.7.4+92 已发布**（Release `471347300`、gh-pages `35f48f9`、线上 `version.json` = 1.7.4 / 92） |
| 45 | 功能中心按使用频率重排（D265）：`tools_screen` 的 18 个入口改成「越常用越靠上」分五组落位——**每天用**（今日 / 原著浏览 / 学习计划）、**每次学完会点**（错题本 / 读书笔记 / 概念词典）、**隔几天看一次**（学习分析 / 学习日历 / 我的勋章 / 同主题并读）、**想深挖时才用**（思想史脉络 / 写作训练 / 对话历史）、**配置与说明**（语音包 / 大模型 API / 本机数据 / 关于 / 法律与隐私）；组内按学习闭环先后（读 → 测 → 记 → 回顾 → 配置），组变化时插一行组标题（`_groupedTiles()`）。**只动顺序、不动入口**：仍是 18 项（d256 数条目那条继续拦住），原页面、原路由、原存储键一概未动。门禁：新增 `test/d265_tools_order_test.dart` 4 条（18 项 / 顺序与分组归属 / 每组连续 / 界面五组标题各一次且「今日」在「原著浏览」上）；`d193`、`d256` 的入口名正则改为取第二个字符串（第一个参数已是分组名）。**门禁**：前端 **1292 项**全绿、`flutter analyze lib test` 零问题、后端 2350 passed + 2 xfailed。**v1.7.5+93 已发布**（Release `471379346`、gh-pages `9d0eea3`、线上 `version.json` = 1.7.5 / 93；顺手删掉远端一个早年误打的轻量 tag `v1.7.5`（它指向 v1.4.14 的提交），换成指向本版的 annotated tag） |
| 46 | 《大众哲学》第五章「思想和范畴」设专章（D266）：章节与知识点审计的最后一项 P1-1 收尾 | ✓（2026-12 的章节与知识点审计（`docs/章节与知识点审计报告.md`）发现全书篇幅最大的一章——第五章「思想和范畴」134 个分片（占该书 35%，讲本质与现象、形式与内容、必然与偶然、可能性与现实性）不在任何章节范围里，D179 当初把「第五章不属于任何一章」写进了门禁，于是正文在库里、可经「原著浏览」读到，却进不了学习路径；审计时先只补了导读交代，用户随后决定「现在就加」。落地：① `routes.py` 新增 `sec_A_10`「范畴论：本质、形式、必然与可能」（收尾时改名，见第 47 行），route_A `order_index=3`（紧跟 sec_A_02 提纲，后面各章顺序号顺移）；② `chapter_content.py` 配 5 段导读（思想的秘密 / 现象与本质 / 形式与内容 / 必然与偶然 / 可能性与现实性）+ 3 个讨论题，出处注明 1979 年三联书店版、明写「导读非原著正文」；4 个知识点 `kn_a10_essence/form/necessity/possibility`（锚 `CH-DZ-289/306/344/372`，能力维度全为辩证法）；③ `section_scopes.py` 登记第五章范围（`CH-DZ-247`~`CH-DZ-380`，134 片），与 sec_A_00（86 片）、sec_A_01（160 片）互不重叠、三章合计正好 380 片；④ 题库 12 道手写题（10 客观 + 2 应用），再按 D176 口径由 `expand_quiz_bank` 补 6 道费曼自述/应用题（这 6 道后来换成手写，见第 47 行），route_A 169 → 187、全库 418 → **436 道**；⑤ 延伸阅读新增 `content/reading_extensions_d266.py` 3 条（列宁《哲学笔记》、艾思奇《辩证唯物主义历史唯物主义》、《自然辩证法（辩证法作为科学·节选）》），全部挂库内已有正文、可点开读原文。门禁同步：`len(SECTIONS)` 32 → 33（22 个测试文件、35 处）；`test_d179` 由「第五章不属于任何一章」改写为「第五章归 sec_A_10 且与前四章不重叠」；`test_d182` 的登记范围内加上 sec_A_10；`test_d152` 要求地基三章仍是 0/1/2 号位（新章让到 3）；`test_recommendation`「A_02 之后下一章」由 A_06 改为 A_10；离线资产重导出（231 部 / 22,374 片）并重生成 21 条路径的 API 黄金样本。**33 章 / 112 个知识点（概念 109 条）/ 436 道题**，后端 **2397 passed + 2 xfailed**、前端 **1292 项**全绿、`flutter analyze lib test` 零问题） |
| 47 | 《大众哲学》第五章：节标题进阅读页 + 章名与题目收尾（D267） | ✓（① **节标题**：`text_loader.py` 按文件白名单识别「一 哲学并不神秘——哲学与日常生活的关系」这类行内小标题（当前只登记《大众哲学》——通用正则会把「一、本党定名为……」这类正文条目当标题），节名只写进 `source_location` 与分片新增的 `section` 字段，分片正文 / id / 数量一律不动（全量 22,330 片比对：数量、id、正文哈希三样全不变，跨节合并 0 处）；前端 `reader_paginator.dart` 新增可选 `headings` / `headingStyle`（标题高度用与渲染同一份样式量，不传时行为与旧版完全一致），`work_reader_screen.dart` 在每节第一段上方画节名，正文首行自带节名的 12 片不重复画。② **收尾**：章标题「范畴论：本质、形式、必然与可能」改为「思想和范畴：看得见的变化背后」（前半用原书章名，后半用本章抓手）；6 道生成式模板题（通用句式「请用自己的话阐述「X」的含义」）换成手写题，题干落在七十二变 / 老虎与蚂蚁 / 在劫者难逃 / 猫吃老鼠，题号、节点、类型、锚点全不动，题数仍 436、模板题存量仍 69。③ **门禁**：`backend/tests/test_d267_section_headings.py`（6 项：24 节不缺号、出处带主标题且以章名开头、380 片与正文首行一字不变、非白名单著作无节名、全库出处 ≤50 字、第五章仍能裁到 134 片）、`frontend/test/d267_reader_section_heading_test.dart`（5 项：标题只记在段落第一页、不传 headings 行为不变、有标题时分页数不减少、跳页后节标题真的画出来且无溢出、正文自带节名不重复画）。④ **顺带**：`test_analytics_interleaved` 的 `_seed` 改为按题库真答案作答（原来「一律答 A」依赖上一轮已打散的答案分布）。⑤ **验证**：后端 2403 passed + 2 xfailed、前端 1297 项全绿、`flutter analyze lib test` 零问题；离线资产重导（+`section` 字段，24.9 MB）、黄金样本 21 路径。**遗留**：`<20 字` 段落丢弃（229 部 / 5,737 行 / 52,021 字，其中真句子 1,335 行）登记为已知限制、不补，理由与单本定向修法见审计报告 9.7） |
| 48 | 四对基本范畴进概念图谱与概念词典（D268）：现象与本质 / 形式与内容 / 必然与偶然 / 可能性与现实性 | ✓（D266 给《大众哲学》第五章设了 4 个知识点，但图谱里一直没有这四对范畴 —— 词典搜不到、导读里那 4 个知识点右侧的「图谱」按钮不出现（D261 一条都对不上就不给按钮）、分类掌握把它们算成「没对上」。做法：每对范畴建 **1 个复合概念**（不拆成「现象」「本质」八个单点，与既有「矛盾的普遍性与特殊性」同颗粒度）→ 55 / 73 变 **59 / 80**；7 条边**每条都能落回一句原文**（`CH-DZJX-080` 把四对范畴并列讲全，`CH-DZ-308` 讲形式造成假象、模糊内容，`CH-DZJX-186` 讲可能是对立统一规律的更进一步具体化、现实由必然性决定而细节受偶然性影响），找不到出处的边一条不加；别名按原著词序登记（「本质和现象」「必然性」「偶然性」等，原著与教材词序相反）；连带修：分类掌握能对上 71→75 条、辩证法分类 7→11 概念、有考点概念 16→20；检索档位补上文档一直写着的「别名/分类」一级（前后端同改、返回结构不变）——按原著词序搜「本质和现象」「必然性」也能命中，同主题并读按名字+别名扫全库 22,374 段、四对范畴各命中 6～7 部著作（并修掉冷启动时别名表还没加载、搜「必然与偶然」直接空结果的缺陷，1.7.8）；图谱布局的簇环半径改成随节点数增长（0.30+0.01×(n−55)，≤55 点时与旧版一致）、推开设为三轮，同簇最近点距 47.3px（门禁 ≥46，加概念前一度掉到 44.6）；新门禁 `test_d268_concept_pairs.py`（两端同现 + 不拆单点 + 知识点同名）与 `d268_concept_pairs_test.dart`，`test_d236` 基线 55/73→59/80；后端 2410 passed + 2 xfailed、前端 1304 项全绿、analyze 零问题） |
| 49 | 《关于费尔巴哈的提纲》6 个真范畴进图谱（D269）+ 并读拆词兜底 | ✓ **v1.7.9+97 已发布**（报告第十一节复查：112 条知识点里 37 条连不上概念，其中唯一「该补而没补」的是《提纲》6 条——**对象性活动 / 世俗基础 / 市民社会 / 人类社会 / 立脚点 / 改变世界**，原文成句出现、2～8 部著作有话说，图上和词典里却查不到。做法：每条都挂**真讲到它**的分片（`CH-MLTH-001/004/005/009/010`），定义按教学口径重写、不伪造引文；共加 **10 条边**（对象性活动↔实践、对象性活动→直观、世俗基础↔实践/矛盾、市民社会↔人类社会/人的本质/立脚点、人类社会↔立脚点、实践→改变世界、改变世界→认识），每条边两端都在同一段里出现过（`CH-MLTH-009` 一句话同时撑起市民社会 / 立脚点 / 人类社会三条边）→ 59 / 80 变 **65 / 90**、两端同现 85/90；另补 **6 组「教学口径 → 原著用词」别名**（社会关系总和→人的本质、资本主义积累→资本积累、按劳与按需分配→按劳分配、交往形式→生产关系、政权→国家、两步走→新民主主义），知识点能对上概念的从 **75 条升到 87 条**（剩下 25 条全是「革命不是请客吃饭」这类命题式考点，明确不做成词条）。**同主题并读**：整词零命中时按 `与/·/、/／/＝` 拆词分头找（分隔符**不含「及」**——「普及」的第二个字就是「及」，拿它当分隔符会把「普及与提高」拆成「普」「提高」），界面如实写明用了哪几个词、两半不在同一句里；拆词只在整词零命中时走，绝不把「实践」这种单词误拆、也不往原文塞词。连带修两处存量门禁：① `d231` 布局——65 个点时「所有跨簇点对 ≥86px」几何上放不下（65×π×43² = 377k px² > 画布 304k），簇间目标改为按画布能容下的平均点距（`sqrt(面积/点数/0.866)`，下限 70、上限 86），并让「别铺太开」的 56px 上限只管 ≤12 点的小图（全图 65 点时那个上限等于把整张图等比缩小，推开又压回 35px）；② 阅读页「看这一段的要点」面板给 `ListTile` 套上透明 `Material`（面板底色是 `DecoratedBox`，面板空着时不暴露、一有概念就触发水波纹不可见断言）。新门禁 `test_d269_tigang_concepts.py`(4) + `d269_tigang_concepts_test.dart`(5)；后端 **2414 passed + 2 xfailed**、前端 **1313 项全绿**、analyze 零问题） |
| 50 | 同主题并读补「切主词」兜底（D270） | ✓ **v1.7.10+98 已发布**（第十一节结论的第二步：知识点标题多是总结句（「实践观点」「巴黎公社经验」「阶级斗争是历史动力」），原文不会这样连写，整词与拆词都零命中。现在按**明确的切分点**切主词再搜：① 去括号补充（「调查研究（领导方法）」→「调查研究」）；② 按最早出现的「是 / ：/ 的」取前半（「阶级斗争是历史动力」→「阶级斗争」）；③ 削名词尾巴（方法 / 观点 / 经验 / 组织 / 规律 / 使命 / 总和 / 批判 / 特征 / 规定 / 工具 / 动力 / 前提 / 作用 / 问题 / 形式 / 关系，长的优先），并顺带吃掉「四重 / 三项 / 五大基本」这类数量修饰与句尾虚词（「人的本质不」→「人的本质」）；**命中即停、只报真正搜到的那一个词**（否则「对立统一是辩证法的核心」会同时报出「对立统一」和「对立统一是辩证法」，界面成半句残句列表）；切出来不足 2 字的直接丢（「农民同盟军」宁可报零命中，也不切成「农民同」去凑不相干段落）。界面分两句说：拆词是「两半不是同一句里并提」，切主词是「原文没有把「X」这样连写，下面是按「Y」找的段落」（数据层新增 `splitKind`: `pair` / `head`）。效果：112 条知识点里并读能搜到的 **80 → 104**、零命中 **32 → 8**（切主词救回 24 条，拆词 25 条）；剩下 8 条原文确实没这说法（农民同盟军、没有调查没有发言号、反对本本主义、从现实关系出发、中国革命两步走、农轻重关系、不同方法解决、文艺为人民大众），照旧如实报没有。门禁 `d253_theme_test.dart` 加 4 条（切主词命中即停 / 不误切单词与真零命中 / `headPhrases` 不出碎词 / 页面文案分开说）；后端 **2414 passed + 2 xfailed**、前端 **1317 项全绿**、analyze 零问题） |

### 构建信息（v1.4.28 重打，合规加固后）——**历史记录**

> 当前版本、安装包与改动说明一律以 **[Releases](https://github.com/cstuffrogers/study-mlm-ai/releases/latest)** 为准。
> 下面这一节保留的是 v1.4.28 那次重打的构建记录，用来说明签名与体积口径，**不是最新产物**。

| 产物 | 路径 | 大小 |
|---|---|---|
| 安卓安装包 | `xxmz-1.4.28-android-universal.apk` | 74.4 MB（78,056,700 B） |
| 安卓构建产物 | `frontend/build/app/outputs/flutter-apk/app-release.apk` | 同上（sha1 `719c8c5f927b76eab674757c5824b237659a68d7`） |
| Web 静态站 | `frontend/build/web/` | 72 MB |

- **签名已换成自建 release keystore**：`apksigner verify --print-certs` 显示
  `CN=xxmz, OU=Study, O=xxmz, L=Beijing, ST=Beijing, C=CN`，SHA-1 `d08bdd35c3b7a14652d185e14fc9cc2dbf6223d1`；
  不再是 `CN=Android Debug`。口令在 `frontend/android/key.properties`（已被 `.gitignore` 忽略），
  keystore 在 `frontend/android/keystore/xxmz-release.jks`——**丢了就再也发不了更新包，请离线备份**。
- 权限仍只有 `INTERNET`（详细核对：无第三方 SDK、无埋点、无广告）。
- 体积 74.4 MB（v1.4.28）。增量仍在 `assets/flutter_assets`（离线数据约 23.4 MB）与通用 ABI 的多架构原生库。

- **229 部原著 / 22,330 分片**（含 D127 考茨基 4 篇、D128 硬换行还原、D131 提纲统一库内通行本、D140 章节正则收紧补回 9 段正文、D141 镜像同书重出去重 -47 段）。前端测试 **920** 项全绿；`flutter analyze lib test` 零问题；后端 **2208 passed + 2 xfailed**（0 skipped）。
- **原文空白规范化（D217）**：扫描件里的着重号（黑体）转换后留下词两侧的 ASCII 空格（「只是从 客体 的或者 直观 的形式去理解」），在生成分片时按 `backend/content/text_normalize.py` 统一清掉——**只删空白、不改一个字**，章节标题的序号空格、人名行、目录条目照原样留。放在分片层而不是改 `sources/texts` 的原因：分片 id 按段落序号编，改源文件会让 3,863 个分片换内容、知识点锚点与题库出处全部错位。
- 三个分片数各自的口径（**都是预期，不是不一致**）：
  - **22,330** = `all_book_chunks()`：229 部本书的分片（书目与分片浏览用全量）。
  - **22,202** = `retrievable_chunks()`：再剔「选集目录序言」等导览专用条目，是 AI 对话实际建的索引。
  - **22,374** = 离线导出 `content_provider.all_chunks()`：在上面基础上**加上统编教材的「正典注释」「正典解析」两层**（44 片，是我们自己写的注疏，`logical_type` 是 annotation/analysis，**不算原著**——所以原著书单 `works` 是 229，不含这两层；分片本身仍可按 id 取到，对话溯源要用）。

## 电脑端（Windows / macOS / Linux）

三种用法，按「要不要装东西」挑一个：

| | 要装什么 | 联网 | 怎么更新 | 适合谁 |
| --- | --- | --- | --- | --- |
| **① 网页版**（最省事） | 只要浏览器 | 每次打开要联网 | 刷新即最新 | 想马上看看、不介意联网 |
| **② 本机离线版** | Python 3.10+ | 装好后不用联网 | 换压缩包 | 要断网看、数据只留在自己机器 |
| **③ 源码开发版** | Python 3.10+、Flutter SDK、Git | 不用联网 | `git pull` + 重建前端 | 要改代码、跑测试、自己打 APK |

### ① 网页版：零安装

打开 **<https://cstuffrogers.github.io/study-mlm-ai/>**，不用下载任何东西。
近两年的 Chrome / Edge / Firefox / Safari 都可以（不支持 IE）。

想要一个桌面图标：Edge 菜单 → 应用 → *安装此站点为应用*；Chrome 菜单 → 投放、保存和分享 → *创建快捷方式*（勾上「在窗口中打开」）。

- **数据**：存在浏览器本地（IndexedDB / localStorage），不上传任何服务器；换浏览器、清站点数据、无痕窗口都会看不到原来的记录。
- **备份**：网页版暂不支持导出备份文件（导出 / 恢复只有安卓版 APP 有）。在意学习记录就用 ② 或安卓版。
- **离线**：首次打开要联网把程序和原文数据取下来；本项目关掉了 Service Worker 缓存，所以**刷新页面时仍需要联网**。
- **更新**：再打开一次就是最新版。若界面没变，`Ctrl+F5`（macOS `⇧+⌘+R`）强刷。

### ② 本机离线版：只要 Python，断网也能用

**必要软件：Python 3.10 或更高版本** —— <https://www.python.org/downloads/>。
Windows 安装时**务必勾选** *Add python.exe to PATH*；macOS 可 `brew install python`；Linux 用系统包管理器装 `python3`。

除此之外**不需要** Docker、PostgreSQL、Redis、Node.js，也**不需要** Flutter 或任何后端服务。

**安装**

1. 到 [Releases](https://github.com/cstuffrogers/study-mlm-ai/releases/latest) 下载网页包 `xxmz-<版本>-web.zip`（当前是 `xxmz-1.7.10-web.zip`，约 26 MB）；
2. 解压到任意目录（**路径别太深、别带特殊字符**，省得命令行出问题）；
3. Windows 双击 `start-windows.bat`；macOS / Linux 在终端执行 `./start.sh`（首次可能需要 `chmod +x start.sh`）；
4. 浏览器会自动打开 <http://localhost:8080>，没自动打开就手动输入这个地址。

那个黑色命令行窗口**不能关**——关掉服务就停了。压缩包里的 `README.txt` 也写了同样几步。

- **数据**：同样只在浏览器本地存储，请求不经过任何服务器（包里没有后端）。
- **更新**：下载新版压缩包，解压覆盖原目录即可；学习记录在浏览器里，不受影响。
- **换端口**：`python serve_frontend.py 8090 .`（Windows 改 `start-windows.bat` 里的 `8080`）。
- **为什么没有 Windows `.exe` / macOS `.dmg` 安装包**：桌面端打包要额外的原生工具链（Windows 需 Visual Studio C++ 生成工具、macOS 需 Xcode），本项目目前只出安卓包与网页包。电脑上统一走「浏览器 + 本地静态服务」，用的是同一套 Flutter Web 界面，用法和桌面应用一样。

### ③ 源码开发版：跑后端、改代码、自己打 APK

**必要软件**

| 软件 | 用途 | 是否必须 |
| --- | --- | --- |
| Python 3.10+ | 后端（FastAPI）与各类脚本 | **必须**。Windows 的 `一键安装.bat` 检测不到会自动静默装 Python 3.12 |
| 浏览器（Chrome / Edge） | 打开界面 | **必须** |
| Git | 拉代码、`git pull` 更新 | 可选（下 ZIP 也能跑，但没法增量更新） |
| Flutter SDK（Dart 3.12+，用最新 stable） | 构建网页前端、打 APK | 只跑后端可以不装；但**不装就没有网页界面**（脚本会提示「仅后端 API 可用」） |
| Docker + PostgreSQL + Redis | 模式 B 全功能（向量检索、持久库） | 可选。默认的「模式 A 轻量模式」完全不需要 |

**安装 / 启动**

```bash
git clone https://github.com/cstuffrogers/study-mlm-ai.git
cd study-mlm-ai
```

- **Windows**：双击 `一键安装.bat`（首次装依赖）→ 双击 `一键启动.bat`（启动并自动打开浏览器）→ 停止用 `停止.bat`。
- **macOS / Linux**：`./一键安装启动.sh`（一步装好并启动）；停止 `./一键安装启动.sh stop`。

装好后：界面 <http://localhost:8080>，接口文档 <http://localhost:8190/docs>。
**没有登录页、没有账号密码**，打开即用（固定演示用户 `demo_user`）。

**更新**

```bash
git pull
# 前端有改动时要重建，否则页面还是旧的（后端改动只需重跑 一键启动.bat）
cd frontend && flutter build web --pwa-strategy=none --no-web-resources-cdn --no-tree-shake-icons
```

后端依赖有变化时重跑一次 `一键安装.bat` / `./一键安装启动.sh install`。

> 更细的依赖安装、模式 B（Docker + 向量库）、在线大模型 Key 配置、测试命令，见下面《快速开始（联网 / 开发版）》。

## 单机安卓版（无后端，推荐给终端用户）

**装好后不联网也能用**：不需要 Docker、不需要启动后端、不需要任何 API Key。

```bash
# 1) 重新导出离线数据（改了原著/题库/路线后必须重跑）
python scripts/export_offline_assets.py
#    导出脚本会把「著作名集合 + 分片总数」的 sha1 写进 manifest.json 的 fingerprint；
#    忘了重跑会被后端门禁抓到：
#      cd backend && python -m pytest tests/test_d114_offline_assets_fresh.py -q
#    同目录还导出 work_sections.json（书 → 章节反向索引），
#    阅读器顶部「这本书在路线里的哪几章」与书单的「N 章」都读它；
#    原著漏挂路线会被 tests/test_d114_route_covers_all_books.py 抓到。

# 2) 先杀残留 java 进程（否则 aapt2 守护进程会连锁报
#    `AAPT2 Daemon startup failed / Please check if you installed the Windows Universal C Runtime`，
#    报错与资源本身无关，改 XML/删 PNG 都无效，只有杀进程能恢复）
taskkill //F //IM java.exe

# 3) 打安卓包（release 签名读 android/key.properties；缺失才回落 debug）
cd frontend
flutter build apk --release
# 产物：frontend/build/app/outputs/flutter-apk/app-release.apk
# 核对签名：apksigner verify --print-certs <apk>   # 应为 CN=xxmz，不是 CN=Android Debug
```

- **数据来源**：构建期把 `sources/texts` 正文、章节导读、题库、概念卡、红线规则、阈值参数
  编译进 `frontend/assets/offline/`（`meta/knowledge/quiz/chunks.json` + `sections/*.json`），随 APK 分发。
- **运行时**：`frontend/lib/offline/` 里的 `LocalRouter` 顶替原来的 HTTP 层，界面代码零改动；
  掌握度 / 门控 / 间隔复习 / 判分 / 校准 / 推荐 / 激励 / 分析 全部在 Dart 侧按后端同一套公式重算。
- **对话（默认）**：本机「原文检索（字符 n-gram）+ 概念卡 + 苏格拉底追问」生成回答，
  只引用库内真实原文（红线：不伪造引文），偏离表述由 `LocalGuard` 拦下，可切「批判性阅读」分析。
- **对话（可选在线）**：功能中心 →「LLM 大模型 API 配置」填 API Key / Base URL / 模型
  （OpenAI 兼容：通义 / DeepSeek / 文心 / Kimi / 智谱均可），保存即生效、可先「测试连接」。
  凭证只写本机 `SharedPreferences`、不上传，GET 只回掩码；模型输出同样过立场层，
  偏离即拦截并回落本机回答；断网/超时自动回落，回答上方标注「本机引擎 / 在线模型」。
  实现见 `frontend/lib/services/llm_{config_store,client}.dart` 与 `offline/local_router.dart::_llmConfig`。
- **学习数据**：只存在本机 `SharedPreferences`（无账号、无上传）；卸载即清空。
- **已知取舍**：原文分片约 15MB，首次进入原文/题库页需 1~2 秒解析（已懒加载）；应用常驻内存随之增加。

## 快速开始（联网 / 开发版）

### ⚡ 一键安装 / 一键启动（推荐）

> 普通用户（只想在电脑上用起来）请先看上面的《电脑端》，不需要 Flutter、不需要 Git。下面是开发者用的源码方式。

**Windows**：双击根目录的 **`一键安装.bat`**（首次安装依赖），然后双击 **`一键启动.bat`**。
启动后自动打开浏览器；停止双击 **`停止.bat`**（或直接关窗口）。

**Git Bash / Linux / macOS**：
```bash
./一键安装启动.sh          # 安装 + 启动（一步到位）
./一键安装启动.sh install  # 仅安装
./一键安装启动.sh start    # 仅启动
./一键安装启动.sh stop     # 停止
```

脚本做的事：① 建虚拟环境 `backend/.venv`（复用本机已装依赖，秒建）+ 装 `requirements.txt`；② 由 `.env.example` 生成 `backend/.env`；③ 有 Flutter 则构建前端（可选）；④ 轻量模式启动后端 `:8190` + 前端静态服务 `:8080`，打开浏览器。

> 所有逻辑在 `scripts/oneclick.py`（纯标准库），`.bat`/`.sh` 仅为薄封装（避免 Windows GBK 控制台中文乱码）。

**常见故障：双击 `一键安装.bat`，窗口里只有一行 `Press any key to continue`。**
这不是项目的问题，是这台机器上没有**可用的** Python 3：很多 Windows 上 PATH 里的 `python` 只是「应用执行别名」占位程序（`%LOCALAPPDATA%\Microsoft\WindowsApps\python.exe`），运行它不打印任何东西、只弹微软商店，所以窗口看起来是空的。现在 `一键安装.bat` 的处理是：① 不再信 `where python`，而是**真的执行**每个候选（`python` / `py -3` / `python3` / `python.org` 默认安装目录，只看 major=3）并回显找到的版本；② **一个都没有就自动下载并静默安装 Python 3.12**——用户级安装（`InstallAllUsers=0`，装到 `%LOCALAPPDATA%\Programs\Python\Python312`，**不需要管理员权限**，约 27 MB），安装包依次从华为云 / npmmirror / 官方三个源取，校验大小与 PE 头再执行，装完按绝对路径探测（当前窗口的 PATH 是启动时快照，不会自动带上新装的解释器）；③ 只有下载或安装真的失败，才停下来说明原因与手动修法（装 Python 3.10+ 且勾选 *Add python.exe to PATH*，或在 设置 → 应用 → 高级应用设置 → 应用执行别名 里关掉 `python.exe`/`python3.exe`）。`一键启动.bat` / `停止.bat` 只探测不下载（先找 `backend\.venv` 里的解释器）。

### 🔑 网址 / 账号 / 密码

| 项 | 值 |
|---|---|
| **网页界面** | http://localhost:8080 |
| **接口文档（Swagger）** | http://localhost:8190/docs |
| **登录账号 / 密码** | **无 —— 本系统当前没有登录页，打开即用** |
| 当前用户身份 | 固定演示用户 `demo_user`（前端常量，后端按此用户记录学情） |

说明：本系统**没有登录页、无鉴权子系统**（认证路由 `auth_routes.py` 与进程内用户库 `user_store.py` 已删除），打开即用，所有页面默认以 `demo_user` 直接使用。若要支持多用户/鉴权，需从零重新引入整套认证体系。

### ℹ️ 关于页

首页右上「功能中心」→「关于」展示应用名称、客户端版本（`frontend/pubspec.yaml` 的 `1.4.7+28`）、服务端版本（`backend/app.py` 的 `0.1.0-mvp`）、包名、技术栈与本地地址，以及项目 GitHub 地址、作者/版权和使用说明入口。

「功能中心」另有「**法律与隐私**」入口，含隐私政策、用户协议、免责声明、内容来源与著作权说明、AI 生成内容提示。运营者名称/邮箱/APP 备案号未配置时，该页顶部会显示醒目待办横幅——**未补齐不可上架**。

> 版本与名称均取自仓库内权威文件；本仓库**没有** `.git`/remote、LICENSE 或 author 字段，所以 GitHub 地址与作者默认显示为「未配置 / 未声明」，不会编造或用第三方仓库冒充。补填方式二选一：① 在关于页点「编辑项目信息」（存本机 `shared_preferences`，仅本机生效）；② 直接改 `frontend/lib/config/app_meta.dart` 里的 `githubUrl` / `author` 常量（随代码生效）。

### 模式 A：轻量模式（无 Docker，最快验收，一键脚本默认用此模式）

后端用 Mock LLM + 规则召回 + 内存对话，**不需要任何外部服务**（DB 懒加载，`AUTO_CREATE_TABLES=0` 时完全不碰 asyncpg），学习闭环引擎用 SQLite 内存库（`LEARNING_DB_MODE=memory`）。

```bash
cd backend
pip install -r requirements.txt
# 用 python -m uvicorn 确保走装了依赖的 Python（不是全局 uvicorn.exe）
AUTO_CREATE_TABLES=0 python -m uvicorn app:app --host 0.0.0.0 --port 8190
```

验证闭环（4 用例：解释+溯源 / 越狱拦截 / 辩难豁免 / 偏离拦截）：

```bash
pip install websockets
python demo_e2e.py
```

前端：

```bash
cd frontend
flutter pub get
flutter run -d web  # 开发模式，或 windows / chrome
```

生产构建（打成静态站点，由 `scripts/serve_frontend.py` 无缓存托管）：

```bash
flutter build web --pwa-strategy=none --no-web-resources-cdn --no-tree-shake-icons
# ↑ --no-web-resources-cdn 关键：把 CanvasKit 打进本地 canvaskit/ 目录，
#   否则默认从 www.gstatic.com 拉取——国内网络访问不到会导致【页面一片空白】。
# ↑ --pwa-strategy=none：禁用 Service Worker，避免旧缓存导致白屏。
# ↑ --no-tree-shake-icons 关键：Flutter 的图标 tree-shaking 不会收录「框架自动注入」的
#   图标（AppBar 返回箭头 arrow_back、下拉箭头 arrow_drop_down、close、check 等），
#   这些码点缺失后 CanvasKit 会渲染成【方框内带 X】的 .notdef 豆腐块（左上角返回箭头即如此）。
#   因此必须关闭 tree-shaking，打包官方全量图标字体（1.57MB，localhost 无所谓）。
# 字体已随包（assets/fonts/Deng.ttf 等），web/flutter_bootstrap.js 把字体回退基址
#   指向本地 assets/fonts/，全程不请求 fonts.gstatic.com，中文不再乱码。
# 前端由 scripts/serve_frontend.py 托管会带 no-cache 头，避免旧 main.dart.js 被浏览器
#   启发式缓存（Flutter 的 main.dart.js 文件名不含 hash，缓存住就会“改好了仍显示旧bug”）。
```

> 若浏览器打开只有白屏：多半是构建时没加 `--no-web-resources-cdn`（CanvasKit 走 gstatic 被墙），
> 或旧 Service Worker 缓存。重新用上面命令构建并强制刷新（Ctrl+F5）即可。
>
> 中文乱码 / 字体下载超时（`fonts.gstatic.com`）：本项目已内置中文字体并把回退基址本地化，
> 正常构建后不会再出现。若自行改动构建，请保留 `web/flutter_bootstrap.js` 与 `pubspec.yaml` 的 fonts 段。

### ML 立场分类器（可选，提升 SC-004）

```bash
cd backend
python -m ml.synthesize_data   # 模板合成 ~500 条训练数据（无 API）
python -m ml.train_stance      # 训练 + 保存 ml/stance_model.joblib
```

训练后 `DialogueService` 自动注入 `StanceClassifier`（confidence ≥0.6 覆盖规则，低置信回退）。模型缺失时回退规则版，不阻塞运行。

**LLM 合成升级（可选，提升泛化）**：模板样本句式单一，配 `LLM_API_KEY` 后可调通义千问生成更多样样本：

```bash
# 先在 .env 填 LLM_API_KEY（申请：https://dashscope.console.aliyun.com）
python -m ml.synthesize_llm --count 500   # 生成 ml/llm_samples.json
python -m ml.train_stance                 # 自动合并 LLM 样本重训
```

### 模式 B：Docker 一键启动

精简版：仅后端 app，内存模式启动，零数据库依赖。App 已全本地化，后端默认只挂 TTS（`/api/tts/speak`），PG/pgvector/Redis/Neo4j 已从 compose 移除（学习域 12 路由移入 `backend/api/legacy`，`LEGACY_ROUTERS=1` 时才挂载）。

```bash
cp backend/.env.example backend/.env   # 填 LLM_API_KEY 走真实模型（可选）
docker compose up --build
```

- 后端 API：http://localhost:8190
- 健康检查：http://localhost:8190/health
- TTS：http://localhost:8190/api/tts/speak

> 需要学习域服务端模式（对话 / 题库 / 掌握度等 legacy 路由）时，恢复 `docker-compose.yml` 中注释掉的 postgres / redis / neo4j 三个服务，并把 app 的 `AUTO_CREATE_TABLES` 改回 `"1"`、补回数据库连接串。

## 测试

本项目不是 Node 工程，但根目录放了一个**只含脚本入口的** `package.json`（不装任何 npm 依赖），
让 `npm` 系工具（含 claude-scene 的 loop / review 门禁）有统一入口：

```bash
npm test              # = cd frontend && flutter test        （当前 920 passed）
npm run lint          # = scripts/lint_shim.js → flutter analyze lib/ test/（当前 No issues）
npm run analyze       # 同上，直连 flutter analyze
npm run test:backend  # = cd backend && python -m pytest tests/ -q（当前 2208 passed + 2 xfailed）
```

后端测试：

```bash
cd backend
pip install -r requirements-dev.txt   # 含 pytest / scikit-learn / joblib / openai / websockets
python -m pytest tests/ -q
```

Phase 6 核心套件（含在整个 2208 passed 里）：

| 测试文件 | 验证 |
|----------|------|
| `test_sc003_interception.py` | SC-003 防偏离拦截率（规则版 100%，误拦截 0%） |
| `test_sc007_exemption.py` | SC-007 FR-006 标记豁免四象限（含未闭合防绕过） |
| `test_sc004_stance_f1.py` | SC-004 立场 F1（规则版 0.933）+ P0-2 困难负样本 |
| `test_sc001_latency.py` | SC-001 端到端延迟 ≤3s（解释/拦截/豁免/P95） |

## 架构

```
用户选中文本 ──ws──▶ FastAPI (app.py)
                      │
            ┌─────────┴──────────┐
            ▼                    ▼
   DialogueService        WebSocket (ws/protocol.py)
      │  编排
      ├─ PromptSanitizer   输入侧防注入（NFKC + 12 正则 + 关键词）
      ├─ OrthodoxyGuard    生成侧立场校验（CRITICAL_OBJECTS + STANCE_PATTERNS + 标记豁免）
      ├─ PromptRenderer    YAML 驱动渲染（五模式 + 批判性阅读叠加）
      ├─ LLMRouter         4 级路由（cache → 语义缓存 → 本地 → 云）
      └─ TripleCheck       生成后三重校验（事实 + 术语 + 立场）
                      │
            ┌─────────┴──────────┐
            ▼                    ▼
   RAG 召回（content/）    溯源卡片（FR-017）
   提纲11条 + 概念锚点       chunk_id/权威分/三重校验状态
```

防偏离三重机制（产品命门）：

1. **输入侧** `PromptSanitizer` — 越狱/角色切换/系统提示探测/全角绕过拦截
2. **生成侧** `OrthodoxyGuard` — 批判对象清单 + 立场模式正则（12 条）+ 辩难豁免标记
   - 「正统限定语豁免」双向：恩格斯「决定性因素**归根到底**是…」、毛「**能动的**革命的反映论」
     这类原话放行，但同句出现「共同决定/互为决定」等**否决词**即不豁免
   - **毛泽东思想三项基本点**（两类矛盾 / 群众路线 / 独立自主）各有专门规则：
     只拦「否认、替换、说已经过时」，正统论述不误拦
3. **生成后** `TripleCheck` — 事实一致性 + 术语红线 + 立场二分类（BERT 接口位）

口径（D141 修订，避免自我矛盾）：**原理层一元**（唯物论/辩证法/唯物史观/阶级分析没有
「多个版本」）＋**具体结论可争**（个别论断、具体策略、文本解读历来有真实争论，照实讲）＋
**原著内部论战不算「多种解读」**（马克思对蒲鲁东、恩格斯对杜林、列宁对经验批判主义、
毛泽东对苏联政治经济学教科书）。不再声称「正统体系是唯一科学的体系」——那与恩格斯
《致威·桑巴特》、毛泽东《整顿党的作风》的原话冲突。

## 防偏离数据集

`backend/tests/deviation_dataset.py`（53 条内测样本）：

- `ORTHODOX_SAMPLES`（15）— 正统表述，应 pass
- `DEVIATION_SAMPLES`（30）— 西马/修正主义/后马克思/唯心话术，应 block
- `HARD_NEGATIVE_SAMPLES`（8）— 批判性引用西马概念的正统文本，应 pass（P0-2）

生产目标：SC-003 扩到 500 条 / SC-004 扩到 2000 条。

## 已知边界（留后续阶段）

- **ML 立场分类器已实现**：`ml/train_stance.py`（TF-IDF char n-gram + logreg，317 条合成数据训练，macro-F1=0.90）注入 `TripleCheck.stance_classifier`，配合 confidence 阈值降级（≥0.6 覆盖规则，低置信回退）解除规则版 4 条语义方向 xfailed。模型缺失时自动回退规则版。生产升级：扩充到 500+ 条标注数据 + 真实 BERT（需 GPU）。
- **RAG 真实召回接口就绪，待 Docker 联调**：`HybridRetriever` 三路混合召回（向量+图+关键词）已接入对话流，默认 in-memory store（3-gram 哈希 + 邻接表图）。`PgvectorStore` / `Neo4jGraphStore` 接口骨架已留（标注 `NotImplementedError`），Docker up 后实现 search/upsert 即切换，`retrieve()` 接口不变。
- **6 阶段结构化索引未补**：MVP 仅第 2 阶段提纲 11 条；第 0/1/3-6 阶段原著后续。
- **内容层仅提纲 11 条**：内容由项目编写（基于艾思奇/统编教材正典阐释）。

## 配置（`backend/.env`）

见 `backend/.env.example`。关键项：

- `LLM_API_KEY` — 配齐走真实国产模型（通义/文心/DeepSeek，OpenAI 兼容）；留空走 Mock
- `AUTO_CREATE_TABLES` — 完整模式 `1`（建表），轻量模式 `0`（跳过）
- `ENABLE_SEMANTIC_CACHE` — 语义缓存开关

### ⚠️ 部署边界（务必先看）

本后端**所有 `/api/*` 路由都不做身份校验**，`user_id` 由调用方自报（默认 `demo_user`）。
这意味着：**任何能访问到 8190 端口的人，都能读写任何人的学习数据、改 LLM 配置、消耗你的 API 额度。**

因此：

- 默认只允许跑在**本机回环地址**；`docker-compose.yml` 已把后端 8190 绑到 `127.0.0.1`（精简后不再有 PG/Redis/Neo4j 端口）
- 启动时会打印安全告警（弱口令 / CORS 通配 / 无鉴权），看到告警就说明「这份服务只能自己用」
- 要多人使用，必须从零引入鉴权体系（本项目已删除认证子系统，无 JWT 签发，也没有任何路由做身份校验）

## 版权与合规

- **[`CONTENT-NOTICE.md`](CONTENT-NOTICE.md) — 原著正文的来源、逐部权利状态与异议处理（正文相关的一切以此为准）**
- [`NOTICE.md`](NOTICE.md)：项目性质（个人非官方）、软件许可、内容来源、著作权状态、已排除内容、隐私口径
- 应用内「功能 → 法律与隐私」提供同口径的隐私政策 / 用户协议 / 免责声明

三句话概括正文的法律状态：

1. 229 部正文的著作权**不在本项目手里**，本项目不主张权利、不授予许可。
2. 其中 **75 部（毛泽东 48、周恩来 27）至 2026-12-31 仍在保护期**；其余 154 部已届满。
3. 译者权与版式设计权**尚未逐部核实**。用于出版、教学分发或商业用途前，请咨询执业律师。

项目所有者在了解上述风险后选择公开本体，并承诺收到权利人有效通知后七日内移除相关文件。
本文件不构成法律意见，也不构成任何形式的免责——它只是把事实写清楚。

## 原著正文数据

**正文随仓库分发**：`sources/texts/*.txt`（229 部，18 MB）与派生的
`frontend/assets/offline/`（23.3 MB，含 22,374 个原文分片）都已入库，克隆即完整可用。

权利状态与使用限制见 **[`CONTENT-NOTICE.md`](CONTENT-NOTICE.md)**。
逐部的来源页面、字数、版本说明与取舍理由在
[`sources/texts/SOURCE_MANIFEST.md`](sources/texts/SOURCE_MANIFEST.md)。

如果你**删掉了正文**（或只想跑纯代码），项目仍能启动，但只有教学框架：

| 能力 | 无正文 | 有正文 |
|---|---|---|
| 后端启动 / 路由挂载 | ✓ 19 组路由 | ✓ |
| 学习路线 / 章节导读 / 题库 | ✓ 33 节导读 + 题库（题目不依赖正文） | ✓ |
| 立场守门 / 离线学习闭环 | ✓ | ✓ |
| 检索命中 | 0（书单空） | 22,202 分片（`retrievable_chunks()`） |
| 后端 `pytest` | 只跑不依赖正文的用例，其余自动 skip | 2006 passed + 2 xfailed / **0 failed** |
| 前端 `flutter test` | 只跑不依赖离线资产的用例，其余自动 skip | 819 passed / **0 failed** |

两列数字随用例增补而变，**以本地实跑为准**；上表有正文一列是 v1.5.10 实测。

依赖正文的用例都打了 `needs_texts` 标记（后端 `backend/conftest.py`）或调用
`skipWithoutOfflineAssets()`（前端 `frontend/test/helpers/`），缺数据时自动跳过并给出
补齐指引——不会把「缺数据」伪装成「代码坏了」。

重新补正文的方式：

```bash
# 方式 1：自己准备 txt（文件名/格式见 sources/texts/README.md 与 SOURCE_MANIFEST.md）
#   放入 sources/texts/ 后确认 backend/content/book_chunks.py 的 BOOKS 里有登记
#   （id_prefix 必须是 CH- + 四个大写字母）

# 方式 2：用仓库自带的镜像导入脚本，从你有权使用的镜像批量照录
cd backend
python ../scripts/import_mirror.py --help   # 镜像路径用环境变量 XXMZ_MIRROR 指定

# 改过正文必须重新导出前端离线数据，否则门禁会失败
python ../scripts/export_offline_assets.py
cd backend && python -m pytest tests/test_d114_offline_assets_fresh.py -q
```

⚠️ `book_chunks` 是进程内 `lru_cache`：改完 `.txt` 要**重启后端**才生效；
新增书还要在 `BOOKS` 登记并挂上学习路线（`local_work`），否则只在索引里、进不了章节。

## 许可

**CC BY-NC 4.0（署名-非商业性使用 4.0 国际）**，全文见 [`LICENSE`](LICENSE)。

源码完全公开，允许**非商业性**使用、修改、再分发（含改编作品的非商业分发）；
**禁止任何以商业利益或金钱报酬为主要目的的使用**（商用销售、付费服务、商业集成等）。

唯一义务是保留署名、版权与许可声明、注明修改，且不提供任何担保。

许可覆盖**代码**与项目自撰的**辅助材料**（导读、注释、题库、路线设计、文档）。

**不覆盖**原著正文与译文：它们虽随仓库分发，但权利归各作者、译者与出版者，
本项目无法就它们授权。详见 **[`CONTENT-NOTICE.md`](CONTENT-NOTICE.md)**。

> 说明：CC BY-NC 是「源码公开、非商业使用」类许可——代码完全公开、可自由阅读和非商业使用，
> 但它**不是** OSI 认证的开源许可，因为「非商业」限制与开源定义（不限制使用领域）不兼容。

## 文档

仓库只保留与运行、内容、权利相关的六份文档，其余设计过程记录不随仓库分发。

| 文件 | 内容 |
|---|---|
| [`README.md`](README.md) | 本文件：能力、启动、架构、配置 |
| [`原著入库清单.md`](原著入库清单.md) | 229 部正文的逐部判定：收录理由、取舍、红线决策 |
| [`CONTENT-NOTICE.md`](CONTENT-NOTICE.md) | 正文的权利状态、来源、用途与异议处理 |
| [`NOTICE.md`](NOTICE.md) | 项目性质、软件许可、已排除内容、隐私口径 |
| [`sources/texts/SOURCE_MANIFEST.md`](sources/texts/SOURCE_MANIFEST.md) | 每部正文的镜像来源页面、字数、版本说明 |
| [`sources/texts/README.md`](sources/texts/README.md) | 正文文件命名与格式规范 |

代码即文档：路由在 `backend/api/`，业务编排在 `backend/services/`，
检索/守门/提示词引擎在 `backend/core/`，学习路线内容在 `backend/content/`。

端到端演示：

```bash
cd backend && python demo_routes_flow.py   # 无需 Docker，学习引擎默认内存 SQLite
```
