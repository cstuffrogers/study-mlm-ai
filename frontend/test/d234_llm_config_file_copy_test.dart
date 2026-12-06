// D234：AI 配置的「第三份副本」（独立文件）回归门禁。
//
// 背景：v1.6.4 之后用户仍报「更新应用后 AI 配置又丢了」。前两份副本
// （设置大文档里的 llm_config、独立小键 off_llm_config_shadow）都住在
// SharedPreferences 这同一个存储后端里 —— 它整体出问题时两份会一起没。
// 所以把配置再落一份到**独立文件**（App 支持目录下的 llm_config.json）：
//   · 保存时三处一起写；清空时三处一起清（不许「清完又被副本复活」）；
//   · 启动时主存储 → 独立小键 → 文件副本，逐级往下救，救回来即写回上两层；
//   · 文件副本只是兜底，读不到/写不进（没有目录、磁盘满）一律忽略，
//     绝不因为副本坏掉就让配置页打不开。
//
// 全部按行为验证，不 grep 源码字符串。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:marxism_reader/offline/data_compat.dart';
import 'package:marxism_reader/offline/local_db.dart';
import 'package:marxism_reader/offline/local_store_keys.dart';
import 'package:marxism_reader/services/llm_config_store.dart';

const String _key = 'sk-d234-abcdef123456';

const Map<String, dynamic> _form = {
  'api_key': _key,
  'base_url': 'https://api.deepseek.com/v1',
  'model': 'deepseek-chat',
};

late Directory _tmp;

/// 模拟「退出进程 → 再启动」：内存全丢，只剩磁盘上的数据。
Future<void> _restartApp() async {
  LocalDb.reloadForTest();
  // 这两个是「本次进程内是否自愈过」的标记，换进程当然要归零。
  LlmConfigStore.restoredFromShadow = false;
  LlmConfigStore.restoredFromFileCopy = false;
  await LocalDb.ensure();
  await DataCompat.run();
}

/// 模拟「应用被卸载重装 / 本机数据被系统清理」：连 SharedPreferences 也清空。
Future<void> _wipeSharedPrefs() async {
  SharedPreferences.setMockInitialValues({});
  LocalDb.reloadForTest();
  await LocalDb.ensure();
  await DataCompat.run();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    _tmp = await Directory.systemTemp.createTemp('llmcfg_');
    LlmConfigStore.debugDirOverride = _tmp;
    SharedPreferences.setMockInitialValues({});
    LocalDb.reloadForTest();
    await LocalDb.ensure();
    LocalDb.settings.clear();
    await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, null);
    LlmConfigStore.restoredFromShadow = false;
    LlmConfigStore.restoredFromFileCopy = false;
  });

  tearDown(() async {
    LlmConfigStore.debugDirOverride = null;
    LlmConfigStore.restoredFromShadow = false;
    LlmConfigStore.restoredFromFileCopy = false;
    if (await _tmp.exists()) await _tmp.delete(recursive: true);
  });

  test('保存后文件副本落盘；连 SharedPreferences 一起被清，启动也能救回来', () async {
    await LlmConfigStore.save(_form);
    final backup = File('${_tmp.path}${Platform.pathSeparator}llm_config.json');
    expect(await backup.exists(), true, reason: '保存时应当落一份到独立文件');
    expect(await backup.readAsString(), contains(_key));

    // 两份 SharedPreferences 里的副本一起消失（存储后端整体出问题）
    await _wipeSharedPrefs();
    expect(LlmConfigStore.restoredFromFileCopy, true,
        reason: '只有从文件副本救回来才置这个标记');
    final cfg = LlmConfigStore.load();
    expect(cfg.enabled, true, reason: '文件副本救回来后应当直接可用');
    expect(cfg.apiKey, _key);
    // 救回来要写回上一层：导出/统计与独立小键都看得到，用户打开配置页也不会再看到空
    expect((LocalDb.settings['llm_config'] as Map)['LLM_API_KEY'], _key);
    expect(LocalDb.extra(LocalStoreKeys.llmConfigShadow), contains(_key));

    // 第二次启动不再重复「自愈」（幂等）
    await _restartApp();
    expect(LlmConfigStore.restoredFromFileCopy, false);
    expect(LlmConfigStore.load().apiKey, _key);
  });

  test('主存储与小键都只剩残缺配置（没密钥）时，从文件副本补回密钥', () async {
    await LlmConfigStore.save(_form);

    // 模拟：备份恢复/半截写入把两份 SharedPreferences 都写成了「不含密钥」的配置
    const partial = {
      'LLM_BASE_URL': 'https://api.deepseek.com/v1',
      'LLM_MODEL': 'deepseek-chat',
    };
    LocalDb.settings['llm_config'] = Map<String, dynamic>.from(partial);
    await LocalDb.flushKey('settings');
    await LocalDb.setExtra(LocalStoreKeys.llmConfigShadow, '{'
        '"LLM_BASE_URL":"https://api.deepseek.com/v1",'
        '"LLM_MODEL":"deepseek-chat"}');

    await _restartApp();
    expect(LlmConfigStore.restoredFromFileCopy, true);
    final cfg = LlmConfigStore.load();
    expect(cfg.enabled, true);
    expect(cfg.apiKey, _key);
    expect(cfg.model, 'deepseek-chat', reason: '端点与模型不该被换掉');
  });

  test('用户主动清空密钥后，重启不会被文件副本复活', () async {
    await LlmConfigStore.save(_form);
    await LlmConfigStore.clear();

    final backup = File('${_tmp.path}${Platform.pathSeparator}llm_config.json');
    expect(await backup.exists(), false, reason: '清空时三份副本要一起清掉');

    await _restartApp();
    expect(LlmConfigStore.restoredFromFileCopy, false);
    expect(LlmConfigStore.restoredFromShadow, false);
    expect(LlmConfigStore.load().apiKey, isEmpty);
  });

  test('文件副本写不进去（目录不可用）时，保存照常成功、别的功能不受影响', () async {
    // 让「副本目录」指向一个已存在的**文件**：create/writeAsString 必然失败。
    final blocker = File('${_tmp.path}${Platform.pathSeparator}not_a_dir');
    await blocker.writeAsString('x');
    LlmConfigStore.debugDirOverride = Directory(blocker.path);

    final saved = await LlmConfigStore.save(_form);
    expect(saved['configured'], true, reason: '副本写失败不能影响主存储保存');
    expect(LlmConfigStore.load().apiKey, _key);

    // 重启后依然从主存储/小键读到，界面不会因为副本坏掉而报错
    await _restartApp();
    expect(LlmConfigStore.load().enabled, true);
    expect(LlmConfigStore.restoredFromFileCopy, false);
  });
}
