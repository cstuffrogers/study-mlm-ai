// 本机原著「分页阅读器」——把已入库的原著正文按行精确分页（不是无限长的一页），
// 提供市面阅读器常见功能：翻页 / 目录跳转 / 页码跳转 / 字号缩放 / 复制 / 划线标色
// / 标签 / 笔记 / 书签 / 进度记忆（下次自动跳到上次页面）/ 会话（选区五模式 AI 精读，含「对话」）
// / 页内查找（D278，Word 式「查找定位」：输入关键词 → 命中处染底 → 上一处/下一处跳着看）。
//
// 数据：GET /api/chunks/by_work/{work}（content_provider → book_chunks，内存）。
// 分页：用 TextPainter 逐行测量，精确切到「填满可视区」的行，杜绝滚动与内容丢失。
// 本地持久化：shared_preferences，按著作名分 key 存 进度/笔记/标签/书签/字号。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/message.dart';
import '../offline/data_change_hook.dart';
import '../offline/local_concepts.dart';
import '../offline/local_notes.dart';
import '../offline/local_store_keys.dart';
import '../offline/local_timeline.dart';
import '../offline/offline_content.dart';
import '../services/chat_service.dart';
import '../services/content_service_api.dart';
import '../services/reader_paginator.dart';
import '../services/reader_autoplay.dart';
import '../services/tts.dart';
import '../services/tts_autostop.dart';
import '../theme/app_theme.dart';
import '../utils/speech_text.dart';
import 'chapter_guide_screen.dart';
import 'concept_path_screen.dart';
import '../widgets/floating_chat.dart';
import '../widgets/related_original_button.dart';
import '../widgets/speak_button.dart';

// ─────────────────────────── 数据模型 ───────────────────────────

// 书签 / 笔记 / 划线都必须记**段落**，不能只记页码。
//
// D199：页码是分页结果的产物 —— 改字号、转屏、改系统字号都会重新分页，
// 「第 20 页」对应的正文换了一批。只存页码时点书签会跳到完全不相干的地方，
// 而列表里那句「第 20 页」也不再指向用户当时看的文字。段落下标是正文里的
// 稳定坐标（`_paragraphs` 由分片生成，与排版无关），所以锚点存段落、
// 页码只在显示时按当前分页现算。旧数据没有段落字段（`para == null`）时
// 退回用存的页码，行为与改造前一致。
class _Bookmark {
  final int page;
  final String label;
  final int createdAt;
  /// 锚定段落；旧版备份/本地数据里没有这个字段时为 null。
  final int? para;
  _Bookmark(this.page, this.label, this.createdAt, {this.para});
  Map<String, dynamic> toJson() =>
      {'p': page, 'l': label, 't': createdAt, if (para != null) 'i': para};
  factory _Bookmark.fromJson(Map<String, dynamic> j) => _Bookmark(
        (j['p'] as num?)?.toInt() ?? 0,
        (j['l'] ?? '').toString(),
        (j['t'] as num?)?.toInt() ?? 0,
        para: (j['i'] as num?)?.toInt(),
      );
}

class _Note {
  final int page;
  String note;
  String tag;
  int color;
  final int createdAt;
  /// 锚定段落（同 [_Bookmark.para]，旧数据为 null）。
  final int? para;
  /// 这段正文来自哪个分片（spec 002 US1）。有了它，笔记能反查到概念图谱 /
  /// 全文检索里的同一段原文；旧数据没有这个字段，按段落定位照旧可用。
  final String chunkId;
  _Note({required this.page, required this.note, required this.tag, required this.color, required this.createdAt, this.para, this.chunkId = ''});
  Map<String, dynamic> toJson() => {
        'p': page,
        'n': note,
        'g': tag,
        'c': color,
        't': createdAt,
        if (para != null) 'i': para,
        if (chunkId.isNotEmpty) 'ci': chunkId,
      };
  factory _Note.fromJson(Map<String, dynamic> j) => _Note(
        page: (j['p'] as num?)?.toInt() ?? 0,
        note: (j['n'] ?? '').toString(),
        tag: (j['g'] ?? '').toString(),
        color: (j['c'] as num?)?.toInt() ?? 0,
        createdAt: (j['t'] as num?)?.toInt() ?? 0,
        para: (j['i'] as num?)?.toInt(),
        chunkId: (j['ci'] ?? '').toString(),
      );
}

// 划线/标色：段落级（para 段整段着色），同时记录选区区间用于列表展示
class _Highlight {
  final int page;
  /// 锚定段落；旧数据（无 `i` 字段）为 null，跳转时退回用页码。
  final int? para;
  final int start;
  final int end;
  int color;
  String label;
  String note;
  final int createdAt;
  _Highlight({required this.page, this.para, required this.start, required this.end, required this.color, required this.label, this.note = '', required this.createdAt});
  Map<String, dynamic> toJson() =>
      {'p': page, if (para != null) 'i': para, 's': start, 'e': end, 'c': color, 'l': label, 'n': note, 't': createdAt};
  // 逐字段容错：以前缺字段会抛异常，被 `_decode` 的 catch 吞掉 ——
  // 整份划线列表连同用户写下的备注一起消失，且界面上没有任何提示。
  factory _Highlight.fromJson(Map<String, dynamic> j) => _Highlight(
        page: (j['p'] as num?)?.toInt() ?? 0,
        para: (j['i'] as num?)?.toInt(),
        start: (j['s'] as num?)?.toInt() ?? 0,
        end: (j['e'] as num?)?.toInt() ?? 0,
        color: (j['c'] as num?)?.toInt() ?? 0,
        label: (j['l'] ?? '').toString(),
        note: (j['n'] ?? '').toString(),
        createdAt: (j['t'] as num?)?.toInt() ?? 0,
      );

  /// 悬停提示用的备注文本（笔记 / 标签二者之一）。
  String get memo => note.trim().isNotEmpty ? note.trim() : label.trim();
}

/// 一次「在本书中查找」命中：段落 + 段内字符区间（含头不含尾）。
///
/// D256 下线的是**全书 22,374 段**的离线检索资产（16.9 MB 拼正文 + 1.1 MB 定位表），
/// 那是「跨著作猜关键词、再扫命中列表」。这里要的是 Word 那种「在**当前这本书**里
/// 查找并跳过去」：语料就是已经加载进本页内存的 `_paragraphs`，不新增任何离线资产、
/// 不走接口，也不动分页（命中只用 `TextStyle.backgroundColor` 染底，不占行高）。
class ReaderFindHit {
  final int para;
  final int start;
  final int end;
  const ReaderFindHit(this.para, this.start, this.end);
}

/// 在已经加载到内存的段落里找关键词（D278）。
///
/// 返回按「段落升序 + 段内偏移升序」排好的命中，[max] 处封顶 —— 一本 16.6 万字的书
/// 命中可能上千处，「下一处」永远按不完，并且每次换命中都要重建可见页，得不偿失。
/// 拉丁文不区分大小写（中文本来没有大小写），与用户对「查找」的预期一致。
@visibleForTesting
List<ReaderFindHit> readerFindHits(List<String> paragraphs, String query,
    {int max = 500}) {
  final q = query.trim();
  if (q.isEmpty || max <= 0) return const <ReaderFindHit>[];
  final needle = q.toLowerCase();
  final hits = <ReaderFindHit>[];
  for (var p = 0; p < paragraphs.length; p++) {
    final lower = paragraphs[p].toLowerCase();
    var at = lower.indexOf(needle);
    while (at >= 0) {
      hits.add(ReaderFindHit(p, at, at + needle.length));
      if (hits.length >= max) return hits;
      at = lower.indexOf(needle, at + needle.length);
    }
  }
  return hits;
}

/// 段落文字按「页面口径」归一（去换行 / 首尾空白）后再查。
///
/// 查找的字符下标要落进**渲染出来的那段字**里，否则每遇到一个换行就错一位。
/// 见 [ReaderPaginator.displayText]。
@visibleForTesting
List<String> readerFindTexts(List<String> paragraphs) =>
    paragraphs.map(ReaderPaginator.displayText).toList(growable: false);

/// 命中所在的页（D280 修正）。
///
/// 不能用 `_pageOfParaIn`：那是「这一段**开头**在哪一页」。一段跨好几百字是常事，
/// 命中在第 3 页、段首却在第 1 页，于是「跳到命中」跳到第 1 页，那页压根没有词 ——
/// 用户看到的就是「说有 22 处，跳过去只有 10 几处」。这里按整段坐标找到这一截
/// 真正所在的页，[starts] 见 [ReaderPaginator.pieceStarts]。
@visibleForTesting
int? readerFindHitPage(ReaderDoc doc, List<Map<int, int>> starts, int para, int offset) {
  if (doc.pages.isEmpty || para < 0) return null;
  int? last;
  for (var i = 0; i < doc.pages.length; i++) {
    final base = i < starts.length ? starts[i][para] : null;
    if (base == null) continue;
    last = i;
    if (offset < base + ReaderPaginator.pieceLength(doc, i, para)) return i;
  }
  return last;
}

/// 把「整段坐标」的命中换算成「本页那一截」的坐标（含头不含尾）。
///
/// 整段跨页时页面上渲染的只是后半截：下标要减掉本截起点才是页内位置。
/// 不在本页这一截里的命中直接丢掉（它属于别的页，交给那页去染）。
@visibleForTesting
List<(int, int)> readerFindRangesInBlock(
    String block, List<ReaderFindHit> finds, int base) {
  final out = <(int, int)>[];
  for (final f in finds) {
    final s = (f.start - base).clamp(0, block.length);
    final e = (f.end - base).clamp(0, block.length);
    if (e <= s) continue;
    out.add((s, e));
  }
  return out;
}

/// 从「当前正在看的这一页」出发挑上一处 / 下一处命中。
///
/// 返回 `(下标, 是否绕回另一端)`；下标 -1 表示一处都没有。
/// [hitPages] 与命中列表一一对应，元素为该命中真正落在的页（算不出给 null）。
///
/// 口径（D282，用户实报）：搜完不跳页；第一次按箭头是「从当前页往后（前）
/// 找第一处」，不是从本书第一处开始 —— 否则停在第 300 页查个词，会被拽回第 1 处。
/// 定位过之后才按相对位置走，首尾循环。
@visibleForTesting
(int, bool) readerFindStep(
    List<int?> hitPages, int current, int page, int dir) {
  final n = hitPages.length;
  if (n == 0) return (-1, false);
  final stepDir = dir < 0 ? -1 : 1;
  if (current >= 0 && current < n) {
    final raw = current + stepDir;
    final idx = ((raw % n) + n) % n;
    return (idx, raw < 0 || raw >= n);
  }
  if (stepDir > 0) {
    for (var i = 0; i < n; i++) {
      final p = hitPages[i];
      if (p != null && p > page) return (i, false);
    }
    return (0, true);
  }
  for (var i = n - 1; i >= 0; i--) {
    final p = hitPages[i];
    if (p != null && p < page) return (i, false);
  }
  return (n - 1, true);
}

const _kColors = <int>[
  0xFFFFE08A, // 黄
  0xFFB9E6A8, // 绿
  0xFFAFD6F6, // 蓝
  0xFFF6B8C8, // 粉
  0xFFE5D4F7, // 紫
];

// ────────────────────── 阅读器口径（D141） ──────────────────────

/// 从「按著作取回的分片」里选出阅读器真正要渲染的那一串。
///
/// 两条过滤，都跟后端 `content_provider.reading_chunks()` 同口径：
/// 1. 丢 `reading_hidden`——`theses_annotations` 给《提纲》人工四层分片的 L1 打了
///    这个标：它与原文文件 `CH-MLTH-001…011` 是同一段文字，两份都渲染就会
///    把十一条讲两遍（用户实报）。检索 / 溯源 / 引文照旧可用，只是不进阅读视图。
/// 2. 优先只取 `layer == 1`：阅读页从来只渲染正文层，L2–L4 命题 / 注释 / 解析
///    是内部合成层，混进来既是重复也是「导读当原文」。
///
/// 万一某部书一片 layer 1 都没有（理论上不该有），退回「非隐藏的全部」，
/// 宁可多显示也不能让书变成空白页。
@visibleForTesting
List<Map<String, dynamic>> readerChunksFrom(List<dynamic> chunks) {
  final visible = chunks
      .whereType<Map>()
      .map((c) => Map<String, dynamic>.from(c))
      .where((c) => c['reading_hidden'] != true)
      .toList();
  final layer1 =
      visible.where((c) => (c['layer'] as num?)?.toInt() == 1).toList();
  return layer1.isEmpty ? visible : layer1;
}

/// 把整本分片裁到「本章对应的那几章」（D179）。
///
/// 背景（用户实报）：「全文放入，但学习路径上不是分开两部分来学吗？每个部分对应的
/// 原文也要分开来。」——《大众哲学》两章共用一部书，点「查看原文」原先都从全书
/// 第一段开始，读的人要自己在 16.6 万字里找本章那部分。
///
/// [chapters] 是原书自带的章标题前缀（如 `['第一章']`），按分片 `source_location`
/// 前缀匹配；为空 = 读整本；一个都没对上 = 退回整本（宁可多给，不能给空白页）。
///
/// D184：延伸阅读条目可能从「序言」读到第一章——序言那些分片没有章标题，
/// 光靠前缀会把它们切掉，所以还可以直接给首尾分片 id（[firstId]/[lastId]），
/// 有 id 区间就按区间切（同一份分片清单里 id 严格递增）。
@visibleForTesting
List<Map<String, dynamic>> scopeReaderChunks(
    List<Map<String, dynamic>> chunks, List<String> chapters,
    {String firstId = '', String lastId = ''}) {
  if (firstId.isNotEmpty && lastId.isNotEmpty) {
    final a = chunks.indexWhere((c) => '${c['id'] ?? ''}' == firstId);
    if (a >= 0) {
      var b = chunks.indexWhere((c) => '${c['id'] ?? ''}' == lastId);
      if (b < a) b = chunks.length - 1;
      final scoped = chunks.sublist(a, b + 1);
      if (scoped.isNotEmpty) return scoped;
    }
  }
  if (chapters.isEmpty) return chunks;
  final scoped = chunks.where((c) {
    final loc = (c['source_location'] ?? '').toString();
    return chapters.any(loc.startsWith);
  }).toList();
  return scoped.isEmpty ? chunks : scoped;
}

// ─────────────────────────── 屏幕 ───────────────────────────

class WorkReaderScreen extends StatefulWidget {
  final String work;
  final String title;

  /// 要直接定位到的原文分片（「相关原文」跳转用）。
  /// 打开后自动翻到该分片所在页，而不是回上次进度；找不到则按常规进度打开。
  final String? focusChunkId;

  /// 打开后要替用户发问的选文（来自原文卡片/溯源卡片里选中的话）。
  /// 会话浮窗全应用只有本页一份实现，别处想发问就把内容带到这里。
  final String? askText;

  /// 与 [askText] 配套的模式；为空时用释义。
  final String? askMode;

  /// 本章对应的原文范围（原书章标题前缀，如 `['第一章']`）。
  ///
  /// 为空 = 读整本（原著浏览、溯源跳转都走这个）；非空 = 只渲染这几章的分片，
  /// 用于「同一部著作被学习路线拆成两章、两章各读其中一部分」的情况。
  final List<String> scopeChapters;

  /// 范围名（如「第一章 绪论」），显示在标题下方；为空则不显示范围条。
  final String scopeTitle;

  /// 范围标识，用于把进度/书签/笔记按范围分开存（一般传本章 section id）。
  /// 为空 = 与整本共用一套记录。
  final String scopeKey;

  /// 范围的首尾分片 id（D184）：延伸阅读条目可能从序言读到第一章，
  /// 序言段没有章标题，只能按区间切。与 [scopeChapters] 同时给时优先用区间。
  final String scopeFirstId;
  final String scopeLastId;

  /// 范围条的抬头（D185）：从导读正文进来是「本章原文」，从延伸阅读条目进来
  /// 是「延伸阅读」—— 后者的范围并不是本章该读的原文，套「本章原文」会说谎。
  final String scopeKind;
  const WorkReaderScreen(
      {super.key,
      required this.work,
      required this.title,
      this.focusChunkId,
      this.askText,
      this.askMode,
      this.scopeChapters = const <String>[],
      this.scopeTitle = '',
      this.scopeKey = '',
      this.scopeFirstId = '',
      this.scopeLastId = '',
      this.scopeKind = '本章原文'});

  @override
  State<WorkReaderScreen> createState() => _WorkReaderScreenState();
}

/// 底栏空位：正文尚未分页完成时也占住与真底栏相同的高度。
/// 少了它，「无底栏 → 有底栏」会让 body 高度变矮，触发整本重新分页、
/// 页码全变（用户实报：输 200 只能跳到 163）。
class _BottomBarPlaceholder extends StatelessWidget {
  const _BottomBarPlaceholder();

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 56,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.card,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
        ),
      ),
    );
  }
}

/// 选区浮窗的重建宿主：只监听 `_selN`，选区变化时仅重建浮窗本身，
/// 不触发阅读器整页 setState（否则会连带重建 PageView + 缓存页 SelectionArea）。
class _SelectionFabHost extends StatefulWidget {
  final ValueNotifier<String> selN;
  final Widget Function(BuildContext context, String sel) builder;
  const _SelectionFabHost({
    required this.selN,
    required this.builder,
  });

  @override
  State<_SelectionFabHost> createState() => _SelectionFabHostState();
}

class _SelectionFabHostState extends State<_SelectionFabHost> {
  @override
  void initState() {
    super.initState();
    widget.selN.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.selN.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return widget.builder(context, widget.selN.value);
  }
}

class _WorkReaderScreenState extends State<WorkReaderScreen> {
  static const _padding = EdgeInsets.fromLTRB(20, 12, 20, 12);

  bool _loading = true;
  String? _error;
  List<String> _paragraphs = const [];
  /// 段落下标 → 节标题（只对登记了节标题的著作有值，如《大众哲学》）。
  /// 分页与渲染都用这一份：分页据此留出标题行高度，渲染据此真的把标题画出来。
  Map<int, String> _headings = const {};
  /// 待定位的段落下标（一次性，定位后清空，避免影响后续翻页/字号重排）
  int? _focusPara;

  /// 打开时带过来的待发问内容（只发一次，发完置空）。
  String? _pendingAsk;
  String? _pendingAskMode;

  ReaderDoc? _doc;
  Size? _docSize;
  // 系统字号缩放也参与分页，变了必须重排（否则缩放后仍是旧排版，末行被裁）
  TextScaler? _docScaler;
  // 分页用的实际文本样式（含 DefaultTextStyle 合并进来的字距）；变了要重排
  TextStyle? _docStyle;
  double _fontSize = 18;

  /// D290：阅读器不再私有 `_night`，直接跟随全局日/夜模式（所有页面一起变）。
  /// 旧键 `reader_night` 仍保留读写做升级兼容（见 _loadPrefs / _toggleNight）。
  bool get _night => AppThemeMode.instance.isDark;
  final double _lineHeight = 1.9;
  int? _keepPage; // 重排后要停留的页（分页数没变时用）
  /// 重排后要停留的段落：分页数变了（改字号 / 转屏）时用它重新定位。
  /// 只留页码会跳到别的正文 —— 见 [_Bookmark] 上方的说明。
  int? _keepPara;
  bool _building = false;
  // 上一次收到的有效视口尺寸：底栏从无到有的时候，body 会在过渡帧收到
  // 零尺寸，若直接拿它做 needBuild 判定会永远为真、进度圈持续动画、
  // pumpAndSettle 永不收敛。零尺寸时沿用 _lastValidSize 兜底。
  Size? _lastValidSize;

  PageController? _pc;
  int _page = 0;
  // 翻页只更新展示态（页码 / 按钮态 / 朗读 id），不要触发整树 setState：
  // 否则每次翻页都重建 PageView（含全部缓存页的 SelectionArea），既卡，
  // 又会在跳转动画进行中被重建阻塞、看似「不能跳转」。用 ValueNotifier
  // 让底栏 / AppBar 等轻量展示区按需重建，PageView 本身不随之重建。
  final ValueNotifier<int> _pageN = ValueNotifier<int>(0);

  // 选中文本的展示态（选区浮窗显示/隐藏）：选/取消选中不再触发整页 setState，
  // 否则每次选区变化都重建 PageView（含全部缓存页 SelectionArea），弹出/退出卡顿。
  // `_selected` 仍保留为逻辑字段（书签/笔记/高亮/TTS 用），展示相关代码消费 `_selN`。
  final ValueNotifier<String> _selN = ValueNotifier<String>('');

  // ── 自动连续发声（当前页循环 / 播到结束 / 播完再整篇循环）──
  /// 当前模式；null = 没开。
  ReaderAutoMode? _autoMode;
  /// 连续朗读正在念第几页（自动翻页以它为准）。
  int _autoPage = 0;
  /// 我们自己发起的那条朗读的 id（用来识别「被别的喇叭抢走」）。
  String? _autoId;
  /// 正在由我们切换页面/分段：此时 ttsCurrent 短暂为空属正常，不算被停止。
  bool _autoLinking = false;
  /// 连续朗读是否处于暂停态（暂停只停发声、保留进度，可继续）。
  bool _autoPaused = false;

  /// 兜底看门狗：不是所有厂商的语音引擎都会老实回调 onDone
  /// （小米/部分讯飞版本、离线包里都见过「读完不吭声」）。
  /// 只靠回调的话，那种机器上连续朗读就会「一页读完就彻底停住」。
  /// 这里按字数估个上限，超时当这一页念完处理 —— 宁可多翻一页，也不能装死。
  Timer? _autoWatchdog;

  String _selected = '';

  // 浮层：会话浮窗（可任意拖动的对话）
  bool _sheetOpen = false;
  ChatService? _chatSvc;
  VoidCallback? _chatListener;

  List<_Bookmark> _bookmarks = [];
  List<_Note> _notes = [];
  List<_Highlight> _highlights = [];

  /// 段落 → 分片 id（与 `_paragraphs` 一一对应）。笔记靠它记住「这段来自哪一片」，
  /// 从而能被概念图谱 / 全文检索反查（spec 002 US1）。
  List<String> _chunkIds = const [];

  /// 这本书在学习路线里出现在哪几章（离线索引 work_sections.json）。
  List<Map<String, dynamic>> _routeRows = const [];

  // ── 页内查找（D278，Word 式「查找定位」）──
  /// 查找条是否展开。展开时 AppBar 的**标题位**让给输入框。
  ///
  /// 为什么不用 `AppBar.bottom` 另起一行：AppBar 一变高，body 可视高度就变小，
  /// `_buildDoc` 会按新尺寸重新分页 → 每页行数变少、页码全变（本页头部那条
  /// 「底栏高度不许变」的坑）。查找条只挤进标题行，排版完全不动。
  bool _findOpen = false;
  final TextEditingController _findCtrl = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  /// 参与比对的关键词（原文、已去首尾空白；空串 = 没在找）。
  String _findQuery = '';
  /// 全部命中，按「段落升序 + 段内偏移升序」。
  List<ReaderFindHit> _findHits = const [];
  /// 当前第几处命中（0 起；-1 = 关键词为空或无命中）。
  int _findIndex = -1;
  /// 命中 → 所在页的缓存（[_hitPage] 填；分页一变就置空）。
  List<int?>? _findPages;
  /// 输入防抖：每敲一个字都重建可见页的高亮会明显发涩，等一下再收集。
  Timer? _findDebounce;
  /// 单次查找的命中上限，见 [readerFindHits]。
  static const int _findMaxHits = 500;
  /// 「页面口径」的段落文字（去换行，见 [readerFindTexts]）。查找必须在它上面算下标，
  /// 否则高位里的 `\n` 会让下标整体偏后。
  List<String> _findTexts = const [];
  /// 每页里各段在整段文字中的起点（见 [ReaderPaginator.pieceStarts]）：
  /// 跳转要用它找到命中真正在哪一页，渲染要用它把整段坐标换算成页内坐标。
  List<Map<int, int>> _pieceStarts = const [];

  // 键名取自登记处（local_store_keys.dart）：升级版本时键必须一字不变，
  // 否则老用户的书签/笔记/划线/阅读进度会「凭空消失」。
  String _k(String suffix) => widget.scopeKey.isEmpty
      ? LocalStoreKeys.reader(widget.work, suffix)
      : LocalStoreKeys.readerScoped(widget.work, widget.scopeKey, suffix);

  /// 分页缓存键 / 阅读器实例标识：必须带范围，否则「整本」与「本章范围」
  /// 共用同一份分页结果，页数对不上（同一份缓存的段落下标含义不同）。
  String get _cacheKeyBase => widget.scopeKey.isEmpty
      ? widget.work
      : '${widget.work}@${widget.scopeKey}';

  @override
  void initState() {
    super.initState();
    // 连续朗读要感知「朗读被停 / 被别的喇叭抢走」，只挂一个监听，别轮询。
    ttsCurrent.addListener(_onTtsChanged);
    // 神经语音合成失败（不切本机语音）时，连续朗读要立刻收摊并明确告知。
    ttsNeuralFailed.addListener(_onTtsFailedChanged);
    // 本机引擎/本地语音包没能出声（安卓特有）：连续朗读必须收摊并说明，
    // 否则会「一声不响地一直翻页」，用户只看到页码自己在跳。
    ttsSpeakError.addListener(_onSpeakErrorChanged);
    AppThemeMode.instance.addListener(_onThemeModeChanged);
    _load();
    _loadRouteIndex();
  }

  /// 反向索引：书 → 出现过的章节（主线主书在前，延伸阅读在后）。
  Future<void> _loadRouteIndex() async {
    await OfflineContent.ensureMeta();
    final rows = OfflineContent.sectionsOfWork(widget.work);
    if (!mounted || rows.isEmpty) return;
    setState(() => _routeRows = rows);
  }

  @override
  void dispose() {
    if (_chatListener != null && _chatSvc != null) {
      _chatSvc!.removeListener(_chatListener!);
    }
    ttsCurrent.removeListener(_onTtsChanged);
    ttsNeuralFailed.removeListener(_onTtsFailedChanged);
    ttsSpeakError.removeListener(_onSpeakErrorChanged);
    AppThemeMode.instance.removeListener(_onThemeModeChanged);
    _autoWatchdog?.cancel();
    _autoWatchdog = null;
    // 离开原文页 = 连续朗读的终点：声音停、后台保活开关复位。
    if (_autoMode != null) {
      _autoMode = null;
      _autoId = null;
      ttsBackgroundKeepAlive.value = false;
      ttsStop();
    }
    _chatEntry?.remove();
    _findDebounce?.cancel();
    _findDebounce = null;
    _findCtrl.dispose();
    _findFocus.dispose();
    _pc?.dispose();
    _pageN.dispose();
    super.dispose();
  }

  void _onThemeModeChanged() {
    if (mounted) setState(() {});
  }

  TextStyle _textStyle() => TextStyle(fontSize: _fontSize, height: _lineHeight, color: AppColors.readerText, fontFamily: 'Deng', fontFamilyFallback: const ['Deng', 'Roboto', 'WarnSym']);

  /// 节标题样式：比正文大一号、加重。分页测量与渲染必须用**同一个**样式，
  /// 否则量出来的高度与画出来的不一样，最后一页就会溢出（阅读器红线）。
  TextStyle _headingStyle() =>
      _textStyle().copyWith(fontSize: _fontSize + 2, fontWeight: FontWeight.w700);

  /// 分页测量用的样式 = **Text 真正渲染时用的样式**。
  ///
  /// `Text(block, style: _textStyle())` 并不是只用这一个样式渲染：它会和最近的
  /// DefaultTextStyle（Scaffold/Material 给的 bodyMedium，带 letterSpacing 0.25、
  /// leadingDistribution.even）合并。只用 _textStyle() 去量 → 每行少算字距，
  /// 一行能多挤一两个字 → 整页多出 1~3 行，用户看到的就是「每页都要往下拉一点
  /// 才能看全最后几行」（实报）。所以测量也必须走同一次 merge。
  TextStyle _measureStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(_textStyle());

  /// 节标题的**测量**样式：与 [_headingStyle] 同样的 merge 路径。
  TextStyle _measureHeadingStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(_headingStyle());

  /// 分片正文里常把节标题当第一行（「一 哲学并不神秘——哲学与日常生活的关系」），
  /// 这种情况下再在段落上方画一遍标题就是重复，所以要认出来。
  /// 这一段是不是「只有标题」的独立分片（后端把标题行单独成片）。
  static bool _bodyIsOnlyHeading(String body, String head) {
    if (!_bodyHasHeading(body, head)) return false;
    String norm(String s) => s.replaceAll(RegExp(r'\s+'), '');
    return norm(body).length <= norm(head).length + 2;
  }

  static bool _bodyHasHeading(String body, String head) {
    String norm(String s) => s.replaceAll(RegExp(r'\s+'), '');
    final b = norm(body);
    final h = norm(head);
    if (b.isEmpty || h.isEmpty) return false;
    if (b.startsWith(h)) return true;
    final main = h.split(RegExp(r'—+')).first;
    return main.length >= 4 && b.startsWith(main);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final chunks = await ContentApi().chunksByWork(widget.work);
      final picked = scopeReaderChunks(
          readerChunksFrom(chunks), widget.scopeChapters,
          firstId: widget.scopeFirstId, lastId: widget.scopeLastId);
      final list = <String>[];
      final texts = <String>[];
      final ids = <String>[];
      final heads = <int, String>{};
      var lastSection = '';
      // 标题行单独成片（D267 之后的后端结构）：这种片不进正文，交给下一段
      // 的页首画标题，否则阅读时标题只是普通正文、跳到节首也看不到标题。
      var pendingHead = '';
      var pendingTitleIds = <String>[];
      final titlePara = <String, int>{};
      for (final c in picked) {
        final t = (c['text'] ?? '').toString().replaceAll('\r', '').trim();
        if (t.isEmpty) continue;
        final sec = (c['section'] ?? '').toString().trim();
        final cid = '${c['id'] ?? ''}';
        if (sec.isNotEmpty && _bodyIsOnlyHeading(t, sec)) {
          pendingHead = sec;
          pendingTitleIds.add(cid);
          lastSection = sec;
          continue;
        }
        if (pendingHead.isNotEmpty) {
          heads[list.length] = pendingHead;
          // 直接跳到标题片时，落到它下面那一段正文，标题仍然画出来。
          for (final id in pendingTitleIds) {
            titlePara[id] = list.length;
          }
          pendingHead = '';
          pendingTitleIds = <String>[];
        } else if (sec.isNotEmpty && sec != lastSection && !_bodyHasHeading(t, sec)) {
          heads[list.length] = sec;
        }
        if (sec.isNotEmpty) lastSection = sec;
        list.add(t);
        texts.add(ReaderPaginator.displayText(t));
        ids.add(cid);
      }
      await _loadPrefs();
      // 「相关原文」跳转：按分片 id 找到段落下标（找不到则按常规进度打开）
      final focus = widget.focusChunkId;
      int? focusPara;
      if (focus != null && focus.isNotEmpty) {
        final i = ids.indexOf(focus);
        if (i >= 0) {
          focusPara = i;
        } else if (titlePara.containsKey(focus)) {
          focusPara = titlePara[focus];
        }
      }
      // 文本已重新加载，清掉该书的分页缓存，避免用旧文本的分页结果。
      _pageCache.removeWhere((k, _) => k.startsWith('$_cacheKeyBase|'));
      // 原文是从离线包/接口拉的，用户可能已经退出本页：await 回来先看 mounted。
      if (!mounted) return;
      setState(() {
        _paragraphs = list;
        _findTexts = texts;
        _pieceStarts = const [];
        _findPages = null;
        _chunkIds = ids;
        _headings = heads;
        _focusPara = focusPara;
        _loading = false;
        _doc = null;
        _docSize = null;
        // 一次性：带上来的问题只发一次，之后翻页/重排都不再重复发
        _findHits = const [];
        _findPages = null;
        _findIndex = -1;
        _findQuery = '';
        _pendingAsk = widget.askText;
        _pendingAskMode = widget.askMode;
        _building = false;
      });
      // 从笔记/检索跳进来：明确告诉用户「已经到了」，不用自己在一页里找。
      if (focusPara != null) _hintLocated();
      _flushPendingAsk();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// 定位成功的一句提示（软底已把段落标出来，这里只用一行字说明为什么标）。
  void _hintLocated() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('已定位到这条笔记所在的段落'),
          duration: Duration(seconds: 3),
        ),
      );
    });
  }

  /// 把「打开时带过来的问题」发出去（只发一次）。
  ///
  /// 为什么放首帧之后：发问会插一个 OverlayEntry，必须在有 Overlay 的
  /// 帧里做；直接在 setState 同一帧插会在某些机型上拿到尚未挂载的 Overlay。
  void _flushPendingAsk() {
    final text = _pendingAsk;
    final modeName = _pendingAskMode;
    _pendingAsk = null;
    _pendingAskMode = null;
    if (text == null || text.trim().isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final m = ChatMode.values.firstWhere(
        (e) => e.name == (modeName ?? 'explain'),
        orElse: () => ChatMode.chat,
      );
      _ask(text, m.name);
    });
  }

  Future<void> _toggleNight() async {
    final next = !_night;
    // 切换的是全局日/夜模式；同时回写旧键 reader_night，保证旧版本/旧偏好兼容。
    AppThemeMode.instance.setDark(next, persist: false);
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(LocalStoreKeys.uiMode, next);
    await sp.setBool(LocalStoreKeys.readerNight, next);
  }

  Future<void> _loadPrefs() async {
    final sp = await SharedPreferences.getInstance();
    _fontSize = sp.getDouble(_k(LocalStoreKeys.readerFontSize)) ?? 18;
    // 以新的全局键为准；没有新键时退回旧阅读器键（老版本升级/旧测试数据）。
    final storedMode = sp.getBool(LocalStoreKeys.uiMode);
    final legacyMode = sp.getBool(LocalStoreKeys.readerNight);
    final loadedMode = storedMode ?? legacyMode ?? false;
    // 老机器只有旧键：回退读到后顺手补上新键，之后全站页面才认同一份偏好。
    if (storedMode == null && legacyMode != null) {
      await sp.setBool(LocalStoreKeys.uiMode, legacyMode);
    }
    if (loadedMode != AppThemeMode.instance.isDark) {
      AppThemeMode.instance.setDark(loadedMode, persist: false);
    }
    _bookmarks =
        _decode(sp.getString(_k(LocalStoreKeys.readerBookmarks)), _Bookmark.fromJson);
    _notes = _decode(sp.getString(_k(LocalStoreKeys.readerNotes)), _Note.fromJson);
    _highlights = _decode(
        sp.getString(_k(LocalStoreKeys.readerHighlights)), _Highlight.fromJson);
  }

  List<T> _decode<T>(String? raw, T Function(Map<String, dynamic>) f) {
    if (raw == null || raw.isEmpty) return <T>[];
    try {
      return (jsonDecode(raw) as List).map((e) => f(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return <T>[];
    }
  }

  /// 只写当前页码（翻页高频，避免每次全量 encode 书签/笔记/高亮造成卡顿）。
  Future<void> _saveLastPage() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_k(LocalStoreKeys.readerLastPage), _page);
    DataChangeHook.notify();
  }

  /// 只写书签/笔记/高亮（标注变更低频，单独写避免连带无关 key）。
  Future<void> _saveAnnotations() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_k(LocalStoreKeys.readerBookmarks),
        jsonEncode(_bookmarks.map((e) => e.toJson()).toList()));
    await sp.setString(_k(LocalStoreKeys.readerNotes),
        jsonEncode(_notes.map((e) => e.toJson()).toList()));
    await sp.setString(_k(LocalStoreKeys.readerHighlights),
        jsonEncode(_highlights.map((e) => e.toJson()).toList()));
    // 汇总索引：笔记列表页不必把每本书的笔记全读一遍（spec 002 US1）。
    // 失败不影响本次保存 —— 索引读不到时会按需重建。
    unawaited(LocalNotes.setWorkCount(widget.work, _notes.length));
    DataChangeHook.notify();
  }

  /// 只写字号（改字号时用）。
  Future<void> _saveFontSize() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble(_k(LocalStoreKeys.readerFontSize), _fontSize);
    DataChangeHook.notify();
  }

  /// 分页缓存：同一本书、同一字号、同一视口、同一系统字号缩放下，
  /// 分页测量结果不变。命中缓存可跳过 TextPainter 逐行测量（进入/返回卡顿主因）。
  static final Map<String, ReaderDoc> _pageCache = <String, ReaderDoc>{};

  /// 段落 → 页码（在给定分页结果上算；段落不在这份分页里时取最近的一页）。
  ///
  /// D199：标注（书签 / 笔记 / 划线）以段落为锚点，页码只在显示与跳转时
  /// 用当前分页现算。只存页码的话，改字号/转屏/改系统字号重新分页后，
  /// 同一页码对应的是另一段正文。
  static int? _pageOfParaIn(ReaderDoc? doc, int? para) {
    if (doc == null || doc.pages.isEmpty || para == null || para < 0) return null;
    for (var i = 0; i < doc.pages.length; i++) {
      final idx = doc.pages[i].paraIndexes;
      if (idx.isEmpty) continue;
      if (idx.contains(para)) return i;
      // 段落早于本页首段 → 落在上一页；保持单调，不回头翻。
      if (idx.first > para) return i == 0 ? 0 : i - 1;
    }
    return doc.pages.length - 1;
  }

  /// 本页的首个段落下标（加书签 / 建笔记时的锚点）。
  static int? _firstParaOfPageIn(ReaderDoc? doc, int page) {
    if (doc == null || page < 0 || page >= doc.pages.length) return null;
    final idx = doc.pages[page].paraIndexes;
    return idx.isEmpty ? null : idx.first;
  }

  /// 标注该跳到哪一页：优先段落锚点，旧数据没有锚点才用存下的页码。
  int _pageOfAnno(int page, int? para) {
    final doc = _doc;
    if (doc == null || doc.pages.isEmpty) return page;
    final byPara = _pageOfParaIn(doc, para);
    return (byPara ?? page).clamp(0, doc.pages.length - 1);
  }

  /// 段落开头一小段文字：标注列表里用于让用户认出自己在哪一段。
  String _paraSnippet(int? para, {int max = 24}) {
    final p = para;
    if (p == null || p < 0 || p >= _paragraphs.length) return '';
    final t = _paragraphs[p].replaceAll('\n', ' ').trim();
    if (t.length <= max) return t;
    return '${t.substring(0, max)}…';
  }

  /// [style] 必须是渲染侧的**实际**样式（见 _measureStyle）：字号、字距、行高
  /// 任何一项对不上，量出来的行数就与渲染不符，页面就会溢出需要下拉。
  Future<void> _buildDoc(Size size, TextStyle style) async {
    final width = size.width - _padding.left - _padding.right;
    final height = size.height - _padding.top - _padding.bottom;
    if (width <= 0 || height <= 0) {
      // 视口临时为零（底栏刚出现、布局未稳定）时不要卡住 _building：
      // 否则 LayoutBuilder 以为正在构建，永不重试，CircularProgressIndicator 不消失。
      _building = false;
      return;
    }
    // 分页测量必须带上系统字号缩放：渲染侧的 Text 会自动应用 textScaler，
    // 测量侧不带就会低估行高，末尾那一行被挤出页面（用户实报）。
    final scaler = MediaQuery.textScalerOf(context);
    // 分页缓存：同一本书 + 字号 + 字距 + 视口 + 系统缩放的测量结果不变，
    // 命中缓存直接用，跳过 TextPainter 逐行测量（进入/返回卡顿主因）。
    final cacheKey = '$_cacheKeyBase|$_fontSize|${style.letterSpacing}|${style.wordSpacing}|'
        '${style.leadingDistribution}|$width|$height|${scaler.scale}';
    final cached = _pageCache[cacheKey];
    final doc = cached ?? ReaderPaginator.paginate(
      paragraphs: _paragraphs, width: width, height: height,
      style: style, textScaler: scaler,
      headings: _headings, headingStyle: _measureHeadingStyle(context),
    );
    if (cached == null) _pageCache[cacheKey] = doc;
    final sp = await SharedPreferences.getInstance();
    final last = sp.getInt(_k(LocalStoreKeys.readerLastPage)) ?? 0;
    // 定位优先级：本次要跳到的分片 > 重排前停留页 > 上次进度
    int? focusPage;
    final focusPara = _focusPara;
    if (focusPara != null) {
      for (var i = 0; i < doc.pages.length; i++) {
        if (doc.pages[i].paraIndexes.contains(focusPara)) {
          focusPage = i;
          break;
        }
      }
    }
    final target = (focusPage ??
            _pageOfParaIn(doc, _keepPara) ??
            _keepPage ??
            last)
        .clamp(0, doc.pages.length - 1);
    _keepPage = null;
    _keepPara = null;
    if (!mounted) return;
    setState(() {
      _doc = doc;
      _pieceStarts = ReaderPaginator.pieceStarts(doc);
      _findPages = null;
      _docSize = size;
      _docScaler = scaler;
      _docStyle = style;
      _page = target;
      _building = false;
      _pc?.dispose();
      _pc = PageController(initialPage: target);
    });
    // _page 与展示态同步：重排后页码可能全变，底栏要立刻显示新页码。
    _pageN.value = target;
    // 重新分页（转屏 / 系统字号变化）后页码全变了：连续朗读跟到当前这一页重起，
    // 否则它会拿着旧页号去念新排版里的别的段落。
    if (_autoMode != null && _autoPage != target) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _autoMode != null) _autoSpeak(target);
      });
    }
  }

  /// 翻页即停朗读。
  ///
  /// 喇叭 id 里带页码（`reader-page-<work>-<page>`），翻页后旧 id 的朗读
  /// 仍在继续念上一页的内容，用户听到的和看到的对不上。所以只要页码变了就停，
  /// 且**只在真的变了时停**——同一页重建、滚动、改字号都不该打断朗读。
  void _stopSpeechIfPageChanged(int next) {
    if (next == _page) return;
    // 连续朗读中翻页不掐声：要么是它自己在往下推进，要么是用户手动翻页
    // 要换到新的一页接着念（用户要求「连续朗读跟着翻页走」）。
    if (_autoMode != null) return;
    ttsStop();
  }

  /// 翻页：只更新页码状态，不重建 PageView。
  void _setPage(int p) {
    _page = p;
    _pageN.value = p;
  }

  Future<void> _goto(int page) async {
    if (_doc == null) return;
    // 用户主动翻页 → 结束「相关原文」定位状态，之后按正常进度记忆
    _focusPara = null;
    final p = page.clamp(0, _doc!.pages.length - 1);
    final auto = _autoMode;
    _stopSpeechIfPageChanged(p);
    final controller = _pc;
    final cur = (controller != null && controller.hasClients)
        ? (controller.page?.round() ?? _page)
        : _page;
    if (controller != null && (p - cur).abs() > 3) {
      // 跳页跨度大时不能 animateToPage：PageView 会沿途构建中间每一页
      // （每页 RepaintBoundary + SelectionArea），跳 200 页就相当于一口气
      // 构建 200 页 —— 这就是「点页码跳转很卡」的真正原因。直接 jump。
      controller.jumpToPage(p);
    } else {
      await controller?.animateToPage(
          p, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
    if (!mounted) return;
    _setPage(p);
    _saveLastPage();
    // 连续朗读中手动翻页：从新的一页重新开始念，而不是停掉。
    if (auto != null && _autoMode != null && p != _autoPage) _autoSpeak(p);
  }

  void _setFont(double fs) {
    final next = fs.clamp(13.0, 30.0);
    if (next == _fontSize) return;
    // 改字号会重新分页，「第 N 页」对应的正文换了一批；正在念的那段接不下去，先收掉。
    if (_autoMode != null) _finishAuto();
    _keepPage = _page;
    // 段落锚点才是重新分页后不跑偏的坐标（见 [_Bookmark] 上方注释）。
    _keepPara = _firstParaOfPageIn(_doc, _page);
    _focusPara = null;
    setState(() {
      _fontSize = next;
      _doc = null;
      _pieceStarts = const [];
      _findPages = null;
      _docSize = null;
      _lastValidSize = null;
      _building = false;
    });
    _saveFontSize();
  }

  /// 只打开/收起会话浮窗，不发送任何内容。
  void _openChatOnly() {
    final svc = context.read<ChatService>();
    if (_sheetOpen) {
      _closeFloatingChat();
    } else {
      _openFloatingChat(svc);
    }
  }

  void _ask(String text, String mode) {
    final svc = context.read<ChatService>();
    final m = ChatMode.values.firstWhere((e) => e.name == mode, orElse: () => ChatMode.chat);
    if (m == ChatMode.chat) {
      // 「对话」是自由提问：只把选中原文挂起并打开输入框，等用户打完自己的问题一起发。
      // 以前这里替他发了一句「这段在说什么？」——用户实报「还没输入就发给 AI 了」，不合理。
      svc.stageSelection(text: text, paragraphId: '${widget.work}:p$_page');
      _openFloatingChat(svc);
      return;
    }
    svc.switchMode(m);
    // 释义 / 追问 / 辩难 / 关联是「就这段怎么展开」的一次性指令：点一下即发，
    // 默认那句话随模式变（不套「展开释义」这类说不通的拼接），选中原文一并进提示词。
    svc.send(content: m.askPrompt(), selectedText: text, paragraphId: '${widget.work}:p$_page');
    _openFloatingChat(svc);
  }

  // 打开（或重新唤起）可任意拖动的会话浮窗。用 Overlay 而非 bottomSheet，
  // 才能让会话浮在正文之上并可自由移动。
  void _openFloatingChat(ChatService svc) {
    if (_sheetOpen) return;
    final overlay = Overlay.of(context);
    final size = MediaQuery.of(context).size;
    final w = (size.width - 64).clamp(280.0, 372.0);
    final h = (size.height * 0.62).clamp(300.0, 560.0);
    final entry = OverlayEntry(
      builder: (_) => FloatingChat(
        turns: svc.turns,
        status: svc.status,
        criticalReading: svc.criticalReading,
        onToggleCritical: svc.toggleCriticalReading,
        onSend: (t) => svc.send(content: t),
        stagedSelection: svc.stagedSelection,
        onClearStaged: svc.clearStagedSelection,
        onClear: svc.clear,
        onClose: () => _closeFloatingChat(),
        onOpenOriginal: _openRelatedOriginal,
        pending: svc.pending,
        error: svc.lastError,
        onRetry: svc.retryLast,
        initialOffset: Offset(size.width - w - 16, 96),
        bounds: size,
        size: Size(w, h),
      ),
    );
    _chatListener = () {
      if (entry.mounted) entry.markNeedsBuild();
    };
    _chatSvc = svc..addListener(_chatListener!);
    overlay.insert(entry);
    _chatEntry = entry;
    setState(() => _sheetOpen = true);
  }

  OverlayEntry? _chatEntry;

  /// 「相关原文」跳转：浮窗是插在 Overlay 里的，会压住任何页面，
  /// 所以先撤下浮窗 → 打开原文（定位到分片所在页）→ 回来后恢复浮窗。
  Future<void> _openRelatedOriginal(List<String> ids) async {
    final svc = context.read<ChatService>();
    final nav = Navigator.of(context, rootNavigator: true);
    _closeFloatingChat();
    await showRelatedOriginalsFrom(nav, ids);
    if (!mounted) return;
    _openFloatingChat(svc);
  }

  void _closeFloatingChat() {
    // 关掉会话浮窗就必须停朗读：浮窗里每条回答都有小喇叭，浮窗一收起，
    // 正在念的那条既看不到也点不到，用户只能干等它念完（用户实报）。
    ttsStop();
    if (_chatListener != null && _chatSvc != null) {
      _chatSvc!.removeListener(_chatListener!);
    }
    _chatEntry?.remove();
    _chatEntry = null;
    _chatListener = null;
    if (mounted) setState(() => _sheetOpen = false);
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _snack('已复制到剪贴板');
  }

  /// [actionLabel] / [onAction] 给「删了还能撤回来」用：带撤销时自动延长展示时间，
  /// 否则 1.1 秒一闪而过，用户根本来不及点。
  void _snack(String s, {String? actionLabel, VoidCallback? onAction, int ms = 1100}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s),
      duration: Duration(milliseconds: actionLabel == null ? ms : 4000),
      action: actionLabel == null
          ? null
          : SnackBarAction(
              label: actionLabel,
              onPressed: () {
                if (!mounted) return;
                onAction?.call();
              },
            ),
    ));
  }

  Future<void> _editAnnotations(int page, int para, {int? selStart, int? selEnd, String? initialLabel, _Highlight? editHighlight, _Note? editNote}) async {
    int color = editHighlight?.color ?? editNote?.color ?? _kColors[0];
    final labelCtl = TextEditingController(text: initialLabel ?? editHighlight?.label ?? editNote?.tag ?? '');
    final noteCtl = TextEditingController(text: editHighlight?.note ?? editNote?.note ?? '');
    final isEdit = editHighlight != null || editNote != null;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Container(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isEdit ? '修改标注' : '标色 / 标签 / 笔记',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink900),
              ),
              const SizedBox(height: 12),
              Text('标色', style: TextStyle(fontSize: 12.5, color: AppColors.ink500)),
              const SizedBox(height: 8),
              Row(
                children: List.generate(_kColors.length, (i) {
                  final cc = _kColors[i];
                  final selected = color == cc;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () => setSt(() => color = cc),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(cc),
                          shape: BoxShape.circle,
                          border: Border.all(color: selected ? AppColors.brand : Colors.transparent, width: 2.5),
                        ),
                        child: selected ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: labelCtl,
                decoration: const InputDecoration(labelText: '标签（可选）', hintText: '如：重点 / 待查 / 结论'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: '笔记（可选）', hintText: '写下你的想法…'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.brand),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('保存'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    setState(() {
      final lbl = labelCtl.text.trim();
      final nt = noteCtl.text.trim();
      if (editHighlight != null) {
        // 修改已有高亮：改颜色 / 标签 / 备注（笔记）
        editHighlight.color = color;
        editHighlight.label = lbl;
        editHighlight.note = nt;
      } else if (editNote != null) {
        editNote.color = color;
        editNote.tag = lbl;
        editNote.note = nt;
      } else {
        if (selStart != null && selEnd != null && selEnd > selStart) {
          _highlights.add(_Highlight(page: page, para: para, start: selStart, end: selEnd, color: color, label: lbl, note: nt, createdAt: DateTime.now().millisecondsSinceEpoch));
        }
        if (nt.isNotEmpty || lbl.isNotEmpty) {
          _notes.add(_Note(
            page: page,
            note: nt,
            tag: lbl,
            color: color,
            para: para,
            chunkId: (para >= 0 && para < _chunkIds.length)
                ? _chunkIds[para]
                : '',
            createdAt: DateTime.now().millisecondsSinceEpoch,
          ));
        }
      }
    });
    _saveAnnotations();
    _snack(isEdit ? '已更新标注' : '已保存标注');
  }

  Future<void> _confirmDeleteHighlight(_Highlight h) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条标注？'),
        content: Text(h.memo.isEmpty ? '删除这条高亮。' : h.memo),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _highlights.removeWhere((x) => identical(x, h)));
    _saveAnnotations();
    _snack('已删除标注');
  }

  void _toggleBookmark() {
    // 判重也按「解析后的页码」：改字号后同一段可能换了页码，
    // 只拿存下的页码判重会留下两枚指向同一处的书签。
    final para = _firstParaOfPageIn(_doc, _page);
    final exist = _bookmarks.where((b) => _pageOfAnno(b.page, b.para) == _page).toList();
    setState(() {
      if (exist.isNotEmpty) {
        _bookmarks.removeWhere((b) => _pageOfAnno(b.page, b.para) == _page);
        _snack('已取消本页书签');
      } else {
        _bookmarks.add(_Bookmark(_page, '第 ${_page + 1} 页',
            DateTime.now().millisecondsSinceEpoch, para: para));
        _snack('已加书签');
      }
    });
    _saveAnnotations();
  }

  /// 学习路线入口：这本书在哪些章里出现（主线主书 / 延伸阅读），点一下直接跳导读页。
  void _openRouteSheet() {
    final routes = {
      for (final r in OfflineContent.routes)
        (r['id'] ?? '').toString(): (r['title'] ?? '').toString(),
    };
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        margin: EdgeInsets.only(top: MediaQuery.of(ctx).size.height * 0.25),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                child: Text('《${widget.work}》在学习路线里',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink700)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Text('点一章直接进入该章导读',
                    style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 10),
                  itemCount: _routeRows.length,
                  itemBuilder: (_, i) {
                    final r = _routeRows[i];
                    final isMain = (r['kind'] ?? '') == 'main';
                    final sid = (r['section_id'] ?? '').toString();
                    final title = (r['section_title'] ?? '').toString();
                    final routeName = routes[(r['route_id'] ?? '').toString()] ?? '';
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isMain ? Icons.flag_rounded : Icons.auto_stories_outlined,
                        size: 18,
                        color: isMain ? AppColors.brand : AppColors.ink400,
                      ),
                      title: Text(title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: AppColors.ink700)),
                      subtitle: Text(
                        [
                          if (routeName.isNotEmpty) routeName,
                          isMain ? '本章主书' : '本章延伸阅读',
                        ].join(' · '),
                        style: TextStyle(fontSize: 11.5, color: AppColors.ink400),
                      ),
                      trailing: Icon(Icons.chevron_right, size: 18, color: AppColors.ink400),
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => ChapterGuideScreen(
                            routeId: (r['route_id'] ?? '').toString(),
                            sectionId: sid,
                            sectionTitle: title,
                          ),
                        ));
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openToc() {
    if (_doc == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _sheetScaffold('目录 · 书签 · 笔记', [
        _sectionHeader('目录（${_doc!.toc.length}）'),
        ..._doc!.toc.map(
          (e) => ListTile(
            dense: true,
            leading: Icon(Icons.menu_book, size: 18, color: AppColors.brand),
            title: Text(e.title, style: const TextStyle(fontSize: 13.5)),
            trailing: Text('第 ${e.page + 1} 页', style: TextStyle(fontSize: 12, color: AppColors.ink400)),
            onTap: () {
              Navigator.pop(context);
              _goto(e.page);
            },
          ),
        ),
        _sectionHeader('书签（${_bookmarks.length}）'),
        if (_bookmarks.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text('暂无书签', style: TextStyle(color: AppColors.ink400, fontSize: 12.5)),
          )
        else
          ..._bookmarks.map(
            (b) => ListTile(
              dense: true,
              leading: Icon(Icons.bookmark, size: 18, color: AppColors.gold),
              title: Text('第 ${_pageOfAnno(b.page, b.para) + 1} 页'),
              subtitle: Text(
                _paraSnippet(b.para).isEmpty ? b.label : _paraSnippet(b.para),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                tooltip: '删除书签',
                onPressed: () {
                  // 一点就没了、还找不回来，太狠：记下位置，删完给一次撤销。
                  final at = _bookmarks.indexOf(b);
                  setState(() => _bookmarks.remove(b));
                  _saveAnnotations();
                  Navigator.pop(context);
                  _snack('已删除书签', actionLabel: '撤销', onAction: () {
                    final pos = at < 0 || at > _bookmarks.length ? _bookmarks.length : at;
                    setState(() => _bookmarks.insert(pos, b));
                    _saveAnnotations();
                  });
                },
              ),
              onTap: () {
                Navigator.pop(context);
                _goto(_pageOfAnno(b.page, b.para));
              },
            ),
          ),
        _sectionHeader('笔记 / 标色（${_notes.length + _highlights.length}）'),
        if (_notes.isEmpty && _highlights.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Text('暂无笔记', style: TextStyle(color: AppColors.ink400, fontSize: 12.5)),
          )
        else ...[
          ..._notes.map(
            (n) => ListTile(
              dense: true,
              leading: _swatch(n.color),
              title: Text(n.note.isEmpty ? (n.tag.isEmpty ? '（标色）' : n.tag) : n.note, style: const TextStyle(fontSize: 13)),
              subtitle: Text('第 ${_pageOfAnno(n.page, n.para) + 1} 页${n.tag.isNotEmpty ? ' · ${n.tag}' : ''}', style: const TextStyle(fontSize: 11.5)),
              trailing: _noteActions(
                onEdit: () {
                  Navigator.pop(context);
                  _editAnnotations(_pageOfAnno(n.page, n.para),
                      n.para ?? _firstParaOfPageIn(_doc, _pageOfAnno(n.page, n.para)) ?? 0,
                      editNote: n);
                },
                onDelete: () {
                  // 笔记是用户手打的字，误触一次就永久没了 —— 删除后给一次撤销。
                  final at = _notes.indexOf(n);
                  setState(() => _notes.remove(n));
                  _saveAnnotations();
                  Navigator.pop(context);
                  _snack('已删除笔记', actionLabel: '撤销', onAction: () {
                    final pos = at < 0 || at > _notes.length ? _notes.length : at;
                    setState(() => _notes.insert(pos, n));
                    _saveAnnotations();
                  });
                },
              ),
              onTap: () {
                Navigator.pop(context);
                _goto(_pageOfAnno(n.page, n.para));
              },
            ),
          ),
          ..._highlights.map(
            (h) => ListTile(
              dense: true,
              leading: _swatch(h.color),
              title: Text(_hlExcerpt(h), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              subtitle: Text('第 ${_pageOfAnno(h.page, h.para) + 1} 页${h.label.isNotEmpty ? ' · ${h.label}' : ''}${h.note.isNotEmpty ? ' · 有备注' : ''}', style: const TextStyle(fontSize: 11.5)),
              trailing: _noteActions(
                onEdit: () {
                  Navigator.pop(context);
                  _editAnnotations(_pageOfAnno(h.page, h.para),
                      h.para ?? _firstParaOfPageIn(_doc, _pageOfAnno(h.page, h.para)) ?? 0,
                      editHighlight: h);
                },
                onDelete: () {
                  setState(() => _highlights.removeWhere((x) => identical(x, h)));
                  _saveAnnotations();
                  Navigator.pop(context);
                  _snack('已删除标注');
                },
              ),
              onTap: () {
                Navigator.pop(context);
                _goto(_pageOfAnno(h.page, h.para));
              },
            ),
          ),
        ],
      ]),
    );
  }

  Widget _noteActions({required VoidCallback onEdit, required VoidCallback onDelete}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        icon: Icon(Icons.edit_outlined, size: 18, color: AppColors.brand),
        tooltip: '修改',
        onPressed: onEdit,
      ),
      IconButton(
        icon: Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
        tooltip: '删除',
        onPressed: onDelete,
      ),
    ],
  );

  Widget _swatch(int color) => Container(
    width: 18,
    height: 18,
    decoration: BoxDecoration(color: Color(color), borderRadius: BorderRadius.circular(4)),
  );

  String _hlExcerpt(_Highlight h) {
    final p = h.para;
    if (p != null && p >= 0 && p < _paragraphs.length) {
      final t = _paragraphs[p];
      final s = h.start.clamp(0, t.length);
      final e = h.end.clamp(s, t.length);
      return t.substring(s, e);
    }
    return '划线';
  }

  Widget _sectionHeader(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Text(
      t,
      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.brand),
    ),
  );

  Widget _sheetScaffold(String title, List<Widget> children) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.94,
      // 用 Material 而不是带背景色的 Container：ListTile 的水波纹只能画在最近的
      // Material 上，外面套一层白底 Container 会把点击反馈整个盖住（调试版直接报
      // 「ListTile background color or ink splashes may be invisible」）。
      builder: (_, controller) => Material(
        color: AppColors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink900),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(controller: controller, children: children),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptGoto() async {
    if (_doc == null) return;
    final ctl = TextEditingController(text: '${_page + 1}');
    final total = _doc!.pages.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('跳转到页面',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.number,
          autofocus: true,
          // 页码输入框也跟着放大：底栏页码调大后，这里还是小字会不协调。
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: '1 - $total',
            hintStyle:
                TextStyle(fontSize: 18, color: AppColors.ink400),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消', style: TextStyle(fontSize: 15))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.brand),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('跳转', style: TextStyle(fontSize: 15)),
          ),
        ],
      ),
    );
    if (ok == true) {
      final n = int.tryParse(ctl.text.trim());
      if (n != null) _goto(n - 1);
    }
  }

  // ─────────────────── 查找（D278：查找定位） ───────────────────

  void _openFind() {
    setState(() => _findOpen = true);
    // 上次的关键词留着（再查一次不用重打），但整段选中，敲新词直接覆盖。
    _findCtrl.selection = TextSelection(
        baseOffset: 0, extentOffset: _findCtrl.text.length);
    // 打开即可打字：别让用户打开再点一下输入框。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _findFocus.requestFocus();
    });
  }

  void _closeFind() {
    _findDebounce?.cancel();
    _findDebounce = null;
    setState(() {
      _findOpen = false;
      _findQuery = '';
      _findHits = const [];
      _findPages = null;
      _findIndex = -1;
    });
    _findFocus.unfocus();
  }

  void _onFindChanged(String raw) {
    _findDebounce?.cancel();
    _findDebounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) _collectFind(raw);
    });
  }

  /// 重新收集命中：只算命中 + 在本页染色，**不跳页**（D282）。
  ///
  /// 用户实报：这里原来一搜就跳到本书第一处，人在第 300 页查个词也被拽回去。
  /// 现在搜完停在原地，走不走、往哪走由右侧上下箭头决定（[_findStep]）。
  void _collectFind(String raw) {
    final q = raw.trim();
    if (q == _findQuery) return;
    if (q.isEmpty) {
      setState(() {
        _findQuery = '';
        _findHits = const [];
        _findPages = null;
        _findIndex = -1;
      });
      return;
    }
    final hits = readerFindHits(_findTexts, q, max: _findMaxHits);
    setState(() {
      _findQuery = q;
      _findHits = hits;
      _findPages = null;
      // 只在本页标出命中，**不跳页**：搜完还站在原地，走不走由箭头决定。
      _findIndex = -1;
    });
    if (hits.length >= _findMaxHits) {
      _snack('命中太多，只列到第 $_findMaxHits 处');
    }
  }

  /// 第 [idx] 处命中落在第几页（拿不到返回 null）。
  int? _hitPage(int idx) {
    if (idx < 0 || idx >= _findHits.length) return null;
    // 一处一算要走一遍整本分页，按箭头又要连着算 → 算一次就缓存，
    // 分页一变（改字号）整表作废（见各 `_pieceStarts` 赋值处）。
    final cache = _findPages ??= [
      for (var i = 0; i < _findHits.length; i++) _hitPageRaw(i),
    ];
    return idx < cache.length ? cache[idx] : null;
  }

  int? _hitPageRaw(int idx) {
    final doc = _doc;
    if (doc == null) return null;
    final hit = _findHits[idx];
    return readerFindHitPage(doc, _pieceStarts, hit.para, hit.start) ??
        _pageOfParaIn(doc, hit.para);
  }

  /// 上一处 / 下一处：[dir] 为 -1 / +1。
  ///
  /// 口径（D282，用户实报）：**搜完不跳页**，只有按箭头才走动；而且是
  /// 「从当前正在看的这一页」往后/往前找，不是每次都从本书第一处开始。
  /// 已经定位过之后才按「上一处/下一处」的相对位置走，首尾循环。
  Future<void> _findStep(int dir, {bool silent = false}) async {
    if (_findHits.isEmpty) return;
    final n = _findHits.length;
    final stepDir = dir < 0 ? -1 : 1;
    final pages = <int?>[for (var i = 0; i < n; i++) _hitPage(i)];
    final (idx, wrapped) = readerFindStep(pages, _findIndex, _page, stepDir);
    if (idx < 0) return;
    setState(() => _findIndex = idx);
    final page = pages[idx];
    if (page != null && page != _page) {
      // 不借 `_focusPara`：那是「笔记定位」的锚点，查找只染色命中字，
      // 不要顺手把整段涂成金色，否则两套定位语义混在一起。
      await _goto(page);
    }
    if (!mounted) return;
    if (!silent && wrapped && n > 1) {
      _snack(stepDir > 0 ? '已回到第一处（共 $n 处）' : '已是最后一处（共 $n 处）');
    }
  }

  void _onSelectionChanged(SelectedContent? sel) {
    final t = (sel?.plainText ?? '').trim();
    if (t.isNotEmpty && t.length < 500) {
      // 选区文本没变（点了已选区域）就不重建，避免无谓的整页重绘（卡顿主因之一）。
      if (t == _selected) return;
      // 换了一段选区：旧浮框消失，它上面的朗读必须跟着停，
      // 否则会一直念着上一段选中的文字（用户实报）。
      if (_selected.isNotEmpty) ttsStop();
      _selected = t;
      // 浮窗展示态用 ValueNotifier 单独驱动：只重建浮窗，
      // 不 setState 重建 PageView + 缓存页 SelectionArea（卡顿根因）。
      _selN.value = t;
      return;
    }
    // 选区没了（点空白 / 太长）→ 浮框收起 → 停朗读
    if (_selected.isNotEmpty) {
      ttsStop();
      _selected = '';
      _selN.value = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surface,
      // 键盘弹收时不让 Scaffold 重排：IME 弹收会触发 body 尺寸变化 →
      // _buildDoc 重新分页（逐行测量整本书，卡）。浮窗自读 viewInsets
      // 抬升，不依赖 Scaffold resize。
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: _findOpen ? _findTitle() : InkWell(
          onTap: _openAboutSheet,
          borderRadius: BorderRadius.circular(8),
          // 窄屏上 actions 会把标题这行挤到十几像素宽：LayoutBuilder 兜住
          // （先丢掉提示图标，再让标题自己省略号），不许出现 Row 溢出。
          child: LayoutBuilder(builder: (ctx, box) {
            // 只剩十几像素时，连「15px 图标 + 4px 间隙」都塞不下，这时先藏图标；
            // 正常宽度（哪怕窄到 70）都照旧显示。
            final showHint = box.maxWidth >= 24;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: widget.scopeTitle.isEmpty
                    ? Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(widget.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text('${widget.scopeKind} · ${widget.scopeTitle}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w400,
                                  color: AppColors.ink400)),
                        ],
                      ),
              ),
              // 小提示图标：告诉用户标题可以点（不占 actions 的宽度，
              // AppBar 那一行已经有 6 个动作）。
                if (showHint) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.info_outline, size: 15, color: AppColors.ink400),
                ],
              ],
            );
          }),
        ),
        actions: [
          if (_findOpen) ..._findActions() else ...<Widget>[
          // 查找：Word 式「在本书中查找并跳过去」（D278）。
          if (_paragraphs.isNotEmpty)
            IconButton(
              tooltip: '在本书中查找',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.search_rounded),
              onPressed: _openFind,
            ),
          IconButton(
            tooltip: _night ? '白天模式' : '夜间阅读',
            icon: Icon(_night ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: _toggleNight,
          ),
          if (_routeRows.isNotEmpty)
            IconButton(
              tooltip: '这本书在路线里的哪几章',
              icon: const Icon(Icons.alt_route_rounded),
              onPressed: _openRouteSheet,
            ),
          IconButton(tooltip: '目录 / 书签 / 笔记', icon: const Icon(Icons.list_alt_rounded), onPressed: _openToc),
          // 自动连续发声：当前页循环 / 从当前页播到结束 / 播完再整篇循环。
          if (_doc != null && !_loading && _error == null)
            IconButton(
              tooltip: _autoMode == null ? '自动连续发声' : '连续朗读中（点开可换模式 / 停止）',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                _autoMode == null ? Icons.headphones_outlined : Icons.headphones,
                color: _autoMode == null ? null : AppColors.gold,
              ),
              onPressed: _openAutoSheet,
            ),
          // 朗读当前页（发音喇叭）
          if (_doc != null && !_loading && _error == null)
            ValueListenableBuilder<int>(
              valueListenable: _pageN,
              builder: (context, page, child) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: SpeakButton(id: 'reader-page-${widget.work}-$page', text: _pageSpeechAt(page)),
                );
              },
            ),
          // 只打开/收起会话浮窗，**不**自动发问。
          // 用户实报：一点就自动释义 —— 上一版把「打开会话」与「就选中文本发问」
          // 混成同一个动作。现在打开是空会话，发什么由用户自己在浮窗里决定。
          IconButton(
            tooltip: '会话（AI 精读 + 对话）',
            icon: const Icon(Icons.forum_outlined),
            onPressed: _openChatOnly,
          ),
          const SizedBox(width: 4),
          ],
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? _errorView()
                : _paragraphs.isEmpty
                ? Center(
                    child: Text('该著作暂无正文。', style: TextStyle(color: AppColors.ink500)),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      // 分页尺寸必须是**正文区（LayoutBuilder）的实际大小**：
                      // 不能用整屏高度 —— 那是整个屏幕，比 body 多出
                      // AppBar + 状态栏 + 底部翻页栏（手机约 110px），按它分页
                      // 每页会多塞 2~4 行，用户得下拉才看得全（实报）。
                      // 注意：Scaffold 已设 `resizeToAvoidBottomInset: false`，键盘
                      // 弹收时 body 高度**不变**，所以这里**不能**再把键盘高度
                      // 加进分页尺寸 —— 否则键盘一弹，分页高度凭空变大 →
                      // 整本重新分页 → 页数骤减（实报：输 200 只能跳到 163）
                      // + 逐行测量整本书，卡顿。
                      // 整数化避免浮点精度导致 needBuild 误判。
                      final vpHeight = constraints.maxHeight.round();
                      final vpWidth = constraints.maxWidth.round();
                      final size = Size(vpWidth.toDouble(), vpHeight.toDouble());
                      // 底栏从无到有的时候 body 过渡帧可能收到零尺寸，
                      // 沿用上一次有效尺寸兜底，避免 needBuild 恒为真。
                      final effectiveSize =
                          (size.width > 0 && size.height > 0) ? size : (_lastValidSize ?? size);
                      if (size.width > 0 && size.height > 0) _lastValidSize = size;
                      // 量文本必须用「Text 实际渲染的样式」：DefaultTextStyle 合并后的字距/行高
                      final style = _measureStyle(context);
                      final needBuild = _doc == null ||
                          _docSize != effectiveSize ||
                          _docScaler != MediaQuery.textScalerOf(context) ||
                          _docStyle != style;
                      if (needBuild) {
                        // 视口为零时不启动构建：等布局稳定后（底栏高度落定）
                        // 尺寸变正常再构建，避免 _building 卡死、进度圈不消失。
                        if (!_building && effectiveSize.width > 0 && effectiveSize.height > 0) {
                          _building = true;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _buildDoc(effectiveSize, style);
                          });
                        }
                        return const Center(child: CircularProgressIndicator());
                      }
                      return _buildReader();
                    },
                  ),
          ),
          // 选中文字后的追问工具条：可任意拖动的浮动面板；默认贴顶出现（
          // 与深入学习页一致，避免浮框盖住刚选中的那句话）。
          // 用 ValueListenableBuilder 隔离：选区变化只重建浮窗，不重建 PageView。
          if (_doc != null && !_loading && _error == null)
            _SelectionFabHost(
              selN: _selN,
              builder: (context, sel) {
                if (sel.isEmpty) return const SizedBox.shrink();
                return MovableBox(
                  key: ValueKey(sel.length),
                  bounds: MediaQuery.of(context).size,
                  size: const Size(360, 120),
                  initialOffset: Offset(
                      (MediaQuery.of(context).size.width - 360) / 2, 10),
                  child: _selectionFab(),
                );
              },
            ),
        ],
      ),
      // 底栏**始终占位**：哪怕正文还没分页完成（_doc == null）也留一个
      // 同高度的空底栏。否则「无底栏 → 有底栏」会让 body 高度从 764 变 707，
      // 触发整本重新分页、页码全变（用户实报：输 200 只能跳到 163）。
      // 高度固定后分页只做一次，页码与跳转目标始终一致。
      bottomNavigationBar: _doc == null || _loading || _error != null
          ? const _BottomBarPlaceholder()
          : ValueListenableBuilder<int>(
              valueListenable: _pageN,
              builder: (context, page, child) {
                return _buildBottomBar(page: page);
              },
            ),
    );
  }

  /// 连续朗读进行中的状态位，**就长在底部栏里面**。
  ///
  /// 为什么不做成单独一条放在底栏上面（用户实报的坑）：底栏一旦变高，
  /// PageView 的可视高度就变小 → `_buildDoc` 用新高度重新分页 →
  /// 每页装的行数变少，当前页顶部就冒出了「上一页的尾巴」。
  /// 排版必须和朗读开关无关，所以这里只替换原有那几个按钮的位置，高度不变。
  Widget _autoInlineStatus() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 暂停 / 继续：左侧按钮，与右侧「停止」配对。
        // 暂停时显示播放图标（点击继续），朗读中显示暂停图标（点击暂停）。
        IconButton(
          onPressed: _toggleAutoPause,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          padding: const EdgeInsets.only(right: 2),
          tooltip: _autoPaused ? '继续朗读' : '暂停朗读',
          icon: Icon(
            _autoPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            size: 16,
            color: AppColors.gold,
          ),
        ),
        Icon(Icons.graphic_eq, size: 16, color: AppColors.gold),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            _autoPaused
                ? '已暂停 · ${_autoMode!.short}'
                : '连续朗读 · ${_autoMode!.short}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AppColors.ink700),
          ),
        ),
        TextButton(
          onPressed: _finishAuto,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: const Text('停止', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  /// 查找态下的标题位：输入框 + 命中计数。
  ///
  /// 计数放在输入框右边而不是 actions 里：窄屏（320dp）动作位只剩三个图标位，
  /// 再多一个「3/17」就会把标题位挤成零宽。
  Widget _findTitle() {
    final total = _findHits.length;
    final label = _findQuery.isEmpty
        ? ''
        : total == 0
            ? '无匹配'
            : _findIndex >= 0
                ? '${_findIndex + 1}/$total'
                : '共 $total 处';
    return Row(
      children: [
        Expanded(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: TextField(
              controller: _findCtrl,
              focusNode: _findFocus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 15, color: AppColors.ink900),
              cursorColor: AppColors.gold,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                isCollapsed: true,
                hintText: '在本书中查找',
                hintStyle: TextStyle(fontSize: 14, color: AppColors.ink400),
              ),
              onChanged: _onFindChanged,
              // 回车 / 键盘上的「查找」＝只收集命中（计数 + 本页染色），
              // **不跳页**；走动交给右侧箭头（D282）。
              onSubmitted: (v) {
                _findDebounce?.cancel();
                _findDebounce = null;
                _collectFind(v);
              },
            ),
          ),
        ),
        if (label.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text(label,
              maxLines: 1,
              style: TextStyle(fontSize: 11.5, color: AppColors.ink500)),
        ],
      ],
    );
  }

  /// 查找态下的动作位：上一处 / 下一处 / 关闭（窄屏也只占 3 个图标位）。
  List<Widget> _findActions() => [
        IconButton(
          tooltip: '上一处（Shift+回车）',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
          onPressed: _findHits.isEmpty ? null : () => _findStep(-1),
        ),
        IconButton(
          tooltip: '下一处（回车）',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: _findHits.isEmpty ? null : () => _findStep(1),
        ),
        IconButton(
          tooltip: '关闭查找',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.close_rounded),
          onPressed: _closeFind,
        ),
      ];

  Widget _errorView() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('加载失败：$_error', style: TextStyle(color: AppColors.ink500)),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: _load, child: const Text('重试')),
      ],
    ),
  );

  /// 「关于这本书」（D262）：写作年代 + 同期在写什么 + 同期发生了什么。
  ///
  /// 为什么不做成底栏新增一格：底栏高度一变就会触发整本重新分页（见本页
  /// 头部注释里那条坑），而这段信息是「偶尔看一眼」的内容，塞进底栏还会
  /// 挤掉页码。所以挂在标题上：点标题弹一张小表，看完即关，不影响排版。
  ///
  /// 口径：年代一律按语料登记如实显示（D8），不推定、不四舍五入；
  /// 「同期」= **同一段年代带**里的其他著作，年代带标签一起显示出来，
  /// 用户看到的就是「1840s 里还有这些」，而不是我们替他猜的「前后五年」。
  Future<void> _openAboutSheet() async {
    try {
      await LocalTimeline.ensure();
    } catch (e) {
      debugPrint('时间线资产不可用：$e');
    }
    if (!mounted) return;
    final yearLabel = LocalTimeline.yearLabelOf(widget.work);
    final era = LocalTimeline.eraOfWork(widget.work);
    final peers = LocalTimeline.contemporariesOfWork(widget.work);
    final events = LocalTimeline.eventRowsOfWork(widget.work);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.title,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink900)),
                const SizedBox(height: 6),
                Text(
                  yearLabel.isEmpty || yearLabel == '年代待考'
                      ? '写作年代：这部著作的年代待考，暂时排不进时间线。'
                      : '写作年代：$yearLabel',
                  style: TextStyle(
                      fontSize: 12.5, height: 1.6, color: AppColors.ink500),
                ),
                if (era != null && peers.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    '同期在写什么 · ${era['label'] ?? ''}',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '同一段年代带里的其他著作，点开就能读；只是一张同期书目，'
                    '不代表它们之间有什么传承关系。',
                    style: TextStyle(
                        fontSize: 11, height: 1.5, color: AppColors.ink400),
                  ),
                  const SizedBox(height: 4),
                  for (final p in peers)
                    InkWell(
                      onTap: () {
                        final name = '${p['work'] ?? ''}';
                        if (name.isEmpty) return;
                        Navigator.of(ctx).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                WorkReaderScreen(work: name, title: name),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '《${p['work'] ?? ''}》',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13, color: AppColors.ink900),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              LocalTimeline.yearLabel(p),
                              style: TextStyle(
                                  fontSize: 11.5, color: AppColors.ink400),
                            ),
                            Icon(Icons.chevron_right,
                                size: 16, color: AppColors.ink400),
                          ],
                        ),
                      ),
                    ),
                ],
                if (events.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '同期发生了什么',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink700),
                  ),
                  const SizedBox(height: 4),
                  for (final e in events)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e['year'] ?? ''}',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink500),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${e['title'] ?? ''}',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.5,
                                  color: AppColors.ink700),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: 14),
                Text(
                  '年代按原著语料里登记的信息如实显示，不做推定；'
                  '年代待考的著作只标「年代待考」，不硬凑一个年份。',
                  style: TextStyle(
                      fontSize: 11, height: 1.5, color: AppColors.ink400),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReader() {
    final doc = _doc!;
    return PageView.builder(
      controller: _pc,
      itemCount: doc.pages.length,
      onPageChanged: (i) {
        // 左右滑动翻页也停朗读（用户实报：翻到下一页，上一页还在念）
        _stopSpeechIfPageChanged(i);
        _setPage(i);
        _saveLastPage();
        // 连续朗读中手动滑到别的页：跟到新的一页接着念（不是停）。
        // 自动翻页时 _autoPage 已经等于 i，这里不会重复触发。
        if (_autoMode != null && i != _autoPage) _autoSpeak(i);
      },
      itemBuilder: (context, i) => _AnnotatedPage(
        page: i,
        item: doc.pages[i],
        style: _textStyle(),
        headings: _headings,
        headingStyle: _headingStyle(),
        padding: _padding,
        // 按**解析后的页**过滤：只比存下的页码的话，改字号/转屏重新分页后
        // 划线会整批从视图里消失（存在，但看不见）。
        highlights: _highlights.where((h) => _pageOfAnno(h.page, h.para) == i).toList(),
        // 从笔记页点进来时定位到的那一段：加一层底色，否则用户已经翻到对的位置
        // 也不知道该看哪句。
        focusPara: _focusPara,
        // 只把本页段落上的命中传下去：高亮要跟着页走，别的页不用管。
        findHits: _findHits.isEmpty
            ? const <ReaderFindHit>[]
            : _findHits
                .where((h) => doc.pages[i].paraIndexes.contains(h.para))
                .toList(),
        activeFind: (_findIndex >= 0 && _findIndex < _findHits.length)
            ? _findHits[_findIndex]
            : null,
        // 本页里各段在整段文字中的起点：查找命中要减掉它才是页内位置。
        pieceStarts: i < _pieceStarts.length ? _pieceStarts[i] : const {},
        onCopy: _copyText,
        onAsk: _ask,
        onAnnotate: (para, s, e) => _editAnnotations(i, para, selStart: s, selEnd: e),
        onSelectionChanged: _onSelectionChanged,
        onEditHighlight: (h) => _editAnnotations(_pageOfAnno(h.page, h.para),
            h.para ?? _firstParaOfPageIn(_doc, _pageOfAnno(h.page, h.para)) ?? 0,
            editHighlight: h),
        onDeleteHighlight: (h) => _confirmDeleteHighlight(h),
      ),
    );
  }

  /// 底栏里的图标按钮：宽度收到 40（默认 48）。
  ///
  /// 为什么必须收：底栏一行里有 5 个 IconButton + 页码 + 字号数字，
  /// 480 宽默认尺寸下光图标就吃掉 240，剩下的宽度由 Flexible 平分，
  /// 页码只分到 ~21px —— FittedBox 把 18 号字压成 0.17 倍（实测约 3px），
  /// 用户看到的就是「页码小得看不清、调大字号也没变化」。
  Widget _barIcon(IconData ic, String tip, VoidCallback? onTap) => Semantics(
        button: true,
        label: tip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          // 不用 IconButton：Material 3 的 IconButton 无论如何都保留 48 的
          // 点击区（tapTargetSize.padded），5 个就是 240，页码会被挤成 3px。
          // 这里 32 宽（20 图标 + 6 内边距），既省宽度又不至于点不中。
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Icon(ic,
                size: 20, color: onTap == null ? AppColors.ink400 : AppColors.ink700),
          ),
        ),
      );

  Widget _buildBottomBar({required int page}) {
    final total = _doc!.pages.length;
    final fs = _fontSize;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            _barIcon(Icons.chevron_left, '上一页', page > 0 ? () => _goto(page - 1) : null),
            // 页码靠 flex 抢够宽度（flex 4 : Spacer 1）。FittedBox 只作兜底：
            // 正常手机宽度下它不该真的缩小，否则页码会小到看不见。
            Flexible(
              flex: 8,
              child: InkWell(
                onTap: _promptGoto,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  // 系统字号放大到 1.3 倍时页码也会变宽，这里封顶 1.2：
                  // 再大就会被 FittedBox 压回去，等于没放大（v1.5.6 实测）。
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${page + 1}/$total',
                        maxLines: 1,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink700),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _barIcon(Icons.chevron_right, '下一页', page < total - 1 ? () => _goto(page + 1) : null),
            const Spacer(flex: 1),
            // 连续朗读中：字号/书签换成状态位（改字号本来就会先停朗读），
            // 行高不变 → 底栏高度不变 → 不会触发重新分页。
            if (_autoMode != null)
              _autoInlineStatus()
            else ...[
              _barIcon(Icons.text_decrease, '缩小字号', fs > 13 ? () => _setFont(fs - 1) : null),
              // 字号数字固定宽度显示，不参与 flex：它只有 1~2 个字符，
              // 占 flex 份额反而把页码挤扁（v1.5.6 的坑）。
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: Text('${fs.toInt()}',
                    maxLines: 1,
                    style: TextStyle(fontSize: 15.5, color: AppColors.ink500)),
              ),
              _barIcon(Icons.text_increase, '放大字号', fs < 30 ? () => _setFont(fs + 1) : null),
              _barIcon(
                _bookmarks.any((b) => b.page == page) ? Icons.bookmark : Icons.bookmark_border,
                '加书签',
                _toggleBookmark,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _selectionFab() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), boxShadow: AppShadows.soft),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _mini(Icons.copy_rounded, '复制', AppColors.ink700, () => _copyText(_selected)),
              const Spacer(),
              _mini(Icons.color_lens_rounded, '标色/标签/笔记', AppColors.gold, () => _annotateSelection()),
              const Spacer(),
              // 朗读当前选中的文字（与全站 TTS 一致）
              ValueListenableBuilder<int>(
                valueListenable: _pageN,
                builder: (context, page, child) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                    child: SpeakButton(id: 'reader-sel-${widget.work}-$page-${_selected.length}', compact: true, text: _selected),
                  );
                },
              ),
              const Spacer(),
              _mini(Icons.close_rounded, '关闭', AppColors.ink400, () {
                ttsStop();
                _selected = '';
                // 只收起浮窗，不 setState 重建整页（否则连带 PageView 重绘）。
                _selN.value = '';
              }),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: kSelectionModes.map((m) {
              return ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(m.label, style: const TextStyle(fontSize: 11.5, color: Colors.white)),
                backgroundColor: Color(m.color),
                onPressed: () {
                  final t = _selected;
                  // 浮框收起，朗读停（不然发问后还在念选中的那段）
                  ttsStop();
                  _selected = '';
                  _selN.value = '';
                  _ask(t, m.name);
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }


  /// 指定页的纯文本（连续朗读要提前取下一页）。
  ///
  /// 顺带剥掉`[1]` `［4］` 这类行内注释编号：原文照录在屏幕上，念出来只是噪声。
  String _pageSpeechAt(int page) {
    final doc = _doc;
    if (doc == null || page < 0 || page >= doc.pages.length) return '';
    // 保留自然段边界：分页器用 `\n\n` 分隔段落，这里拆成段、段内空白折成空格、
    // 再以单个 `\n` 连回。朗读切分（_splitForTts）才能在段落处断句，
    // 而不是把整页压成一行、切点落在段落中间。
    return stripFootnoteMarkers(doc.pages[page].text)
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => p.isNotEmpty)
        .join('\n')
        .trim();
  }

  // ─────────────────── 自动连续发声 ───────────────────

  /// 弹出三个模式选项（当前页循环 / 播到结束 / 播完再整篇循环）。
  void _openAutoSheet() {
    final doc = _doc;
    if (doc == null) return;
    // 进弹层前先清掉上次可能没用完的一次性豁免，别让它跨场景生效。
    ttsSkipStopOnNextSheetClose = false;
    final total = doc.pages.length;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.headphones_rounded, size: 20, color: AppColors.brand),
                  const SizedBox(width: 8),
                  Text('自动连续发声',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink900)),
                  const Spacer(),
                  Text('第 ${_page + 1} / $total 页',
                      style: TextStyle(fontSize: 14.5, color: AppColors.ink500)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '从现在这一页开始念，念完自动翻下一页；切后台、息屏也继续，退出本页才停。',
                style: TextStyle(fontSize: 12, color: AppColors.ink500),
              ),
              const SizedBox(height: 8),
              if (_autoMode != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.stop_circle_outlined, color: AppColors.danger),
                  title: const Text('停止连续朗读', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('正在：${_autoMode!.label}',
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink500)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _finishAuto();
                  },
                ),
              ...ReaderAutoMode.values.map(
                (m) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    m == ReaderAutoMode.pageLoop
                        ? Icons.repeat_one_rounded
                        : m == ReaderAutoMode.toEnd
                            ? Icons.trending_flat_rounded
                            : Icons.repeat_rounded,
                    color: _autoMode == m ? AppColors.gold : AppColors.brand,
                  ),
                  title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(m.hint,
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink500)),
                  trailing: _autoMode == m
                      ? Icon(Icons.graphic_eq, size: 18, color: AppColors.gold)
                      : Icon(Icons.chevron_right, size: 18, color: AppColors.ink400),
                  onTap: () {
                    // 关闭本弹层正是为了开始念：给观察者一个一次性豁免，
                    // 否则「关弹层就停」那条规则会把刚起头的连续朗读掐掉。
                    ttsSkipStopOnNextSheetClose = true;
                    Navigator.pop(ctx);
                    _startAuto(m);
                  },
                ),
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  void _startAuto(ReaderAutoMode mode) {
    final doc = _doc;
    if (doc == null || doc.pages.isEmpty) return;
    ttsStop();
    setState(() {
      _autoMode = mode;
      _autoPage = _page.clamp(0, doc.pages.length - 1);
      _autoPaused = false;
    });
    // 用户要求：连续朗读时切后台/息屏也得继续，由它自己管到退出本页为止。
    ttsBackgroundKeepAlive.value = true;
    _autoSpeak(_autoPage);
  }

  /// 念第 [page] 页，并提前把下一页的开头音频拉好（只一段，不预生成整篇）。
  void _autoSpeak(int page) {
    final mode = _autoMode;
    final doc = _doc;
    if (mode == null || doc == null) return;
    // 手动翻页 / 自动推进时取消暂停态，从新页开始念。
    if (_autoPaused) setState(() => _autoPaused = false);
    if (page < 0 || page >= doc.pages.length) {
      _finishAuto(announce: true);
      return;
    }
    final text = _pageSpeechAt(page);
    if (text.isEmpty) {
      // 空页（分页边界的极端情况）：跳过去，别让它把连续朗读卡死。
      final skip = nextAutoPage(mode: mode, current: page, pageCount: doc.pages.length);
      if (skip == null || skip == page) {
        _finishAuto(announce: true);
        return;
      }
      _autoPage = skip;
      _autoGoto(skip);
      _autoSpeak(skip);
      return;
    }
    _autoPage = page;
    _autoGoto(page);
    final id = 'reader-auto-${widget.work}-$page';
    _autoId = id;
    _autoLinking = true;
    ttsSpeak(text, id: id, onDone: _onAutoPageDone);
    _autoLinking = false;
    _armAutoWatchdog(text);
    // 只预热「下一页的第一段」：换页时接得上、不断档，又不把全文送去合成。
    final next = nextAutoPage(mode: mode, current: page, pageCount: doc.pages.length);
    if (next != null && next != page) ttsPrefetch(_pageSpeechAt(next));
  }

  /// 给「这一页」装一个超时兜底：引擎不回调 onDone 时，到点自己接下一页。
  ///
  /// 估时口径：中文语音在语速 1.0 下约 4~5 字/秒，这里按 4 字/秒算再乘 3 倍余量，
  /// 另加 15 秒起停开销（长句气口、引擎排队）。只有明显「读完很久还没动静」
  /// 才会触发，正常朗读不会被打断。上限 15 分钟，免得极端长页把计时器撑爆。
  void _armAutoWatchdog(String text) {
    _autoWatchdog?.cancel();
    final chars = text.runes.length;
    final seconds = (chars / 4.0 * 3 + 15).clamp(20.0, 900.0);
    _autoWatchdog = Timer(Duration(milliseconds: (seconds * 1000).round()), () {
      if (!mounted || _autoMode == null) return;
      debugPrint('连续朗读：这一页 ${seconds.round()} 秒没有收到读完回调，按读完处理');
      _onAutoPageDone();
    });
  }

  /// 这一页念完了：按模式接下一页，或到此为止。
  void _onAutoPageDone() {
    final mode = _autoMode;
    final doc = _doc;
    if (mode == null || doc == null) return;
    final next = nextAutoPage(mode: mode, current: _autoPage, pageCount: doc.pages.length);
    if (next == null) {
      _finishAuto(announce: true);
      return;
    }
    _autoSpeak(next);
  }

  /// 连续朗读自己翻页：页码与 PageView 立刻对齐。
  /// 用 jumpToPage 而不是动画 —— 切后台/息屏时不出帧，动画会停在半路，
  /// 页码和实际显示的页就对不上了。
  void _autoGoto(int page) {
    final doc = _doc;
    if (doc == null) return;
    final p = page.clamp(0, doc.pages.length - 1);
    if (_page == p) return;
    if (mounted) _setPage(p);
    final pc = _pc;
    if (pc != null && pc.hasClients) pc.jumpToPage(p);
    _saveLastPage();
  }

  /// 收掉连续朗读（用户点停止 / 读到末尾 / 被别的朗读接管）。
  void _finishAuto({bool announce = false}) {
    final wasOn = _autoMode != null;
    _autoMode = null;
    _autoId = null;
    _autoLinking = false;
    _autoPaused = false;
    _autoWatchdog?.cancel();
    _autoWatchdog = null;
    // 开关必须复位：否则退出本页后切后台也不停朗读了。
    ttsBackgroundKeepAlive.value = false;
    if (wasOn) ttsStop();
    if (!mounted) return;
    setState(() {});
    if (wasOn && announce) _snack('已读到最后一页，连续朗读结束');
  }

  /// 暂停 / 继续连续朗读。
  ///
  /// 暂停只停当前发声、保留进度（不释放音频缓冲），看门狗一并取消，
  /// 避免暂停期间误判读完、把朗读错接到下一页。继续时从暂停处接上。
  void _toggleAutoPause() {
    if (_autoMode == null) return;
    if (_autoPaused) {
      setState(() => _autoPaused = false);
      ttsResume();
      // 续播也要重新武装看门狗：暂停时已取消，引擎不回调的机型否则会永远静默。
      _armAutoWatchdog(_pageSpeechAt(_autoPage));
    } else {
      _autoWatchdog?.cancel();
      _autoWatchdog = null;
      setState(() => _autoPaused = true);
      ttsPause();
    }
  }

  /// 神经语音合成失败（重试用尽）：**不切本机语音**（那是变声），直接收摊并告知。
  ///
  /// 只管连续朗读：单段朗读的提示由喇叭按钮自己弹（一个页面可能挂好几个喇叭，
  /// 在这里弹会叠出好几条）。
  void _onTtsFailedChanged() {
    if (!mounted || !ttsNeuralFailed.value) return;
    if (_autoMode == null) return;
    // 先收摊（内部会 ttsStop，把失败标志复位），再提示——顺序反了提示会被清掉。
    _finishAuto();
    _snack('语音合成失败，已停止朗读（不会改成本机机器语音）。网络恢复后再点一次，或到「语音包设置」里手选本机语音');
  }

  /// 本机引擎 / 本地语音包没能出声：连续朗读收摊并说明原因。
  ///
  /// 只处理「这次失败属于连续朗读」的情况（耳机那一路的 id 前缀是 `reader-auto-`）；
  /// 单个喇叭点不出声由那个按钮自己提示，这里的页面不该抢着弹。
  void _onSpeakErrorChanged() {
    final f = ttsSpeakError.value;
    if (f == null || !mounted) return;
    if (_autoMode == null) return;
    if (f.id != _autoId && !f.id.startsWith('reader-auto-')) return;
    // 先收摊（内部会 ttsStop），再提示 —— 顺序反了提示会被收摊流程冲掉。
    _finishAuto();
    // 这句话是定位问题的唯一证据：给个「复制」，用户不用手抄。
    _snack(
      '连续朗读已停止：${f.message}',
      ms: 6000,
      actionLabel: '复制',
      onAction: () {
        Clipboard.setData(ClipboardData(text: f.message));
        _snack('已复制');
      },
    );
  }

  /// 朗读被停 / 被别的喇叭抢走 → 连续朗读跟着收摊，
  /// 避免留下一个「看着还在播、其实早没声了」的状态条。
  void _onTtsChanged() {
    if (_autoMode == null || _autoLinking) return;
    if (ttsCurrent.value == _autoId) return;
    // 念完一页接下一页时 ttsCurrent 会在同一个 tick 里短暂为 null，
    // 所以等这轮事件循环结束再判定，别把正常接续误判成「被停止」。
    Future.microtask(() {
      if (!mounted || _autoMode == null) return;
      if (ttsCurrent.value == _autoId) return;
      _finishAuto();
    });
  }

  void _annotateSelection() {
    final sel = _selected;
    // 收起释义浮框：标注弹层打开后不再需要它，且浮框与输入法候选框叠加
    // 会导致每次按键触发重绘（填入内容卡顿的主因）。
    // 只用 ValueNotifier 收浮窗，不 setState 重建整页。
    if (sel.isNotEmpty) {
      _selected = '';
      _selN.value = '';
    }
    final page = _doc!.pages[_page];
    // 在当前页所有段落里找包含选中文本的段落 + 字符偏移，保证黄底高亮精确落在选中片段上
    final candidates = page.paraIndexes.isNotEmpty ? page.paraIndexes : <int>[0];
    for (final para in candidates) {
      final pText = para < _paragraphs.length ? _paragraphs[para] : '';
      final i = sel.isEmpty ? -1 : pText.indexOf(sel);
      if (i >= 0) {
        _editAnnotations(_page, para, selStart: i, selEnd: i + sel.length);
        return;
      }
    }
    final para = candidates.first;
    _editAnnotations(_page, para, selStart: 0, selEnd: sel.length.clamp(0, (_paragraphs.length > para ? _paragraphs[para].length : 0)));
  }

  Widget _mini(IconData ic, String label, Color c, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ic, size: 18, color: c),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 10.5, color: c)),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────── 单页渲染 ───────────────────────────

class _AnnotatedPage extends StatelessWidget {
  /// 查找命中底色：非当前处（淡）/ 当前处（重）。只用底色不占行高。
  static const Color _findHitBg = Color(0x3DFFC940);
  static const Color _findActiveBg = Color(0xA6FFB300);
  static const Color _findActiveInk = Color(0xFF8A5B00);

  final int page;
  final ReaderPage item;
  final TextStyle style;
  final EdgeInsets padding;
  /// 段落下标 → 节标题（只在本页需要画标题的段上取用）。
  final Map<int, String> headings;
  final TextStyle? headingStyle;
  final List<_Highlight> highlights;
  /// 需要标出来的段落下标（笔记定位用；null = 不标）。
  final int? focusPara;
  /// 本页段落上的查找命中（D278）；空 = 没在查找。
  final List<ReaderFindHit> findHits;
  /// 当前那一处命中（染重一点 + 下划线）；不属于本页时为 null。
  final ReaderFindHit? activeFind;
  /// 本页各段在整段文字中的起点（见 [ReaderPaginator.pieceStarts]）。
  final Map<int, int> pieceStarts;
  final Future<void> Function(String) onCopy;
  final void Function(String text, String mode) onAsk;
  final void Function(int para, int start, int end) onAnnotate;
  final void Function(SelectedContent?) onSelectionChanged;
  final void Function(_Highlight h) onEditHighlight;
  final void Function(_Highlight h) onDeleteHighlight;

  const _AnnotatedPage({required this.page, required this.item, required this.style, required this.padding, this.headings = const {}, this.headingStyle, required this.highlights, this.focusPara, this.findHits = const <ReaderFindHit>[], this.activeFind, this.pieceStarts = const <int, int>{}, required this.onCopy, required this.onAsk, required this.onAnnotate, required this.onSelectionChanged, required this.onEditHighlight, required this.onDeleteHighlight});

  int _paraForBlock(String block, List<int> paraIndexes, int order) {
    // 每页的 block 顺序大致对应 paraIndexes 顺序；用长度匹配更稳
    return order < paraIndexes.length ? paraIndexes[order] : (paraIndexes.isNotEmpty ? paraIndexes.first : 0);
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    // 不先过滤空块：过滤会让 `k` 与 `paraIndexes` 错位，整页标注/命中都挂到
    // 别的段落上。空块在下面循环里跳过（下标照旧前进）。
    final blocks = item.text.split('\n\n');
    final hlByPara = <int, List<_Highlight>>{};
    for (final h in highlights) {
      // 没有段落锚点的旧数据不画：宁可少一条底色，也不能画到别的段落上误导人。
      final p = h.para;
      if (p == null) continue;
      hlByPara.putIfAbsent(p, () => []).add(h);
    }
    final findByPara = <int, List<ReaderFindHit>>{};
    for (final f in findHits) {
      findByPara.putIfAbsent(f.para, () => []).add(f);
    }
    // 先挑出真正要渲染的块（空块跳过但保留下标），段间距只加在块之间，
    // 末尾多出来的 12px 会让「精确装下」的页面溢出。
    final visible = <(int, String)>[];
    for (var k = 0; k < blocks.length; k++) {
      final block = blocks[k];
      if (block.trim().isEmpty) continue;
      visible.add((_paraForBlock(block, item.paraIndexes, k), block));
    }
    final children = <Widget>[];
    for (var k = 0; k < visible.length; k++) {
      final paraIdx = visible[k].$1;
      final block = visible[k].$2;
      final base = pieceStarts[paraIdx] ?? 0;
      final hls = hlByPara[paraIdx] ?? const <_Highlight>[];
      final finds = findByPara[paraIdx] ?? const <ReaderFindHit>[];
      // 段落内含标注 / 查找命中时，用可直接选中文字的 Text.rich 逐段渲染
      // （标注：黄底 + 下划线 + 悬停备注；命中：只染底，不占行高）
      final Widget body = (hls.isEmpty && finds.isEmpty)
          ? Text(block, style: style)
          : _markedPara(block, hls, finds, activeFind, base);
      // 定位高亮只用底色（不加 padding / border）：分页是按纯文本测量的，
      // 任何会改变段落内框尺寸的装饰都会让最后一页多出几行被裁掉。
      final isFocus = focusPara != null && paraIdx == focusPara;
      // 节标题：只在「本页确实是这一节的第一段」时画（headingParas 由分页器算）。
      // 高度已经在分页时扣掉了（reader_paginator.headingGap），所以这里只能有
      // 一个 Text + 一个 SizedBox，不能加边框、内边距之类的装饰。
      final head = item.headingParas.contains(paraIdx) ? headings[paraIdx] : null;
      final Widget block0 = body;
      final Widget rendered = (head == null || head.trim().isEmpty)
          ? block0
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(head, style: headingStyle ?? style),
                const SizedBox(height: ReaderPaginator.headingGap),
                block0,
              ],
            );
      children.add(
        GestureDetector(
          onLongPress: () => _showParaActions(context, block, paraIdx),
          child: Container(
            width: double.infinity,
            decoration: isFocus
                ? BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                  )
                : null,
            padding: const EdgeInsets.symmetric(horizontal: ReaderPaginator.blockPaddingH, vertical: ReaderPaginator.blockPaddingV), child: rendered),
        ),
      );
      if (k != visible.length - 1) {
        children.add(const SizedBox(height: ReaderPaginator.paraGap));
      }
    }
    // 每页用 RepaintBoundary 隔离 paint：保存标注 / 输入 / 退出时，
    // 只重绘当前页，不连带其他缓存页整片重绘（页数多时成本随页数增长）。
    return RepaintBoundary(
      child: SelectionArea(
        // 屏蔽系统自带的「copy/share」工具条：本页选中即弹自己的追问浮框（复制/朗读/标色 + 五枚选区模式 chip），
        // 两套浮窗同时出现会互相遮挡，用户也分不清该点哪一个。
        contextMenuBuilder: (context, state) => const SizedBox.shrink(),
        onSelectionChanged: onSelectionChanged,
        child: Padding(
          padding: padding,
          child: SingleChildScrollView(
            // 分页是「精确装下」的，正常不产生滚动；但混排中英数字时行宽可能与
            // 测量有差，留一手可滚，避免最末一行被直接裁掉看不见。
            physics: const ClampingScrollPhysics(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
      ),
    );
  }

  /// 把段落按「标注区间 + 查找命中区间」切片渲染。
  ///
  /// 标注片段：淡色底 + 下划线 + 悬停浮出备注，可直接修改/删除（原有交互）。
  /// 查找命中：只用 `TextStyle.backgroundColor` 染底，当前那处再加一道下划线。
  /// 这里**绝不能**加内边距 / 边框 / 改字重字号 —— 分页是按纯文本量的，
  /// 任何改变内框尺寸的装饰都会让页面多出或少掉一行（阅读器红线）。
  /// 两套区间重叠时标注优先：用户自己划的那条是意图，查找只是指路。
  Widget _markedPara(String block, List<_Highlight> hls, List<ReaderFindHit> finds,
      ReaderFindHit? active, int base) {
    // 构造互不重叠的可渲染区间（后建覆盖前者）
    final hs = [...hls]..sort((a, b) => a.start.compareTo(b.start));
    final spans = <InlineSpan>[];
    int cursor = 0;
    for (final h in hs) {
      final s = h.start.clamp(0, block.length);
      final e = h.end.clamp(s, block.length);
      if (e <= cursor) continue;
      final start = s < cursor ? cursor : s;
      if (start > cursor) {
        spans.addAll(_findSpans(block, cursor, start, finds, active, base));
      }
      final seg = block.substring(start, e);
      final bg = Color(h.color == 0 ? 0xFFFFF3B0 : h.color).withValues(alpha: 0.42);
      final mark = WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _HlHover(
          memo: h.memo,
          onEdit: () => onEditHighlight(h),
          onDelete: () => onDeleteHighlight(h),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: bg,
              border: Border(bottom: BorderSide(color: AppColors.gold, width: 1.6)),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(seg, style: style),
          ),
        ),
      );
      spans.add(mark);
      cursor = e;
    }
    if (cursor < block.length) {
      spans.addAll(_findSpans(block, cursor, block.length, finds, active, base));
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }

  /// 把 [from]–[to] 这一段里被查找命中的片段切成「染底片段 + 普通片段」。
  /// 只加 `backgroundColor` / 下划线，两者都不参与排版测量。
  List<InlineSpan> _findSpans(String block, int from, int to,
      List<ReaderFindHit> finds, ReaderFindHit? active, int base) {
    final out = <InlineSpan>[];
    var cursor = from;
    // 命中是「整段坐标」，页面上渲染的是本页那一截 → 先减掉本截起点。
    final act = active == null ? null : (active.start - base, active.end - base);
    for (final r in readerFindRangesInBlock(block, finds, base)) {
      final s = r.$1.clamp(from, to);
      final e = r.$2.clamp(from, to);
      if (e <= cursor) continue;
      final start = s < cursor ? cursor : s;
      if (start > cursor) {
        out.add(TextSpan(text: block.substring(cursor, start)));
      }
      final isActive = act != null && act.$1 == r.$1 && act.$2 == r.$2;
      out.add(TextSpan(
        text: block.substring(start, e),
        style: TextStyle(
          backgroundColor: isActive ? _findActiveBg : _findHitBg,
          decoration: isActive ? TextDecoration.underline : null,
          decorationColor: _findActiveInk,
          decorationThickness: 2,
        ),
      ));
      cursor = e;
    }
    if (cursor < to) {
      out.add(TextSpan(text: block.substring(cursor, to)));
    }
    return out;
  }

  /// 「这一段在讲哪个概念」：按概念名 + 原文别名在正文里真出现来匹配，
  /// 匹配不到就直说匹配不到，**不做推理式贴标签**（贴错了比不贴更坏）。
  Future<void> _showParaConcepts(BuildContext context, String block) async {
    await LocalConcepts.ensure();
    if (!context.mounted) return;
    final hits = LocalConcepts.conceptsInText(block);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('这一段提到的概念', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink900)),
            const SizedBox(height: 4),
            Text('按原文里的用词对上的，点开可以查它到别的概念的链路。', style: TextStyle(fontSize: 12, color: AppColors.ink500)),
            const SizedBox(height: 10),
            const Divider(height: 1),
            if (hits.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  '这一段暂时没对上本机收录的概念。可以先顺着上下文读，或用「问 AI」让它把这段讲清楚。',
                  style: TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.ink500),
                ),
              )
            else
              Flexible(
                // ListTile 的水波纹必须落在 Material 上：这个面板外面套的是
                // 带白底的 DecoratedBox，直接放 ListTile 会触发
                // 「ListTile background color or ink splashes may be invisible」
                // 断言（D269 之前这一段常对不上概念、列表是空的，所以没暴露）。
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView.builder(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: 8),
                    itemCount: hits.length,
                    itemBuilder: (_, i) {
                    final c = hits[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${c['name']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink900)),
                      subtitle: Text(
                        '${c['category']} · 原文用词「${c['hit']}」  ${c['definition']}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.ink500),
                      ),
                      trailing: Icon(Icons.route, size: 18, color: AppColors.brand),
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ConceptPathScreen(fromName: '${c['name']}')),
                        );
                      },
                    );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showParaActions(BuildContext context, String block, int paraIdx) {
    final sel = block.length > 60 ? '${block.substring(0, 60)}…' : block;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                sel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
              ),
            ),
            const Divider(height: 1),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('复制本段'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    onCopy(block);
                  },
                ),
                ActionChip(
                  avatar: Icon(Icons.color_lens_rounded, size: 16, color: AppColors.gold),
                  label: const Text('标色 / 标签 / 笔记'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    onAnnotate(paraIdx, 0, block.length);
                  },
                ),
                ActionChip(
                  avatar: Icon(Icons.hub_rounded, size: 16, color: AppColors.info),
                  label: const Text('看这一段的要点'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showParaConcepts(context, block);
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('就本段唤起 AI 精读', style: TextStyle(fontSize: 12.5, color: AppColors.ink500)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: kSelectionModes.map((m) {
                return ActionChip(
                  label: Text(m.label, style: const TextStyle(fontSize: 12, color: Colors.white)),
                  backgroundColor: Color(m.color),
                  onPressed: () {
                    Navigator.pop(ctx);
                    onAsk(block, m.name);
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一条已标注片段的悬停交互：鼠标移上浮出备注浮层（可选「修改」「删除」）。
/// 桌面/Web 用 MouseRegion.onEnter 控制；触屏无 hover，长按段落仍可走「标色/笔记」入口。
class _HlHover extends StatefulWidget {
  final String memo;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final Widget child;
  const _HlHover({required this.memo, required this.onEdit, required this.onDelete, required this.child});
  @override
  State<_HlHover> createState() => _HlHoverState();
}

class _HlHoverState extends State<_HlHover> {
  OverlayEntry? _overlay;
  Timer? _hideTimer;

  /// 光标从标注挪到卡片上要跨过一条 6px 的缝：给个缓冲，别一离开标注就把卡片收掉，
  /// 否则「修改 / 删除」根本点不到。
  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 220), _hide);
  }

  void _cancelHide() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _show() {
    if (_overlay != null) return;
    final box = context.findRenderObject();
    final mq = MediaQuery.of(context).size;
    double dx = 0, dy = 0, mw = 0, mh = 0;
    if (box is RenderBox && box.hasSize) {
      final origin = box.localToGlobal(Offset.zero);
      dx = origin.dx;
      dy = origin.dy;
      mw = box.size.width;
      mh = box.size.height;
    }
    const gap = 6.0;
    final maxW = mq.width - 24 < 300 ? mq.width - 24 : 300.0;
    // 横向：默认与标注左对齐，靠右边缘会溢出就改成右对齐
    final alignRight = dx + maxW > mq.width - 8;
    // 纵向：下方放不下就翻到上方；用 bottom 定位，卡片高度随文本变也不会压住标注
    final above = mq.height - (dy + mh) < 230;
    final rightInset = mq.width - (dx + mw);
    final memo = widget.memo;
    _overlay = OverlayEntry(
      builder: (_) => Positioned(
        left: alignRight ? null : dx,
        right: alignRight ? rightInset.clamp(8.0, mq.width - 8) : null,
        top: above ? null : dy + mh + gap,
        bottom: above ? mq.height - dy + gap : null,
        child: MouseRegion(
          onEnter: (_) => _cancelHide(),
          onExit: (_) => _scheduleHide(),
          child: Material(
            color: Colors.transparent,
            child: Container(
              // 宽度跟着笔记文字走：短笔记就是一个小气泡，超过 maxW 才换行
              constraints: BoxConstraints(minWidth: 96, maxWidth: maxW),
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.gold.withValues(alpha: 0.7)),
                boxShadow: AppShadows.soft,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 3),
                        child: Icon(Icons.sticky_note_2_outlined, size: 16, color: AppColors.gold),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          memo.isEmpty ? '（无备注内容）' : memo,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.6,
                            color: AppColors.ink900,
                            fontFamily: 'Deng',
                            fontFamilyFallback: ['Deng', 'Roboto', 'WarnSym'],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _act(Icons.edit_outlined, '修改', () {
                        _hide();
                        widget.onEdit();
                      }),
                      const SizedBox(width: 4),
                      _act(Icons.delete_outline, '删除', () {
                        _hide();
                        widget.onDelete();
                      }, danger: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_overlay!);
  }

  Widget _act(IconData ic, String label, VoidCallback onTap, {bool danger = false}) {
    final c = danger ? AppColors.danger : AppColors.brand;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ic, size: 14, color: c),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, color: c, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  void _hide() {
    _cancelHide();
    _overlay?.remove();
    _overlay = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        _cancelHide();
        _show();
      },
      onExit: (_) => _scheduleHide(),
      child: GestureDetector(onLongPress: widget.onEdit, child: widget.child),
    );
  }
}
