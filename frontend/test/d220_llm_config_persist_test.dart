// D220：AI 配置「更新之后又要重填一遍」的回归门禁。
//
// 背景：用户反馈升级装包后大模型 API 配置得重新填。链路查下来，配置确实只写
// 本机（SharedPreferences），落盘前有几条会**静默丢数据**的缝：
//   · 设置文档（一份大 JSON）被半截写坏 → 里面只剩残缺配置或整份消失；
//   · 本机存储拿不到时（空间满 / 被系统拦）LocalDb 退化成纯内存，
//     界面照样显示「已保存」，重启就没了——这才是「没保存下来」最像的原因。
//
// 这里不放源码字符串断言，全部按**行为**验证：
//   1. 保存 → 重启（模拟覆盖安装）→ 密钥还在，不用重填；
//   2. 设置文档丢了密钥 → 启动即从独立副本补回，并写回主存储；
//   3. 设置文档整份读坏 → 启动即自愈，「本机数据」统计也立刻看得到密钥；
//   4. 用户主动清空 → 重启后不会被副本复活；
//   5. 本机存储不可用 → 保存结果如实回报 persisted=false，页面当场说明。
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/offline/offline_content.dart';
import 'package:marxism_reader/screens/llm_config_screen.dart';
import 'package:marxism_reader/services/llm_config_store.dart';

const String _key = 'sk-d220-abcdef123456';

const Map<String, dynamic> _form = {
  'api_key': _key,
  'base_url': 'https://api.deepseek.com/v1',
  'model': 'deepseek-chat',
};

/// 落盘形态（store 自己那套键名）
const Map<String, dynamic> _stored = {
  'LLM_API_KEY': _key,
  'LLM_BASE_URL': 'https://api.deepseek.com/v1',
  'LLM_MODEL': 'deepseek-chat',
};

/// 模拟「退出进程 → 装上新包 → 再启动」：内存全丢，只剩磁盘上的数据。
Future<void> _restartApp() async {
  LocalDb.reloadForTest();
  await LocalDb.ensure();
  await DataCompat.run();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // 元数据先读好（真文件 IO 要在 testWidgets 之外完成，否则页面加载链
    // 会卡在 rootBundle 上，pump 推不动）。
    await OfflineContent.ensureMeta();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    LocalDb.settings.clear();
    await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, null);
    LlmConfigStore.restoredFromShadow = false;
  });

  test('保存后重启（模拟覆盖安装升级）不需要重填密钥', () async {
    final saved = await LlmConfigStore.save(_form);
    expect(saved['configured'], true);

    await _restartApp();

    final cfg = LlmConfigStore.load();
    expect(cfg.enabled, true, reason: '重启后密钥/端点/模型都得还在');
    expect(cfg.apiKey, _key);
    expect(cfg.model, 'deepseek-chat');
    expect(LlmConfigStore.status()['configured'], true);
    expect(LlmConfigStore.restoredFromShadow, false,
        reason: '主存储完好时不该走「自愈」分支');
  });

  test('设置文档只剩残缺配置（少了密钥），启动时从副本补回并写回主存储', () async {
    await LlmConfigStore.save(_form);

    // 模拟：主存储里的 llm_config 被不含密钥的备份/半截写入覆盖
    LocalDb.settings.clear();
    LocalDb.settings['llm_config'] = {
      'LLM_BASE_URL': 'https://api.deepseek.com/v1',
      'LLM_MODEL': 'deepseek-chat',
    };
    await LocalDb.flushKey('settings');

    await _restartApp();

    final cfg = LlmConfigStore.load();
    expect(cfg.enabled, true, reason: '密钥不该因为主存储残缺就丢');
    expect(cfg.apiKey, _key);
    final written = (LocalDb.settings['llm_config'] as Map)['LLM_API_KEY'];
    expect(written, _key, reason: '自愈后要写回主存储，导出与统计才看得到密钥');
  });

  test('设置文档整份读坏，启动即自愈，本机数据统计也立刻看得到密钥', () async {
    SharedPreferences.setMockInitialValues({
      'off_settings': '{"route_id": "route_A", ', // 截断的坏 JSON
      'off_llm_config_shadow': jsonEncode(_stored),
    });
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    await DataCompat.run();

    expect(LocalDb.corruptedOnLoad, contains('off_settings'));
    expect(LlmConfigStore.load().apiKey, _key);
    // 启动阶段就修好主存储：不依赖用户先打开配置页
    final stats = await DataCompat.stats();
    expect(stats['llm_configured'], 1);
  });

  test('用户主动清空密钥，重启后不会被副本复活', () async {
    await LlmConfigStore.save(_form);
    await LlmConfigStore.clear();

    await _restartApp();

    expect(LocalDb.extra(LocalStoreKeys.llmConfigShadow), isNull);
    expect(LlmConfigStore.load().enabled, false);
    expect(LlmConfigStore.status()['configured'], false);
  });

  test('本机存储不可用时不谎报已保存', () async {
    LocalDb.simulateMemoryOnlyForTest();
    expect(LocalDb.persistent, false);

    final saved = await LlmConfigStore.save(_form);
    expect(saved['persisted'], false, reason: '存不下来就要如实回报');

    // 也确实没存下来：重启后回到未配置（页面会据此提前警告用户）
    await _restartApp();
    expect(LlmConfigStore.load().enabled, false);
  });

  testWidgets('本机存储不可用时，配置页当场说明而不是显示「已保存」', (tester) async {
    LocalDb.simulateMemoryOnlyForTest();

    await tester.pumpWidget(const MaterialApp(home: LlmConfigScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('重启应用后会丢'), findsOneWidget);
    expect(find.text('已保存，下一次提问即走在线大模型'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
