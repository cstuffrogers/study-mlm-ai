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
import '../widgets/concept_misconception.dart';
import 'chapter_test.dart';
import 'concept_path_screen.dart';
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
  /// 打开就定位到某个概念（概念词典/每日一句等处跳进来用）。
  /// 概念名对不上任何节点时按常规全图打开，不硬凑。
  final String initialFocusName;
  const ConceptGraphScreen({super.key, this.initialFocusName = ''});

  @override
  State<ConceptGraphScreen> createState() => _ConceptGraphScreenState();
}

class _ConceptGraphScreenState extends State<ConceptGraphScreen> {
  bool _loading = true;
  String _category = '';
  String _camp = '';
  String? _selectedId;

  /// 搜索定位到的概念（画一个醒目圈并把它挪到视野中央）。
  /// 与 `_selectedId` 分开：定位是「带你找到它」，选中是「你要看它的详情」。
  String? _focusId;
  String _focusName = '';

  /// 布局算完之后要居中的那个 id（布局在 build 里发生，居中只能等下一帧）。
  String? _pendingFocus;
  Map<String, dynamic> _data = const {};
  Size? _size;
  Map<String, Offset> _pos = const {};
  /// 缩放/平移：概念多时一屏塞不下，标签会叠在一起看不清，
  /// 所以整张画布交给 InteractiveViewer，可双指放大、也可用右下角按钮放大。
  final TransformationController _tx = TransformationController();
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (!mounted) return;
      final want = widget.initialFocusName.trim();
      if (want.isEmpty) return;
      final node = LocalConcepts.byName(want);
      if (node == null) return;
      _locate('${node['id']}', '${node['name']}');
    });
  }

  @override
  void dispose() {
    _tx.dispose();
    super.dispose();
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
    _focusId = null;
    _focusName = '';
    // 换筛选等于换了一张图，旧的缩放/位移没有意义
    _tx.value = Matrix4.identity();
    _zoom = 1;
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
        onPath: (name) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ConceptPathScreen(fromName: name)),
          );
        },
      ),
    );
  }

  /// 图内检索：只查本机收录的概念（名字、原文别名、分类、定义），点了就定位。
  ///
  /// 以前这里的放大镜是跳「全文搜索」页——要在原文里翻句子就回那页，
  /// 在图谱里点它的人想要的是「这个知识点在图上的哪」，不是换个页面再搜一遍。
  Future<void> _openConceptSearch() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ConceptLocateSheet(),
    );
    if (!mounted || picked == null) return;
    await _locate('${picked['id']}', '${picked['name']}');
  }

  /// 把某个概念定位到视野中央并圈出来。
  ///
  /// 当前筛选下看不到它就先把筛选清空（它是「全部」视图里的点），
  /// 否则会出现「搜到了却没放大到任何地方」——那比搜不到还奇怪。
  Future<void> _locate(String id, String name) async {
    var visible = _nodes.any((n) => '${n['id']}' == id);
    if (!visible) {
      _category = '';
      _camp = '';
      _data = LocalConcepts.graph(category: '', camp: '');
      _pos = const {};
      _size = null;
      visible = _nodes.any((n) => '${n['id']}' == id);
    }
    if (!visible) return;
    setState(() {
      _focusId = id;
      _focusName = name;
      _selectedId = null;
    });
    _pendingFocus = id;
    // 触发重建：画布发现 `_pos` 为空会重排一次，排完下一帧居中。
    setState(() {});
  }

  void _centerOn(String id) {
    final size = _size;
    final at = _pos[id];
    if (size == null || at == null) return;
    final s = 1.6;
    _tx.value = Matrix4.identity()
      ..translateByDouble(
        size.width / 2 - at.dx * s,
        size.height / 2 - at.dy * s,
        0,
        1,
      )
      ..scaleByDouble(s, s, 1, 1);
    setState(() => _zoom = s);
  }

  void _clearFocus() {
    setState(() {
      _focusId = null;
      _focusName = '';
    });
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
                tooltip: '在图里找概念',
                onPressed: _openConceptSearch,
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
                        if (_focusId != null) _focusBar(),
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

  /// 定位后的提示：告诉用户「找到了、就圈在那里」，并给一个退出口。
  Widget _focusBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.brandSoft),
      ),
      child: Row(
        children: [
          const Icon(Icons.my_location, size: 15, color: AppColors.brand),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '已定位到「$_focusName」',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.ink700),
            ),
          ),
          IconButton(
            tooltip: '取消定位',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 15, color: AppColors.ink400),
            onPressed: _clearFocus,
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
          final want = _pendingFocus;
          if (want != null) {
            _pendingFocus = null;
            // 布局是在 build 里算的，居中要等这一帧画完
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _centerOn(want);
            });
          }
        }
        return Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _tx,
                // 缩到最小时也能挪一点，免得贴边后图被挤在一角出不来
                minScale: 0.6,
                maxScale: 3.0,
                boundaryMargin: const EdgeInsets.all(120),
                onInteractionEnd: (_) => setState(
                  () => _zoom = _tx.value.getMaxScaleOnAxis(),
                ),
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: GestureDetector(
                    // localPosition 是画布内坐标（缩放后的指针也被换算回去），
                    // 所以放大后点选仍然落在对的节点上。
                    onTapUp: (d) => _hitTest(d.localPosition, nodes, size),
                    child: CustomPaint(
                      painter: _GraphPainter(
                        nodes: nodes,
                        edges: edges,
                        pos: _pos,
                        selected: _selectedId,
                        focus: _focusId,
                      ),
                      size: size,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(right: 8, bottom: 8, child: _zoomBar()),
          ],
        );
      },
    );
  }

  Widget _zoomBar() {
    Widget btn(IconData icon, String tip, VoidCallback? onTap) => Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Tooltip(
            message: tip,
            child: Material(
              color: Colors.white.withValues(alpha: 0.94),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: AppColors.line),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Icon(icon, size: 18, color: AppColors.ink700),
                ),
              ),
            ),
          ),
        );
    final canZoom = !_loading && _pos.isNotEmpty;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 百分比只在放大过之后才有意义（让用户知道自己在哪一档）
        if ((_zoom - 1).abs() > 0.02)
          Container(
            margin: const EdgeInsets.only(right: 2),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.line),
            ),
            child: Text(
              '${(_zoom * 100).round()}%',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink500,
              ),
            ),
          ),
        btn(Icons.remove, '缩小', canZoom ? () => _zoomBy(1 / 1.3) : null),
        btn(Icons.add, '放大', canZoom ? () => _zoomBy(1.3) : null),
        btn(Icons.fit_screen_outlined, '适应屏幕', canZoom ? _resetZoom : null),
      ],
    );
  }

  /// 以画布中心为锚点缩放：放大后视野不会跳走，用户能接着看刚才那块。
  void _zoomBy(double factor) {
    final size = _size;
    if (size == null) return;
    final s0 = _tx.value.getMaxScaleOnAxis();
    final s1 = (s0 * factor).clamp(0.6, 3.0);
    if ((s1 - s0).abs() < 1e-6) return;
    final f = s1 / s0;
    final c = Offset(size.width / 2, size.height / 2);
    final around = Matrix4.translationValues(c.dx, c.dy, 0) *
        Matrix4.diagonal3Values(f, f, 1) *
        Matrix4.translationValues(-c.dx, -c.dy, 0);
    _tx.value = around * _tx.value;
    setState(() => _zoom = s1);
  }

  void _resetZoom() {
    _tx.value = Matrix4.identity();
    setState(() => _zoom = 1);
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
    Widget swatch(Color c, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 14, height: 2.5, color: c),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 10.5, color: AppColors.ink500),
            ),
          ],
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final e in _relationColors.entries)
                swatch(e.value, _relationLabel(e.key)),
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CustomPaint(painter: _DashedRingPainter()),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    '关系在别的分类',
                    style: TextStyle(fontSize: 10.5, color: AppColors.ink500),
                  ),
                ],
              ),
            ],
          ),
          // 一屏放不下全部名字时会少画一些标签，这句告诉用户怎么看全
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '双指可放大看细节；名字太密时会先省略一部分，放大后再出现。',
              style: TextStyle(fontSize: 10, color: AppColors.ink400),
            ),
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

  // 初始位置：网格铺开（不是挤在一个圆环上）。圆环会让所有节点
  // 起始间距极小，斥力来不及把孤立节点推开，最终挤成一团。
  final cols = math.max(1, math.sqrt(n * (w / h)).ceil());
  final cellW = w / cols;
  final cellH = h / math.max(1, (n / cols).ceil());
  for (var i = 0; i < n; i++) {
    final c = i % cols;
    final r = i ~/ cols;
    xs[i] = cellW * (c + 0.5) + (next() % 100 - 50) / 100 * cellW * 0.25;
    ys[i] = cellH * (r + 0.5) + (next() % 100 - 50) / 100 * cellH * 0.25;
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
  final cx = w / 2;
  final cy = h / 2;

  // 分类簇（用户实报：唯物论 / 政治经济学 / 科学社会主义 / 辩证法 / 认识论
  // 这几个分类里的点散得太开，而整个图又挤在一起）。做法：每个分类占一个
  // 「锚点」，节点被本簇锚点吸住 → 簇内收得紧；锚点之间按圆环摊开 → 簇间
  // 拉得开。最小间距兜底也分两档：同簇 inSep、异簇 outSep。
  final catOf = <String>[];
  for (var i = 0; i < n; i++) {
    catOf.add('${nodes[i]['category'] ?? ''}');
  }
  final cats = <String>[];
  for (var i = 0; i < n; i++) {
    if (!cats.contains(catOf[i])) cats.add(catOf[i]);
  }
  cats.sort();
  final anchor = <Offset>[];
  {
    // 簇锚点用**椭圆**环而不是正圆。画布是竖长的（390×780），拿 min(w,h)
    // 当半径会在左右两侧顶到画布边，被夹回边界后簇内部就被压扁了
    // （D275 把概念从 65 加到 78 后，近一半节点卡在 x=14 / x=376 上，同簇
    // 最小间距从 46px 掉到 39px）。椭圆横向最多 w*0.38、纵向最多 h*0.42，
    // 竖向空间就能真正用上。55 个点及以下与改动前一致（横向半径仍为 w*0.30）。
    final grow = ((n - 55).clamp(0, 20)) * 0.01;
    final fr = math.min(1.0, 0.30 + grow);
    final rx = w * math.min(0.38, fr);
    final ry = h * math.min(0.42, fr);
    for (var c = 0; c < cats.length; c++) {
      if (cats.length == 1) {
        anchor.add(Offset(cx, cy));
      } else {
        final a = 2 * math.pi * c / cats.length - math.pi / 2;
        anchor.add(Offset(cx + math.cos(a) * rx, cy + math.sin(a) * ry));
      }
    }
  }
  final clusterOf = [for (var i = 0; i < n; i++) cats.indexOf(catOf[i])];

  const iterations = 600;
  final t0 = math.min(w, h) * 0.12;
  for (var it = 0; it < iterations; it++) {
    dx.fillRange(0, n, 0);
    dy.fillRange(0, n, 0);
    // 斥力（强度加倍，保证节点能推开）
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
        final f = (k * k * 2.0) / d;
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
    // 引力：主要吸向**本簇锚点**（簇才成形），另加一点全局居中，防止图漂走
    for (var i = 0; i < n; i++) {
      final a = anchor[clusterOf[i]];
      dx[i] += (a.dx - xs[i]) * 0.06 + (cx - xs[i]) * 0.008;
      dy[i] += (a.dy - ys[i]) * 0.06 + (cy - ys[i]) * 0.008;
    }
    // 温度随迭代降低，最后收敛
    final t = t0 * (1 - it / iterations) + 0.5;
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
  const padX = 36.0;
  const padY = 28.0;
  var scale = math.min(
    math.max(1.0, w - padX * 2) / spanX,
    math.max(1.0, h - padY * 2) / spanY,
  );
  // 「为了铺满画布」的等比放大会把点距拉到很大：筛选到某个分类只剩 5 个点时，
  // 铺满后点距能到 110px（用户实报：辩证法 / 认识论 的点散得太开）。
  // 这里给放大设一个上限：放完还要保证最近的一对点不超过 maxSep。
  const maxSep = 56.0;
  // 这个「别铺得太开」的上限只对**小图**有意义（筛选到某个分类只剩 5 个点时
  // 铺满会把点距拉到 110px+）。全图 65 个点时，最近的原始点距本来就大于 56，
  // 再套上限等于把整张图等比缩小一遍 —— 结果刚推开又压回去（D269 实测 35px）。
  //
  // D275：上限从「≤12 个点」放宽到「≤20 个点」。分类补到 13~19 个概念后
  // （政经 15、科社 15、历史观 19），单分类视图不再是 5 个点的迷你图，铺满
  // 画布会把最近点距拉到 100px（门禁上限 62px），得让它同样受上限约束。
  final smallGraph = n <= 20;
  var minRaw = double.infinity;
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final ddx = xs[i] - xs[j];
      final ddy = ys[i] - ys[j];
      final d = math.sqrt(ddx * ddx + ddy * ddy);
      if (d < minRaw) minRaw = d;
    }
  }
  if (smallGraph && minRaw.isFinite && minRaw > 0 && minRaw * scale > maxSep) {
    scale = maxSep / minRaw;
  }
  final offX = (w - spanX * scale) / 2;
  final offY = (h - spanY * scale) / 2;

  // 最小间距兜底：力导向偶尔仍会留几对贴得很近的节点（尤其没有连线的
  // 孤立节点，斥力不足以把它们完全推开）。归一化后做一次硬性推开。
  // 两档目标：同簇更紧（簇看起来是一团），异簇更开（簇与簇之间留白）。
  final px = List<double>.filled(n, 0);
  final py = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    px[i] = (xs[i] - minX) * scale + offX;
    py[i] = (ys[i] - minY) * scale + offY;
  }
  // 同簇点距：比异簇小，但不至于挨在一起看不清。
  //
  // 65 个点时定的是 48（门禁阈值 46）。概念涨到 78 个之后，画布面积没变，
  // 48 就撑不住了：推开 + 夹回画布来回拉扯，实测同簇最近一对掉到 32px。
  // 这是几何上限，不是参数没调好 —— 六边形铺满时平均点距
  // sqrt(画布面积/点数/0.866) 只有 ~55px，还要再留 1.4 倍的簇间空隙。
  // 所以同簇阈值按 sqrt(65/n) 随点数收缩（下限 42px，再小就该改画布了），
  // 簇间仍守住 1.42 倍（门禁要求 > 1.4 倍）。
  final inSep = math.min(48.0, math.max(42.0, 48.0 * math.sqrt(65 / n)));
  // 异簇点距：比同簇大一截，簇与簇才会分开。
  //
  // 「所有跨簇点对 ≥86」在节点变多时是几何上放不下的：每个点都要留出一圈
  // 半个跨簇空隙，合计面积很快就超过画布。所以取「1.42×同簇」与「画布能
  // 容下的平均点距 sqrt(面积/点数/0.866)」两者的较大值，上限 86。
  final avgSep = math.sqrt(area / n / 0.866);
  final outSep = math.min(86.0, math.max(1.42 * inSep + 1, avgSep));
  // 推开目标略大于阈值，留浮点安全余量。
  final inTarget = inSep + 0.5;
  final outTarget = outSep + 0.5;
  // 夹进画布时留的边距：节点半径最大 10 + 标签一点余量。
  const edge = 14.0;

  void push(int passes) {
    for (var pass = 0; pass < passes; pass++) {
      var moved = false;
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          final t = clusterOf[i] == clusterOf[j] ? inTarget : outTarget;
          final ddx = px[j] - px[i];
          final ddy = py[j] - py[i];
          final d2 = ddx * ddx + ddy * ddy;
          if (d2 < t * t) {
            final d = math.max(0.01, math.sqrt(d2));
            final ov = (t - d) / 2;
            final ux = ddx / d;
            final uy = ddy / d;
            px[i] -= ux * ov;
            py[i] -= uy * ov;
            px[j] += ux * ov;
            py[j] += uy * ov;
            moved = true;
          }
        }
      }
      // 每轮都把节点夹回画布：否则推开后边缘节点跑到画布外，用户根本看不到。
      for (var i = 0; i < n; i++) {
        px[i] = px[i].clamp(edge, math.max(edge, w - edge));
        py[i] = py[i].clamp(edge, math.max(edge, h - edge));
      }
      if (!moved) break;
    }
  }

  push(240);
  // 推开 + 夹边会互相拉扯：再补几轮，让被夹住的边缘节点也尽量达标
  // （节点多了以后一轮推不满，D268 起加两轮）。
  push(120);
  push(60);

  // 推开后整体重新居中。不做等比缩放——缩放会把已拉开的间距再压回去，
  // 反而让节点挤在中心。
  var mnx = px.first, mxx = px.first, mny = py.first, mxy = py.first;
  for (var i = 1; i < n; i++) {
    mnx = math.min(mnx, px[i]);
    mxx = math.max(mxx, px[i]);
    mny = math.min(mny, py[i]);
    mxy = math.max(mxy, py[i]);
  }
  final offX2 = (w - (mxx - mnx)) / 2;
  final offY2 = (h - (mxy - mny)) / 2;

  final out = <String, Offset>{};
  for (var i = 0; i < n; i++) {
    out[ids[i]] = Offset(
      (px[i] - mnx + offX2).clamp(0.0, w),
      (py[i] - mny + offY2).clamp(0.0, h),
    );
  }
  return out;
}

class _GraphPainter extends CustomPainter {
  final List<Map<String, dynamic>> nodes;
  final List<Map<String, dynamic>> edges;
  final Map<String, Offset> pos;
  final String? selected;

  /// 搜索定位到的点：多画一圈，一眼能找到。
  final String? focus;
  Size? canvasSize;

  /// 这一帧实际画出来的标签（概念 id → 外框）。
  ///
  /// 放出这个字段是为了能被测试盯住：以前标签「放不下就不画」，节点上就
  /// 只剩一个没字的圆点（用户实报：认识论视图里「思维的此岸性」看不到字，
  /// 点一下才出来）。门禁 `d276_concept_label_visibility_test.dart` 现在
  /// 直接断言「可见节点都有标签、长名字没被截」。
  final Map<String, Rect> labelRects = {};

  /// 折两行仍被省略号截掉的概念 id（正常应为空）。
  final Set<String> labelClipped = {};

  /// 四个方位都撞上、最终没画标签的概念 id（正常应为空或极少）。
  final Set<String> labelHidden = {};

  _GraphPainter({
    required this.nodes,
    required this.edges,
    required this.pos,
    required this.selected,
    this.focus,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvasSize = size;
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

    // 标签延后统一放（见下方 pending），这里只记下每个节点的落点与重要度
    final nameOf = {for (final n in nodes) '${n['id']}': '${n['name']}'};
    final pending = <({String id, Offset center, double r, bool dim, int rank})>[];

    for (final n in nodes) {
      final id = '${n['id']}';
      final o = pos[id];
      if (o == null) continue;
      final cat = '${n['category'] ?? ''}';
      final color = _categoryColors[cat] ?? AppColors.ink500;
      final criticized = '${n['camp'] ?? 'primary'}' == 'criticized';
      final dim = sel != null && !near.contains(id);
      final r = 6.0 + math.min(4.0, (deg[id] ?? 0) * 1.0);

      final fill = Paint()
        ..color = dim ? Colors.white.withValues(alpha: 0.65) : Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawCircle(o, r, fill);

      final ring = Paint()
        ..color = dim ? color.withValues(alpha: 0.35) : color
        ..style = PaintingStyle.stroke
        ..strokeWidth = id == sel ? 3.0 : 1.6;
      canvas.drawCircle(o, r, ring);

      // 搜索定位：外两圈光晕，缩到 1.6 倍时也一眼看得到
      if (id == focus) {
        canvas.drawCircle(
          o,
          r + 9,
          Paint()
            ..color = AppColors.brand.withValues(alpha: 0.16)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          o,
          r + 6,
          Paint()
            ..color = AppColors.brand.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }

      if (criticized) {
        // 虚线外圈 = 批判对象（非借鉴）
        _dashedCircle(
          canvas,
          o,
          r + 3.0,
          Paint()..color = AppColors.danger.withValues(alpha: dim ? 0.3 : 0.8),
        );        final tp = TextPainter(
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

      // 当前视图里一根线都没有：它的关系全在别的分类里（分类筛选 / 搜索后
      // 很常见，「世俗基础」在历史观视图就只有实践与矛盾两条类外关系）。
      // 用灰虚线圈标一下，免得看起来像「关系漏了」。
      if ((deg[id] ?? 0) == 0 && edges.isNotEmpty) {
        _dashedCircle(
          canvas,
          o,
          r + 3.5,
          Paint()..color = AppColors.ink400.withValues(alpha: 0.8),
        );
      }

      // 重要度：选中的一定画；邻居次之；再按连接数从多到少
      pending.add((
        id: id,
        center: o,
        r: r,
        dim: dim,
        rank: id == sel ? 1 << 20 : (near.contains(id) ? 1000 : 0) + (deg[id] ?? 0),
      ));
    }

    // 标签最后统一放：概念多的时候标签必然互相压住，全画出来就是一片糊。
    // 但**不能**像以前那样「放不下就直接不画」—— 认识论视图里「思维的此岸性」
    // 整条标签消失，节点上只剩一个没字的圆点，用户以为字被节点遮住了。
    // 现在每个标签依次试四个方位（下 → 上 → 右 → 左），长名字允许折两行
    // （「矛盾的普遍性和特殊性」一行 88px 放不下、折两行正好），四个方位都
    // 撞上才放弃，退成「点节点看详情」。
    final occupied = <Rect>[
      // 先占住所有节点圆本身：标签不许压在别的点上。
      for (final p in pending) Rect.fromCircle(center: p.center, radius: p.r),
    ];
    labelRects.clear();
    labelClipped.clear();
    labelHidden.clear();
    pending.sort((a, b) => b.rank.compareTo(a.rank));

    TextPainter layoutLabel(String text,
        {required bool isSel, required bool dim, required double fontSize}) {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
            color: dim ? AppColors.ink400 : AppColors.ink900,
            height: 1.15,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: fontSize * 8.8);
    }

    // 两轮：第一轮正常字号只试上下左右，第二轮给还没放下的换小一号字体、
    // 再补四个斜角。全图 81 个概念时第一轮会剩十几个放不下，第二轮基本能收完。
    final placed = <String, TextPainter>{};
    for (var pass = 0; pass < 2; pass++) {
      for (final p in pending) {
        if (placed.containsKey(p.id)) continue;
        final isSel = p.rank >= (1 << 20);
        final base = isSel ? 11.5 : 10.0;
        final fontSize = pass == 0 ? base : base - 1.5;
        final tp = layoutLabel(nameOf[p.id] ?? '',
            isSel: isSel, dim: p.dim, fontSize: fontSize);
        final w = tp.width;
        final h = tp.height;
        final c = p.center;
        final r = p.r;
        // 下 / 上 / 右 / 左 —— 节点自己那圈已经占住了，起点都从圆外算
        final offsets = <Offset>[
          Offset(c.dx - w / 2, c.dy + r + 4),
          Offset(c.dx - w / 2, c.dy - r - 4 - h),
          Offset(c.dx + r + 5, c.dy - h / 2),
          Offset(c.dx - r - 5 - w, c.dy - h / 2),
          // 第二轮补的斜角：四个方向都撞上时往对角线缩一点
          if (pass > 0) ...[
            Offset(c.dx + r * 0.7 + 2, c.dy + r * 0.7 + 2),
            Offset(c.dx - w - r * 0.7 - 2, c.dy + r * 0.7 + 2),
            Offset(c.dx + r * 0.7 + 2, c.dy - h - r * 0.7 - 2),
            Offset(c.dx - w - r * 0.7 - 2, c.dy - h - r * 0.7 - 2),
          ],
        ];
        Rect? chosen;
        for (final at in offsets) {
          final rect = Rect.fromLTWH(at.dx, at.dy, w, h);
          // 画布外的不要（贴边的节点宁可换方位，也别把字切一半）
          if (rect.left < 1 || rect.top < 1) continue;
          if (rect.right > size.width - 1 || rect.bottom > size.height - 1) {
            continue;
          }
          if (occupied.any((o) => o.overlaps(rect.inflate(1.5)))) continue;
          chosen = rect;
          break;
        }
        if (chosen == null) continue;
        // 选中 / 邻居的标签优先级高，先占位（同一轮里按 rank 顺序已经在做）
        occupied.add(chosen);
        labelRects[p.id] = chosen;
        if (tp.didExceedMaxLines) labelClipped.add(p.id);
        placed[p.id] = tp;
      }
    }
    for (final p in pending) {
      final tp = placed[p.id];
      if (tp == null) {
        // 两轮八个方位都撞上：宁可留一个点（点开能看名字），也不画一片糊字。
        labelHidden.add(p.id);
        continue;
      }
      tp.paint(canvas, labelRects[p.id]!.topLeft);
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
      old.selected != selected ||
      old.focus != focus ||
      old.pos != pos ||
      old.edges != edges;
}

/// 图内检索面板：输入即筛，点了返回那个概念（由调用方定位到图上）。
///
/// 只在**本机收录的概念**里找：名字、原文别名、分类、定义。搜不到就直说
/// 「换一个说法试试」，不拿别的概念凑数。
class _ConceptLocateSheet extends StatefulWidget {
  const _ConceptLocateSheet();

  @override
  State<_ConceptLocateSheet> createState() => _ConceptLocateSheetState();
}

class _ConceptLocateSheetState extends State<_ConceptLocateSheet> {
  final TextEditingController _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  /// 命中档位：0 = 名字完全一致，1 = 名字前缀，2 = 名字包含，3 = 别名/分类/定义
  List<({Map<String, dynamic> row, int rank, String hit})> _hits() {
    final term = _q.trim();
    if (term.isEmpty) return const [];
    final out = <({Map<String, dynamic> row, int rank, String hit})>[];
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name'] ?? ''}';
      if (name.isEmpty) continue;
      final row = {
        'id': c['id'],
        'name': name,
        'category': '${c['category'] ?? ''}',
        'camp': '${c['camp'] ?? 'primary'}',
      };
      var rank = -1;
      var hit = '';
      if (name == term) {
        rank = 0;
      } else if (name.startsWith(term)) {
        rank = 1;
      } else if (name.contains(term)) {
        rank = 2;
      } else {
        final alias = LocalConcepts.aliasesOf(name)
            .firstWhere((a) => a.contains(term), orElse: () => '');
        if (alias.isNotEmpty) {
          rank = 3;
          hit = alias;
        } else if ('${c['category'] ?? ''}'.contains(term)) {
          rank = 3;
          hit = '${c['category']}';
        } else if ('${c['definition'] ?? ''}'.contains(term)) {
          rank = 3;
        }
      }
      if (rank >= 0) out.add((row: row, rank: rank, hit: hit));
    }
    out.sort((a, b) {
      final r = a.rank.compareTo(b.rank);
      return r != 0 ? r : '${a.row['name']}'.compareTo('${b.row['name']}');
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits();
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(bottom: bottom),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 3.5,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  const Text(
                    '在图里找概念',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink900,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _ctl,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _q = v),
                style: const TextStyle(fontSize: 14, color: AppColors.ink900),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  hintText: '输入概念名，比如「矛盾」「实践」',
                  hintStyle: const TextStyle(fontSize: 13, color: AppColors.ink400),
                  prefixIcon:
                      const Icon(Icons.search, size: 18, color: AppColors.ink400),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          tooltip: '清除',
                          onPressed: () {
                            _ctl.clear();
                            setState(() => _q = '');
                          },
                        ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            if (_q.trim().isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 18),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选一个概念，会直接放大到它在图上的位置并圈出来。',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
                  ),
                ),
              )
            else if (hits.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 18),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '本机收录的概念里没有这一项。换一个说法试试，'
                    '比如教材里的写法或原著里的说法。',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: hits.length,
                  itemBuilder: (context, i) {
                    final h = hits[i];
                    final row = h.row;
                    final crit = '${row['camp']}' == 'criticized';
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.place_outlined,
                          size: 18, color: AppColors.brand),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${row['name']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink900,
                              ),
                            ),
                          ),
                          if (crit)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                border: Border.all(
                                    color:
                                        AppColors.danger.withValues(alpha: 0.6)),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: const Text(
                                '批判对象',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: AppColors.danger,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Text(
                        h.hit.isEmpty
                            ? '${row['category']}'
                            : '${row['category']} · 原文用词「${h.hit}」',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5, color: AppColors.ink500),
                      ),
                      onTap: () => Navigator.pop(context, row),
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
}

/// 概念详情：定义 / 邻居 / 真实出处。出处只显示从真实分片截到的原句。
class _DetailSheet extends StatelessWidget {
  final Map<String, dynamic> detail;
  final ValueChanged<String> onJump;
  final ValueChanged<String> onPath;

  const _DetailSheet({
    required this.detail,
    required this.onJump,
    required this.onPath,
  });

  /// 「考这个概念」：概念 → 知识点 → 同一章的一小组题（P1-7）。
  ///
  /// 没有同名知识点的概念不给卷子（59 个概念里 20 个有考点），点下去直说
  /// 「题库还没覆盖」，不拿相邻概念的题顶替。
  Future<void> _quiz(BuildContext context, String name) async {
    final plan = await LocalConcepts.quizPlan(name);
    if (!context.mounted) return;
    final nav = Navigator.of(context);
    final items = ((plan['item_ids'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    if (plan['found'] != true || items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('「$name」还没有对应的练习题')),
      );
      return;
    }
    final nodeNames = ((plan['node_names'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    nav.pop();
    nav.push(
      MaterialPageRoute(
        builder: (_) => ChapterTestScreen(
          routeId: 'route_A',
          sectionId: '${plan['section_id']}',
          sectionTitle: name,
          retryItemIds: items,
          titleOverride: '考「$name」',
          introOverride: '${items.length} 题 · 考的是'
              '${nodeNames.isEmpty ? '这个概念' : '「${nodeNames.join('」「')}」'}',
        ),
      ),
    );
  }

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
    final misc =
        (c['misconceptions'] as Map?)?.cast<String, dynamic>() ?? const {};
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
            if (misc.isNotEmpty) ...[
              const SizedBox(height: 14),
              ConceptMisconceptionBlock(data: misc),
            ],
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
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => onPath('${c['name']}'),
              icon: const Icon(Icons.route, size: 18),
              label: const Text('查它到别的概念的链路'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _quiz(context, '${c['name']}'),
              icon: const Icon(Icons.quiz_outlined, size: 18),
              label: const Text('考这个概念'),
            ),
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

/// 图例里的小灰虚线圈：表示「这个节点在本视图里没有连线，关系在别的分类」。
class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final paint = Paint()
      ..color = AppColors.ink400
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    const segments = 8;
    const sweep = 2 * math.pi / segments;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 5),
        i * sweep,
        sweep * 0.55,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
