// 单机版学习计划（spec 002 US3）
//
// 与 `backend/services/learning_plan_service.py` 同状态机、同响应结构：
//
//     active ──暂停──> paused ──恢复──> active
//     active ──章节全部完成──> completed
//     active/paused ──放弃──> abandoned（终态，打卡记录保留可查）
//
// **连续天数（SC-09）**：`streak_days` 只从 `LocalInsight.motivation()` 取原值，
// 本模块不自己数天。两处各算一套的话，「计划页 5 天、首页 6 天」这种矛盾迟早出现。
//
// 持久化：`LocalDb.plans`（{active_id, items:{planId: plan}}），只写自己这一份文档，
// 不整库序列化（笔记/作答流水可能很大）。
import 'dart:math' as math;

import 'local_db.dart';
import 'local_insight.dart';
import 'offline_content.dart';

class LocalPlans {
  LocalPlans._();

  static const Set<String> validStatus = {
    'active',
    'paused',
    'completed',
    'abandoned',
  };

  static const Set<String> terminalStatus = {'completed', 'abandoned'};

  /// 东八区「今天」——与后端 `learning_plan_service.today()` 及
  /// `motivation_service` 的分桶口径一致（学习日按东八区算）。
  static String today() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    return '${now.year}-${_two(now.month)}-${_two(now.day)}';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static Future<void> ensure() async {
    await OfflineContent.ensurePlanTemplates();
    await OfflineContent.ensureMeta();
    await LocalDb.ensure();
  }

  static bool get available => OfflineContent.planTemplatesAvailable;

  // ---------------------------------------------------------------- 存储
  static Map<String, dynamic> get _store {
    if (LocalDb.plans['items'] is! Map) {
      LocalDb.plans['items'] = <String, dynamic>{};
    }
    return LocalDb.plans;
  }

  static Map<String, dynamic> get _items => (_store['items'] as Map).cast();

  static List<Map<String, dynamic>> _plans() => [
    for (final v in _items.values)
      if (v is Map) v.cast<String, dynamic>(),
  ];

  static Map<String, dynamic>? planById(String planId) {
    final v = _items[planId];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  static String? get activeId {
    final v = _store['active_id'];
    return v is String && v.isNotEmpty ? v : null;
  }

  static Future<void> _save() => LocalDb.flushKey('plans');

  // ---------------------------------------------------------------- 模板
  static Map<String, dynamic> templates() {
    final items = OfflineContent.planTemplates;
    return {'items': items, 'total': items.length};
  }

  // ---------------------------------------------------------------- 计划
  /// 新建计划。已有进行中的计划且 `replaceActive=false` 时返回
  /// `{'error':'active_exists'}`（后端等价于 409，界面据此弹「是否替换」）。
  /// 按考试日期把模板的章节顺序压进剩下的周数（P3-12）。
  ///
  /// 模板给的是「四周读完某条线」的推荐节奏，但考试日期是死的：只剩 10 天就得
  /// 10 天读完。排法只有一个原则 —— **顺序不动**（顺序是导读给的先后，改了就是
  /// 乱读），把章节平均分到 `ceil(天数/7)` 周里，余数先给靠前的周。
  static List<List<String>> squeezeWeeks(
    List<List<String>> weeks,
    DateTime start,
    DateTime exam,
  ) {
    final flat = [for (final wk in weeks) ...wk];
    if (flat.isEmpty) return const [];
    final days = exam.difference(start).inDays;
    var total = ((days + 6) ~/ 7).clamp(1, flat.length);
    final base = flat.length ~/ total;
    final extra = flat.length % total;
    final out = <List<String>>[];
    var i = 0;
    for (var w = 0; w < total; w++) {
      final take = base + (w < extra ? 1 : 0);
      out.add(flat.sublist(i, i + take));
      i += take;
    }
    return out;
  }

  static Future<Map<String, dynamic>> create(
    String templateId, {
    String startDate = '',
    bool replaceActive = false,
    String routeId = '',
    String examDate = '',
  }) async {
    await ensure();
    final tpl = OfflineContent.planTemplate(templateId);
    if (tpl == null) {
      return {'error': 'template_not_found', 'detail': '未找到该计划模板'};
    }
    var weeks = [
      for (final wk in (tpl['weeks'] as List? ?? const []))
        [for (final sid in (wk as List)) '$sid'],
    ];
    if (weeks.isEmpty) {
      return {'error': 'template_empty', 'detail': '该模板暂无可排的章节'};
    }
    final start = _isoDate(startDate.isEmpty ? today() : startDate);
    if (start == null) {
      return {'error': 'bad_date', 'detail': '开始日期格式不对'};
    }
    var exam = '';
    if (examDate.isNotEmpty) {
      final e = _isoDate(examDate);
      if (e == null) {
        return {'error': 'bad_date', 'detail': '考试日期格式不对'};
      }
      if (DateTime.parse(e).isBefore(DateTime.parse(start))) {
        return {'error': 'bad_exam_date', 'detail': '考试日期不能早于开始日期'};
      }
      exam = e;
      weeks = squeezeWeeks(weeks, DateTime.parse(start), DateTime.parse(e));
    }
    return _install(
      templateId: '${tpl['id']}',
      title: '${tpl['title'] ?? ''}',
      routeId: '${tpl['route_id'] ?? routeId}',
      start: start,
      exam: exam,
      weeks: weeks,
      replaceActive: replaceActive,
    );
  }

  /// 自定义计划（B8）：用户自己挑著作、勾章节，再按每周几章排周。
  ///
  /// 三条硬口径（与模板排程、D245 同一条线）：
  ///   · **顺序不动**：按传进来的顺序排周，不重排、不按章节号洗牌；
  ///   · **不排空周**：最后一周只放剩下的章节，不会「一周没内容」；
  ///   · **不重复章节**：同一章勾两次只留一次（去重保序）。
  ///
  /// 传了考试日期就按剩余天数压周（`squeezeWeeks`，与模板同一套算法）。
  static Future<Map<String, dynamic>> createCustom({
    required List<String> sectionIds,
    String title = '',
    String routeId = '',
    String startDate = '',
    String examDate = '',
    int perWeek = 5,
    bool replaceActive = false,
  }) async {
    await ensure();
    final seen = <String>{};
    final pickedIds = <String>[];
    for (final raw in sectionIds) {
      final sid = raw.trim();
      if (sid.isEmpty || !seen.add(sid)) continue;
      final meta = OfflineContent.sectionMeta(sid);
      if (meta == null) continue; // 不认识的章节直接忽略，不塞进计划
      if (routeId.isNotEmpty && '${meta['route_id'] ?? ''}' != routeId) continue;
      pickedIds.add(sid);
    }
    if (pickedIds.isEmpty) {
      return {'error': 'empty_sections', 'detail': '还没有勾选章节'};
    }
    final start = _isoDate(startDate.isEmpty ? today() : startDate);
    if (start == null) {
      return {'error': 'bad_date', 'detail': '开始日期格式不对'};
    }
    var exam = '';
    if (examDate.isNotEmpty) {
      final e = _isoDate(examDate);
      if (e == null) {
        return {'error': 'bad_date', 'detail': '考试日期格式不对'};
      }
      if (DateTime.parse(e).isBefore(DateTime.parse(start))) {
        return {'error': 'bad_exam_date', 'detail': '考试日期不能早于开始日期'};
      }
      exam = e;
    }
    final per = perWeek.clamp(1, 14);
    var weeks = <List<String>>[];
    for (var i = 0; i < pickedIds.length; i += per) {
      weeks.add(pickedIds.sublist(
        i,
        i + per > pickedIds.length ? pickedIds.length : i + per,
      ));
    }
    if (exam.isNotEmpty) {
      weeks = squeezeWeeks(weeks, DateTime.parse(start), DateTime.parse(exam));
    }
    final t = title.trim();
    return _install(
      templateId: '',
      title: t.isEmpty ? '自定义计划' : t,
      routeId: routeId.isEmpty ? LocalDb.routeId : routeId,
      start: start,
      exam: exam,
      weeks: weeks,
      replaceActive: replaceActive,
    );
  }

  /// 落库（模板计划与自定义计划共用）。
  static Future<Map<String, dynamic>> _install({
    required String templateId,
    required String title,
    required String routeId,
    required String start,
    required String exam,
    required List<List<String>> weeks,
    bool replaceActive = false,
  }) async {
    final cur = activeId;
    if (cur != null && planById(cur) != null) {
      if (!replaceActive) {
        return {'error': 'active_exists', 'detail': '已有一个进行中的计划，是否替换？'};
      }
      planById(cur)!['status'] = 'paused';
    }
    // 毫秒时间戳 + 自增序：同一毫秒内连建两个计划不会撞 id，
    // 否则「换计划」会把新计划写成旧计划，进度直接串台。
    final base = '${DateTime.now().millisecondsSinceEpoch}_'
        '${templateId.isEmpty ? 'custom' : templateId}';
    var planId = base;
    var seq = 0;
    while (_items.containsKey(planId)) {
      seq++;
      planId = '$base-$seq';
    }
    final plan = <String, dynamic>{
      'plan_id': planId,
      'template_id': templateId,
      'title': title,
      'route_id': routeId,
      'start_date': start,
      'exam_date': exam,
      'weeks': weeks,
      'completed_sections': <String>[],
      'check_ins': <dynamic>[],
      'status': 'active',
      'created_at': DateTime.now().millisecondsSinceEpoch,
    };
    _items[planId] = plan;
    _store['active_id'] = planId;
    await _save();
    return {'plan': plan};
  }

  static String? _isoDate(String raw) {
    final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final dt = DateTime(y, mo, d);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return '$y-${_two(mo)}-${_two(d)}';
  }

  /// 第几周：按开始日期每 7 天一周，超出总周数就停在最后一周（不报错）。
  static int weekOf(Map<String, dynamic> plan, String day) {
    final weeks = (plan['weeks'] as List?) ?? const [];
    final total = weeks.isEmpty ? 1 : weeks.length;
    final start = _isoDate('${plan['start_date'] ?? ''}');
    final cur = _isoDate(day);
    if (start == null || cur == null) return 1;
    final s = DateTime.parse(start);
    final c = DateTime.parse(cur);
    final idx = c.difference(s).inDays ~/ 7 + 1;
    return math.max(1, math.min(total, idx));
  }

  static List<Map<String, dynamic>> weekSections(
    Map<String, dynamic> plan,
    int week,
  ) {
    final weeks = (plan['weeks'] as List?) ?? const [];
    if (week < 1 || week > weeks.length) return const [];
    final done = {
      for (final s in (plan['completed_sections'] as List? ?? const [])) '$s',
    };
    final out = <Map<String, dynamic>>[];
    for (final sid0 in (weeks[week - 1] as List)) {
      final sid = '$sid0';
      final meta = OfflineContent.sectionMeta(sid);
      out.add({
        'section_id': sid,
        'title': '${meta?['title'] ?? ''}',
        'work': '${meta?['work'] ?? ''}',
        'work_short': '${meta?['work_short'] ?? ''}',
        'done': done.contains(sid),
      });
    }
    return out;
  }

  static void _fillStreak(Map<String, dynamic> progress, String routeId) {
    // SC-09：连续天数只认 motivation 的那个数，不在这里再算一遍。
    try {
      final m = LocalInsight.motivation(
        routeId.isEmpty ? LocalDb.routeId : routeId,
      );
      progress['streak_days'] = (m['streak_days'] as num?)?.toInt() ?? 0;
      progress['review_due_count'] = (m['due_count'] as num?)?.toInt() ?? 0;
    } catch (_) {
      progress['streak_days'] = 0;
      progress['review_due_count'] = 0;
    }
  }

  /// 当前计划 + 进度。没有计划时 `plan`/`progress` 均为 null（界面显示引导）。
  static Map<String, dynamic> current() {
    final day = today();
    var plan = activeId == null ? null : planById(activeId!);
    if (plan == null) {
      final candidates = _plans()
          .where((p) => p['status'] != 'abandoned')
          .toList();
      plan = candidates.isEmpty ? null : candidates.last;
    }
    if (plan == null) {
      return {'plan': null, 'progress': null, 'week_sections': const []};
    }
    final week = weekOf(plan, day);
    final checkIns = (plan['check_ins'] as List?) ?? const [];
    final checked = checkIns.any((c) => c is Map && '${c['date']}' == day);
    final weeks = (plan['weeks'] as List?) ?? const [];
    final done = {
      for (final s in (plan['completed_sections'] as List? ?? const [])) '$s',
    };
    final allIds = [
      for (final wk in weeks)
        for (final sid in (wk as List)) '$sid',
    ];
    final weekIds = week >= 1 && week <= weeks.length
        ? [for (final sid in (weeks[week - 1] as List)) '$sid']
        : const <String>[];
    final progress = <String, dynamic>{
      'overall_done': allIds.where(done.contains).length,
      'overall_total': allIds.length,
      'week_done': weekIds.where(done.contains).length,
      'week_total': weekIds.length,
      'weeks_left': math.max(0, weeks.length - week),
      'checked_in_today': checked,
    };
    _fillStreak(progress, '${plan['route_id'] ?? ''}');
    return {
      'plan': plan,
      'progress': progress,
      'week_sections': weekSections(plan, week),
      'day': day,
      'week': week,
    };
  }

  static List<Map<String, dynamic>> allPlans() {
    final rows = _plans()
      ..sort(
        (a, b) => ((b['created_at'] as num?)?.toInt() ?? 0).compareTo(
          (a['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
    return rows;
  }

  /// 打卡。同一天重复调用是幂等的（`already_checked_in=true`，天数不变）。
  static Future<Map<String, dynamic>> checkIn(
    String planId, {
    String day = '',
  }) async {
    await ensure();
    final plan = planById(planId);
    if (plan == null) {
      return {'error': 'plan_not_found', 'detail': '未找到该计划'};
    }
    if (plan['status'] == 'abandoned') {
      return {'error': 'plan_abandoned', 'detail': '该计划已放弃，不能再打卡'};
    }
    final d = _isoDate(day.isEmpty ? today() : day);
    if (d == null) return {'error': 'bad_date', 'detail': '日期格式不对'};
    final checkIns = plan.putIfAbsent('check_ins', () => <dynamic>[]) as List;
    final already = checkIns.any((c) => c is Map && '${c['date']}' == d);
    var streak = 0;
    try {
      final m = LocalInsight.motivation(
        '${plan['route_id'] ?? LocalDb.routeId}',
      );
      streak = (m['streak_days'] as num?)?.toInt() ?? 0;
    } catch (_) {
      streak = 0;
    }
    if (!already) {
      checkIns.add({
        'date': d,
        'ts': DateTime.now().millisecondsSinceEpoch,
        'streak_at_check_in': math.max(1, streak),
      });
      await _save();
    }
    return {
      'ok': true,
      'already_checked_in': already,
      'streak_days': streak,
      'plan': plan,
    };
  }

  /// 章节完成（由章节测验通过自动驱动，也可在计划页手动勾）。
  /// 全部完成时自动转 completed；重复调用幂等。
  static Future<Map<String, dynamic>> sectionDone(
    String planId,
    String sectionId,
  ) async {
    await ensure();
    final plan = planById(planId);
    if (plan == null) {
      return {'error': 'plan_not_found', 'detail': '未找到该计划'};
    }
    final weeks = (plan['weeks'] as List?) ?? const [];
    final valid = {
      for (final wk in weeks)
        for (final sid in (wk as List)) '$sid',
    };
    if (!valid.contains(sectionId)) {
      return {'error': 'section_not_in_plan', 'detail': '该章节不在这个计划里'};
    }
    final done =
        (plan.putIfAbsent('completed_sections', () => <dynamic>[]) as List);
    if (!done.any((s) => '$s' == sectionId)) {
      done.add(sectionId);
      if (done.length >= valid.length && plan['status'] == 'active') {
        plan['status'] = 'completed';
        plan['completed_at'] = DateTime.now().millisecondsSinceEpoch;
        if (activeId == planId) _store.remove('active_id');
      }
      await _save();
    }
    final week = weekOf(plan, today());
    return {
      'ok': true,
      'plan': plan,
      'week': week,
      'week_sections': weekSections(plan, week),
    };
  }

  /// 暂停 / 恢复 / 放弃。`abandoned` 是终态，之后再改会返回错误。
  static Future<Map<String, dynamic>> setStatus(
    String planId,
    String status,
  ) async {
    await ensure();
    final plan = planById(planId);
    if (plan == null) {
      return {'error': 'plan_not_found', 'detail': '未找到该计划'};
    }
    if (!validStatus.contains(status)) {
      return {'error': 'bad_status', 'detail': '不认识的状态'};
    }
    if (plan['status'] == 'abandoned') {
      return {'error': 'plan_abandoned', 'detail': '已放弃的计划不能再改动'};
    }
    final curActive = activeId;
    if (status == 'active' && curActive != null && curActive != planId) {
      final other = planById(curActive);
      if (other != null && other['status'] == 'active') {
        other['status'] = 'paused';
      }
    }
    plan['status'] = status;
    if (status == 'active') {
      _store['active_id'] = planId;
    } else if (status == 'abandoned') {
      plan['abandoned_at'] = DateTime.now().millisecondsSinceEpoch;
      if (curActive == planId) _store.remove('active_id');
    } else if (status == 'completed') {
      plan['completed_at'] = DateTime.now().millisecondsSinceEpoch;
      if (curActive == planId) _store.remove('active_id');
    }
    await _save();
    return {'ok': true, 'plan': plan};
  }

  /// 完成一章时由测验提交链路调用：当前有 active 计划且包含该章 → 标记完成。
  /// 没有计划时**静默无操作**（功能是可选引导，不能反过来阻塞测验）。
  static Future<void> onSectionPassed(String sectionId) async {
    _store;
    final pid = activeId;
    if (pid == null) return;
    final plan = planById(pid);
    if (plan == null || plan['status'] != 'active') return;
    final valid = {
      for (final wk in (plan['weeks'] as List? ?? const []))
        for (final sid in (wk as List)) '$sid',
    };
    if (!valid.contains(sectionId)) return;
    await sectionDone(pid, sectionId);
  }
}
