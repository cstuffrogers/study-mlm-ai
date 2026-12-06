// 自定义学习计划（B8）—— 自己挑著作、勾章节，再按每周几章排周。
//
// 模板计划解决「不知道从哪开始」，这一页解决「模板不合我的考试范围」。
//
// 三条排程口径与模板完全一致（D245）：
//   · **顺序不动**：按课程顺序排周，不重排、不洗牌；
//   · **不排空周**：最后一周放剩下的章节；
//   · **不重复章节**：同一章勾两次只算一次。
import 'package:flutter/material.dart';

import '../offline/local_plans.dart';
import '../offline/offline_content.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';

class PlanCustomScreen extends StatefulWidget {
  final String routeId;
  const PlanCustomScreen({super.key, this.routeId = 'route_A'});

  @override
  State<PlanCustomScreen> createState() => _PlanCustomScreenState();
}

class _PlanCustomScreenState extends State<PlanCustomScreen> {
  bool _loading = true;
  bool _busy = false;
  late String _routeId = widget.routeId;
  final Set<String> _picked = {};
  int _perWeek = 5;
  DateTime _start = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await OfflineContent.ensureMeta();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  List<Map<String, dynamic>> get _sections => OfflineContent.sectionsOf(_routeId);

  /// 按课程顺序把勾中的章节排好（顺序不动）。
  List<String> get _pickedInOrder {
    final out = <String>[];
    for (final s in _sections) {
      final id = '${s['id'] ?? ''}';
      if (_picked.contains(id)) out.add(id);
    }
    return out;
  }

  /// 按著作分组（保持课程顺序）。
  List<Map<String, dynamic>> get _groups {
    final order = <String>[];
    final map = <String, List<Map<String, dynamic>>>{};
    for (final s in _sections) {
      final w = '${s['work_short'] ?? ''}'.trim().isEmpty
          ? '${s['work'] ?? ''}'.trim()
          : '${s['work_short']}'.trim();
      final key = w.isEmpty ? '未标注著作' : w;
      if (!map.containsKey(key)) {
        order.add(key);
        map[key] = <Map<String, dynamic>>[];
      }
      map[key]!.add(s);
    }
    return [
      for (final k in order) {'work': k, 'items': map[k]!}
    ];
  }

  @override
  Widget build(BuildContext context) {
    final picked = _pickedInOrder;
    final weeks = (picked.length / _perWeek).ceil();
    return Scaffold(
      appBar: AppBar(title: const Text('自定义计划')),
      body: AuroraBackground(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                _routeBar(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                    children: [
                      _configCard(picked.length, weeks),
                      const SizedBox(height: 10),
                      for (final g in _groups) _workGroup(g),
                      const SizedBox(height: 4),
                      const Text(
                        '生成的计划按上面的顺序排周，最后一周放剩下的章节；'
                        '之后可以在学习计划页打卡、调整状态。',
                        style: TextStyle(
                            fontSize: 11, height: 1.6, color: AppColors.ink400),
                      ),
                    ],
                  ),
                ),
                _bottomBar(picked.length, weeks),
              ]),
      ),
    );
  }

  Widget _routeBar() {
    final routes = OfflineContent.routes;
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: routes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (c, i) {
          final r = routes[i];
          final id = '${r['id'] ?? ''}';
          final on = id == _routeId;
          return ChoiceChip(
            label: Text('${r['name'] ?? id}', style: const TextStyle(fontSize: 12)),
            selected: on,
            onSelected: (_) => setState(() {
              _routeId = id;
              _picked.clear(); // 换路线等于换章节表，旧的勾选没有意义
            }),
            labelStyle: TextStyle(
              fontSize: 12,
              color: on ? Colors.white : AppColors.ink700,
            ),
            selectedColor: AppColors.brand,
            backgroundColor: Colors.white,
            side: const BorderSide(color: AppColors.line),
          );
        },
      ),
    );
  }

  Widget _configCard(int n, int weeks) {
    String two(int v) => v.toString().padLeft(2, '0');
    final startText = '${_start.year}-${two(_start.month)}-${two(_start.day)}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('已选 $n 章${n == 0 ? '' : ' · 约 $weeks 周'}',
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink900)),
          ),
          if (n > 0)
            TextButton(
              onPressed: () => setState(_picked.clear),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.ink500,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('清空', style: TextStyle(fontSize: 12)),
            ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
            children: [
          const Text('每周学',
              style: TextStyle(fontSize: 12, color: AppColors.ink500)),
          IconButton(
            tooltip: '少一章',
            onPressed: _perWeek <= 1
                ? null
                : () => setState(() => _perWeek -= 1),
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            visualDensity: VisualDensity.compact,
          ),
          Text('$_perWeek 章',
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          IconButton(
            tooltip: '多一章',
            onPressed: _perWeek >= 14
                ? null
                : () => setState(() => _perWeek += 1),
            icon: const Icon(Icons.add_circle_outline, size: 20),
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            onPressed: _pickStart,
            icon: const Icon(Icons.event_rounded, size: 16),
            label: Text('开始 $startText', style: const TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.brand,
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _workGroup(Map<String, dynamic> g) {
    final items = ((g['items'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final chosen = items.where((s) => _picked.contains('${s['id']}')).length;
    // ExpansionTile / CheckboxListTile 必须紧贴 Material：外面套带底色的
    // DecoratedBox 会触发「ListTile background color or ink splashes may be
    // invisible」断言（D249 同类坑）。
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: const BorderSide(color: AppColors.line),
        ),
        child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          title: Text('${g['work']}',
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink900)),
          subtitle: Text(
            chosen == 0 ? '${items.length} 章' : '已选 $chosen / ${items.length} 章',
            style: const TextStyle(fontSize: 11, color: AppColors.ink500),
          ),
          children: [
            for (final s in items)
              CheckboxListTile(
                value: _picked.contains('${s['id']}'),
                onChanged: (v) => setState(() {
                  final id = '${s['id']}';
                  if (v == true) {
                    _picked.add(id);
                  } else {
                    _picked.remove(id);
                  }
                }),
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('${s['title'] ?? s['id']}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.ink700)),
              ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(int n, int weeks) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Row(children: [
          Expanded(
            child: Text(
              n == 0 ? '先勾几章' : '$n 章 · 约 $weeks 周',
              style: const TextStyle(fontSize: 12, color: AppColors.ink500),
            ),
          ),
          FilledButton.icon(
            onPressed: n == 0 || _busy ? null : () => _create(false),
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.play_arrow_rounded, size: 18),
            label: const Text('开始这个计划'),
          ),
        ]),
      ),
    );
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(now.year - 1),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() => _start = picked);
  }

  Future<void> _create(bool replaceActive) async {
    if (_busy) return;
    setState(() => _busy = true);
    Map<String, dynamic> r;
    try {
      r = await LocalPlans.createCustom(
        sectionIds: _pickedInOrder,
        routeId: _routeId,
        startDate:
            '${_start.year}-${_start.month.toString().padLeft(2, '0')}-${_start.day.toString().padLeft(2, '0')}',
        perWeek: _perWeek,
        replaceActive: replaceActive,
      );
    } catch (e) {
      r = {'error': 'failed', 'detail': '$e'};
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['error'] == 'active_exists') {
      final ok = await _askReplace();
      if (ok == true) await _create(true);
      return;
    }
    if (r['error'] != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${r['detail'] ?? '没能建立计划'}')),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('计划已开始，去学习计划页看看')),
    );
    Navigator.pop(context, true);
  }

  Future<bool?> _askReplace() => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('已有一个进行中的计划'),
          content: const Text('要把它暂停，换成这个自定义计划吗？原来的打卡记录会保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('先不换'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('换这个'),
            ),
          ],
        ),
      );
}
