// 记忆抽认卡（B5）：把「概念名」从原文句子里挖掉，看句子想概念。
//
// 为什么不是通用挖空：乱挖虚词等于背填空题，对理解没帮助。这里只挖**概念名
// 或它的原文别名**（如教材的「能动的反映论」对上原文的「能动的革命的反映论」），
// 一句话只挖一处，其余部分保持原文 —— 读到的是原著句子，不是改写过的教材腔。
//
// 出处红线（D236）：每张卡都必须有真实分片（`source_chunk_id`），且那句话里
// **真的**出现了概念名/别名；找不到就不出卡，绝不把定义句拼成「原文」。
import 'local_concepts.dart';
import 'offline_content.dart';

class LocalCloze {
  LocalCloze._();

  static const int maxCards = 60;
  static const int maxLen = 160;

  /// 一张卡最多挖几处 —— 只挖一处，其余保持原文可读。
  static const int blanksPerCard = 1;

  static String _flat(String s) => s.replaceAll('\r', '').replaceAll('\n', '').trim();

  /// 从整段里取第一句包含 [term] 的话（截不到返回空串，绝不拼）。
  static String sentenceWith(String text, String term) {
    if (term.isEmpty) return '';
    final flat = _flat(text);
    if (flat.isEmpty) return '';
    for (final raw in flat.split(RegExp(r'(?<=[。！？；])'))) {
      final s = raw.trim();
      if (s.isEmpty || !s.contains(term)) continue;
      if (s.length <= maxLen) return s;
      final i = s.indexOf(term);
      final start = (i - maxLen ~/ 2).clamp(0, s.length);
      final end = (start + maxLen).clamp(0, s.length);
      return '${start > 0 ? '……' : ''}${s.substring(start, end)}……';
    }
    return '';
  }

  /// 全部可出的卡（按概念名升序，同一份数据每次顺序相同）。
  ///
  /// 返回 `{items, total, skipped}`：`skipped` 是没有真实出处/句子里找不到
  /// 概念名而**放弃出卡**的概念数，界面可如实说明「不是每个概念都有卡」。
  static Future<Map<String, dynamic>> cards() async {
    await LocalConcepts.ensure();
    final out = <Map<String, dynamic>>[];
    var skipped = 0;
    for (final c in OfflineContent.graphConcepts) {
      final name = '${c['name'] ?? ''}'.trim();
      final cid = '${c['source_chunk_id'] ?? ''}'.trim();
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      final aliases = LocalConcepts.aliasesOf(name);
      if (cid.isEmpty) {
        skipped++;
        continue;
      }
      await OfflineContent.ensureChunkForId(cid);
      final chunk = OfflineContent.chunk(cid);
      if (chunk == null) {
        skipped++;
        continue;
      }
      final text = _flat('${chunk['text'] ?? ''}');
      final term = [name, ...aliases].firstWhere(
        (t) => t.isNotEmpty && text.contains(t),
        orElse: () => '',
      );
      if (term.isEmpty) {
        skipped++;
        continue;
      }
      final sentence = sentenceWith(text, term);
      if (sentence.isEmpty) {
        skipped++;
        continue;
      }
      final at = sentence.indexOf(term);
      final front = '${sentence.substring(0, at)}____'
          '${sentence.substring(at + term.length)}';
      out.add({
        'concept': name,
        'concept_id': c['id'],
        'category': c['category'] ?? '',
        'camp': c['camp'] ?? 'primary',
        'work': chunk['source'] ?? '',
        'chunk_id': cid,
        'locator': {
          'work': chunk['source'] ?? '',
          'section': chunk['source_location'] ?? '',
          'para': chunk['paragraph_id'] ?? '',
        },
        'front': front,
        'answer': term,
        'sentence': sentence,
        // 原文用词与概念名不同（别名命中）时明说，别让人以为写错了。
        'aliased': term != name,
        'aliases': aliases,
      });
      if (out.length >= maxCards) break;
    }
    out.sort((a, b) => '${a['concept']}'.compareTo('${b['concept']}'));
    return {'items': out, 'total': out.length, 'skipped': skipped};
  }
}
