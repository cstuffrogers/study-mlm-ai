// 读书笔记汇总页（spec 002 US1）
//
// 之前笔记只能在「打开某本书 → 标注列表」里看到：换一本书就找不回来，
// 也没法带走。这一页把散在各书里的笔记按著作聚起来，并能导出 Markdown
// （文件写到临时目录再交给系统分享面板，与勋章分享同一套做法）。
//
// D235（用户实报「新增的笔记看不到」+ 要能搜能删）：
//   · 阅读器里只挑了颜色 / 只写了标签的标注存在 `_hl`（标色），这一页以前
//     只读 `_nt`，所以「刚标的看不到」。现在两者都收，同一处成对的去重；
//   · 顶部加搜索框（著作 / 标签 / 笔记内容），副标题显示「匹配 N 条」；
//   · 每条可单独删、多选可批量删，删除时连配对的另一半一起删，并同步索引。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../offline/local_notes.dart';
import '../widgets/note_quote_sheet.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  bool _loading = true;
  bool _exporting = false;
  List<Map<String, dynamic>> _rows = const [];
  String _work = '';
  /// 多选导出：存的是 `_rows` 里的下标（行本身没有稳定 id，下标在同一份
  /// 读回的列表里唯一，切换著作筛选也不会错位）。
  bool _selecting = false;
  final Set<int> _selected = <int>{};
  /// 搜索词：匹配著作名 / 标签 / 笔记内容（不区分大小写）。
  String _query = '';
  final TextEditingController _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _loading = true);
    final rows = await LocalNotes.allNotes();
    // 索引与实读不一致时（老版本升级上来、别处清过数据）顺手校正一次，
    // 免得「本机数据」页显示的数字与实际笔记对不上。
    final idx = LocalNotes.index();
    final actual = <String, int>{};
    for (final r in rows) {
      final w = '${r['work']}';
      if (w.isEmpty) continue;
      actual[w] = (actual[w] ?? 0) + 1;
    }
    final indexed = (idx['works'] as Map).cast<String, dynamic>();
    final same =
        indexed.length == actual.length &&
        actual.entries.every((e) => indexed[e.key] == e.value);
    if (!same) {
      for (final w in actual.keys) {
        await LocalNotes.setWorkCount(w, actual[w]!);
      }
      for (final w in indexed.keys) {
        if (!actual.containsKey(w)) await LocalNotes.setWorkCount(w, 0);
      }
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
      // 重新读回后下标可能变（笔记在别处被删），越界的选中项直接丢掉。
      _selected.removeWhere((i) => i < 0 || i >= rows.length);
      if (_selected.isEmpty) _selecting = false;
    });
  }

  List<String> get _works {
    final out = <String>[];
    for (final r in _rows) {
      final w = '${r['work']}';
      if (w.isEmpty || out.contains(w)) continue;
      out.add(w);
    }
    return out;
  }

  /// 当前可见的行：著作筛选 + 搜索词（都空则全部）。
  List<Map<String, dynamic>> get _visible {
    final q = _query.trim().toLowerCase();
    return _rows.where((r) {
      if (_work.isNotEmpty && '${r['work']}' != _work) return false;
      if (q.isEmpty) return true;
      final hay = '${r['work']}\n${r['tag']}\n${r['note']}'.toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  /// 当前筛选下的行是不是都已勾选（全选按钮据此显示全选/取消全选）。
  bool get _allSelected {
    final vis = _visible;
    if (vis.isEmpty) return false;
    for (final r in vis) {
      if (!_selected.contains(_rows.indexOf(r))) return false;
    }
    return true;
  }

  void _toggleSelectAll() {
    final vis = _visible;
    setState(() {
      final all = _allSelected;
      for (final r in vis) {
        final i = _rows.indexOf(r);
        if (i < 0) continue;
        if (all) {
          _selected.remove(i);
        } else {
          _selected.add(i);
        }
      }
    });
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final md = await LocalNotes.exportMarkdown(work: _work);
      await _shareMarkdown(md, LocalNotes.exportFileName());
    } catch (e) {
      if (!mounted) return;
      _snack('导出失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// 只导出勾选的笔记（按 `_rows` 顺序，与全量导出同一种排版）。
  Future<void> _exportSelected() async {
    if (_exporting) return;
    final picked = _rows
        .asMap()
        .entries
        .where((e) => _selected.contains(e.key))
        .map((e) => e.value)
        .toList();
    if (picked.isEmpty) {
      _snack('先选一条要导出的笔记');
      return;
    }
    setState(() => _exporting = true);
    try {
      final md = await LocalNotes.exportMarkdown(rows: picked);
      await _shareMarkdown(md, LocalNotes.exportSelectedFileName(picked.length));
      if (!mounted) return;
      setState(() {
        _selected.clear();
        _selecting = false;
      });
    } catch (e) {
      if (!mounted) return;
      _snack('导出失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _shareMarkdown(String md, String name) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsString(md);
    final res = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/markdown')],
        text: '我的读书笔记',
      ),
    );
    if (!mounted) return;
    if (res.status != ShareResultStatus.success) {
      _snack('已生成文件：${file.path}');
    }
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          GradientHeader(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              tooltip: '返回',
              onPressed: () => Navigator.maybePop(context),
            ),
            title: '读书笔记',
            subtitle: _loading
                ? '正在读取本机笔记…'
                : _selecting
                ? '已选 ${_selected.length} 条 · 可只导出其中一条或几条'
                : _query.trim().isEmpty
                ? '共 ${_rows.length} 条 · ${_works.length} 部著作'
                : '匹配 ${_visible.length} 条 / 共 ${_rows.length} 条',
            actions: [
              if (!_loading && _rows.isNotEmpty)
                IconButton(
                  icon: Icon(
                    _selecting ? Icons.close : Icons.checklist,
                    color: Colors.white,
                  ),
                  tooltip: _selecting ? '退出多选' : '多选导出',
                  onPressed: () => setState(() {
                    _selecting = !_selecting;
                    if (!_selecting) _selected.clear();
                  }),
                ),
              if (_selecting)
                IconButton(
                  icon: Icon(
                    _allSelected ? Icons.deselect : Icons.select_all,
                    color: Colors.white,
                  ),
                  tooltip: _allSelected ? '取消全选' : '全选',
                  onPressed: _toggleSelectAll,
                ),
              IconButton(
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.ios_share, color: Colors.white),
                tooltip: _selecting ? '导出选中' : '导出 Markdown',
                onPressed: _rows.isEmpty || _exporting
                    ? null
                    : (_selecting ? _exportSelected : _export),
              ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _rows.isEmpty
                  ? _empty()
                  : Column(
                      children: [
                        if (_works.length > 1) _workFilter(),
                        _searchBar(),
                        Expanded(
                          child: _visible.isEmpty ? _noMatch() : _list(),
                        ),
                        if (_selecting) _selectBar(),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.edit_note, size: 48, color: AppColors.ink400),
            SizedBox(height: 12),
            Text(
              '还没有写过笔记',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.ink900,
              ),
            ),
            SizedBox(height: 6),
            Text(
              '在原文阅读时长按选文即可记下想法，之后会汇总到这里。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.ink500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _workFilter() {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [_chip('全部', ''), for (final w in _works) _chip(w, w)],
      ),
    );
  }

  Widget _chip(String label, String value) {
    final sel = _work == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 12.5)),
        selected: sel,
        onSelected: (_) => setState(() => _work = value),
        selectedColor: AppColors.brandSoft,
        labelStyle: TextStyle(
          color: sel ? AppColors.brandDeep : AppColors.ink700,
          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
      child: TextField(
        controller: _searchCtl,
        textInputAction: TextInputAction.search,
        onChanged: (v) => setState(() => _query = v),
        style: const TextStyle(fontSize: 13.5, color: AppColors.ink900),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          hintText: '搜著作、标签或笔记内容',
          hintStyle: const TextStyle(fontSize: 13, color: AppColors.ink400),
          prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.ink400),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 34,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  tooltip: '清除搜索',
                  onPressed: () {
                    _searchCtl.clear();
                    setState(() => _query = '');
                  },
                ),
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  /// 搜索没命中时不要显示「还没有写过笔记」——那会让人以为笔记被删了。
  Widget _noMatch() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.search_off, size: 44, color: AppColors.ink400),
            const SizedBox(height: 12),
            const Text(
              '没有匹配的笔记',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _query.trim().isEmpty
                  ? '这部著作下的标注已经删完了。'
                  : '换个词试试，或清除搜索看全部笔记。',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.ink500),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () {
                _searchCtl.clear();
                setState(() {
                  _query = '';
                  _work = '';
                });
              },
              child: Text(_query.trim().isEmpty ? '看全部标注' : '清除搜索'),
            ),
          ],
        ),
      ),
    );
  }

  /// 多选态底部条：只放「删除选中」。导出按钮留在右上角，避免顶部挤成五个图标。
  Widget _selectBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      decoration: const BoxDecoration(color: Colors.white),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '删除后无法恢复',
              style: const TextStyle(fontSize: 11.5, color: AppColors.ink400),
            ),
          ),
          TextButton.icon(
            onPressed: _selected.isEmpty ? null : _deleteSelected,
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('删除选中'),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          ),
        ],
      ),
    );
  }

  void _deleteSelected() {
    final picked = _rows
        .asMap()
        .entries
        .where((e) => _selected.contains(e.key))
        .map((e) => e.value)
        .toList();
    _deleteRows(picked);
  }

  /// 删除一条或一批标注。
  ///
  /// 连配对一起删：阅读器保存「标签 / 笔记」时同时写了一笔记一标色，只删一条
  /// 会留下文字完全一样的另一条，看起来就像没删掉。
  Future<void> _deleteRows(List<Map<String, dynamic>> picked) async {
    if (picked.isEmpty) return;
    final one = picked.length == 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(one ? '删除这条标注？' : '删除选中的 ${picked.length} 条标注？'),
        content: Text(
          one
              ? '这条笔记与原文里的同一处标色会一起删掉，删除后无法恢复。'
              : '这 ${picked.length} 条笔记与原文里的对应标色会一起删掉，删除后无法恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final n = await LocalNotes.deleteRows(picked);
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selecting = false;
    });
    await _load();
    if (!mounted) return;
    _snack(n > 0 ? '已删除 $n 条标注' : '这几条已经不在了，列表已刷新');
  }

  /// 点一条笔记：从屏幕下方弹出一个面板，就地显示这条笔记对应的原文那一段。
  ///
  /// 以前是直接跳进原文阅读器再自己找是哪一段——用户反馈「还得翻」。改成
  /// 先弹层看标记的那句话，想接着读原文时再点面板里的「去原文阅读」。
  Future<void> _openNote(Map<String, dynamic> r) async {
    final chunkId = '${r['chunk_id']}';
    final work = '${r['work']}';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => NoteQuoteSheet(
        work: work,
        tag: '${r['tag']}',
        note: '${r['note']}',
        chunkId: chunkId,
        para: r['para'] as int?,
        // 旧版本记的笔记没存分片 id，列表里按「著作 + 段落下标」补回来了，
        // 弹层要标注位置是推算的。
        inferred: r['chunk_id_inferred'] == true,
        onJump: chunkId.isEmpty
            ? null
            : () {
                Navigator.pop(sheetCtx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WorkReaderScreen(
                      work: work,
                      title: work,
                      // 带上分片 id：阅读器会直接翻到这段所在的页，
                      // 并把这一段用底色标出来（不然翻过去了也找不到那条笔记的位置）。
                      focusChunkId: chunkId,
                    ),
                  ),
                );
              },
      ),
    );
  }

  Widget _list() {
    final rows = _visible;
    return RefreshIndicator(
      // 在原文里又记了新笔记时，不必退出重进这一页
      onRefresh: () => _load(showSpinner: false),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final r = rows[i];
          final tag = '${r['tag']}';
          final note = '${r['note']}';
          final chunkId = '${r['chunk_id']}';
          final kind = '${r['kind']}';
          final gi = _rows.indexOf(r);
          final checked = _selected.contains(gi);
          void toggle() {
            if (gi < 0) return;
            setState(() {
              if (!_selecting) _selecting = true;
              if (!_selected.remove(gi)) _selected.add(gi);
            });
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: checked ? AppColors.brandSoft : Colors.white,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _selecting ? toggle : () => _openNote(r),
                // 长按也能入多选：不必先点右上角按钮
                onLongPress: toggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_selecting)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, top: 1),
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: Checkbox(
                              value: checked,
                              onChanged: (_) => toggle(),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${r['work']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.brandDeep,
                                      ),
                                    ),
                                  ),
                                  if (tag.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.goldSoft,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        tag,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.ink700,
                                        ),
                                      ),
                                    ),
                                  if (kind == 'highlight')
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.brandSoft,
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: const Text(
                                          '标色',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppColors.ink700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!_selecting)
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                        color: AppColors.ink400,
                                      ),
                                      tooltip: '删除这条笔记',
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(
                                        minWidth: 30,
                                        minHeight: 30,
                                      ),
                                      padding: EdgeInsets.zero,
                                      onPressed: () => _deleteRows([r]),
                                    ),
                                ],
                              ),
                              if (note.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  note,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.5,
                                    color: AppColors.ink900,
                                  ),
                                ),
                              ],
                              if (chunkId.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: const [
                                    Icon(
                                      Icons.menu_book_outlined,
                                      size: 13,
                                      color: AppColors.ink400,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      '点开看原文段落',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.ink400,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
