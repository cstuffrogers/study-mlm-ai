// 概念词典（A2）—— 把图谱里的概念当成书来查。
//
// 图谱适合看「谁连着谁」，不适合查「这个词到底什么意思」：59 个点在画布上
// 挤成一团，想读一遍根本无从下手。这一页按「查词」的方式组织：
//   · 顶部搜索框（名字 / 原文别名 / 分类 / 定义都能命中，与图谱内检索同档位）；
//   · 按分类筛选，列表按名字排序（同一份数据每次顺序一样）；
//   · 点开一条看定义、别名、相邻概念，以及**真实原文出处**（没有出处就不写）。
//
// D255：概念图谱不再单独占一个功能中心入口 —— 图谱是「看关系」，词典是「查词」，
// 查词的人顺着关系看下去才是自然动线。所以图谱的入口收在这里：顶部图标、「在图谱里看
// 整体关系」一行，以及每条详情里的「在图谱里定位」。
import 'package:flutter/material.dart';

import '../offline/local_concepts.dart';
import '../offline/local_dialogue_insight.dart';
import '../offline/offline_content.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import '../widgets/chunk_tag.dart';
import '../widgets/concept_misconception.dart';
import 'concept_graph_screen.dart';
import 'concept_path_screen.dart';
import 'dialogue_history_screen.dart';
import 'theme_reading_screen.dart';

class ConceptDictionaryScreen extends StatefulWidget {
  const ConceptDictionaryScreen({super.key});

  @override
  State<ConceptDictionaryScreen> createState() => _ConceptDictionaryScreenState();
}

class _ConceptDictionaryScreenState extends State<ConceptDictionaryScreen> {
  bool _loading = true;
  String _category = '';
  List<Map<String, dynamic>> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await LocalConcepts.ensure();
    if (!mounted) return;
    setState(() {
      _rows = _all();
      _loading = false;
    });
  }

  List<Map<String, dynamic>> _all() {
    final out = <Map<String, dynamic>>[];
    for (final c in OfflineContent.graphConcepts) {
      if (_category.isNotEmpty && '${c['category'] ?? ''}' != _category) continue;
      final name = '${c['name'] ?? ''}';
      if (name.isEmpty) continue;
      out.add({
        'id': c['id'],
        'name': name,
        'category': '${c['category'] ?? ''}',
        'camp': '${c['camp'] ?? 'primary'}',
        'definition': '${c['definition'] ?? ''}',
        'aliases': LocalConcepts.aliasesOf(name),
      });
    }
    out.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    return out;
  }

  List<Map<String, dynamic>> _visible() {
    final q = _query.trim();
    if (q.isEmpty) return _rows;
    // 与图谱内检索同一套档位：名字精确 > 前缀 > 包含 > 别名/分类/定义。
    final hits = LocalConcepts.search(q);
    final rank = <String, int>{};
    var i = 0;
    for (final h in ((hits['items'] as List?) ?? const [])) {
      if (h is Map) rank['${h['id'] ?? ''}'] = i++;
    }
    final own = _rows.where((r) {
      final id = '${r['id']}';
      if (rank.containsKey(id)) return true;
      final hay = '${r['name']} ${r['category']} ${r['definition']} '
          '${(r['aliases'] as List).join(' ')}';
      return hay.contains(q);
    }).toList();
    own.sort((a, b) {
      final ra = rank['${a['id']}'] ?? 999;
      final rb = rank['${b['id']}'] ?? 999;
      if (ra != rb) return ra.compareTo(rb);
      return '${a['name']}'.compareTo('${b['name']}');
    });
    return own;
  }

  String _query = '';
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final rows = _visible();
    return Scaffold(
      appBar: AppBar(
        title: const Text('概念词典'),
        actions: [
          IconButton(
            tooltip: '打开概念图谱',
            icon: const Icon(Icons.hub_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ConceptGraphScreen()),
            ),
          ),
        ],
      ),
      body: AuroraBackground(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              controller: _c,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: '查概念、别名或分类',
                isDense: true,
                filled: true,
                fillColor: AppColors.card,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _c.clear();
                          setState(() => _query = '');
                        },
                      ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  borderSide: BorderSide(color: AppColors.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  borderSide: BorderSide(color: AppColors.line),
                ),
              ),
            ),
          ),
          _chips(),
          _graphLink(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                    ? _empty()
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                        itemCount: rows.length,
                        itemBuilder: (c, i) => _tile(rows[i]),
                      ),
          ),
        ]),
      ),
    );
  }

  Widget _chips() {
    final cats = ['', ...OfflineContent.conceptCategories];
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        itemCount: cats.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (c, i) {
          final cat = cats[i];
          final on = _category == cat;
          return ChoiceChip(
            label: Text(cat.isEmpty ? '全部' : cat),
            selected: on,
            onSelected: (_) => setState(() {
              _category = cat;
              _rows = _all();
            }),
            labelStyle: TextStyle(
              fontSize: 12,
              color: on ? Colors.white : AppColors.ink700,
            ),
            selectedColor: AppColors.brand,
            backgroundColor: AppColors.card,
            side: BorderSide(color: AppColors.line),
          );
        },
      ),
    );
  }

  Widget _graphLink() {
    // 图谱是「看关系」、词典是「查词」：不再各占一个功能中心入口（D255），
    // 想顺着关系看的人在这里就有一条明路，而不是靠猜顶部图标。
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 6, 2),
      child: Row(children: [
        Icon(Icons.hub_outlined, size: 15, color: AppColors.brand),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '想顺着关系看整体',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: AppColors.ink500),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ConceptGraphScreen()),
          ),
          child: const Text('打开概念图谱', style: TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _query.trim().isEmpty
                ? '这个分类下还没有概念'
                : '没有找到「$_query」：本机收录的概念里没有这个词。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.6, color: AppColors.ink500),
          ),
        ),
      );

  Widget _tile(Map<String, dynamic> r) {
    final aliases = ((r['aliases'] as List?) ?? const []).map((e) => '$e').toList();
    final def = '${r['definition'] ?? ''}';
    // ListTile 必须紧贴 Material：外面套带底色的 DecoratedBox 会触发
    // 「ListTile background color or ink splashes may be invisible」断言（D249 同类）。
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: AppColors.line),
        ),
        child: ListTile(
        onTap: () => _open('${r['name']}'),
        title: Row(children: [
          Flexible(
            child: Text('${r['name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          const SizedBox(width: 6),
          if ('${r['category'] ?? ''}'.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.brandSoft,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text('${r['category']}',
                  style: TextStyle(fontSize: 10, color: AppColors.brand)),
            ),
          if (r['camp'] == 'criticized') ...[
            const SizedBox(width: 4),
            Text('批判对象',
                style: TextStyle(fontSize: 10, color: AppColors.danger)),
          ],
        ]),
        subtitle: Text(
          aliases.isEmpty ? def : '别名：${aliases.join('、')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.ink500),
        ),
        trailing: Icon(Icons.chevron_right, size: 18, color: AppColors.ink400),
        ),
      ),
    );
  }

  Future<void> _open(String name) async {
    final detail = await LocalConcepts.detail(name);
    if (!mounted) return;
    if (detail == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这条概念的详情还没加载好')),
      );
      return;
    }
    final quotes = LocalDialogueInsight.forConcept(name);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DictSheet(
        detail: detail,
        quotes: quotes,
        onQuote: (q) {
          Navigator.pop(context);
          final id = '${q['dialogue_id'] ?? ''}'.trim();
          if (id.isEmpty) return;
          final seqRaw = q['message_seq'];
          final seq = seqRaw is int ? seqRaw : int.tryParse('${seqRaw ?? ''}');
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DialogueHistoryScreen(
                initialDialogueId: id,
                initialMessageSeq: seq,
              ),
            ),
          );
        },
        onLocate: (n) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => ConceptGraphScreen(initialFocusName: n)),
          );
        },
        onTheme: (n) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ThemeReadingScreen(initialName: n)),
          );
        },
        onPath: (n) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ConceptPathScreen(fromName: n)),
          );
        },
      ),
    );
  }
}

class _DictSheet extends StatelessWidget {
  final Map<String, dynamic> detail;
  final List<Map<String, dynamic>> quotes;
  final void Function(Map<String, dynamic> quote) onQuote;
  final void Function(String name) onLocate;
  final void Function(String name) onTheme;
  final void Function(String name) onPath;
  const _DictSheet({
    required this.detail,
    required this.quotes,
    required this.onQuote,
    required this.onLocate,
    required this.onTheme,
    required this.onPath,
  });

  Color _quoteColor(Map<String, dynamic> q) {
    final level = '${q['level'] ?? ''}';
    final direction = '${q['direction'] ?? ''}';
    if (level == 'application' && direction == 'positive') {
      return AppColors.success;
    }
    if (level == 'recognition' && direction == 'positive') {
      return AppColors.brand;
    }
    if (level == 'misconception' || direction == 'negative') {
      return AppColors.danger;
    }
    return AppColors.ink500;
  }

  @override
  Widget build(BuildContext context) {
    AppThemeMode.watch(context);
    final c = (detail['concept'] as Map?)?.cast<String, dynamic>() ?? const {};
    final name = '${c['name'] ?? ''}';
    final aliases = LocalConcepts.aliasesOf(name);
    final neighbors = ((detail['neighbors'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final sources = ((detail['sources'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final misc =
        (c['misconceptions'] as Map?)?.cast<String, dynamic>() ?? const {};
    final maxH = MediaQuery.of(context).size.height * 0.82;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
        children: [
          Row(children: [
            Expanded(
              child: Text(name,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink900)),
            ),
            IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
          ]),
          Row(children: [
            if ('${c['category'] ?? ''}'.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.brandSoft,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                ),
                child: Text('${c['category']}',
                    style: TextStyle(fontSize: 11, color: AppColors.brand)),
              ),
            if (c['camp'] == 'criticized') ...[
              const SizedBox(width: 6),
              Text('【批判对象·非借鉴】',
                  style: TextStyle(fontSize: 10.5, color: AppColors.danger)),
            ],
          ]),
          if (aliases.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('原文用词：${aliases.join('、')}',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink500)),
          ],
          if ('${c['definition'] ?? ''}'.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('${c['definition']}',
                style: TextStyle(
                    fontSize: 13, height: 1.75, color: AppColors.ink700)),
          ],
          if (misc.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConceptMisconceptionBlock(data: misc),
          ],
          if (quotes.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('你在这说过什么',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
            const SizedBox(height: 4),
            Text('来自你在对话框里自己说过的话，只作参考；点一句回到那段对话。',
                style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.ink400)),
            const SizedBox(height: 6),
            for (final q in quotes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  onTap: () => onQuote(q),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(AppRadius.chip),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('“${q['quote'] ?? ''}”',
                            style: TextStyle(
                                fontSize: 12.5,
                                height: 1.6,
                                color: AppColors.ink700)),
                        const SizedBox(height: 5),
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: _quoteColor(q).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text('${q['level_label'] ?? ''}',
                                style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: _quoteColor(q))),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              [
                                if ('${q['dialogue_title'] ?? ''}'
                                    .trim()
                                    .isNotEmpty)
                                  '《${q['dialogue_title']}》',
                                if ('${q['created_at'] ?? ''}'.length >= 10)
                                  '${q['created_at']}'.substring(0, 10),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 10.5, color: AppColors.ink400),
                            ),
                          ),
                          Icon(Icons.open_in_new,
                              size: 12, color: AppColors.ink400),
                        ]),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 6, runSpacing: 4, children: [
            OutlinedButton.icon(
              onPressed: () => onLocate(name),
              icon: const Icon(Icons.hub_outlined, size: 16),
              label: const Text('在图谱里定位'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.brand,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => onTheme(name),
              icon: const Icon(Icons.library_books_outlined, size: 16),
              label: const Text('并读其他著作'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink700,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            if (neighbors.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => onPath(name),
                icon: const Icon(Icons.alt_route, size: 16),
                label: const Text('查关联链条'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink700,
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
          ]),
          if (neighbors.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('相关概念',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
            const SizedBox(height: 6),
            for (final n in neighbors)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(n['direction'] == 'out' ? '→ ' : '← ',
                      style: TextStyle(
                          fontSize: 12, color: AppColors.ink400)),
                  Expanded(
                    child: Text(
                      '${n['name'] ?? ''}'
                      '${'${n['label'] ?? ''}'.isEmpty ? '' : '（${n['label']}）'}',
                      style: TextStyle(
                          fontSize: 12.5, height: 1.5, color: AppColors.ink700),
                    ),
                  ),
                ]),
              ),
          ],
          const SizedBox(height: 16),
          Text('原文出处',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          const SizedBox(height: 6),
          if (sources.isEmpty)
            Text('本机还没有找到它在原文里的句子',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink400))
          else
            for (final s in sources)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('「${s['quote'] ?? ''}」',
                        style: TextStyle(
                            fontSize: 12.5, height: 1.7, color: AppColors.ink700)),
                    const SizedBox(height: 6),
                    if ('${s['chunk_id'] ?? ''}'.isNotEmpty)
                      ChunkTag(
                        chunkId: '${s['chunk_id']}',
                        label: '溯源 原文段落',
                        fallbackText: '${s['quote'] ?? ''}',
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
