// 全文搜索页（spec 002 US5）
//
// 检索在本机做：语料是离线包里拼好的整块正文，命中是**短语精确匹配**，
// 不做分词、不建倒排（理由见 lib/offline/local_search.dart 与 research.md D10/D11）。
// 页脚如实写出索引范围与分片数 —— 「能不能搜到」这种承诺必须能自证。
import 'dart:async';

import 'package:flutter/material.dart';

import '../offline/local_search.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery = ''});

  /// 从别处带着关键词进来（例如概念详情里的「搜这句」）。
  final String initialQuery;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctl = TextEditingController();
  Timer? _debounce;
  bool _loading = true;
  bool _busy = false;
  String _query = '';
  int _total = 0;
  List<Map<String, dynamic>> _items = [];
  final List<Map<String, dynamic>> _all = [];

  static const int _pageSize = 30;

  @override
  void initState() {
    super.initState();
    _ctl.text = widget.initialQuery;
    _query = widget.initialQuery.trim();
    _boot();
  }

  Future<void> _boot() async {
    await LocalSearch.ensure();
    if (!mounted) return;
    setState(() => _loading = false);
    if (_query.isNotEmpty) _run();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), () {
      final q = v.trim();
      if (q == _query) return;
      _query = q;
      if (q.isEmpty) {
        setState(() {
          _items = [];
          _all.clear();
          _total = 0;
        });
        return;
      }
      _run();
    });
  }

  void _run() {
    if (_query.isEmpty) return;
    setState(() => _busy = true);
    // 直线扫描全库（5.76MB）在手机上也是十几毫秒量级，但仍放到下一帧，
    // 免得输入时掉帧。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final res = LocalSearch.search(_query, limit: _pageSize);
      final items = [
        for (final e in (res['items'] as List? ?? const []))
          (e as Map).cast<String, dynamic>(),
      ];
      final hydrated = await LocalSearch.withParagraphs(items);
      if (!mounted) return;
      setState(() {
        _total = (res['total'] as num?)?.toInt() ?? 0;
        _all
          ..clear()
          ..addAll(hydrated);
        _items = List.of(_all);
        _busy = false;
      });
    });
  }

  void _loadMore() {
    if (_busy || _all.length >= _total) return;
    setState(() => _busy = true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final res = LocalSearch.search(
        _query,
        limit: _pageSize,
        offset: _all.length,
      );
      final items = [
        for (final e in (res['items'] as List? ?? const []))
          (e as Map).cast<String, dynamic>(),
      ];
      final hydrated = await LocalSearch.withParagraphs(items);
      if (!mounted) return;
      setState(() {
        _all.addAll(hydrated);
        _items = List.of(_all);
        _busy = false;
      });
    });
  }

  void _open(Map<String, dynamic> item) {
    final work = '${item['work']}';
    final chunkId = '${item['chunk_id']}';
    if (work.isEmpty || chunkId.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            WorkReaderScreen(work: work, title: work, focusChunkId: chunkId),
      ),
    );
  }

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
            title: '全文搜索',
            subtitle: _loading
                ? '正在载入本机正文…'
                : '${LocalSearch.indexedChunks} 段正文 · '
                      '${LocalSearch.scope == 'all_text' ? '全部原文' : '仅正典原文'}',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              controller: _ctl,
              autofocus: widget.initialQuery.isEmpty,
              textInputAction: TextInputAction.search,
              onChanged: _onChanged,
              onSubmitted: (v) {
                _query = v.trim();
                if (_query.isNotEmpty) _run();
              },
              decoration: InputDecoration(
                hintText: '输入关键词，如「异化」「实践」「剩余价值」',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _ctl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: '清空',
                        onPressed: () {
                          _ctl.clear();
                          _onChanged('');
                        },
                      ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _query.isEmpty
                  ? _hint()
                  : _busy && _items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                  ? _noResult()
                  : _results(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint() {
    const samples = ['异化', '实践', '剩余价值', '阶级', '矛盾'];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '试试这些词',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.ink900,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in samples)
                ActionChip(
                  label: Text(s),
                  onPressed: () {
                    _ctl.text = s;
                    _query = s;
                    _run();
                  },
                ),
            ],
          ),
          const SizedBox(height: 22),
          const Text(
            '搜索说明',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.ink700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '检索在本机完成，按整段原文做短语匹配（不做分词），所以搜「资本」'
            '与搜「资本积累」结果不同。命中处会在片段里标红，点开可直接跳到原文。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: AppColors.ink500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _noResult() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.search_off, size: 44, color: AppColors.ink400),
            const SizedBox(height: 12),
            Text(
              '没有找到「$_query」',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '换个更短的关键词试试，比如只搜其中两三个字。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '找到 $_total 段（已显示 ${_items.length} 段）',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.ink500,
                  ),
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.pixels >= n.metrics.maxScrollExtent - 240) {
                _loadMore();
              }
              return false;
            },
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
              itemCount: _items.length,
              itemBuilder: (context, i) => _card(_items[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(Map<String, dynamic> it) {
    final spans = (it['hit_spans'] as List? ?? const []);
    final range = spans.isEmpty
        ? null
        : [
            ((spans.first as List)[0] as num).toInt(),
            ((spans.first as List)[1] as num).toInt(),
          ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _open(it),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${it['work']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brandDeep,
                        ),
                      ),
                    ),
                    Text(
                      '命中 ${(it['score'] as num?)?.toInt() ?? 0} 次',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.ink400,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _snippetText('${it['snippet']}', range),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _snippetText(String snippet, List<int>? range) {
    const base = TextStyle(fontSize: 14, height: 1.6, color: AppColors.ink900);
    if (range == null ||
        range[0] < 0 ||
        range[1] > snippet.length ||
        range[0] >= range[1]) {
      return Text(snippet, style: base);
    }
    return RichText(
      text: TextSpan(
        style: base,
        children: [
          TextSpan(text: snippet.substring(0, range[0])),
          TextSpan(
            text: snippet.substring(range[0], range[1]),
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.brand,
              backgroundColor: AppColors.brandSoft,
            ),
          ),
          TextSpan(text: snippet.substring(range[1])),
        ],
      ),
    );
  }
}
