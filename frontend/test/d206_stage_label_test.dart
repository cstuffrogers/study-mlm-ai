import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// D206 门禁：路线页的阶段表头不能只显示「阶段 0」这样的裸数字。
///
/// 实报：公共地基三章（sec_A_00 / sec_A_01 / sec_A_02）的 stage_no 是 0，
/// 切到路线 B 时页面先出「阶段 0」再出「阶段 1」，读者不知道 0 是什么；
/// 后端一直返回 stage_label（0 革命前 · 理论奠基 / 1 革命中 · 组织革命 /
/// 2 建国 · 建设社会主义），前端没接。这里把「解析 + 渲染」两处都钉住。
void main() {
  final model = File('lib/models/learning_models.dart').readAsStringSync();
  final routeMap = File('lib/screens/route_map.dart').readAsStringSync();

  test('RouteSection 解析后端的 stage_label', () {
    expect(model.contains('final String stageLabel;'), isTrue,
        reason: 'RouteSection 少了 stageLabel 字段');
    expect(model.contains("stageLabel: (j['stage_label'] as String?) ?? ''"), isTrue,
        reason: '没有从 JSON 读 stage_label（离线资产 meta.json 里就有）');
    expect(model.contains("this.stageLabel = ''"), isTrue,
        reason: 'stageLabel 必须有缺省值，否则所有构造点都要改');
  });

  test('阶段表头显示阶段名，而不是裸数字', () {
    expect(routeMap.contains('s.stageLabel'), isTrue,
        reason: '阶段表头还在渲染裸数字（阶段 0 / 阶段 1 两个表头看不出区别）');
    expect(
      routeMap.contains("'阶段 \${s.stageNo} · \${s.stageLabel}'"),
      isTrue,
      reason: '表头文案应为「阶段 N · 阶段名」',
    );
    // 缺 label 时（旧资产）仍要能显示数字，不能崩也不能空
    expect(routeMap.contains("'阶段 \${s.stageNo}'"), isTrue,
        reason: 'stageLabel 为空时要退回「阶段 N」');
  });

  test('后端与离线资产都提供 stage_label', () {
    final meta = File('assets/offline/meta.json').readAsStringSync();
    expect(meta.contains('"stage_labels"'), isTrue,
        reason: '离线资产缺 stage_labels 映射');
    expect(meta.contains('"stage_label"'), isTrue,
        reason: '离线资产的分章条目缺 stage_label');
  });
}
