// D196 门禁：重置的边界、统计的去重、文案与实现的一致。
//
// 三件事都属「用户自己数一下就能验证」的事实：
//  ① 点「重置学习进度」之后，大模型 API 配置必须还在 —— 从前这里调的是
//     resetAll()，连 settings 一起清，用户"重置进度"后 AI 就哑了，还得重填密钥。
//  ② 「本机数据」页的「读过的原著」必须按书去重 —— 同一部书既有整本记录
//     又有多个「本章范围」记录时，按键计数会把一本书记成两三本。
//  ③ 隐私说明里列的网络请求，必须与实际发出的请求一致（含下载安装包、网页版朗读）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/backup_reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _read(String rel) => File(rel).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalDb.reloadForTest();
  });

  test('重置学习进度保留设置与密钥', () async {
    await LocalDb.ensure();
    LocalDb.settings['llm_config'] = {
      'LLM_API_KEY': 'sk-test',
      'LLM_BASE_URL': 'https://example.invalid/v1',
    };
    LocalDb.settings['current_route'] = 'route_B';
    LocalDb.mastery['route_A'] = {
      'n1': {'score': 0.5},
    };
    LocalDb.attempts.add({'node_id': 'n1', 'correct': true});
    LocalDb.badges['b1'] = {'badge_id': 'b1'};
    LocalDb.signals.add({'kind': 'chat'});
    await LocalDb.flush();

    await LocalDb.resetLearning();

    // 设置类必须原样保留（路线 + API 配置）
    final cfg = LocalDb.settings['llm_config'] as Map?;
    expect(cfg?['LLM_API_KEY'], 'sk-test');
    expect(LocalDb.settings['current_route'], 'route_B');
    // 学习域必须清空（勋章跟着掌握度走，掌握度归零后旧勋章不成立）
    expect(LocalDb.mastery, isEmpty);
    expect(LocalDb.attempts, isEmpty);
    expect(LocalDb.tests, isEmpty);
    expect(LocalDb.signals, isEmpty);
    expect(LocalDb.badges, isEmpty);
  });

  test('读过的原著按著作名去重', () async {
    SharedPreferences.setMockInitialValues({
      'reader_资本论_last': 5,
      'reader_资本论@sec_A_08_last': 3,
      'reader_资本论_fs': 18, // 字号不是阅读记录，不该计数
      'reader_剩余价值理论_last': 2,
    });
    LocalDb.reloadForTest();
    await LocalDb.ensure();

    final stats = await DataCompat.stats();
    expect(stats['read_works'], 2,
        reason: '同一部书有整本 + 本章范围两份记录，应算 1 部');
    // 键名契约没变，还原著作名要能剥掉 @范围 尾巴
    expect(LocalStoreKeys.readerWorkOf('reader_资本论@sec_A_08_last'), '资本论');
  });

  test('重置入口调的是 resetLearning，且弹窗把清除范围说全', () {
    final src = _read('lib/screens/analytics_dashboard.dart');
    final block = src.split('Future<void> _resetProgress()')[1].split('Widget _fitCard()')[0];
    expect(block.contains('LocalDb.resetLearning()'), isTrue);
    expect(block.contains('LocalDb.resetAll()'), isFalse,
        reason: 'resetAll 会连 settings（含大模型 API 配置）一起清，重置进度不该用它');
    // 弹窗必须交代会被清的（勋章）和不会被清的（笔记/设置/密钥）
    expect(block.contains('勋章'), isTrue);
    expect(block.contains('大模型 API 配置'), isTrue);
    expect(block.contains('阅读笔记'), isTrue);
  });

  test('隐私说明列出的网络请求与实际一致', () {
    final legal = _read('lib/screens/legal_screen.dart');
    // 应用内更新会下载安装包，不只是「查一次版本号」
    expect(legal.contains('下载安装包'), isTrue);
    // 网页版朗读会请求部署它的那台服务（D203 起改写为「部署这个网页的那台服务」）
    expect(legal.contains('部署这个网页的那台服务'), isTrue);
    expect(legal.contains('除这两类之外不产生任何网络请求'), isFalse,
        reason: '这句话把网页版朗读排除在外，是假承诺');
  });

  test('从未备份过的用户也能收到备份提醒', () async {
    // 契约：null（从未备份）算过期
    expect(BackupReminder.overdue(null), isTrue);
    expect(BackupReminder.overdue(DateTime.now().millisecondsSinceEpoch), isFalse);

    final src = _read('lib/screens/home_screen.dart');
    final banner = src.split('_BackupReminderBanner(')[0];
    expect(banner.contains('_backupTsLoaded'), isTrue,
        reason: '初始 null（还没读出）与读出来是 null（从未备份）必须分开');
    expect(banner.contains('_hasBackupWorthyData'), isTrue,
        reason: '一条数据都没有时不催备份');
    expect(banner.contains('_lastBackupTs != null'), isFalse,
        reason: '这个判据会把「从未备份」一并排掉，新用户永远看不到提醒');
  });

  test('缓存清理的说法与实现一致', () {
    final sweep = _read('lib/services/cache_sweep.dart');
    final ui = _read('lib/screens/tts_settings_screen.dart');
    // 说明里承诺「只删音频、只删超过一小时的」，实现必须是这两条
    expect(sweep.contains("const Duration(hours: 1)"), isTrue);
    for (final ext in ['.mp3', '.wav', '.m4a', '.aac', '.ogg']) {
      expect(sweep.contains(ext), isTrue, reason: '只删音频的说法要求 $ext 在白名单里');
    }
    expect(sweep.contains('st.modified.isAfter(cutoff)'), isTrue,
        reason: '只删一小时没动过的');
    expect(ui.contains('只删超过一小时的'), isTrue);
    expect(ui.contains('只删音频'), isTrue);
  });
}
