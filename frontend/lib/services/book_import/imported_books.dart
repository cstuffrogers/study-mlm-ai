// 导入书籍的本机存储：元数据索引 + 正文 + 「喂给阅读器」的分片视图。
//
// 为什么不复用内置原著的存储：
//   · 内置原著的正文来自 `backend/content` 导出的离线资产（assets/offline/），
//     导入书是用户自己的文件，不可能进资产包；
//   · 所以正文单独存本机，元数据单独一份索引，阅读记录（笔记/书签/划线/进度）
//     用 `imp:<书 id>` 作为著作键，天然与内置原著隔离，删除书籍时按前缀清理。
//
// 跨平台：正文走 SharedPreferences（安卓 XML / 网页 localStorage），
// 不写文件系统——网页版没有可写的用户目录，同一套代码两端都能跑。
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../offline/local_notes.dart';
import '../../offline/local_store_keys.dart';
import 'book_extract.dart';
import 'book_toc.dart';

/// 一本导入的书（元数据）。
class ImportedBook {
  const ImportedBook({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.fileName,
    required this.chapterCount,
    required this.charCount,
    required this.createdAtMs,
    required this.fingerprint,
  });

  final String id;
  final String title;
  final String author;

  /// 原始格式：txt / html / epub / docx / pdf / mobi。
  final String format;

  /// 导入时的文件名（「查改」里要显示来源，用户认这个）。
  final String fileName;

  final int chapterCount;
  final int charCount;
  final int createdAtMs;

  /// 正文指纹：长度 + 首尾片段，用来挡「同一本书导第二遍」。
  final String fingerprint;

  /// 阅读器里的著作键。笔记/书签/进度都挂在这个键上。
  String get work => '${LocalStoreKeys.importedWorkPrefix}$id';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'format': format,
        'file': fileName,
        'chapters': chapterCount,
        'chars': charCount,
        'at': createdAtMs,
        'fp': fingerprint,
      };

  static ImportedBook fromJson(Map<String, dynamic> m) => ImportedBook(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        author: (m['author'] ?? '').toString(),
        format: (m['format'] ?? '').toString(),
        fileName: (m['file'] ?? '').toString(),
        chapterCount: (m['chapters'] as num?)?.toInt() ?? 0,
        charCount: (m['chars'] as num?)?.toInt() ?? 0,
        createdAtMs: (m['at'] as num?)?.toInt() ?? 0,
        fingerprint: (m['fp'] ?? '').toString(),
      );

  ImportedBook copyWith({String? title, String? author}) => ImportedBook(
        id: id,
        title: title ?? this.title,
        author: author ?? this.author,
        format: format,
        fileName: fileName,
        chapterCount: chapterCount,
        charCount: charCount,
        createdAtMs: createdAtMs,
        fingerprint: fingerprint,
      );
}

/// 后台解析：抽取正文 + 识别目录。入参/出参只用 Map/List/String/int，
/// 保证能跨 isolate 传递（自定义类跨 isolate 要额外的 copy 语义，不值得）。
Map<String, Object?> _parseImport(Map<String, Object?> arg) {
  final bytes = arg['bytes'] as Uint8List? ?? Uint8List(0);
  final ext = '${arg['ext'] ?? ''}';
  final fileName = '${arg['fileName'] ?? ''}';
  try {
    final r = BookExtract.extract(bytes: bytes, ext: ext);
    final text = r.text.trim();
    var title = r.title.trim();
    if (title.isEmpty) title = ImportedBooks.titleFromFileName(fileName);
    final chapters = BookToc.split(text, bookTitle: title);
    return {
      'title': title,
      'author': r.author.trim(),
      'chars': text.length,
      'fp': BookToc.fingerprint(text),
      'chapters': [
        for (final c in chapters) [c.title, c.text],
      ],
    };
  } on BookExtractException catch (e) {
    return {'error': e.message};
  } catch (e) {
    return {'error': '$e'};
  }
}

/// 导入失败（格式不认识 / 抽不出文字 / 存储放不下…），message 直接给用户看。
class BookImportException implements Exception {
  BookImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ImportedBooks {
  ImportedBooks._();

  /// 网页版 localStorage 总量只有几 MB，安卓上 SharedPreferences 宽裕得多。
  static int get maxChars => kIsWeb ? 2000000 : 8000000;

  static SharedPreferences? _prefs;
  static bool _tried = false;

  static List<ImportedBook>? _meta;
  static final Map<String, List<BookChapter>> _bodies = {};

  static Future<SharedPreferences?> _p() async {
    if (_prefs != null || _tried) return _prefs;
    _tried = true;
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // 测试 / 插件不可用：退化成内存态，界面会按「存储不可用」提示
      _prefs = null;
    }
    return _prefs;
  }

  /// 仅供测试：重置内存缓存（换 mock 的 SharedPreferences 后要清）。
  @visibleForTesting
  static void resetForTest() {
    _prefs = null;
    _tried = false;
    _meta = null;
    _bodies.clear();
  }

  static String _bodyKey(String id) => '${LocalStoreKeys.importedBodyPrefix}$id';

  // ------------------------------------------------------------- 列表 / 读取

  /// 全部导入书籍（按导入时间倒序，最新的在最上面）。
  static Future<List<ImportedBook>> list() async {
    if (_meta != null) return List<ImportedBook>.from(_meta!);
    final prefs = await _p();
    final raw = prefs?.getString(LocalStoreKeys.importedBooks);
    final out = <ImportedBook>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) {
              final b = ImportedBook.fromJson(e.cast<String, dynamic>());
              if (b.id.isNotEmpty) out.add(b);
            }
          }
        }
      } catch (e) {
        // 索引读坏不静默丢弃：留一条可读提示，让用户知道去「导入书籍」重导
        debugPrint('ImportedBooks: 元数据索引读坏了：$e');
      }
    }
    out.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    _meta = out;
    return List<ImportedBook>.from(out);
  }

  static Future<ImportedBook?> find(String id) async {
    for (final b in await list()) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// 按著作键（`imp:<id>`）找书。
  static Future<ImportedBook?> findByWork(String work) async {
    final prefix = LocalStoreKeys.importedWorkPrefix;
    if (!work.startsWith(prefix)) return null;
    return find(work.substring(prefix.length));
  }

  /// 读取一本书的全部章节（缓存）。
  static Future<List<BookChapter>> chapters(String id) async {
    final cached = _bodies[id];
    if (cached != null) return cached;
    final prefs = await _p();
    final raw = prefs?.getString(_bodyKey(id));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final list = (decoded['chapters'] as List?) ?? const [];
      final out = list
          .whereType<Map>()
          .map((e) => BookChapter.fromJson(e.cast<String, dynamic>()))
          .toList();
      _bodies[id] = out;
      return out;
    } catch (e) {
      debugPrint('ImportedBooks: 正文读坏了（$id）：$e');
      return const [];
    }
  }

  // ------------------------------------------------------------- 导入 / 改 / 删

  /// 导入一份文件。失败抛 [BookImportException]（message 给用户看）。
  static Future<ImportedBook> importBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final ext = _extOf(fileName);
    if (ext.isEmpty) {
      throw BookImportException('认不出这本书的格式：${fileName.isEmpty ? '文件没有扩展名' : fileName}');
    }
    if (!BookExtract.supportedExtensions.contains(ext)) {
      throw BookImportException(
          '暂不支持 .$ext 格式。可以导入：${BookExtract.supportedExtensions.map((e) => '.$e').join(' ')}');
    }
    // 抽取 + 目录识别放在后台 isolate：一本 300 页的 PDF 要解析几百毫秒到几秒，
    // 主线程算的话导入进度条会整段僵住（网页版没有 isolate，就地算，慢一点但不报错）。
    final parsed = await compute(_parseImport, <String, Object?>{
      'bytes': bytes,
      'ext': ext,
      'fileName': fileName,
    });
    final error = parsed['error'];
    if (error is String && error.isNotEmpty) {
      throw BookImportException(_friendly(error, ext));
    }
    final chars = (parsed['chars'] as num?)?.toInt() ?? 0;
    if (chars < 20) {
      throw BookImportException(_friendly('这本书里没有能复制的文字', ext));
    }
    if (chars > maxChars) {
      throw BookImportException(
          '这本书太长了（约 ${_wan(chars)} 万字），本机存储放不下。可以先拆分后再导入。');
    }
    final chapters = <BookChapter>[
      for (final c in (parsed['chapters'] as List?) ?? const [])
        BookChapter(
          title: '${(c as List)[0]}',
          text: '${c[1]}',
        ),
    ];
    if (chapters.isEmpty) {
      throw BookImportException(_friendly('这本书里没有能复制的文字', ext));
    }
    final title = '${parsed['title'] ?? ''}'.trim().isEmpty
        ? _titleFromFileName(fileName)
        : '${parsed['title']}'.trim();
    final author = '${parsed['author'] ?? ''}'.trim();
    final fp = '${parsed['fp'] ?? ''}';
    final existing = await list();
    for (final b in existing) {
      if (fp.isNotEmpty && b.fingerprint == fp) {
        throw BookImportException('《${b.title}》已经导入过了，不用再导一遍。');
      }
    }

    final id = _newId();
    final body = {
      'v': 1,
      'title': title,
      'chapters': [for (final c in chapters) c.toJson()],
    };
    final bodyStr = jsonEncode(body);
    if (bodyStr.length > maxChars * 1.2) {
      throw BookImportException('这本书太长了，本机存储放不下。可以先拆分后再导入。');
    }
    final prefs = await _p();
    if (prefs == null) {
      throw BookImportException('本机存储不可用，暂时没法保存导入的书。');
    }
    final ok = await prefs.setString(_bodyKey(id), bodyStr);
    if (!ok) {
      throw BookImportException('本机存储空间不足，这本书没存下来。');
    }

    final book = ImportedBook(
      id: id,
      title: title,
      author: author,
      format: ext,
      fileName: fileName,
      chapterCount: chapters.length,
      charCount: chars,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      fingerprint: fp,
    );
    _bodies[id] = chapters;
    final next = List<ImportedBook>.from(existing)..insert(0, book);
    await _saveMeta(next);
    return book;
  }

  /// 改书名 / 作者（「改」）。正文不动，阅读记录照旧挂在同一个 id 上。
  static Future<ImportedBook> update(String id,
      {String? title, String? author}) async {
    final all = await list();
    final i = all.indexWhere((b) => b.id == id);
    if (i < 0) throw BookImportException('这本书已经不在了，请刷新列表。');
    var next = all[i];
    final t = title?.trim();
    final a = author?.trim();
    if (t != null && t.isNotEmpty && t != next.title) {
      next = next.copyWith(title: t);
    }
    if (a != null && a != next.author) {
      next = next.copyWith(author: a);
    }
    all[i] = next;
    await _saveMeta(all);
    return next;
  }

  /// 删书（「删」）：正文、元数据、以及挂在 `imp:<id>` 上的阅读记录一起清掉。
  ///
  /// 阅读记录必须一起删：留着就是「书没了，笔记还在」，汇总页里会出现
  /// 点不进去的死条目。
  static Future<void> remove(String id) async {
    final all = await list();
    ImportedBook? book;
    for (final b in all) {
      if (b.id == id) book = b;
    }
    if (book == null) return;
    final prefs = await _p();
    await prefs?.remove(_bodyKey(id));
    _bodies.remove(id);
    await _saveMeta(all.where((b) => b.id != id).toList());

    // 清该书的阅读记录（`reader_imp:<id>_<后缀>` 与按范围存的那批）
    if (prefs != null) {
      final work = book.work;
      final base = '${LocalStoreKeys.readerPrefix}$work';
      for (final k in prefs.getKeys().toList()) {
        if (k == base || k.startsWith('${base}_') || k.startsWith('$base@')) {
          await prefs.remove(k);
        }
      }
    }
    // 笔记汇总索引去掉这本书（否则汇总页会指向一本不存在的书）
    try {
      await LocalNotes.rebuildIndex();
    } catch (_) {
      // 索引重建失败不影响删书本身
    }
  }

  // ------------------------------------------------------------- 阅读器视图

  /// 一本书被阅读器看见的样子：每章逐段一个「分片」。
  ///
  /// 分片 id 用 `imp:<书 id>:<章序号>-<段序号>`：只要正文不变，id 就稳定，
  /// 笔记/书签/划线都能一直对上。
  static Future<List<Map<String, dynamic>>> chunksOf(String work) async {
    final book = await findByWork(work);
    if (book == null) return const [];
    final chs = await chapters(book.id);
    final out = <Map<String, dynamic>>[];
    for (var ci = 0; ci < chs.length; ci++) {
      final ch = chs[ci];
      final paras = BookToc.paragraphs(ch.text);
      for (var pi = 0; pi < paras.length; pi++) {
        out.add({
          'id': '${book.work}:$ci-$pi',
          'work': book.work,
          'work_name': book.title,
          'source': book.work,
          'text': paras[pi],
          'section': ch.title,
          'chapter_index': ci,
          'paragraph_index': pi,
          'source_location': ch.title,
          'layer': 1,
          'reading_hidden': false,
          'char_count': paras[pi].length,
          'is_imported': true,
        });
      }
    }
    return out;
  }

  /// 按分片 id 取单段（对话检索、跳转用）。
  static Future<Map<String, dynamic>?> chunk(String chunkId) async {
    final parts = chunkId.split(':');
    if (parts.length < 3) return null;
    final bookId = parts[1];
    final tail = parts[2];
    final dash = tail.indexOf('-');
    if (dash <= 0) return null;
    final ci = int.tryParse(tail.substring(0, dash));
    final pi = int.tryParse(tail.substring(dash + 1));
    if (ci == null || pi == null) return null;
    final book = await find(bookId);
    if (book == null) return null;
    final chs = await chapters(bookId);
    if (ci < 0 || ci >= chs.length) return null;
    final paras = BookToc.paragraphs(chs[ci].text);
    if (pi < 0 || pi >= paras.length) return null;
    return {
      'id': chunkId,
      'work': book.work,
      'work_name': book.title,
      'source': book.work,
      'text': paras[pi],
      'section': chs[ci].title,
      'chapter_index': ci,
      'paragraph_index': pi,
      'source_location': chs[ci].title,
      'layer': 1,
      'reading_hidden': false,
      'char_count': paras[pi].length,
      'is_imported': true,
    };
  }

  /// 这本书有多少段（列表页显示规模用）。
  static Future<int> paragraphCount(String id) async {
    final chs = await chapters(id);
    var n = 0;
    for (final c in chs) {
      n += BookToc.paragraphs(c.text).length;
    }
    return n;
  }

  // ------------------------------------------------------------- 备份

  /// 备份用：元数据 + 各书正文。
  static Future<Map<String, dynamic>> exportForBackup() async {
    final all = await list();
    final bodies = <String, String>{};
    final prefs = await _p();
    for (final b in all) {
      final raw = _bodies.containsKey(b.id)
          ? jsonEncode({
              'v': 1,
              'title': b.title,
              'chapters': [for (final c in _bodies[b.id]!) c.toJson()],
            })
          : prefs?.getString(_bodyKey(b.id));
      if (raw != null && raw.isNotEmpty) bodies[b.id] = raw;
    }
    return {
      'meta': [for (final b in all) b.toJson()],
      'bodies': bodies,
    };
  }

  /// 备份恢复：按 id 合并（备份里有的覆盖，本机多出来的保留）。
  static Future<int> importFromBackup(Map<String, dynamic> data) async {
    final prefs = await _p();
    if (prefs == null) return 0;
    final bodies = (data['bodies'] as Map?)?.cast<String, dynamic>() ?? const {};
    final incoming = <ImportedBook>[];
    for (final e in (data['meta'] as List?) ?? const []) {
      if (e is! Map) continue;
      final b = ImportedBook.fromJson(e.cast<String, dynamic>());
      if (b.id.isEmpty) continue;
      final body = bodies[b.id];
      if (body is String && body.isNotEmpty) {
        await prefs.setString(_bodyKey(b.id), body);
        _bodies.remove(b.id);
      }
      incoming.add(b);
    }
    if (incoming.isEmpty) return 0;
    final current = await list();
    final byId = <String, ImportedBook>{for (final b in current) b.id: b};
    // 本机已有的同名 id：备份不覆盖「更新过的元数据」？按备份为准（与其它文档同口径）
    for (final b in incoming) {
      byId[b.id] = b;
    }
    _meta = byId.values.toList();
    await _saveMeta(_meta!);
    return incoming.length;
  }

  // ------------------------------------------------------------- 内部

  static Future<void> _saveMeta(List<ImportedBook> list) async {
    final sorted = List<ImportedBook>.from(list)
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    _meta = sorted;
    final prefs = await _p();
    await prefs?.setString(
        LocalStoreKeys.importedBooks,
        jsonEncode([for (final b in sorted) b.toJson()]));
  }

  static String _newId() {
    final t = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final r = DateTime.now().microsecond.remainder(1000).toRadixString(36);
    return 'b$t$r';
  }

  static String _extOf(String name) {
    final i = name.lastIndexOf('.');
    if (i < 0 || i == name.length - 1) return '';
    return name.substring(i + 1).toLowerCase();
  }

  @visibleForTesting
  static String titleFromFileName(String name) => _titleFromFileName(name);

  static String _titleFromFileName(String name) {
    var base = name;
    final slash = base.lastIndexOf(RegExp(r'[/\\]'));
    if (slash >= 0) base = base.substring(slash + 1);
    final dot = base.lastIndexOf('.');
    if (dot > 0) base = base.substring(0, dot);
    return base.trim().isEmpty ? '导入的书' : base.trim();
  }

  static String _wan(int chars) => (chars / 10000).toStringAsFixed(1);

  /// 把抽取层的技术化报错翻成用户能看懂的话。
  static String _friendly(String raw, String ext) {
    final r = raw.trim();
    if (r.contains('扫描') || r.contains('图片')) {
      return '这个 PDF 里的文字是扫描图片，复制不出来，暂时没法导入。';
    }
    if (ext == 'pdf' && (r.isEmpty || r.contains('没有能复制的文字') || r.contains('抽不出'))) {
      return '这个 PDF 里没有能直接复制的文字（多半是扫描版或加了密），暂时没法导入。';
    }
    return r.isEmpty ? '这本书没能读出来，换个文件再试试。' : r;
  }
}
