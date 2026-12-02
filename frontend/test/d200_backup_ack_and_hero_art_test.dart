// D200 门禁：①「点了去备份就不再显示提醒」②首页人物图不许贴底。
//
// 用户实报两件事：
//   · 首页的「该备份了」横幅，点了「去备份」回来还在 —— 点了等于没点；
//   · 红色顶栏右侧的人物图贴着底边，看着被压住。
//
// 口径（写在这两处实现里，测试只锁口径，别在界面层另写条件）：
//   · `BackupReminder.shouldShowBanner()` 是横幅显示的唯一判据；
//   · 点过「去备份」→ 本轮静默；但一直没真导出的，过了下一个提醒周期还要再提
//     （本机数据是唯一副本，永久静默 = 放弃兜底）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:marxism_reader/services/backup_reminder.dart';

/// 读源码并剥掉 `//` 行注释（D194 口径：先剥注释再比对，
/// 否则实现里的说明文字会把门禁自己坑红）。
String _codeOnly(String path) {
  final out = <String>[];
  for (final line in File(path).readAsLinesSync()) {
    if (line.trimLeft().startsWith('//')) continue;
    out.add(line);
  }
  return out.join('\n');
}

void main() {
  final now = DateTime(2026, 12, 3, 10, 0, 0);
  int ms(DateTime t) => t.millisecondsSinceEpoch;
  final period = BackupReminder.remindAfterDays * 24 * 60 * 60 * 1000;

  group('备份提醒横幅：点了「去备份」就不再显示', () {
    test('从未备份、也没点过 → 要提醒', () {
      expect(BackupReminder.shouldShowBanner(null, null, now: now), isTrue);
    });

    test('点过「去备份」→ 本轮不再显示', () {
      expect(BackupReminder.shouldShowBanner(null, ms(now), now: now), isFalse);
      // 几天后（还没到一个周期）依然静默
      final later = now.add(const Duration(days: 3));
      expect(BackupReminder.shouldShowBanner(null, ms(now), now: later), isFalse);
    });

    test('点过但一直没真导出 → 下一个周期再提一次（不许永久静默）', () {
      final afterPeriod = now.add(Duration(milliseconds: period + 1));
      expect(BackupReminder.shouldShowBanner(null, ms(now), now: afterPeriod),
          isTrue);
    });

    test('真导出过（时间戳新鲜）→ 不显示，与点没点过无关', () {
      expect(BackupReminder.shouldShowBanner(ms(now), null, now: now), isFalse);
      expect(BackupReminder.shouldShowBanner(ms(now), ms(now), now: now), isFalse);
    });

    test('导出时间已过期 → 再提醒', () {
      final old = now.subtract(const Duration(days: 40));
      expect(BackupReminder.shouldShowBanner(ms(old), null, now: now), isTrue);
    });

    test('首页只走 this 一个判据，不另写一套条件', () {
      final src = _codeOnly('lib/screens/home_screen.dart');
      expect(src, contains('BackupReminder.shouldShowBanner(_lastBackupTs, _backupAckTs)'));
      expect(src, isNot(contains('BackupReminder.overdue(')),
          reason: '界面层自己判到期就不认「点过了」，点了还会再弹');
      // 点「去备份」= 先标记，再进页面；回来重读时间戳（可能刚导出成功）
      final tap = src.split('_openBackupFromBanner() async {');
      expect(tap.length, greaterThan(1), reason: '点横幅必须走单独的处理函数');
      final body = tap[1].split('\n  }')[0];
      expect(body, contains('BackupReminder.markBannerHandled()'));
      expect(body, contains('_backupAckTs = DateTime.now().millisecondsSinceEpoch'),
          reason: '标记后要立刻把横幅收掉，不能等下次冷启动');
      expect(body, contains('_push(const DataBackupScreen())'));
      expect(body, contains('_loadLastBackupTs()'),
          reason: '备份页里真导出了就要刷新时间戳');
      expect(src, contains('onTap: _openBackupFromBanner'));
    });
  });

  group('首页人物图不许贴底', () {
    test('GradientHeader 支持 artBottomInset，且默认仍然贴底', () {
      final anim = _codeOnly('lib/widgets/anim.dart');
      expect(anim, contains('this.artBottomInset = 0'));
      expect(anim, contains('right: 4, bottom: artBottomInset'));
      expect(anim, isNot(contains('bottom: 0, child: IgnorePointer(child: art!)')),
          reason: '硬编码贴底就只能改代码，没法按页面调');
    });

    test('首页把人物图往上提', () {
      final home = _codeOnly('lib/screens/home_screen.dart');
      expect(home, contains('artBottomInset: 12'));
    });
  });
}
