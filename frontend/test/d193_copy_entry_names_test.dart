// D193 文案对账门禁：
//  1. 「关于」页里写的入口路径「功能 → X」，X 必须真的是「功能」页上的菜单项名。
//     原写「AI 大模型 API 配置」，而菜单里叫「LLM 大模型 API 配置」—— 用户按指引找不到。
//  2. 「关于」页对延伸阅读分档的描述，档位名必须能在渲染端 `_kindLabel` 里找到对应。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String rel) => File(rel).readAsStringSync();

void main() {
  final tools = _read('lib/screens/tools_screen.dart');
  final about = _read('lib/screens/about_screen.dart');
  final guide = _read('lib/screens/chapter_guide_screen.dart');

  test('「关于」页提到的功能入口名都真的存在', () {
    // dart format 会把菜单项拆成多行，这里容忍换行与缩进
    // dart format 会把菜单项拆成多行，这里容忍换行与缩进；
    // D265 起第一个参数是分组名，入口名在第二个位置（只取名字做对账）。
    final items = RegExp(r"_ToolItem\(\s*'[^']+',\s*'([^']+)'")
        .allMatches(tools)
        .map((m) => m.group(1)!)
        .toList();
    expect(items.length, greaterThan(5), reason: '没抓到功能中心菜单项');

    final paths = RegExp('「功能 → ([^」]+)」')
        .allMatches(about)
        .map((m) => m.group(1)!)
        .toList();
    expect(paths, isNotEmpty, reason: '「关于」页应当写明入口路径');
    for (final p in paths) {
      final hit = items.any((it) => it.contains(p) || p.contains(it));
      expect(hit, isTrue, reason: '「关于」页写的入口「功能 → $p」在功能中心里没有，菜单项有：$items');
    }
  });

  test('「关于」页描述的延伸阅读分档与渲染端一致', () {
    // 渲染端四档：classic / historical / private / contested
    for (final k in ['classic', 'historical', 'private', 'contested']) {
      expect(guide.contains("'$k':"), isTrue, reason: '渲染端缺少分档 $k');
    }
    final m = RegExp('延伸阅读([^。]*)').firstMatch(about);
    expect(m, isNotNull);
    final sentence = m!.group(1)!;
    for (final pair in {
      '经典': 'classic',
      '历史': 'historical',
      '民间': 'private',
      '争议': 'contested',
    }.entries) {
      if (sentence.contains(pair.key)) {
        expect(guide.contains("'${pair.value}':"), isTrue,
            reason: '「关于」页提到「${pair.key}」，渲染端应有 ${pair.value} 档');
      }
    }
  });

  test('整个 lib 里引用配置入口时都用菜单真名', () {
    // 菜单项叫「LLM 大模型 API 配置」；写成「AI 大模型 API 配置」用户按字去找找不到。
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final bad = <String>[];
    for (final f in files) {
      final src = f.readAsStringSync();
      for (final m in RegExp(r'AI\s*大模型').allMatches(src)) {
        final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
        bad.add('${f.path}:$line');
      }
    }
    expect(bad, isEmpty,
        reason: '这些地方把入口写成了「AI 大模型 …」，菜单真名是「LLM 大模型 API 配置」：$bad');
  });

  test('使用说明里「首页右上 N 个图标」的 N 必须等于实际图标数', () {
    final home = _read('lib/screens/home_screen.dart');
    // actions 列表里每个入口都带 tooltip:（构造函数 _HeaderAction({ 不算）
    final real = RegExp(r'_HeaderAction\(\s*tooltip:').allMatches(home).length;
    expect(real, greaterThan(1), reason: '没抓到首页头部图标');
    final usage = _read('lib/widgets/guide_dialog.dart');
    final m = RegExp('首页右上(\\S+?)个图标').firstMatch(usage);
    expect(m, isNotNull, reason: '使用说明里没写图标个数');
    const cn = {
      '一': 1, '两': 2, '二': 2, '三': 3, '四': 4, '五': 5,
      '六': 6, '七': 7, '八': 8, '九': 9, '十': 10,
    };
    final raw = m!.group(1)!;
    final n = cn[raw] ?? int.tryParse(raw);
    expect(n, real, reason: '使用说明写「$raw 个图标」，首页实际 $real 个');
  });

  test('界面文案里不出现内部路径，也不写死章节 id', () {
    // 两条都是踩过的真坑：
    //  · `assets/offline` / `pubspec.yaml` 出现在给用户看的句子里（应为「随安装包内置」）；
    //  · `?? 'sec_A_02'` 这种兑底会把用户静默送进《提纲》那一章（D192/D193）。
    final sectionId = RegExp(r'''['"]sec_[A-Z]_[0-9]{2}['"]''');
    const paths = ['assets/offline', 'pubspec.yaml', 'lib/config/', 'lib/screens/'];
    final bad = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      // 路径只查读者可见层；offline/ 里持有真实资产路径是应该的。
      final visible = f.path.contains('lib${Platform.pathSeparator}screens') ||
          f.path.contains('lib${Platform.pathSeparator}widgets');
      final lines = f.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        final trimmed = lines[i].trimLeft();
        if (trimmed.startsWith('//') ||
            trimmed.startsWith('import ') ||
            trimmed.startsWith('export ')) {
          continue;
        }
        final code = lines[i].split('//').first;
        if (sectionId.hasMatch(code)) bad.add('${f.path}:${i + 1} 写死了章节 id');
        if (!visible) continue;
        for (final p in paths) {
          if (code.contains(p)) bad.add('${f.path}:${i + 1} 内部路径 $p');
        }
      }
    }
    expect(bad, isEmpty, reason: '这些位置有问题：$bad');
  });
}
