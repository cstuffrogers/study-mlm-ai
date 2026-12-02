// D204 门禁：纯图标按钮必须有说明；误触删除必须能撤回来；`.then` 回调也要 mounted。
//
// 本轮实测的三件事：
//  1. 10 个纯图标按钮没有 tooltip（刷新 / 返回 / 关闭 / 发送 / 删除书签）——
//     读屏用户听到的只有「按钮」，长按也没有说明；界面上也没有文字。
//  2. 书签和笔记的删除按钮一点就删、没有确认、也没有撤销，而同一页的高亮删除
//     是先弹「删除这条标注？」的 —— 同一页两套口径，丢的还是用户手打的字。
//  3. `_confirmDeleteHighlight` 用 `showDialog(...).then((ok) {...setState...})`，
//     没有 mounted 守卫。D202 的脚本只扫 `async` 函数体，`.then` 回调整类漏掉。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String p) => File(p).readAsStringSync();

/// 剥掉行注释（`://` 里的 // 不算）后整份拼成一串。
String _code(String src) {
  return src.split('\n').map((raw) {
    final line = raw.replaceAll('\r', '');
    final i = line.indexOf('//');
    if (i < 0) return line;
    if (i >= 1 && line[i - 1] == ':') return line;
    return line.substring(0, i);
  }).join('\n');
}

/// 从 `start` 处那个 `(` 起，按括号配对找出整块调用文本。
String _callAt(String code, int start, int openParenIdx) {
  var depth = 0;
  for (var j = openParenIdx; j < code.length; j++) {
    final c = code[j];
    if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) return code.substring(start, j + 1);
    }
  }
  return code.substring(start);
}

int _lineOf(String code, int idx) => '\n'.allMatches(code.substring(0, idx)).length + 1;

List<String> _libFiles() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .map((f) => f.path.replaceAll('\\', '/'))
      .toList()
    ..sort();
  expect(files.length, greaterThan(60), reason: '扫不到源码说明路径不对');
  return files;
}

void main() {
  group('D204 · 纯图标按钮必须有 tooltip', () {
    test('全部 lib：IconButton 都带 tooltip', () {
      final offenders = <String>[];
      for (final f in _libFiles()) {
        final code = _code(_read(f));
        var i = 0;
        while (true) {
          final idx = code.indexOf('IconButton(', i);
          if (idx < 0) break;
          final block = _callAt(code, idx, idx + 'IconButton'.length);
          if (!block.contains('tooltip:')) {
            offenders.add('$f:${_lineOf(code, idx)} ${block.split('\n').first.trim()}');
          }
          i = idx + 'IconButton('.length;
        }
      }
      expect(offenders, isEmpty,
          reason: '纯图标按钮没有文字也没有 tooltip，读屏只会念「按钮」：\n'
              '${offenders.join('\n')}');
    });
  });

  group('D204 · 误触删除必须能撤回来', () {
    final src = _read('lib/screens/work_reader_screen.dart');

    test('_snack 支持撤销动作，且带撤销时展示更久', () {
      expect(src, contains('void _snack(String s,'), reason: '要能带一个动作');
      expect(src, contains('String? actionLabel'), reason: '撤销按钮的文案');
      expect(src, contains('SnackBarAction('), reason: '撤销靠 SnackBarAction');
      expect(src, contains('actionLabel == null ? ms : 4000'),
          reason: '默认 1.1 秒一闪而过，带撤销必须留够时间点');
    });

    test('书签删除给撤销，且记下原位置', () {
      expect(src, contains("tooltip: '删除书签'"), reason: '垃圾桶图标要有说明');
      expect(src, contains("_snack('已删除书签', actionLabel: '撤销'"),
          reason: '一点就删、还找不回来，太狠');
      expect(src, contains('_bookmarks.indexOf(b)'), reason: '撤销要插回原位，不能全塞到末尾');
    });

    test('笔记删除给撤销，且记下原位置', () {
      expect(src, contains("_snack('已删除笔记', actionLabel: '撤销'"),
          reason: '笔记是用户手打的字，误触一次就永久没了');
      expect(src, contains('_notes.indexOf(n)'), reason: '撤销要插回原位');
    });

    test('高亮删除先确认（这条口径原本就有，别在改动中丢掉）', () {
      expect(src, contains('删除这条标注？'));
    });
  });

  group('D204 · .then 回调也要 mounted 守卫', () {
    test('全部 lib：.then 块里 setState 前必须有 mounted', () {
      final offenders = <String>[];
      for (final f in _libFiles()) {
        final code = _code(_read(f));
        var i = 0;
        while (true) {
          final idx = code.indexOf('.then(', i);
          if (idx < 0) break;
          final block = _callAt(code, idx, idx + '.then'.length);
          if (block.contains('setState(') && !block.contains('mounted')) {
            offenders.add('$f:${_lineOf(code, idx)}');
          }
          i = idx + '.then('.length;
        }
      }
      expect(offenders, isEmpty,
          reason: 'D202 只扫了 async 函数体，.then 回调是同一类风险：\n'
              '${offenders.join('\n')}');
    });

    test('高亮删除改成了 await 写法', () {
      final src = _read('lib/screens/work_reader_screen.dart');
      expect(src, contains('Future<void> _confirmDeleteHighlight(_Highlight h) async {'));
      expect(src, contains('if (ok != true || !mounted) return;'),
          reason: '弹窗关掉时页面可能已经退出');
    });
  });

  group('D204 · 报错页要有出路', () {
    test('学习分析：错误态也有「重试」（不能只靠页头刷新）', () {
      final src = _read('lib/screens/analytics_dashboard.dart');
      expect(src, contains("onPressed: _load, child: const Text('重试')"),
          reason: '页头刷新在窄屏上不显眼，用户看到「加载失败」第一反应是找重试');
    });
  });
}
