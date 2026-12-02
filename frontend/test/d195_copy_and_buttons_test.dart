// D195 门禁：文案与按钮的「看得见的事实」。
//
// 三件事在三轮复查里反复出事，这里各钉一条：
//  ① 文案里的 `**加粗**` 必须走能解析粗体的渲染器 —— 纯 `Text()` 会把星号
//     原样显示成「**不会被删除**」（本轮实测 5 处）。
//  ② 页面名必须是目标页真实标题 —— 「我的数据」这个页面根本不存在，
//     真名是「本机数据」（D193 红线：条目名 = 目标页 AppBar 标题）。
//  ③ 「去做巩固题」这类按钮的 enabled 判据必须与回调里的早退条件同源
//     （D193 红线：不许出现点了没反应的死按钮）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String rel) => File(rel).readAsStringSync();

/// 能解析 `**粗体**` 的渲染入口（含法律页自己的 `_p` / `_bullet` 包装）。
const _boldRenderers = [
  'RichBold(',
  '_Rich(',
  '_p(',
  '_bullet(',
  'MarkdownBody(',
  'ChatMarkdown(',
];

Iterable<File> _dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

void main() {
  test('界面文件里出现 ** 就必须接上能解析粗体的渲染器', () {
    final offenders = <String>[];
    for (final dir in ['lib/screens', 'lib/widgets']) {
      for (final f in _dartFiles(dir)) {
        final src = f.readAsStringSync();
        // 只判代码行：整行注释里写 `**xxx**` 是说明，不算界面文案
        final hasStar = src
            .split('\n')
            .any((l) => !l.trimLeft().startsWith('//') && l.contains('**'));
        if (!hasStar) continue;
        if (_boldRenderers.any(src.contains)) continue;
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty,
        reason: '这些文件里的 ** 会原样显示成星号，改用 RichBold：\n${offenders.join('\n')}');
  });

  test('更新说明的两处渲染点都走 RichBold', () {
    // changelog.dart 的条目全带 `**`，两个渲染点都不能用裸 Text
    for (final rel in [
      'lib/screens/about_screen.dart',
      'lib/widgets/whats_new_dialog.dart',
    ]) {
      final src = _read(rel);
      expect(src.contains('RichBold(item'), isTrue,
          reason: '$rel 直接用 Text(item) 渲染更新说明，星号会露出来');
    }
  });

  test('指路文案里的页面名与真实标题一致', () {
    final guide = _read('lib/widgets/guide_dialog.dart');
    final dataBackup = _read('lib/screens/data_backup_screen.dart');
    // 真实标题（data_backup_screen.dart 的 AppBar）
    expect(dataBackup.contains("Text('本机数据')"), isTrue,
        reason: '备份页标题应为「本机数据」，改名要同步所有指路文案');
    // 指路文案必须用真名
    expect(guide.contains('「本机数据」'), isTrue);
    expect(guide.contains('「我的数据」'), isFalse,
        reason: '「我的数据」这个页面不存在，用户按名字找不到');
    // 全 lib 都不许再出现这个不存在的页面名
    final ghosts = <String>[];
    for (final f in _dartFiles('lib')) {
      for (final line in f.readAsStringSync().split('\n')) {
        if (line.trimLeft().startsWith('//')) continue;
        if (line.contains('我的数据')) ghosts.add(f.path);
      }
    }
    expect(ghosts, isEmpty, reason: '不存在的页面名还在：${ghosts.join('、')}');
  });

  test('巩固题按钮的可用条件与回调早退条件一致', () {
    final src = _read('lib/widgets/review_card.dart');
    final consol = src.split('Widget _consolRow(')[1];
    // 判据必须同时看回调存在 + 有 sectionId（_practice 里 sectionId 为空会直接 return）
    expect(consol.contains('canPractice'), isTrue,
        reason: '要用一个显式变量表达可用条件，别把判据散在 onPressed 里');
    expect(consol.contains('sectionId.isNotEmpty'), isTrue,
        reason: '缺 section_id 时 _practice() 会早退，按钮必须同时置灰');
  });

  test('备份说明与实现行为一致', () {
    final backup = _read('lib/screens/data_backup_screen.dart');
    final restore = backup.split('从备份恢复？')[1];
    expect(restore.contains('RichBold('), isTrue,
        reason: '恢复确认框里的 ** 要用 RichBold 渲染');
    expect(restore.contains('复制一份备份'), isFalse,
        reason: '本机数据页只做文件导入导出，没有复制/粘贴');
    // 恢复时 API Key 的实际行为：本机有才保留，本机没有才用备份里的
    expect(restore.contains('本机没配时才用备份里的'), isTrue);
  });
}
