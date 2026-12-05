// 思想史时间线页（spec 002 US4）
//
// 目的不是「给每本书贴一个年份」，而是让人看出**思想是怎么一步步长出来的**：
// 哪个年代出现了什么主张、哪些著作是同一时期的不同侧面、哪些概念是在回应
// 什么样的历史处境。
//
// 年代如实：只显示登记过、核对过的年份；没登记的著作归到「年代待考」，
// 不猜、不硬塞进年代带（research.md D8）。
import 'package:flutter/material.dart';

import '../offline/local_timeline.dart';
import '../theme/app_theme.dart';
import '../widgets/anim.dart';
import 'work_reader_screen.dart';

class TimelineScreen extends StatefulWidget {
  const TimelineScreen({super.key});

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  bool _loading = true;
  bool _showUnknown = false;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await LocalTimeline.ensure();
    if (!mounted) return;
    setState(() {
      _data = LocalTimeline.worksPayload();
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _eras => ((_data['eras'] as List?) ?? const [])
      .map((e) => (e as Map).cast<String, dynamic>())
      .toList();

  List<Map<String, dynamic>> get _works =>
      ((_data['works'] as List?) ?? const [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();

  int get _unknownCount => (_data['unknown_era_count'] as num?)?.toInt() ?? 0;

  List<Map<String, dynamic>> _worksOf(String eraId) =>
      _works.where((w) => '${w['era_id'] ?? ''}' == eraId).toList();

  List<Map<String, dynamic>> _eventsOf(Map<String, dynamic> era) =>
      LocalTimeline.eventsInEra(era);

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
            title: '思想史脉络',
            subtitle: _loading
                ? '正在载入年代资料…'
                : '${_eras.length} 个年代 · ${_works.length} 部著作'
                      '${_unknownCount > 0 ? ' · $_unknownCount 部年代待考' : ''}',
          ),
          Expanded(
            child: AuroraBackground(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      children: [
                        _intro(),
                        const SizedBox(height: 12),
                        for (final era in _eras) _eraCard(era),
                        if (_unknownCount > 0) _unknownCard(),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _intro() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Text(
        '按年代读原著，看的不是「谁先谁后」，而是问题怎么被提出、概念怎么被改造。'
        '年代标「约」「年代」的是史料只能定到这个精度；没定到年代的单独列在最后，不做推测。',
        style: TextStyle(fontSize: 12.5, height: 1.65, color: AppColors.ink700),
      ),
    );
  }

  Widget _eraCard(Map<String, dynamic> era) {
    final works = _worksOf('${era['id']}');
    final events = _eventsOf(era);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            initiallyExpanded: works.isNotEmpty,
            title: Text(
              '${era['label']}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.ink900,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${era['evolution_note']}',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.ink500,
                ),
              ),
            ),
            children: [
              for (final e in events)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 46,
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '${e['year']}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.warning,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e['title']}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink900,
                              ),
                            ),
                            if ('${e['description'] ?? ''}'.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '${e['description']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.55,
                                    color: AppColors.ink500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (works.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    '本机未收录这一时期的原著。',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink400),
                  ),
                ),
              for (final w in works) _workTile(w),
            ],
          ),
        ),
      ),
    );
  }

  Widget _workTile(Map<String, dynamic> w) {
    final work = '${w['work']}';
    final year = LocalTimeline.yearLabel(w);
    final kind = '${w['kind'] ?? ''}';
    final summary = '${w['summary'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => WorkReaderScreen(work: work, title: work),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        work,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      year,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brandDeep,
                      ),
                    ),
                  ],
                ),
                if (summary.isNotEmpty || kind.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      [
                        if (kind.isNotEmpty) kind,
                        if (summary.isNotEmpty) summary,
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: AppColors.ink500,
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

  Widget _unknownCard() {
    final rows = _works.where((w) => '${w['precision']}' == 'unknown').toList();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const PageStorageKey('unknown-era'),
          initiallyExpanded: _showUnknown,
          onExpansionChanged: (v) => setState(() => _showUnknown = v),
          tilePadding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          title: const Text(
            '年代待考',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink900,
            ),
          ),
          subtitle: const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '这些著作的写作年份在史料上没有定论，不猜一个年份塞进上面某个年代。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: AppColors.ink500,
              ),
            ),
          ),
          children: [for (final w in rows) _workTile(w)],
        ),
      ),
    );
  }
}
