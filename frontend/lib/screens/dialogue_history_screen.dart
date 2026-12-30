// 功能中心 →「对话历史」：本机会话列表 + 消息回看。
//
// 读取本机会话 + 续聊：
// · 数据源是本机 LocalDb.dialogues（单机版全部对话都存在 SharedPreferences）；
// · 底部输入条直接接在这段会话上（ChatService → 本机引擎），回答同样落盘，
//   与正文侧的追问、原书页的提问是同一条链，历史里接着看得到；
// · 气泡从 ChatService.turns 渲染（历史由 connect() 读回、新消息由 send() 追加），
//   不用发完再回存储读一遍；历史消息的分片 id 必须带回，否则旧消息上的
//   「相关原文」入口会全部消失。

// 数据源：**本机 LocalDb.dialogues**（单机版全部对话都存在 SharedPreferences）。
// 早先这页读的是后端 `/api/dialogue/*`，单机包没有后端 → 列表永远空，
// 于是出现「左右分栏、左边一片空白」的观感。
//
// 布局口径：
// · 窄屏（手机，<760）：单列——先列表，点一条进消息页（带返回），不再做左右分栏；
// · 宽屏（平板/桌面/Web）：左侧列表 272 + 右侧消息；
// · 气泡宽度用 maxWidth 约束，不做固定 560，避免窄屏横向溢出。
//
// 口径：界面不显示 CH- 等内部原文编码；每条助手消息只给一个「相关原文」入口。
import 'package:flutter/material.dart';

import '../models/message.dart';
import '../offline/local_db.dart';
import '../services/chat_service.dart';
import '../widgets/anim.dart';
import '../widgets/chat_markdown.dart';
import '../widgets/related_original_button.dart';
import '../widgets/speak_button.dart';
import '../theme/app_theme.dart';

class DialogueHistoryScreen extends StatefulWidget {
  const DialogueHistoryScreen({
    super.key,
    this.initialDialogueId,
    this.initialMessageSeq,
  });

  /// D312：从学情档案「从对话看你的理解」点进来时，直接打开对应会话；
  /// [initialMessageSeq] 指向用户说过那句话的消息下标，用来高亮原话。
  final String? initialDialogueId;
  final int? initialMessageSeq;

  @override
  State<DialogueHistoryScreen> createState() => _DialogueHistoryScreenState();
}

class _DialogueHistoryScreenState extends State<DialogueHistoryScreen> {
  bool _loading = true;
  /// 读本机会话失败时留原因：不加这一条，`_load()` 抛错就只剩一直转圈。
  String? _error;
  List<Map<String, dynamic>> _list = const [];
  /// 窄屏下「已进到哪一段会话」；宽屏忽略它，用 _selectedId。
  String? _openId;
  String? _selectedId;
  /// 需要高亮的用户消息下标（来自 D312 的「点回原话」）。
  int? _focusSeq;

  /// 当前绑到哪一段会话的聊天服务：同一段会话复用同一个实例，
  /// 切到别的会话时把旧的释放掉（它带在途计时器）。
  ChatService? _chat;
  String? _chatId;
  final TextEditingController _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _chat?.removeListener(_onChat);
    _chat?.dispose();
    _input.dispose();
    super.dispose();
  }

  /// 取（必要时新建）绑定到 [id] 的聊天服务。
  ///
  /// 先 `connect()` 再加监听：`connect()` 会把本机会话记录读回 turns 并
  /// 通知一次，若监听已挂就只能在一个 build 里 setState。
  ChatService _chatFor(String id) {
    final cur = _chat;
    if (cur != null && _chatId == id) return cur;
    final s = ChatService(dialogueId: id)..connect();
    s.addListener(_onChat);
    cur?.removeListener(_onChat);
    cur?.dispose();
    _chat = s;
    _chatId = id;
    return s;
  }

  void _onChat() {
    if (!mounted) return;
    final wasPending = _chat?.pending ?? false;
    setState(() {});
    // 回复已经落盘：刷新左侧列表的「条数 / 刚刚」与排序（不转圈，也不闪页）。
    if (!wasPending) _refreshQuiet();
  }

  /// 静默重读会话列表（不动 _loading，避免每发一条就闪一次进度圈）。
  Future<void> _refreshQuiet() async {
    try {
      await LocalDb.ensure();
      final docs = LocalDb.dialogues.values
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList()
        ..sort((a, b) =>
            '${b['updated_at'] ?? ''}'.compareTo('${a['updated_at'] ?? ''}'));
      if (!mounted) return;
      setState(() => _list = docs);
    } catch (_) {
      // 刷新失败不影响已展示的会话
    }
  }

  void _send(String id) {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final chat = _chatFor(id);
    if (chat.pending) return;
    _input.clear();
    chat.send(content: text);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final List<Map<String, dynamic>> docs;
    try {
      await LocalDb.ensure();
      docs = LocalDb.dialogues.values
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      // 最近更新在前
      docs.sort((a, b) =>
          '${b['updated_at'] ?? ''}'.compareTo('${a['updated_at'] ?? ''}'));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _list = const [];
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _list = docs;
      _loading = false;
      if (_selectedId != null && !docs.any((d) => '${d['id']}' == _selectedId)) {
        _selectedId = null;
      }
      if (_openId != null && !docs.any((d) => '${d['id']}' == _openId)) {
        _openId = null;
      }
      // D312：带目标会话进来时直接定位；窄屏同时打开消息页，宽屏选中右栏。
      final want = widget.initialDialogueId;
      if (want != null && want.isNotEmpty) {
        Map<String, dynamic>? target;
        for (final d in docs) {
          if ('${d['id']}' == want) {
            target = d;
            break;
          }
        }
        if (target != null) {
          _selectedId = want;
          _openId = want;
          final total = ((target['messages'] as List?) ?? const []).length;
          // ChatService.connect() 只读回最近 40 条：消息多于 40 时换算下标。
          final shown = total > 40 ? 40 : total;
          final offset = total - shown;
          final seq = widget.initialMessageSeq;
          if (seq != null && seq >= offset && seq - offset < shown) {
            _focusSeq = seq - offset;
          } else {
            _focusSeq = null;
          }
        }
      }
    });
  }

  Future<void> _delete(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这段会话？'),
        content: const Text('仅删除本机记录，不影响学习进度与答题历史。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    LocalDb.dialogues.remove(id);
    await LocalDb.flushKey('dialogues');
    if (_chatId == id) {
      _chat?.removeListener(_onChat);
      _chat?.dispose();
      _chat = null;
      _chatId = null;
    }
    if (!mounted) return;
    setState(() {
      if (_openId == id) _openId = null;
      if (_selectedId == id) _selectedId = null;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      if (wide) {
        final selected = _selectedId ??
            (_list.isEmpty ? null : '${_list.first['id']}');
        return Scaffold(
          appBar: AppBar(
            title: const Text('对话历史'),
            backgroundColor: AppColors.brand,
            foregroundColor: Colors.white,
            actions: [_refreshBtn()],
          ),
          body: Row(children: [
            SizedBox(width: 272, child: _listPane(selected, wide: true)),
            const VerticalDivider(width: 1),
            Expanded(child: _messagePane(_docOf(selected))),
          ]),
        );
      }

      // 窄屏：列表与消息二选一
      final doc = _docOf(_openId);
      // 进了会话再按系统返回键，应该回列表而不是直接退出整页
      return PopScope(
        canPop: doc == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _openId = null);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(doc == null ? '对话历史' : _titleOf(doc)),
            backgroundColor: AppColors.brand,
            foregroundColor: Colors.white,
            leading: doc == null
                ? null
                : IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: '返回列表',
                    onPressed: () => setState(() {
                      _openId = null;
                      _focusSeq = null;
                    }),
                  ),
            actions: doc == null ? [_refreshBtn()] : null,
          ),
          body: doc == null ? _listPane(null, wide: false) : _messagePane(doc),
        ),
      );
    });
  }

  Widget _refreshBtn() => IconButton(
        icon: const Icon(Icons.refresh),
        tooltip: '刷新',
        onPressed: _load,
      );

  Map<String, dynamic>? _docOf(String? id) {
    if (id == null) return null;
    for (final d in _list) {
      if ('${d['id']}' == id) return d;
    }
    return null;
  }

  String _titleOf(Map<String, dynamic> d) {
    final t = '${d['title'] ?? ''}'.trim();
    return t.isEmpty ? '未命名会话' : t;
  }

  // ------------------------------------------------------------- 列表
  /// [wide] 必须由外层 LayoutBuilder 传入：这里再读 MediaQuery.size 会与
  /// 实际布局宽度不一致（测试/分屏场景下曾导致点列表项没反应）。
  Widget _listPane(String? selectedId, {required bool wide}) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.cloud_off_rounded, size: 44, color: AppColors.ink400),
            const SizedBox(height: 12),
            Text('会话记录没能读出来：$_error',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.ink500)),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ]),
        ),
      );
    }
    if (_list.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.forum_outlined, size: 44, color: AppColors.ink400),
            SizedBox(height: 12),
            Text('还没有对话记录',
                style: TextStyle(fontSize: 14, color: AppColors.ink500)),
            SizedBox(height: 6),
            Text('在正文选中一句话、点浮窗里的模式追问后，会话会记在这里。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink400)),
          ]),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: _list.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 12, endIndent: 12),
      itemBuilder: (ctx, i) {
        final d = _list[i];
        final id = '${d['id']}';
        final msgs = (d['messages'] as List?) ?? const [];
        final mode = ChatMode.values.firstWhere(
          (m) => m.name == '${d['current_mode'] ?? ''}',
          orElse: () => ChatMode.chat,
        );
        return ListTile(
          selected: id == selectedId || id == _openId,
          selectedTileColor: AppColors.brandSoft,
          contentPadding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          title: Text(_titleOf(d),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.ink700)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Color(mode.color).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(mode.label,
                    style: TextStyle(
                        fontSize: 10, fontWeight: FontWeight.w700, color: Color(mode.color))),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text('${msgs.length} 条 · ${_ago(d['updated_at'])}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: AppColors.ink400)),
              ),
            ]),
          ),
          trailing: IconButton(
            tooltip: '删除',
            icon: Icon(Icons.delete_outline, size: 18, color: AppColors.ink400),
            onPressed: () => _delete(id),
          ),
          onTap: () => setState(() {
            _focusSeq = null;
            if (wide) {
              _selectedId = id;
            } else {
              _openId = id;
            }
          }),
        );
      },
    );
  }

  /// 「3 分钟前 / 2 小时前 / 昨天 / 3 天前」——只读本机时间戳，不做时区换算。
  String _ago(Object? raw) {
    final t = DateTime.tryParse('${raw ?? ''}');
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24) return '${d.inHours} 小时前';
    if (d.inDays == 1) return '昨天';
    if (d.inDays < 30) return '${d.inDays} 天前';
    return '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------------- 消息
  Widget _messagePane(Map<String, dynamic>? doc) {
    if (doc == null) {
      return Center(
          child: Text('从列表里选一段会话', style: TextStyle(color: AppColors.ink400)));
    }
    final id = '${doc['id']}';
    // 气泡统一从 ChatService.turns 渲染：历史消息由 connect() 读回，
    // 新消息由 send() 追加，两者形状一致——这样发完不必回到本机存储再读一遍。
    final chat = _chatFor(id);
    final msgs = chat.turns
        .map((t) => <String, dynamic>{
              'role': t.role,
              'content': t.content,
              'mode': t.mode,
              'source_chunks': t.sourceChunks,
              'engine': t.engine,
              'concepts': t.concepts,
              'nodes': t.nodes,
            })
        .toList();
    final err = chat.lastError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Text(_titleOf(doc),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink700)),
        ),
        const Divider(height: 1),
        Expanded(
          child: msgs.isEmpty
              ? Center(child: Text('该会话暂无消息', style: TextStyle(color: AppColors.ink400)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  itemCount: msgs.length,
                  itemBuilder: (ctx, index) => AnimatedEntrance(
                    delayMs: (index % 8) * 30,
                    child: _bubble(msgs[index], index,
                        focused: _focusSeq == index),
                  ),
                ),
        ),
        if (err != null)
          Container(
            color: AppColors.danger.withValues(alpha: 0.06),
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(children: [
              Icon(Icons.error_outline, size: 16, color: AppColors.danger),
              const SizedBox(width: 6),
              Expanded(
                child: Text('没能答上来：$err',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.danger)),
              ),
              TextButton(
                onPressed: chat.pending ? null : chat.retryLast,
                child: const Text('重试'),
              ),
            ]),
          ),
        _composer(id, chat),
      ],
    );
  }

  /// 续聊输入条：这里的提问与正文侧的追问走同一条链（ChatService → 本机引擎），
  /// 回答同样落进这段会话，历史里能接着看。
  Widget _composer(String id, ChatService chat) {
    final pending = chat.pending;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                style: TextStyle(fontSize: 14, color: AppColors.ink700),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '继续这段对话…',
                  hintStyle:
                      TextStyle(fontSize: 13.5, color: AppColors.ink400),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
                onSubmitted: (_) => _send(id),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: pending ? '正在作答' : '发送',
              onPressed: pending ? null : () => _send(id),
              icon: pending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.send_rounded, color: AppColors.brand),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> m, int index, {bool focused = false}) {
    final role = '${m['role'] ?? ''}';
    final isUser = role == 'user';
    final blocked = role == 'blocked';
    final content = '${m['content'] ?? ''}';
    final related = _relatedIds(m, content);
    final mode = ChatMode.values.firstWhere(
      (x) => x.name == '${m['mode'] ?? ''}',
      orElse: () => ChatMode.chat,
    );
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        key: ValueKey('dialogue-bubble-$index'),
        // 不做固定 width，窄屏不再横向溢出
        constraints: const BoxConstraints(maxWidth: 560),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isUser ? AppColors.brand : AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: focused
              ? Border.all(
                  color: isUser ? AppColors.gold : AppColors.brand, width: 2)
              : isUser
                  ? null
                  : Border.all(color: blocked ? AppColors.danger.withValues(alpha: 0.5) : AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (focused)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '你在这说过这句话',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isUser
                      ? Colors.white.withValues(alpha: 0.9)
                      : AppColors.brand,
                ),
              ),
            ),
          if (!isUser)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Color(mode.color).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(mode.label,
                      style: TextStyle(
                          fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(mode.color))),
                ),
                if (blocked) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.shield_outlined, size: 13, color: AppColors.danger),
                  const SizedBox(width: 3),
                  Text('防偏离拦截',
                      style: TextStyle(
                          fontSize: 10.5, color: AppColors.danger, fontWeight: FontWeight.w700)),
                ],
              ]),
            ),
          Row(
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              SpeakButton(
                id: 'hist-$index',
                compact: true,
                text: ChatMarkdown.toSpeech(content),
                onDark: isUser,
              ),
            ],
          ),
          const SizedBox(height: 4),
          ChatMarkdown(
            text: content,
            baseColor: isUser ? Colors.white : AppColors.ink700,
          ),
          if (isUser) _tagsRow(m, index),
          if (!isUser && related.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: RelatedOriginalButton(chunkIds: related),
            ),
        ]),
      ),
    );
  }

  /// D306：用户消息命中的概念/知识点，只展示读者可见的名称（不显示 id）。
  /// 老会话没有这份标签就不显示，不回溯猜测；Wrap 避免窄屏横向溢出。
  Widget _tagsRow(Map<String, dynamic> m, int index) {
    final names = <String>[];
    for (final key in const ['concepts', 'nodes']) {
      final raw = m[key];
      if (raw is! List) continue;
      for (final e in raw) {
        final name = e is Map ? '${e['name'] ?? ''}'.trim() : '${e ?? ''}'.trim();
        if (name.isNotEmpty && !names.contains(name)) names.add(name);
      }
    }
    if (names.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('dialogue-tags-$index'),
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 5,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('涉及',
              style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: 0.8))),
          for (final n in names.take(6))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(n,
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white)),
            ),
        ],
      ),
    );
  }

  /// 正文标记 + 历史记录里的 source_chunks 合并去重，仅作为按钮取数用。
  List<String> _relatedIds(Map<String, dynamic> m, String content) {
    final ids = <String>{};
    final out = <String>[];
    void add(String? id) {
      final v = (id ?? '').trim();
      if (v.isNotEmpty && ids.add(v)) out.add(v);
    }

    for (final id in ChatMarkdown.chunkIdsIn(content)) {
      add(id);
    }
    final chunks = (m['source_chunks'] as List?) ?? const [];
    for (final c in chunks) {
      if (c is Map) {
        add(c['chunk_id']?.toString() ?? c['id']?.toString());
      } else {
        add(c?.toString());
      }
    }
    return out;
  }
}
