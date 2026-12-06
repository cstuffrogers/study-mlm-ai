// 「明天再考我」的本机队列（A4）
//
// 错题本以前只有「重练」一个动作，而且是**立刻**再练：刚看完解析就重做，
// 记的是短时记忆，第二天照样错。这里补上中间那一步——把题先挂到今天之外，
// 明天（或用户指定的某天之后）再出现在「今日复习」和错题本顶部。
//
// 存在 `LocalDb.settings['retry_queue']` 里而不是新开存储键：
//   · 设置文档本来就在备份/恢复范围内（`LocalStoreKeys.docs`），队列跟着走；
//   · 新增独立文档键要连迁移、体检、备份三条链路一起改，收益不抵风险。
// 因此这里是**设置里的一个普通字段**，不是「第八份文档」。
import 'local_db.dart';

class LocalRetryQueue {
  LocalRetryQueue._();

  static const String key = 'retry_queue';

  /// 队列上限：错题本是「最近 60 条」，队列没必要更长；超了丢最早的。
  static const int maxItems = 200;

  /// 默认「明天再考我」= 明天（+1 天）到期。
  static const int defaultDeferDays = 1;

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String dayKey(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// 队列原始行（最新加入的在后）。
  static List<Map<String, dynamic>> rows() {
    final raw = LocalDb.settings[key];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  /// 把一道错题挂到 [deferDays] 天后再考（1 = 明天）。
  ///
  /// 同一题重复添加只更新到期日（不叠成两条）。返回整队列，方便界面就地刷新。
  static Future<Map<String, dynamic>> add(
    String itemId, {
    String sectionId = '',
    String routeId = '',
    int deferDays = defaultDeferDays,
    DateTime? now,
  }) async {
    final id = itemId.trim();
    if (id.isEmpty) {
      return {'error': 'empty_item', 'items': const [], 'count': 0};
    }
    await LocalDb.ensure();
    final at = now ?? DateTime.now();
    final due = _dayOf(at).add(Duration(days: deferDays.clamp(0, 60)));
    final list = rows().where((r) => '${r['item_id'] ?? ''}' != id).toList()
      ..add({
        'item_id': id,
        'section_id': sectionId,
        'route_id':
            routeId.isEmpty ? LocalDb.routeId : routeId,
        'due_date': dayKey(due),
        'added_at': at.toIso8601String(),
      });
    while (list.length > maxItems) {
      list.removeAt(0);
    }
    LocalDb.settings[key] = list;
    await LocalDb.flushKey('settings');
    return {'items': list, 'count': list.length};
  }

  /// 今天该考的题（`due_date <= today`，含逾期）。
  static Map<String, dynamic> due({String routeId = '', DateTime? now}) {
    final at = _dayOf(now ?? DateTime.now());
    final today = dayKey(at);
    final out = <Map<String, dynamic>>[];
    for (final r in rows()) {
      final rid = '${r['route_id'] ?? ''}';
      if (routeId.isNotEmpty && rid.isNotEmpty && rid != routeId) continue;
      final d = '${r['due_date'] ?? ''}';
      if (d.isEmpty || d.compareTo(today) > 0) continue;
      final parsed = DateTime.tryParse(d);
      out.add({
        ...r,
        'overdue_days': parsed == null
            ? 0
            : at.difference(_dayOf(parsed)).inDays.clamp(0, 999),
      });
    }
    out.sort((a, b) {
      final c = '${a['due_date']}'.compareTo('${b['due_date']}');
      return c != 0 ? c : '${a['item_id']}'.compareTo('${b['item_id']}');
    });
    return {'items': out, 'count': out.length, 'date': today};
  }

  static Future<Map<String, dynamic>> remove(String itemId) async {
    final id = itemId.trim();
    final list = rows().where((r) => '${r['item_id'] ?? ''}' != id).toList();
    LocalDb.settings[key] = list;
    await LocalDb.flushKey('settings');
    return {'items': list, 'count': list.length};
  }

  /// 练完之后把这几道题从队列里摘掉（一道题只挂一次）。
  static Future<Map<String, dynamic>> removeAll(Iterable<String> itemIds) async {
    final gone = itemIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (gone.isEmpty) return {'items': rows(), 'count': rows().length};
    final list =
        rows().where((r) => !gone.contains('${r['item_id'] ?? ''}')).toList();
    LocalDb.settings[key] = list;
    await LocalDb.flushKey('settings');
    return {'items': list, 'count': list.length};
  }

  static Future<void> clear() async {
    LocalDb.settings[key] = <dynamic>[];
    await LocalDb.flushKey('settings');
  }
}
