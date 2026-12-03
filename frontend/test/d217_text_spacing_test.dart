// D217：原著里「着重号空格」不该出现在读者眼前。
//
// 背景：`sources/texts/*.txt` 是扫描件转来的，原文的着重号（黑体）转换后变成
// 词两侧的 ASCII 空格——「只是从 客体 的或者 直观 的形式去理解」「作为 价值
// 保存下来」。这些空格会原样出现在原文阅读器、对话「相关原文」、题库引文里。
//
// 处置：源文件不动（分片 id 按段落序号编，改源文件会让 3863 个分片换内容、
// 锚点全错），在 `backend/content/text_normalize.py` 里清，生成分片时就干净了。
// 本文件钉住「导出的离线资产确实干净」：单机版读的就是这份资产，后端改了没
// 重导就会在真机上露出来。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _blob(String dir, {String suffix = '.json'}) {
  final files = Directory(dir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith(suffix));
  final b = StringBuffer();
  for (final f in files) {
    b.write(f.readAsStringSync());
  }
  return b.toString();
}

void main() {
  // 规范化前的原样（都在 D217 之前的离线资产里出现过），现在必须一处不剩。
  const artifacts = [
    '认为 资本主义社会 是唯一符合人性和 天 意',
    '作为 价值 保存下来',
    '生产过程 以前 就已具有',
    '化为 神学 问题',
    '的 市场价格 在长时期内会与它的 价值',
  ];

  test('离线分片里没有着重号空格', () {
    final text = _blob('assets/offline/chunks');
    expect(text.length, greaterThan(1000000));
    for (final bad in artifacts) {
      expect(text.contains(bad), isFalse, reason: '分片里仍有着重号空格：$bad');
    }
    // 清理后的正常形态能查到（说明不是靠删正文过关）
    expect(text.contains('只是从客体的或者直观的形式去理解'), isTrue);
  });

  test('延伸阅读的引文清完空格后与原文逐字一致', () {
    final sections = _blob('assets/offline/sections');
    expect(sections.contains('政治制度在成为原因之前是结果'), isTrue);
    expect(sections.contains('成为 原因 之前是 结果'), isFalse);
  });

  test('有意义的间隔没被误删', () {
    final text = _blob('assets/offline/chunks');
    // 章标题的序号空格、目录条目、人名行
    expect(text.contains('一 哲学并不神秘'), isTrue);
    expect(text.contains('［资本主义生产以前的各种形式］ [228]'), isTrue);
  });
}
