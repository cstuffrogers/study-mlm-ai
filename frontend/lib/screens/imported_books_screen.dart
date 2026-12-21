// 导入书籍 — 用户自己带进来的书（word/txt/epub/html/pdf/mobi）的增删查改。
//
// 为什么单独一页而不是塞进「原著浏览」：
//   · 原著浏览读的是构建期导出的离线资产，是只读的、随版本更新的内容；
//   · 导入的书是用户数据，要能改名、能删、删了连笔记一起清，两件事不能混在一起。
//
// 导入的书进入 WorkReaderScreen 后，除了「学习路线」（那是内置原著才有的章节归属），
// 阅读、翻页、目录、笔记、收藏、提问、记忆页全部照旧 —— 因为阅读器只认
// `/api/chunks/by_work/{work}`，而 `imp:<书 id>` 这条路径已经由 LocalRouter 接上。
import 'package:flutter/material.dart';

import '../services/book_import/book_toc.dart';
import '../services/book_import/import_pick.dart';
import '../services/book_import/imported_books.dart';
import '../theme/app_theme.dart';
import 'work_reader_screen.dart';

class ImportedBooksScreen extends StatefulWidget {
  const ImportedBooksScreen({super.key});

  @override
  State<ImportedBooksScreen> createState() => _ImportedBooksScreenState();
}

class _ImportedBooksScreenState extends State<ImportedBooksScreen> {
  List<ImportedBook> _books = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ImportedBooks.list();
      if (!mounted) return;
      setState(() {
        _books = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// 失败提示走对话框：PDF 抽不出文字的说明有好几句，SnackBar 两秒就没了。
  Future<void> _fail(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message, style: const TextStyle(height: 1.6)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('知道了')),
        ],
      ),
    );
  }

  Future<void> _import() async {
    if (_busy) return;
    if (!canPickDocument) {
      await _fail('这个环境不能选文件',
          '要用系统的文件选择器才能导入：手机上直接可用，电脑请用浏览器打开网页版。');
      return;
    }
    PickedDocument? doc;
    try {
      doc = await pickDocument();
    } on ImportPickException catch (e) {
      await _fail('没能选到文件', e.message);
      return;
    }
    if (doc == null) return; // 用户取消
    if (!mounted) return; // 选文件期间可能已经退出这一页
    setState(() => _busy = true);
    try {
      final book = await ImportedBooks.importBytes(
        bytes: doc.bytes,
        fileName: doc.name,
      );
      await _load();
      _toast('《${book.title}》导入成功：${book.chapterCount} 章，约 ${_wan(book.charCount)} 万字');
    } on BookImportException catch (e) {
      await _fail('没能导入这本书', e.message);
    } catch (e) {
      await _fail('没能导入这本书', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(ImportedBook book, {String? focusChunkId}) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WorkReaderScreen(
        work: book.work,
        title: book.title,
        focusChunkId: focusChunkId,
      ),
    ));
    // 回来时刷新：阅读会产生进度/笔记，列表上的字数不变但「最近在读」要能反映
    await _load();
  }

  /// 改名 / 改作者（「改」）。正文与阅读记录都不动。
  Future<void> _rename(ImportedBook book) async {
    final res = await showDialog<List<String>>(
      context: context,
      builder: (_) => _RenameDialog(title: book.title, author: book.author),
    );
    if (res == null) return;
    final newTitle = res[0].trim();
    final newAuthor = res[1].trim();
    if (newTitle.isEmpty) {
      _toast('书名不能为空');
      return;
    }
    try {
      await ImportedBooks.update(book.id, title: newTitle, author: newAuthor);
      await _load();
      _toast('已保存');
    } on BookImportException catch (e) {
      _toast(e.message);
    }
  }

  /// 删书（「删」）。阅读记录（笔记/书签/划线/进度）会一起清掉。
  Future<void> _delete(ImportedBook book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这本书？'),
        content: Text(
          '《${book.title}》会从本机删掉。\n\n'
          '这本书里的笔记、书签、划线、阅读进度也会一起删除，删掉之后找不回来。',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ImportedBooks.remove(book.id);
    await _load();
    _toast('已删除《${book.title}》');
  }

  /// 看目录：点一章就跳到那一章开头（章节多的时候比在阅读器里翻目录快）。
  Future<void> _showToc(ImportedBook book) async {
    final chapters = await ImportedBooks.chapters(book.id);
    if (!mounted) return;
    if (chapters.isEmpty) {
      _toast('这本书没有识别出章节');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      // 目录里的 ListTile 要在 Material 上画背景与水波纹；
      // 用带背景色的 Container 包会触发 debug 断言（墨迹被盖住）。
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.72,
        child: Material(
          color: AppColors.card,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                  child: Text('《${book.title}》目录',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink700)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Text('共 ${chapters.length} 章 · 点一章直接跳到那里',
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    itemCount: chapters.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, indent: 18, endIndent: 18),
                    itemBuilder: (c, i) => ListTile(
                      dense: true,
                      title: Text(
                        chapters[i].title.isEmpty ? '第 ${i + 1} 章' : chapters[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: AppColors.ink700),
                      ),
                      subtitle: Text('${BookToc.paragraphs(chapters[i].text).length} 段',
                          style: TextStyle(fontSize: 11, color: AppColors.ink400)),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _open(book, focusChunkId: '${book.work}:$i-0');
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<ImportedBook> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _books;
    return _books
        .where((b) =>
            b.title.toLowerCase().contains(q) ||
            b.author.toLowerCase().contains(q) ||
            b.fileName.toLowerCase().contains(q))
        .toList();
  }

  static String _wan(int chars) => (chars / 10000).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('导入书籍'),
        actions: [
          IconButton(
            tooltip: '导入一本书',
            icon: const Icon(Icons.add_rounded),
            onPressed: _busy ? null : _import,
          ),
        ],
      ),
      body: Stack(
        children: [
          _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('读不出本机的书籍清单：$_error',
                          style: TextStyle(color: AppColors.ink500)),
                      const SizedBox(height: 10),
                      OutlinedButton(onPressed: _load, child: const Text('重试')),
                    ]))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        children: [
                          _introCard(),
                          if (_books.length > 3) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                hintText: '搜书名 / 作者 / 原文件名',
                                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                                isDense: true,
                                filled: true,
                                fillColor: AppColors.card,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onChanged: (v) => setState(() => _query = v),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (_books.isEmpty)
                            _emptyHint()
                          else if (_filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text('没有符合条件的书',
                                    style: TextStyle(color: AppColors.ink400, fontSize: 13)),
                              ),
                            )
                          else
                            ..._filtered.map(_bookCard),
                        ],
                      ),
                    ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.35),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2.6)),
                      SizedBox(height: 12),
                      Text('正在读这本书、识别目录…',
                          style: TextStyle(fontSize: 13, color: AppColors.ink500)),
                      SizedBox(height: 4),
                      Text('书大的话要几秒钟，请别退出',
                          style: TextStyle(fontSize: 11, color: AppColors.ink400)),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _introCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [AppColors.brand.withValues(alpha: 0.08), AppColors.card],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('把自己手里的书带进来读',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink900)),
          const SizedBox(height: 6),
          Text('支持 .txt .html .epub .docx .pdf .mobi。导入后能翻页、做笔记、收藏、划线、提问，'
              '和内置原著一样的读法（没有「学习路线」，那是内置原著才有的）。',
              style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.ink500)),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('从本机选一本书'),
          ),
          const SizedBox(height: 8),
          Text('提示：PDF 只能导入能直接复制文字的那种；扫描版、加了密的 PDF 复制不出文字，'
              '这里会明确告诉你，不会导成一本空书。',
              style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
        ],
      ),
    );
  }

  Widget _emptyHint() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(children: [
        Icon(Icons.auto_stories_outlined, size: 44, color: AppColors.ink400),
        const SizedBox(height: 10),
        Text('还没有导入过书',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink500)),
        const SizedBox(height: 6),
        Text('点上面的「从本机选一本书」开始',
            style: TextStyle(fontSize: 12, color: AppColors.ink400)),
      ]),
    );
  }

  Widget _bookCard(ImportedBook book) {
    final meta = [
      if (book.author.isNotEmpty) book.author else '作者未标注',
      '${book.chapterCount} 章',
      '约 ${_wan(book.charCount)} 万字',
      book.format.toUpperCase(),
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(book),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(children: [
            Container(
              width: 40,
              height: 52,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: LinearGradient(
                  colors: [AppColors.brand, AppColors.brand.withValues(alpha: 0.72)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                book.format.toUpperCase(),
                style: const TextStyle(
                    color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink900)),
                  const SizedBox(height: 4),
                  Text(meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink400)),
                  const SizedBox(height: 2),
                  Text('来自 ${book.fileName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: AppColors.ink400)),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              icon: Icon(Icons.more_vert_rounded, size: 20, color: AppColors.ink400),
              onSelected: (v) {
                switch (v) {
                  case 'toc':
                    _showToc(book);
                  case 'rename':
                    _rename(book);
                  case 'delete':
                    _delete(book);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'toc', child: Text('看目录')),
                PopupMenuItem(value: 'rename', child: Text('改书名 / 作者')),
                PopupMenuItem(value: 'delete', child: Text('删除这本书')),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

/// 修改书籍信息的对话框。
///
/// 控制器放在 State 里：对话框关掉的退出动画还会重建一帧 TextField，
/// 在 `showDialog` 返回后立刻 dispose 会撞上「controller used after disposed」。
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.title, required this.author});

  final String title;
  final String author;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.title);
  late final TextEditingController _authorCtrl =
      TextEditingController(text: widget.author);

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    return AlertDialog(
        title: const Text('修改书籍信息'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: '书名'),
            maxLength: 80,
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _authorCtrl,
            decoration: const InputDecoration(
              labelText: '作者（可留空）',
              hintText: '不确定就留空，不会瞎猜',
            ),
            maxLength: 40,
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(context)
                  .pop(<String>[_titleCtrl.text, _authorCtrl.text]),
              child: const Text('保存')),
        ],
      );
  }
}
