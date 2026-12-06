// 间隔复习 API 封装（P1-① D8）
import '../models/learning_models.dart';
import 'api_client.dart';
import 'api_config.dart';

class ReviewApi {
  /// [fresh] 为 true 时跳过 GET 短缓存（30s）。到期队列是「此刻该复习什么」，
  /// 读旧缓存会让刚复习完或刚播种的记录照样出现在队列里。
  Future<List<ReviewItem>> due({String routeId = 'route_A', String userId = kDemoUserId, bool fresh = false}) async {
    final j = await ApiClient.get('/api/review/due',
        query: {'route_id': routeId, 'user_id': userId}, fresh: fresh);
    return ((j['due'] as List?) ?? const [])
        .map((e) => ReviewItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> submit({
    required String nodeId,
    double correctRatio = 1.0,
    String routeId = 'route_A',
    String userId = kDemoUserId,
  }) async {
    return ApiClient.post('/api/review/submit', {
      'user_id': userId,
      'route_id': routeId,
      'node_id': nodeId,
      'correct_ratio': correctRatio,
    });
  }

  /// 交错复习队列（P2-⑤）
  /// [fresh] 同 [due]：今日页与首页汇总都要「此刻」的数，不吃 30s 缓存。
  Future<List<ReviewItem>> interleaved({String routeId = 'route_A', String userId = kDemoUserId, int n = 8, bool fresh = false}) async {
    final j = await ApiClient.get('/api/review/interleaved',
        query: {'route_id': routeId, 'user_id': userId, 'n': '$n'}, fresh: fresh);
    return ((j['items'] as List?) ?? const [])
        .map((e) => ReviewItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// FSRS 参数拟合建议（D15）
  Future<Map<String, dynamic>> fit({String? routeId, String userId = kDemoUserId}) async {
    return ApiClient.get('/api/review/fit',
        query: {'user_id': userId, 'route_id': ?routeId});
  }
}
