// 本机数据存储键的**唯一登记处**。
//
// 为什么单列一个文件：这些字符串一旦随版本发布，就等于用户数据的地址。
// 改一个字母 = 老用户的数据还躺在旧键里，新版本读不到 → 表现为「升级后笔记/记录没了」。
// 因此：
//   · 任何业务代码必须从这里取键，不准再写字面量；
//   · 键名改动必须先加迁移（见 data_compat.dart），并补回归测试；
//   · 只许新增键，不许重命名既有键。
class LocalStoreKeys {
  LocalStoreKeys._();

  // —— LocalDb 七份文档（学情 / 记录 / 对话 / 设置）——
  /// 掌握度：routeId -> {nodeId: 记录}
  static const String mastery = 'off_mastery';

  /// 章节进度：routeId -> {sectionId: 记录}
  static const String progress = 'off_progress';

  /// 答题流水（列表）
  static const String attempts = 'off_attempts';

  /// 章节测验记录：testId -> 记录
  static const String tests = 'off_tests';

  /// 对话记录：dialogueId -> {…, messages: []}
  static const String dialogues = 'off_dialogues';

  /// 设置（当前路线、阅读偏好、大模型 API 配置、数据版本…）
  static const String settings = 'off_settings';

  /// 全局日/夜模式：true = 夜间（SharedPreferences 直读，不分著作）。
  ///
  /// 旧版只有阅读器的 `reader_night`；升级时若本键不存在，
  /// data_compat.dart 会从旧键迁出初值，保证老用户的选择不丢。
  static const String uiMode = 'off_ui_mode';

  /// 学情信号（对话 / 费曼）
  static const String signals = 'off_signals';

  /// 勋章授予记录：badgeId -> {award_id, badge_id, awarded_at, source_event, read_flag}
  static const String badges = 'off_badges';

  // —— 学习成长包（spec 002）新增文档 ——
  /// 笔记汇总索引：{version, last_updated, works: {著作名: 条数}, total}
  /// 只记「哪部著作有多少条笔记」，笔记正文仍在各著作自己的 `reader_<著作>_nt` 键里。
  /// 为什么要这份索引：汇总页需要知道「去哪几部著作里找笔记」，
  /// 而遍历 229 部著作的键既慢又容易把别人的键扫进来。
  static const String notesIndex = 'off_notes_index';

  /// 学习计划：{active_id, items: {planId: 计划对象}}
  static const String plans = 'off_plans';

  /// 写作草稿：promptId -> {prompt_id, content, saved_at, char_count}
  static const String writingDrafts = 'off_writing_drafts';

  /// 写作提交与批改记录（列表，最新在后）
  static const String writingSubmissions = 'off_writing_submissions';

  // —— 朗读设置（SharedPreferences 直读，早于 LocalDb 初始化）——
  /// 朗读风格预设 id（见 services/tts_settings.dart::TtsPresets）
  static const String ttsPreset = 'off_tts_preset';

  /// 选中的系统语音包名（'' = 自动优选）
  static const String ttsVoice = 'off_tts_voice';

  /// 选中的**本地语音包** id（'' = 没选；见 services/sherpa/sherpa_voice.dart）。
  /// 系统 TTS 不出声/不存在的手机靠它，选了它就不再走系统引擎。
  static const String ttsSherpaPack = 'off_tts_sherpa_pack';

  /// 本地语音包里的音色编号（model 里的 speaker id，见 SherpaPack.speakers）。
  static const String ttsSherpaSpeaker = 'off_tts_sherpa_speaker';

  // —— 版本更新说明（SharedPreferences，早于 UI）——
  /// 已经看过更新说明的客户端版本（如 `1.4.19`）。
  /// 只用来决定「升级后第一次启动要不要弹本次更新内容」；
  /// 不存在 = 还没弹过（或老版本升上来、本功能上线前的安装）。
  static const String changelogSeen = 'off_changelog_seen';

  /// 上次成功导出备份的时间戳（毫秒，见 services/backup_reminder.dart）。
  /// 用于「N 天没备份就提醒导出」：本机数据是唯一副本（allowBackup=false），
  /// 丢了就全没，所以要定期提示用户导出一份 JSON 落盘。
  static const String backupLastTs = 'off_backup_last_ts';

  /// 上次点「去备份」的时间戳（毫秒，见 services/backup_reminder.dart）。
  /// 首页提醒横幅点过就把这一轮静默掉，但要留痕才能在下一个提醒周期重新提醒：
  /// 本机数据是唯一副本，用户没真导出就不能永久静默。
  static const String backupAckTs = 'off_backup_ack_ts';

  /// LocalDb 全部文档键，按 flush 顺序
  static const List<String> docs = [
    mastery,
    progress,
    attempts,
    tests,
    dialogues,
    settings,
    signals,
    badges,
    notesIndex,
    plans,
    writingDrafts,
    writingSubmissions,
  ];

  // —— 原文阅读器：每部著作一份 ——
  /// 前缀：`reader_<著作名>_<后缀>`
  static const String readerPrefix = 'reader_';

  /// 字号
  static const String readerFontSize = 'fs';

  /// 书签
  static const String readerBookmarks = 'bm';

  /// 原文笔记
  static const String readerNotes = 'nt';

  /// 划线
  static const String readerHighlights = 'hl';

  /// 上次阅读页（原文浏览记录）
  static const String readerLastPage = 'last';

  /// 原文阅读器的夜间配色（旧版 P3-10 的阅读器独立偏好）。
  ///
  /// 键只许新增不许改名/删除：保留它做升级兼容与回写，新的全局开关
  /// 以 [uiMode] 为准。
  static const String readerNight = 'reader_night';

  static const List<String> readerSuffixes = [
    readerFontSize,
    readerBookmarks,
    readerNotes,
    readerHighlights,
    readerLastPage,
  ];

  static String reader(String work, String suffix) =>
      '$readerPrefix${work}_$suffix';

  /// 同一部著作被学习路线拆成多章、各读其中一部分时，阅读记录按「著作 + 范围」分开存：
  ///
  /// 键形如 `reader_<著作名>@<范围标识>_<后缀>`。
  /// 必须分开：范围视图里的「第 3 页」与整本视图里的「第 3 页」不是同一段文字，
  /// 共用一套键会让书签/笔记/划线跑到别的页上。
  ///
  /// 范围标识一般传本章 section id（永不变动）；`@` 之后的尾巴在 [readerWorkOf]
  /// 里会被剥掉，备份/体检仍然认成同一部著作。
  static String readerScoped(String work, String scope, String suffix) =>
      '$readerPrefix$work@${scope}_$suffix';

  /// 从完整键还原著作名（备份导入 / 体检用）。
  static String? readerWorkOf(String key) {
    if (!key.startsWith(readerPrefix)) return null;
    for (final s in readerSuffixes) {
      final tail = '_$s';
      if (key.endsWith(tail)) {
        final w = key.substring(readerPrefix.length, key.length - tail.length);
        // `@` 之后是本章范围标识（见 readerScoped），不是著作名的一部分。
        final at = w.indexOf('@');
        final base = at >= 0 ? w.substring(0, at) : w;
        return base.isEmpty ? null : base;
      }
    }
    return null;
  }

  // —— 导入书籍（用户本地导入的外部书籍，非内置原著）——
  /// 导入书籍元数据索引（JSON 列表，每条含 id/标题/作者/格式/章节数/字数/时间戳）。
  ///
  /// 只存元数据；正文另存 [importedBodyPrefix]，列表页不用把几十万字一起读出来。
  static const String importedBooks = 'off_imported_books';

  /// 导入书籍正文键前缀：`off_imp_body_<书 id>`，值是 `{"v":1,"chapters":[…]}`。
  ///
  /// 正文确实很长（几十万字），但只能放 SharedPreferences：网页版没有可写的
  /// 用户目录，同一套代码要两端都能跑；安卓上存这个量级没问题（写作提交记录
  /// 已有同量级先例）。导入时按平台上限校验体积，超限就明确拒绝。
  static const String importedBodyPrefix = 'off_imp_body_';

  /// 早期设计的正文目录名（每个文件一本 `<id>.txt`）。
  ///
  /// 现已不用：正文改走 [importedBodyPrefix]（网页版没有文件系统）。
  /// 键名保留不删，防止老版本数据变成孤儿。
  static const String importedBooksDir = 'imported_books';

  /// 导入书籍进入原文阅读器时的著作键前缀：`imp:<书 id>`。
  ///
  /// 笔记/书签/划线/进度按这个键分书存储，与内置原著天然隔离；
  /// 删除书籍时按该前缀清理阅读记录。
  static const String importedWorkPrefix = 'imp:';

  // —— 跨文档冗余副本（独立键，不属于七份文档）——
  /// 大模型配置的**冗余副本**（JSON 字符串，与 settings 里的 llm_config 同构）。
  ///
  /// 为什么需要：API Key 只存在 `off_settings` 这一份文档里，而这整份文档是
  /// 「一次读出 + 整篇回写」的。一旦这份 JSON 读坏了（升级装包时进程被杀、
  /// 写到一半被截断），LocalDb 会把它隔离到 `off_settings_corrupt` 并按空数据
  /// 启动——结果是掌握/进度/对话都还在，**只有设置类（AI 配置）没了**，
  /// 用户看到的就是「更新后 AI 用不了，又得重新配置一遍」（D174）。
  /// 有了副本，读不到主存储时能从副本自愈，不用用户重填。
  static const String llmConfigShadow = 'off_llm_config_shadow';

  /// 匿名云端身份与访问令牌（JSON 字符串，见 services/cloud/cloud_identity.dart）。
  ///
  /// 为什么单独成键、不放进 settings 也不进备份：
  ///   · 身份是本机凭证，跟着备份同步到另一台设备会导致两台设备共用一个
  ///     云端账号（数据归属、配额、按账号删除云端数据都会串）；
  ///   · 本地学习与本地学情分析永远不需要它，没开启云端功能就一直是空；
  ///   · 清空本机数据时随 extras 一起删掉，重置学习进度则保留。
  static const String cloudIdentity = 'off_cloud_identity';

  /// 云端对话分析设置（用户同意开关；JSON 字符串）。
  ///
  /// 云端地址已内置在 CloudEndpoint，界面不再展示也不允许手填；旧版本可能
  /// 残留的 base_url 字段只做兼容读取，运行时不使用。
  /// 与匿名身份一样不进学习备份：它只控制「是否启用云端能力」，
  /// 换设备时由用户自己决定是否重新开启，不把授权状态跟着备份搬走。
  static const String cloudAnalysis = 'off_cloud_analysis';

  /// 全部「独立小键」（LocalDb 启动时会一次性读进内存）
  static const List<String> extras = [
    llmConfigShadow,
    cloudIdentity,
    cloudAnalysis,
  ];

  // —— 其它 ——
  /// 学习记录同步队列
  static const String syncQueue = 'sync_queue_v1';

  /// 自动云备份配置（提供方 / 凭证 / 路径 / 开关）。
  /// 独立于 LocalDb.settings：云存储密钥绝不进导出的备份文件。
  static const String cloudConfig = 'off_cloud_backup_config';

  /// 自动云备份同步状态（上次同步时间/结果、3-way 合并基线摘要）。
  static const String cloudSyncState = 'off_cloud_backup_state';

  /// 学习使用情况自动上传的授权状态（D317，JSON 字符串）。
  ///
  /// 为什么不用 LocalDb.extras：清空本机学习数据不应该顺手抹掉隐私授权，
  /// 也不能被备份/恢复带到另一台设备；它和 changelogSeen 一样是启动即读的
  /// 界面/授权状态键，放 SharedPreferences 单独读写。
  static const String usageConsent = 'off_usage_consent';

  /// 使用情况事件队列与游标（D317，JSON 字符串；只存待上传事件，不进备份）。
  static const String usageTracker = 'off_usage_tracker';

  /// 使用情况上报状态（上次成功时间/摘要，D317，不进备份）。
  static const String usageReportState = 'off_usage_report_state';

  /// 损坏文档隔离键：`<文档键>_corrupt`。
  /// LocalDb 读到解析失败的文档时，把原文原样存到这里，内存按空数据运行，
  /// 保证坏数据可找回（不影响七份文档键本身的备份/恢复面）。
  static String corruptKey(String docKey) => '${docKey}_corrupt';
}
