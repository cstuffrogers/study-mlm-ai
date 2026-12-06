// D185 —— 阅读器抬头不能一律写「本章原文」。
//
// 从导读正文进来，范围确实是「本章该读的那几章」；但从延伸阅读条目进来时，
// 范围是**那条条目要读的几章**（比如《资本论》第十一至十三章），
// 这时抬头再写「本章原文」就是说谎——那是延伸阅读的范围，不是本章原文。
//
// 同时守住提示文案：原文阅读器没有全文搜索，卡片上不许写「可搜索定位」。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  final reader = _src('lib/screens/work_reader_screen.dart');
  final guide = _src('lib/screens/chapter_guide_screen.dart');
  final hint = _src('lib/utils/extension_hint.dart');

  group('阅读器抬头', () {
    test('scopeKind 默认是「本章原文」，范围条按它拼抬头', () {
      expect(reader, contains('this.scopeKind = \'本章原文\''));
      expect(reader, contains(r'${widget.scopeKind} · ${widget.scopeTitle}'));
      expect(reader, isNot(contains(r'本章原文 · ${widget.scopeTitle}')));
    });

    test('延伸阅读进来时抬头写「延伸阅读」', () {
      expect(
        guide,
        contains("scopeKind: extScopeChunks > 0 ? '延伸阅读' : '本章原文'"),
      );
    });

    test('只有条目自带范围时才改抬头（套本章范围时仍是本章原文）', () {
      // extScopeChunks 来自条目自己的 scope；沿用本章范围的分支不走这里。
      expect(guide, contains('extScopeChunks > 0 ? \'延伸阅读\''));
    });
  });

  group('提示文案', () {
    test('不许承诺一个不存在的搜索', () {
      for (final line in hint.split('\n')) {
        final code = line.trim();
        if (code.startsWith('//')) continue;
        expect(code.contains('搜索'), isFalse,
            reason: '原文阅读器没有全文搜索，提示里不能写：$code');
      }
    });

    test('规模提示改说「按小标题往后翻」', () {
      expect(hint, contains('按小标题往后翻'));
    });

    test('定位提示只说「只读第X章、逐段往后翻」', () {
      expect(hint, contains('本条只读'));
      expect(hint, contains('逐段往后翻'));
    });

    test('定位提示不许断言「原文没有章标题」', () {
      // 《中国职工运动简史》确实有章标题（只是正文与附录章号撞了才没裁），
      // 统一写「不带章标题的节选本」等于对那本书说谎。只说怎么做。
      for (final line in hint.split('\n')) {
        final code = line.trim();
        if (code.startsWith('//')) continue;
        expect(code.contains('不带章标题'), isFalse, reason: code);
      }
    });
  });

  group('更新日志', () {
    test('全文搜索下线那一版如实写明，且任何条目都不夸大成阅读器内搜索', () {
      // D256：全文搜索已整体下线（入口、检索资产、后端路由一并移除）。
      // 用过这个功能的人会问「怎么没了」，所以**下线那一版**（1.7.2）的说明
      // 必须写清楚。后续版本不必反复念同一个下线公告（那是读者可见的噪声），
      // 但历史条目要一直留着这段说明 —— 所以按版本号定位，而不是取最新一条。
      final changelog = _src('lib/config/changelog.dart');
      final at = changelog.indexOf("version: '1.7.2'");
      expect(at, greaterThan(-1), reason: '更新日志里没有 1.7.2 那一版');
      final start = changelog.lastIndexOf("ChangelogEntry(", at);
      expect(start, greaterThan(-1));
      final block = changelog.substring(start, at + 1200);
      expect(block, contains('全文搜索'),
          reason: '下线那一版的更新说明必须写明全文搜索已下线');
      // 阅读器画面里从来没有搜索框：任何一条更新说明都不许承诺它。
      for (final line in changelog.split(String.fromCharCode(10))) {
        expect(line.contains('阅读器内搜索') || line.contains('阅读器里搜索'),
            isFalse, reason: '更新日志是读者可见文案：$line');
      }
    });
  });
}
