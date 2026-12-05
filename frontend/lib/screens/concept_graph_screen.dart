// 概念图谱页（spec 002 US2）
//
// 自绘力导向图：不引第三方图库（包体积与离线一致性都要紧）。
// 布局用简单斥力 + 弹簧，迭代到稳定后整体缩放进画布，同一份数据每次布局一致
// （确定性扰动，不用 Math.random），免得每次打开图都变个形状。
//
// 两条内容红线：
//   · 被批判的立场必须带标记（节点外圈虚线 + 「批判对象」标签），
//     否则用户会把对立观点当结论学走；
//   · 详情里的「原文出处」是从真实分片里截的原句，截不到就不显示，绝不补写。
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../offline/local_concepts.dart';
import '../offline/offline_content.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'search_screen.dart';
import 'work_reader_screen.dart';

const _categoryColors = <String, Color>{
  '唯物论': Color(0xFFC8161D),
  '辩证法': Color(0xFF7A0E13),
  '认识论': Color(0xFFD4A017),
  '历史观': Color(0xFF16A34A),
  '政治经济学': Color(0xFF1D4ED8),
  '科学社会主义': Color(0xFF9333EA),
};

const _relationColors = <String, Color>{
  'determines': Color(0xFFC8161D),
  'opposes': Color(0xFF991B1B),
  'equivalent': Color(0xFF6B5D59),
  'form_of': Color(0xFF1D4ED8),
  'derives': Color(0xFF16A34A),
};

class ConceptGraphScreen extends StatefulWidget {
  const ConceptGraphScreen({super.key});

  @override
  State<ConceptGraphScreen> createState() => _ConceptGraphScreenState();
}

class _ConceptGraphScreenState extends State<ConceptGraphScreen> {
  bool _loading = true;
  String _category = '';
  String _camp = '';
  String? _selectedId;
  Map<String, dynamic> _data = const {};
  Size? _size;
  Map<String, Offset> _pos = const {};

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
      _data = LocalConcepts.graph(category: _category, camp: _camp);
      _loading = false;
      _pos = const {};
      _selectedId = null;
    });
  }

  List<Map<String, dynamic>> get _nodes =>
      ((_data['concepts'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  List<Map<String, dynamic>> get _edges =>
      ((_data['relations'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  void _reload({String? category, String? camp}) {
    _category = category ?? _category;
    _camp = camp ?? _camp;
    _data = LocalConcepts.graph(category: _category, camp: _camp);
    _pos = const {};
    _selectedId = null;
    setState(() {});
  }

  Future<void> _open(String id) async {
    setState(() => _selectedId = id);
    final node =
        LocalConcepts.byName(id) ??
        _nodes.firstWhere((n) => '${n['id']}' == id, orElse: () => const {});
    if (node.isEmpty) return;
    final detail = await LocalConcepts.detail('${node['name']}');
    if (!mounted || detail == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DetailSheet(
        detail: detail,
        onJump: (name) {
          Navigator.pop(context);
          _openOnce(name);
        },
      ),
    );
  }

  void _openOnce(String idOrName) {
    final node = LocalConcepts.byName(idOrName);
    if (node == null) return;
    _open('${node['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _nodes;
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
            title: '概念图谱',
            subtitle: _loading
                ? '正在载入概念…'
                : '${nodes.length} 个概念 · ${_edges.length} 条关系',
            actions: [
              IconButton(
                icon: const Icon(Icons.search, color: Colors.white),
                tooltip: '查概念',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SearchScreen()),
                ),
              ),
            ],
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        _filters(),
                        Expanded(
                          child: nodes.isEmpty
                              ? const Center(
                                  child: Text(
                                    '没有符合条件的概念',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.ink500,
                                    ),
                                  ),
                                )
                              : _canvas(nodes, _edges),
                        ),
                        _legend(),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    final cats = ((_data['categories'] as List?) ?? const [])
        .map((e) => '$e')
        .toList();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          _chip(
            '全部',
            _category.isEmpty && _camp.isEmpty,
            () => _reload(category: '', camp: ''),
          ),
          for (final c in cats)
            _chip(
              c,
              _category == c,
              () => _reload(category: _category == c ? '' : c),
            ),
          _chip(
            '批判对象',
            _camp == 'criticized',
            () => _reload(camp: _camp == 'criticized' ? '' : 'criticized'),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: AppColors.brandSoft,
        labelStyle: TextStyle(
          color: selected ? AppColors.brandDeep : AppColors.ink700,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }

  Widget _canvas(
    List<Map<String, dynamic>> nodes,
    List<Map<String, dynamic>> edges,
  ) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        if (_size != size || _pos.isEmpty) {
          _size = size;
          _pos = _layout(nodes, edges, size);
        }
        return GestureDetector(
          onTapUp: (d) => _hitTest(d.localPosition, nodes, size),
          child: CustomPaint(
            painter: _GraphPainter(
              nodes: nodes,
              edges: edges,
              pos: _pos,
              selected: _selectedId,
            ),
            size: size,
          ),
        );
      },
    );
  }

  void _hitTest(Offset p, List<Map<String, dynamic>> nodes, Size size) {
    String? best;
    var bestD = 26.0;
    for (final n in nodes) {
      final id = '${n['id']}';
      final o = _pos[id];
      if (o == null) continue;
      final d = (o - p).distance;
      if (d < bestD) {
        bestD = d;
        best = id;
      }
    }
    if (best != null) _open(best);
  }

  Widget _legend() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Wrap(
        spacing: 12,
        runSpacing: 6,
        children: [
          for (final e in _relationColors.entries)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 14, height: 2.5, color: e.value),
                const SizedBox(width: 5),
                Text(
                  _relationLabel(e.key),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.ink500,
                  ),
                ),
              ],
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.danger, width: 1.4),
                ),
                child: const Center(
                  child: Text(
                    '×',
                    style: TextStyle(fontSize: 8, color: AppColors.danger),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              const Text(
                '批判对象',
                style: TextStyle(fontSize: 10.5, color: AppColors.ink500),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _relationLabel(String type) {
    for (final t in OfflineContent.conceptRelationTypes) {
      if ('${t['type']}' == type) return '${t['label']}';
    }
    return type;
  }
}

/// 力导向布局：斥力 + 弹簧，迭代后整体缩放进画布。
/// 确定性：初始位置用固定公式 + 线性同余扰动，不用随机数，保证同一份数据
/// 每次布局一致（否则用户每次打开图都换个形状，读不出结构）。
Map<String, Offset> _layout(
  List<Map<String, dynamic>> nodes,
  List<Map<String, dynamic>> edges,
  Size size,
) {
  final n = nodes.length;
  if (n == 0) return const {};
  if (n == 1) return {'${nodes.first['id']}': size.center(Offset.zero)};

  final ids = <String>[];
  final idx = <String, int>{};
  for (var i = 0; i < n; i++) {
    final id = '${nodes[i]['id']}';
    ids.add(id);
    idx[id] = i;
  }

  final w = size.width <= 0 ? 320.0 : size.width;
  final h = size.height <= 0 ? 320.0 : size.height;
  final area = w * h;
  final k = math.sqrt(area / n) * 0.62;

  final xs = List<double>.filled(n, 0);
  final ys = List<double>.filled(n, 0);
  var seed = 20260101;
  int next() {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed;
  }

  for (var i = 0; i < n; i++) {
    final a = 2 * math.pi * i / n;
    // 半径按「节点数开方」摊开，密集数据也不会全挤在圆心
    final r = k * (0.65 + (next() % 100) / 200);
    xs[i] = r * math.cos(a);
    ys[i] = r * math.sin(a);
  }

  final pairs = <List<int>>[];
  for (final e in edges) {
    final a = idx['${e['from']}'];
    final b = idx['${e['to']}'];
    if (a == null || b == null || a == b) continue;
    pairs.add([a, b]);
  }

  final dx = List<double>.filled(n, 0);
  final dy = List<double>.filled(n, 0);
  const iterations = 280;
  for (var it = 0; it < iterations; it++) {
    dx.fillRange(0, n, 0);
    dy.fillRange(0, n, 0);
    // 斥力
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        var ddx = xs[i] - xs[j];
        var ddy = ys[i] - ys[j];
        var d2 = ddx * ddx + ddy * ddy;
        if (d2 < 1) {
          // 重合时给一个确定性微扰，避免除零
          ddx = ((i + j) % 2 == 0) ? 0.6 : -0.6;
          ddy = 0.6;
          d2 = ddx * ddx + ddy * ddy;
        }
        final d = math.sqrt(d2);
        final f = (k * k) / d;
        final ux = ddx / d;
        final uy = ddy / d;
        dx[i] += ux * f;
        dy[i] += uy * f;
        dx[j] -= ux * f;
        dy[j] -= uy * f;
      }
    }
    // 弹簧
    for (final p in pairs) {
      final a = p[0];
      final b = p[1];
      final ddx = xs[a] - xs[b];
      final ddy = ys[a] - ys[b];
      final d = math.max(0.8, math.sqrt(ddx * ddx + ddy * ddy));
      final f = (d * d) / k;
      final ux = ddx / d;
      final uy = ddy / d;
      dx[a] -= ux * f;
      dy[a] -= uy * f;
      dx[b] += ux * f;
      dy[b] += uy * f;
    }
    // 温度随迭代降低，最后收敛
    final t = k * (1 - it / iterations) * 0.16 + 0.4;
    for (var i = 0; i < n; i++) {
      final len = math.max(0.01, math.sqrt(dx[i] * dx[i] + dy[i] * dy[i]));
      final step = math.min(len, t);
      xs[i] += dx[i] / len * step;
      ys[i] += dy[i] / len * step;
    }
  }

  // 归一化：等比缩放进画布并留边
  var minX = xs.first, maxX = xs.first, minY = ys.first, maxY = ys.first;
  for (var i = 1; i < n; i++) {
    minX = math.min(minX, xs[i]);
    maxX = math.max(maxX, xs[i]);
    minY = math.min(minY, ys[i]);
    maxY = math.max(maxY, ys[i]);
  }
  final spanX = math.max(1e-6, maxX - minX);
  final spanY = math.max(1e-6, maxY - minY);
  const padX = 46.0;
  const padY = 34.0;
  final scale = math.min(
    math.max(1.0, w - padX * 2) / spanX,
    math.max(1.0, h - padY * 2) / spanY,
  );
  final offX = (w - spanX * scale) / 2;
  final offY = (h - spanY * scale) / 2;
  final out = <String, Offset>{};
  for (var i = 0; i < n; i++) {
    out[ids[i]] = Offset(
      (xs[i] - minX) * scale + offX,
      (ys[i] - minY) * scale + offY,
    );
  }
  return out;
}

class _GraphPainter extends CustomPainter {
  final List<Map<String, dynamic>> nodes;
  final List<Map<String, dynamic>> edges;
  final Map<String, Offset> pos;
  final String? selected;

  _GraphPainter({
    required this.nodes,
    required this.edges,
    required this.pos,
    required this.selected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final sel = selected;
    // 选中节点的直接邻居，用来弱化无关部分
    final near = <String>{?sel};
    if (sel != null) {
      for (final e in edges) {
        if ('${e['from']}' == sel) near.add('${e['to']}');
        if ('${e['to']}' == sel) near.add('${e['from']}');
      }
    }

    final deg = <String, int>{};
    for (final e in edges) {
      deg['${e['from']}'] = (deg['${e['from']}'] ?? 0) + 1;
      deg['${e['to']}'] = (deg['${e['to']}'] ?? 0) + 1;
    }

    for (final e in edges) {
      final a = pos['${e['from']}'];
      final b = pos['${e['to']}'];
      if (a == null || b == null) continue;
      final inFocus =
          sel == null || '${e['from']}' == sel || '${e['to']}' == sel;
      final color = _relationColors['${e['type']}'] ?? AppColors.ink400;
      final paint = Paint()
        ..color = color.withValues(alpha: inFocus ? 0.55 : 0.13)
        ..strokeWidth = inFocus ? 1.5 : 0.9
        ..style = PaintingStyle.stroke;
      canvas.drawLine(a, b, paint);
      // 方向点：靠近目标端，弱提示「谁指向谁」
      if (inFocus) {
        final p = a + (b - a) * 0.72;
        canvas.drawCircle(
          p,
          2.2,
          Paint()..color = color.withValues(alpha: 0.75),
        );
      }
    }

    for (final n in nodes) {
      final id = '${n['id']}';
      final o = pos[id];
      if (o == null) continue;
      final cat = '${n['category'] ?? ''}';
      final color = _categoryColors[cat] ?? AppColors.ink500;
      final criticized = '${n['camp'] ?? 'primary'}' == 'criticized';
      final dim = sel != null && !near.contains(id);
      final r = 9.0 + math.min(7.0, (deg[id] ?? 0) * 1.6);

      final fill = Paint()
        ..color = dim ? Colors.white.withValues(alpha: 0.65) : Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawCircle(o, r, fill);

      final ring = Paint()
        ..color = dim ? color.withValues(alpha: 0.35) : color
        ..style = PaintingStyle.stroke
        ..strokeWidth = id == sel ? 3.0 : 1.6;
      canvas.drawCircle(o, r, ring);

      if (criticized) {
        // 虚线外圈 = 批判对象（非借鉴）
        _dashedCircle(
          canvas,
          o,
          r + 3.5,
          Paint()..color = AppColors.danger.withValues(alpha: dim ? 0.3 : 0.8),
        );
        final tp = TextPainter(
          text: const TextSpan(
            text: '×',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: AppColors.danger,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, o + Offset(-tp.width / 2, r + 1));
      }

      final label = TextPainter(
        text: TextSpan(
          text: '${n['name']}',
          style: TextStyle(
            fontSize: id == sel ? 11.5 : 10,
            fontWeight: id == sel ? FontWeight.w800 : FontWeight.w600,
            color: dim ? AppColors.ink400 : AppColors.ink900,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 84);
      label.paint(canvas, o + Offset(-label.width / 2, r + 5));
    }
  }

  void _dashedCircle(Canvas canvas, Offset c, double r, Paint paint) {
    const segments = 16;
    const sweep = 2 * math.pi / segments;
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        i * sweep,
        sweep * 0.55,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GraphPainter old) =>
      old.selected != selected || old.pos != pos || old.edges != edges;
}

/// 概念详情：定义 / 邻居 / 真实出处。出处只显示从真实分片截到的原句。
class _DetailSheet extends StatelessWidget {
  final Map<String, dynamic> detail;
  final ValueChanged<String> onJump;

  const _DetailSheet({required this.detail, required this.onJump});

  @override
  Widget build(BuildContext context) {
    final c = (detail['concept'] as Map).cast<String, dynamic>();
    final neighbors = ((detail['neighbors'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final sources = ((detail['sources'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final criticized = '${c['camp'] ?? 'primary'}' == 'criticized';
    final category = '${c['category'] ?? ''}';
    final color = _categoryColors[category] ?? AppColors.ink500;

    return DraggableScrollableSheet(
      initialChildSize: 0.62,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, scroll) => Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${c['name']}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink900,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    category,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            if (criticized)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEC),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '【批判对象·非借鉴】这是被批判的立场，用来对照辨析，不是本系统的结论。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.55,
                      fontWeight: FontWeight.w600,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${c['definition'] ?? ''}',
              style: const TextStyle(
                fontSize: 14,
                height: 1.75,
                color: AppColors.ink900,
              ),
            ),
            if (neighbors.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                '相关概念',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink900,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final nb in neighbors)
                    ActionChip(
                      label: Text(
                        '${nb['direction'] == 'out' ? '' : '← '}'
                        '${nb['name']} · ${nb['label'] ?? ''}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => onJump('${nb['name']}'),
                    ),
                ],
              ),
            ],
            if (sources.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  '本机收录的原文里暂时截不到这个概念的出处句子，先看定义。',
                  style: TextStyle(fontSize: 12, color: AppColors.ink500),
                ),
              )
            else ...[
              const SizedBox(height: 18),
              const Text(
                '原文出处',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink900,
                ),
              ),
              const SizedBox(height: 8),
              for (final s in sources) _source(context, s),
            ],
          ],
        ),
      ),
    );
  }

  Widget _source(BuildContext context, Map<String, dynamic> s) {
    final loc = (s['locator'] as Map?)?.cast<String, dynamic>() ?? const {};
    final work = '${loc['work'] ?? ''}';
    final chunkId = '${s['chunk_id'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '「${s['quote']}」',
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.75,
                color: AppColors.ink900,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$work · ${loc['section'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.ink400,
                    ),
                  ),
                ),
                if (work.isNotEmpty && chunkId.isNotEmpty)
                  InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => WorkReaderScreen(
                            work: work,
                            title: work,
                            focusChunkId: chunkId,
                          ),
                        ),
                      );
                    },
                    child: const Text(
                      '读原文',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brand,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
