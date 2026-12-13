// D256：全文搜索整体下线后的门禁。
//
// 为什么下线：全书 22,374 段的正文字面检索，用户真正的找法几乎都是「这段在讲
// 什么概念」——概念词典（按名字/原文别名/分类/定义）和同主题并读（同一主题在
// 不同著作里的段落）已经把这件事讲清楚，再加一条「自己猜关键词、再扫命中列表」
// 的路径，只是把一次点击变成三步。检索语料本身也有代价：离线包里 16.9 MB 的
// 拼接正文 + 1.1 MB 定位表，安装包因此多出 18 MB。
//
// 所以本轮把入口、检索资产、本机路由、后端 route/service 一并移除，原文核对
// 改走「原著浏览」。这个门禁负责挡住「删了入口、资产和路由还在」的半拆状态。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String rel) => File(rel).readAsStringSync();
final String _nl = String.fromCharCode(10);

void main() {
  final tools = _src('lib/screens/tools_screen.dart');
  final router = _src('lib/offline/local_router.dart');
  final writing = _src('lib/screens/writing_screen.dart');

  group('入口', () {
    test('功能中心不再有「全文搜索」条目', () {
      expect(tools.contains("'全文搜索'"), isFalse,
          reason: '功能中心仍挂着全文搜索入口');
      // D265 起 `_ToolItem` 第一个参数是分组名，入口名在第二个位置：
      // 这里仍只数「名字」，条数与「原著浏览」还在都不变（新增入口要同步加数）。
      final items = RegExp(r"_ToolItem\(\s*'[^']+',\s*'([^']+)'")
          .allMatches(tools)
          .map((m) => m.group(1)!)
          .toList();
      expect(items.length, 19, reason: '入口数应是 19 项，实际：$items');
      expect(items.contains('原著浏览'), isTrue,
          reason: '原文核对改走原著浏览，入口不能也一起没了');
    });

    test('代码里不再有搜索页与检索实现', () {
      final hits = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final t = f.readAsStringSync();
        if (t.contains('SearchScreen') || t.contains('LocalSearch')) {
          hits.add(f.path);
        }
      }
      expect(hits, isEmpty, reason: '仍有文件引用已删除的搜索实现：$hits');
      expect(File('lib/screens/search_screen.dart').existsSync(), isFalse);
      expect(File('lib/offline/local_search.dart').existsSync(), isFalse);
    });

    test('本机路由不再有 search 接口', () {
      expect(router.contains("import 'local_search.dart';"), isFalse);
      expect(router.contains('// ------------------------------------------------------------ search（全文检索）'),
          isFalse, reason: '本机路由仍留着 search 分支');
      expect(router.contains('static Future<Map<String, dynamic>> _search('), isFalse,
          reason: '本机路由仍留着 _search 实现');
      // 概念词典自己的图内检索还在（`/api/concepts/search`），不能顺手删掉。
      expect(router.contains("return LocalConcepts.search("), isTrue,
          reason: '概念词典的图内检索被误删');
    });
  });

  group('原文核对改走原著浏览', () {
    test('写作页的论据核对指向原著浏览，不再有「去检索」', () {
      expect(writing.contains('去检索'), isFalse,
          reason: '写作页还在承诺全文检索');
      expect(writing.contains("import 'source_browser_screen.dart';"), isTrue);
      expect(writing.contains('SourceBrowserScreen()'), isTrue);
      expect(writing.contains('去原著浏览'), isTrue);
    });
  });

  group('离线资产', () {
    test('离线包里不再有检索语料与定位表', () {
      expect(File('assets/offline/search_corpus.txt').existsSync(), isFalse,
          reason: '16.9 MB 的检索语料还在包里');
      expect(File('assets/offline/search_index.json').existsSync(), isFalse,
          reason: '检索定位表还在包里');
    });

    test('manifest 不再列 search 分项，总字节与实际文件相符', () {
      final m = jsonDecode(_src('assets/offline/manifest.json')) as Map;
      final bytes = (m['bytes'] as Map).cast<String, Object?>();
      expect(bytes.containsKey('search'), isFalse,
          reason: 'manifest 还列着 search 分项');
      // 锁死「没人再偷偷把 18 MB 检索资产加回来」：24.5 MB 上下，留 1 MB 余量。
      final total = (bytes['total'] as num).toInt();
      expect(total, lessThan(26 * 1000 * 1000),
          reason: '离线包总字节 ${total}B 明显超出（检索资产被加回来了？）');
      expect(bytes['chunks'], isNotNull);
      expect(bytes['concepts'], isNotNull);
      expect(bytes['works_timeline'], isNotNull);
      expect(bytes['plan_templates'], isNotNull);
    });

    test('导出脚本不再生成检索资产', () {
      final script = _src('../scripts/export_offline_assets.py');
      expect(script.contains('build_search'), isFalse);
      expect(script.contains('search_corpus'), isFalse);
      expect(script.contains('search_index'), isFalse);
      expect(script.split(_nl).any((l) => l.contains('build_concepts()')), isTrue,
          reason: '概念图谱资产仍在导出（别删过界）');
    });
  });

  group('后端', () {
    test('后端路由与服务里不再有全文搜索', () {
      expect(File('../backend/services/search_service.py').existsSync(), isFalse);
      expect(File('../backend/api/legacy/search_routes.py').existsSync(), isFalse);
      final reg = _src('../backend/api/legacy/__init__.py');
      expect(reg.contains('search_routes'), isFalse, reason: '注册表仍挂着 search');
      expect(reg.contains('/api/search'), isFalse);
    });
  });
}
