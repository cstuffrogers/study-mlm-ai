// D295 门禁：连续朗读「后台/息屏继续念」不许只停在 Dart 侧不喊停。
//
// 用户实报：原文阅读器的「自动连续发声」一切到后台 / 息屏就不念了。
// 根因不在 Dart 的 ttsStop 豁免（D147 已做好），而在安卓系统层：
//   · App 退到后台会被当缓存进程冻结（Android 11+），Dart 定时器、每句播完
//     的回调都不再跑；
//   · 息屏后 CPU 进休眠，一样不跑；
//   · 朗读偏偏靠本进程里的回调一段段接力（系统引擎念完回 done 才接下一批/
//     下一页，本地语音包每句播完才播下一句）→ 断在当前这句/页。
// 修法：Dart 的 ttsBackgroundKeepAlive 开关变了就同步给原生（xxmz/tts 的
// `keepAlive`），原生在连读期间起 mediaPlayback 前台服务 + PARTIAL_WAKE_LOCK，
// 停读就收掉。本文件既测通道行为，也钉住三处接线（Dart 门面 / 生命周期作用域 /
// 原生服务 + 清单），避免「只做一半」。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/services/tts_autostop.dart';
import 'package:marxism_reader/services/tts_native.dart' as native;

String readFile(String p) => File(p).readAsStringSync();

/// 从 [from] 截到 [to] 的源码片段（[to] 不存在时截到文件尾）。
String slice(String src, String from, String to) {
  final i = src.indexOf(from);
  expect(i, greaterThan(-1), reason: '找不到锚点：$from');
  if (to.isEmpty) return src.substring(i);
  final j = src.indexOf(to, i);
  return j < 0 ? src.substring(i) : src.substring(i, j);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, Object?>> keepAliveCalls;

  setUp(() {
    keepAliveCalls = <Map<String, Object?>>[];
    ttsBackgroundKeepAlive.value = false;
    native.ttsCurrent.value = null;
    native.debugSetTtsAvailable(true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), (call) async {
      if (call.method == 'keepAlive') {
        keepAliveCalls.add((call.arguments as Map).cast<String, Object?>());
      }
      return null;
    });
  });

  tearDown(() {
    ttsBackgroundKeepAlive.value = false;
    native.ttsCurrent.value = null;
    native.debugSetTtsAvailable(false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('xxmz/tts'), null);
  });

  group('① Dart 门面：ttsSetBackgroundKeepAlive 走 xxmz/tts 的 keepAlive', () {
    test('开/关都发往原生，参数名是 on', () async {
      native.ttsSetBackgroundKeepAlive(true);
      await Future<void>.delayed(Duration.zero);
      native.ttsSetBackgroundKeepAlive(false);
      await Future<void>.delayed(Duration.zero);
      expect(keepAliveCalls, [
        {'on': true},
        {'on': false},
      ]);
    });

    test('三端门面签名一致（web / stub 也要有空实现，否则编译不过）', () {
      for (final f in [
        'lib/services/tts_native.dart',
        'lib/services/tts_web.dart',
        'lib/services/tts_stub.dart',
      ]) {
        final s = readFile(f);
        expect(s, contains('void ttsSetBackgroundKeepAlive(bool on)'),
            reason: '$f 缺 ttsSetBackgroundKeepAlive');
      }
      final nativeSrc = readFile('lib/services/tts_native.dart');
      expect(nativeSrc, contains("_ch.invokeMethod<void>('keepAlive'"));
    });
  });

  group('② 接线：ttsBackgroundKeepAlive 一变就同步原生', () {
    testWidgets('生命周期作用域挂着监听：切 true 起保活、切 false 收保活', (t) async {
      await t.pumpWidget(const TtsAutoStopScope(child: SizedBox.shrink()));
      await t.pump();
      final before = keepAliveCalls.length;

      ttsBackgroundKeepAlive.value = true;
      await t.pump();
      ttsBackgroundKeepAlive.value = false;
      await t.pump();

      expect(keepAliveCalls.sublist(before), [
        {'on': true},
        {'on': false},
      ], reason: '开关一变就要通知原生，不能只在 Dart 里记个 bool');
    });

    test('源码上：TtsAutoStopScope 注册/注销监听，读到的是同一个开关', () {
      final src = readFile('lib/services/tts_autostop.dart');
      final scope = slice(src, 'class TtsAutoStopScope', '');
      expect(scope, contains('ttsBackgroundKeepAlive.addListener(_syncNativeKeepAlive)'));
      expect(scope, contains('ttsBackgroundKeepAlive.removeListener(_syncNativeKeepAlive)'));
      final sync = slice(scope, 'void _syncNativeKeepAlive()', '}');
      expect(sync, contains('ttsSetBackgroundKeepAlive(ttsBackgroundKeepAlive.value)'));
    });

    test('原文页仍在开连读时置 true、结束/退出时复位 false（D147 不回归）', () {
      final src = readFile('lib/screens/work_reader_screen.dart');
      final start = slice(src, 'void _startAuto(ReaderAutoMode mode)', 'void _autoSpeak(');
      expect(start, contains('ttsBackgroundKeepAlive.value = true'));
      final finish = slice(src, 'void _finishAuto(', 'void _onTtsChanged(');
      expect(finish, contains('ttsBackgroundKeepAlive.value = false'));
    });
  });

  group('③ 原生接线：后台保活服务 + 通道 + 清单', () {
    final kt = readFile(
        'android/app/src/main/kotlin/com/weiwu/marxism_reader/MainActivity.kt');
    final manifest = readFile('android/app/src/main/AndroidManifest.xml');

    test('xxmz/tts 通道接了 keepAlive，转给 setReadingKeepAlive', () {
      final ch = slice(kt, '"setVoice" -> {', 'else -> result.notImplemented()');
      expect(ch, contains('"keepAlive" ->'));
      expect(ch, contains('call.argument<Boolean>("on")'));
      expect(ch, contains('setReadingKeepAlive('));
    });

    test('开关真的起/收前台服务（Android 8+ 走 startForegroundService）', () {
      final fn = slice(kt, 'private fun setReadingKeepAlive(', 'override fun onDestroy()');
      expect(fn, contains('startForegroundService(intent)'));
      expect(fn, contains('stopService(intent)'));
      expect(fn, contains('ReadingKeepAliveService::class.java'));
    });

    test('服务是 mediaPlayback 前台服务 + PARTIAL_WAKE_LOCK（息屏不睡）', () {
      final svc = slice(kt, 'class ReadingKeepAliveService : Service()', '');
      expect(svc, contains('startForeground('));
      expect(svc, contains('FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK'));
      expect(svc, contains('PowerManager.PARTIAL_WAKE_LOCK'));
      expect(svc, contains('wl.acquire()'));
      expect(svc, contains('wl.release()'));
      // 通知必须静音：提示音会抢音频焦点，把正在念的朗读打断
      expect(svc, contains('ch.setSound(null, null)'));
      expect(svc, contains('.setSilent(true)'));
      // 点通知回到应用、划掉任务就收
      expect(svc, contains('PendingIntent.getActivity('));
      expect(svc, contains('override fun onTaskRemoved('));
      // 性能红线：服务里不留常驻 Timer
      expect(svc, isNot(contains('Timer')));
    });

    test('清单声明了权限与 service（Android 14+ 缺类型/权限会起不来）', () {
      expect(manifest, contains('android.permission.FOREGROUND_SERVICE"'));
      expect(manifest, contains('android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"'));
      expect(manifest, contains('android.permission.WAKE_LOCK"'));
      final svc = slice(manifest, '.ReadingKeepAliveService', '/>');
      expect(svc, contains('android:exported="false"'));
      expect(svc, contains('android:foregroundServiceType="mediaPlayback"'));
    });
  });
}
