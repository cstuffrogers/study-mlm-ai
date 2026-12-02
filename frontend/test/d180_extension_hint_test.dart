import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/utils/extension_hint.dart';

// D180：延伸阅读卡片两处纯计算。
// 之前「阅读原文」直接开整本《资本论》第一卷（1221 段 / 35.9 万字），
// 卡片上不写尺寸，读者会以为要通读；21 条的章节还会把页面撑成一面墙。
void main() {
  group('原文规模提示', () {
    test('万字级按一位小数写', () {
      expect(extensionSizeHint(1221, 359237),
          contains('本馆原文共 1221 段（约 35.9 万字）'));
    });

    test('不满一万字按千字写，不出现 0.6 万字这种', () {
      expect(extensionSizeHint(12, 6300), contains('（约 6 千字）'));
      expect(extensionSizeHint(3, 980), contains('（约 1 千字）'));
    });

    test('一定说明「只需读其中一部分」和怎么定位', () {
      final s = extensionSizeHint(446, 120000);
      expect(s, contains('只需读其中一部分'));
      expect(s, contains('按小标题往后翻'));
      expect(s, isNot(contains('搜索')));
    });

    test('段落数与字数对不上时以传入值为准，不瞎算', () {
      expect(extensionSizeHint(0, 0), contains('0 段'));
    });
  });

  group('默认折叠', () {
    test('8 条以内全显示，不出现展开按钮', () {
      expect(extensionVisibleCount(0, false), 0);
      expect(extensionVisibleCount(8, false), 8);
      expect(extensionVisibleCount(8, false) < 8, isFalse);
    });

    test('超过 8 条先给 8 条，其余交给展开', () {
      expect(extensionVisibleCount(21, false), 8);
      expect(extensionVisibleCount(21, false) < 21, isTrue);
    });

    test('展开后全给', () {
      expect(extensionVisibleCount(21, true), 21);
    });

    test('门槛可配（头部章节用同一套逻辑）', () {
      expect(extensionVisibleCount(5, false, limit: 3), 3);
      expect(extensionVisibleCount(3, false, limit: 3), 3);
    });
  });

  // 离线资源门禁：卡片上的两处新信息必须真的导出到本机包里，
  // 否则单机模式下「阅读原文」还是开整本、第二部著作还是没有入口。
  group('离线包（assets/offline）', () {
    Map<String, dynamic> section(String sid) {
      final f = File('assets/offline/sections/$sid.json');
      expect(f.existsSync(), isTrue,
          reason: '先跑 scripts/export_offline_assets.py');
      return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    }

    test('每条延伸阅读都带原文规模字段', () {
      for (final sid in ['sec_A_08', 'sec_C_04', 'sec_B_01']) {
        for (final e in section(sid)['extensions'] as List) {
          final m = e as Map;
          expect(m.containsKey('local_work_chunks'), isTrue, reason: sid);
          expect(m.containsKey('local_work_chars'), isTrue, reason: sid);
          expect(m.containsKey('has_local_text'), isTrue, reason: sid);
        }
      }
    });

    test('《资本论》第一卷条目必须报出 1221 段（否则提示不会出现）', () {
      final ext = (section('sec_A_08')['extensions'] as List).cast<Map>();
      final cap = ext.firstWhere(
          (e) => '${e['local_work']}' == '资本论（第一卷节选）');
      expect(cap['local_work_chunks'], 1221);
      expect(cap['local_work_chunks'] as int >= kBigWorkChunks, isTrue);
    });

    test('sec_A_03 带着《矛盾论》入口，且分片是《矛盾论》的第一段', () {
      final chapter = section('sec_A_03')['source_links']['chapter'] as Map;
      final extra = (chapter['extra'] as List).cast<Map>();
      expect(extra, hasLength(1));
      expect(extra.first['work'], '矛盾论');
      expect(extra.first['first_chunk_id'], 'CH-MDL-001');
      expect(extra.first['chunk_count'], greaterThan(0));
    });

    test('本章原文范围（D179）不会被这次改动弄丢', () {
      final a00 = section('sec_A_00')['source_links']['chapter'] as Map;
      expect(a00['scope'], isNotNull);
      expect(a00['scope']['chunk_count'], 86);
    });
  });
}
