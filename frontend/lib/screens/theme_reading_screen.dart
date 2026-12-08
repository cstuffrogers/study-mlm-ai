// 同主题并读（B6）—— 同一个概念，几部原著里各是怎么说的。
//
// 这不是「对照译本」：本机没有做过逐句对齐，谁也不该被暗示成「同一段话的两个版本」。
// 这里只做一件老实的事：把**真的提到这个概念**的段落按著作摊开，让人自己顺着读。
//
// 口径：
//   · 只认概念名或原文别名在段落里真出现，命中不到整块不显示；
//   · 每部著作最多 2 条，总共最多 12 条（再多就成检索结果列表了）；
//   · 扫描范围是本机全部原文分片，扫不到就如实说「没有找到」。
//
// D258（A1「概念的年代」）：同一份结果可以换一种排法 —— 按年代。
// 横切看「同一个词在几部书里怎么说」，纵切看「同一个词在 128 年里怎么说」。
// 标题只说「提到它的原话」，**不说「定义演变」**：本机没有做义项标注，
// 宣称语义学结论就是编。年代分档照 `works_timeline` 的 precision 如实写，
// 未登记年代的著作单列在末尾「年代待考」，不硬塞年份（D8）。
import 'package:flutter/material.dart';

import '../offline/local_theme.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class ThemeReadingScreen extends StatefulWidget {
  /// 初始主题（从概念词典/每日一句跳进来时带上）。
  final String initialName;
  const ThemeReadingScreen({super.key, this.initialName = ''});

  @override
  State<ThemeReadingScreen> createState() => _ThemeReadingScreenState();
}

class _ThemeReadingScreenState extends State<ThemeReadingScreen> {
  late final TextEditingController _c =
      TextEditingController(text: widget.initialName);
  bool _loading = false;
  bool _done = false;

  /// 查看方式：按著作摊开（默认）还是按年代排（A1）。
  bool _byEra = false;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    if (widget.initialName.trim().isNotEmpty) _search();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final name = _c.text.trim();
    if (name.isEmpty) return;
    setState(() => _loading = true);
    Map<String, dynamic> data;
    try {
      data = await LocalTheme.paragraphs(name);
    } catch (_) {
      data = const {};
    }
    if (!mounted) return;
    setState(() {
      _data = data;
      _loading = false;
      _done = true;
    });
  }

  List<Map<String, dynamic>> get _works => ((_data['works'] as List?) ?? const [])
      .map((e) => (e as Map).cast<String, dynamic>())
      .toList();

  Map<String, dynamic> get _eraData => LocalTheme.byEra(_data);

  List<Map<String, dynamic>> get _eras =>
      ((_eraData['eras'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  List<Map<String, dynamic>> get _undated =>
      ((_eraData['undated'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('同主题并读')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            _searchBar(),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (!_done)
              _intro()
            else if (_works.isEmpty)
              _none()
            else ...[
              _summary(),
              const SizedBox(height: 10),
              _modeToggle(),
              const SizedBox(height: 10),
              if (!_byEra)
                for (final w in _works) ...[
                  _workBlock(w),
                  const SizedBox(height: 10),
                ]
              else ...[
                for (final era in _eras) ...[
                  _eraBlock(
                    label: '${era['label'] ?? ''}',
                    works: ((era['works'] as List?) ?? const [])
                        .map((e) => (e as Map).cast<String, dynamic>())
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_undated.isNotEmpty)
                  _eraBlock(
                    label: '年代待考',
                    works: _undated,
                    undated: true,
                  ),
                _eraNote(),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );

  Widget _searchBar() => Row(children: [
        Expanded(
          child: TextField(
            controller: _c,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: '输入概念或人名，比如：实践、矛盾、现象与本质',
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.chip),
                borderSide: const BorderSide(color: AppColors.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.chip),
                borderSide: const BorderSide(color: AppColors.line),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _loading ? null : _search,
          child: const Text('找'),
        ),
      ]);

  Widget _intro() => _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('同一个概念，不同著作各说一处',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          const SizedBox(height: 8),
          const Text(
            '输入一个概念，这里会从本机收的原文里挑出真的提到它的段落，按著作分组摊开。\n'
            '这不是译本对照：没有做过逐句对齐，只是把相关段落摆在一起读。',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AppColors.ink500),
          ),
        ]),
      );

  Widget _none() => _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('没有找到「${_data['name'] ?? _c.text.trim()}」的段落',
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          const SizedBox(height: 8),
          Text(
            '本机原文里没有出现这个词（也可能用的是别的说法）。'
            '换了词再找，或者去概念词典看看有没有别名。',
            style: const TextStyle(
                fontSize: 12, height: 1.6, color: AppColors.ink500),
          ),
        ]),
      );

  Widget _summary() {
    final aliases = ((_data['aliases'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    final split = ((_data['split'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    final splitByHead = '${_data['splitKind'] ?? ''}' == 'head';
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('「${_data['name'] ?? ''}」',
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900)),
        const SizedBox(height: 6),
        Text(
          '${_works.length} 部著作 · ${_data['total'] ?? 0} 个段落'
          '${(_data['scanned'] as num?) == null ? '' : '（在 ${_data['scanned']} 个段落里找）'}',
          style: const TextStyle(fontSize: 11.5, color: AppColors.ink500),
        ),
        if (aliases.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('原文里的其他说法：${aliases.join('、')}',
              style: const TextStyle(fontSize: 11.5, color: AppColors.brand)),
        ],
        if (split.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            splitByHead
                ? '原文没有把「${_data['name'] ?? ''}」这样连写，'
                    '下面是按「${split.join('」「')}」找的段落。'
                : '原文没有把「${_data['name'] ?? ''}」整个写出来，'
                    '下面是按「${split.join('」「')}」分别找的段落，两半不是同一句里并提。',
            style: const TextStyle(
                fontSize: 11.5, height: 1.6, color: AppColors.ink500),
          ),
        ],
      ]),
    );
  }

  /// 按著作 / 按年代 二选一。
  Widget _modeToggle() => Row(children: [
        Expanded(
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12)),
            ),
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('按著作'),
                icon: Icon(Icons.menu_book_rounded, size: 15),
              ),
              ButtonSegment(
                value: true,
                label: Text('按年代'),
                icon: Icon(Icons.timeline_rounded, size: 15),
              ),
            ],
            selected: {_byEra},
            onSelectionChanged: (v) => setState(() => _byEra = v.first),
          ),
        ),
      ]);

  /// 一个年代的块：左边一列年代刻度，右边是那十年里提到这个概念的著作。
  Widget _eraBlock({
    required String label,
    required List<Map<String, dynamic>> works,
    bool undated = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 62,
          child: Column(children: [
            const SizedBox(height: 6),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: undated ? AppColors.ink400 : AppColors.brand,
              ),
            ),
            Container(width: 1, height: 28, color: AppColors.line),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: undated ? AppColors.ink400 : AppColors.ink700,
              ),
            ),
          ]),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(children: [
            for (final w in works) ...[
              _eraWorkBlock(w),
              const SizedBox(height: 8),
            ],
          ]),
        ),
      ],
    );
  }

  Widget _eraWorkBlock(Map<String, dynamic> w) {
    final chunks = ((w['chunks'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final yearLabel = '${w['year_label'] ?? ''}';
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('${w['work'] ?? ''}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          if (yearLabel.isNotEmpty)
            Text(yearLabel,
                style: const TextStyle(fontSize: 11, color: AppColors.brand)),
        ]),
        const SizedBox(height: 6),
        for (final c in chunks) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFBF7F5),
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('「${c['quote'] ?? ''}」',
                    style: const TextStyle(
                        fontSize: 12.5, height: 1.75, color: AppColors.ink700)),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _openSource(w, c),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.brand,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('看原文', style: TextStyle(fontSize: 11.5)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ]),
    );
  }

  /// 年代视图的脚注：这句话必须写清楚，否则「按年代」会被读成「语义演变」。
  Widget _eraNote() => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 8),
        child: Text(
          '这里排的是「原著里提到这个词的原话」，按写作年代从早到晚。'
          '同一个词在不同年代可能指的不是一回事，本页不做义项判断，'
          '年代按资料登记的精确程度如实标注，未登记的排在最后「年代待考」。',
          style: const TextStyle(fontSize: 11, height: 1.6, color: AppColors.ink400),
        ),
      );

  Widget _workBlock(Map<String, dynamic> w) {
    final chunks = ((w['chunks'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    return _card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.menu_book_rounded, size: 16, color: AppColors.brand),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${w['work'] ?? ''}',
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          Text('${w['count'] ?? chunks.length} 处',
              style: const TextStyle(fontSize: 11, color: AppColors.ink400)),
        ]),
        const SizedBox(height: 8),
        for (final c in chunks) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFBF7F5),
              borderRadius: BorderRadius.circular(AppRadius.chip),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('「${c['quote'] ?? ''}」',
                    style: const TextStyle(
                        fontSize: 13, height: 1.75, color: AppColors.ink700)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: Text(
                      '${(c['locator'] as Map?)?['section'] ?? ''}'
                      '${(c['locator'] as Map?)?['para'] == null ? '' : ' · 第 ${(c['locator'] as Map?)?['para']} 段'}',
                      style: const TextStyle(
                          fontSize: 10.5, color: AppColors.ink400),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openSource(w, c),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.brand,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('看原文', style: TextStyle(fontSize: 11.5)),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ]),
    );
  }

  Future<void> _openSource(
      Map<String, dynamic> w, Map<String, dynamic> c) async {
    final work = '${w['work'] ?? ''}';
    if (work.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WorkReaderScreen(
          work: work,
          title: work,
          focusChunkId: '${c['chunk_id'] ?? ''}',
        ),
      ),
    );
    if (!mounted) return;
    setState(() {});
  }
}
