// D282：「下一处 / 上一处」从**当前正在看的这一页**出发，而不是从本书第一处。
//
// 用户实报原话：「点搜索了，不能直接跳转页面，保持原来的位置，只有点击 < > 箭头
// 是再跳到上一个或下一个出现该字段的页面位置。而不是从头开始直接跳到第一个出现
// 字段的位置。」
//
// 所以这里锁两条口径：
//   1. `readerFindStep` 在「还没定位过」（current < 0）时，往后取第一处 `page > 当前页`，
//      往前取最后一处 `page < 当前页`；都没有才绕回另一端；
//   2. 定位过之后才按相对位置走，首尾循环（Word 的行为）。
// 页面整合（不跳页、按箭头才动）在 d278_reader_find_test.dart 里用真语料验。
import 'package:flutter_test/flutter_test.dart';

import 'package:marxism_reader/screens/work_reader_screen.dart';

void main() {
  group('readerFindStep（从当前页出发）', () {
    test('没有命中：返回 -1，不抛异常', () {
      expect(readerFindStep(const <int?>[], -1, 7, 1), (-1, false));
      expect(readerFindStep(const <int?>[], 3, 7, -1), (-1, false));
    });

    test('还没定位过、往后：取当前页之后的第一处（不是第 0 处）', () {
      // 命中分别在第 3 / 10 / 20 页，人停在第 5 页 → 应该去第 10 页那一处。
      expect(readerFindStep(const [3, 10, 20], -1, 5, 1), (1, false));
    });

    test('还没定位过、往后：当前页正好有命中时跳过它（人已经在看它了）', () {
      expect(readerFindStep(const [3, 10, 20], -1, 10, 1), (2, false));
    });

    test('还没定位过、往后：后面没有了才绕回第一处，并标记绕回', () {
      expect(readerFindStep(const [3, 10, 20], -1, 25, 1), (0, true));
    });

    test('还没定位过、往前：取当前页之前的最后一处', () {
      expect(readerFindStep(const [3, 10, 20], -1, 15, -1), (1, false));
      expect(readerFindStep(const [3, 10, 20], -1, 12, -1), (1, false));
    });

    test('还没定位过、往前：前面没有了才绕到最后一处', () {
      expect(readerFindStep(const [3, 10, 20], -1, 1, -1), (2, true));
    });

    test('定位过之后：按相对位置走，首尾循环', () {
      expect(readerFindStep(const [3, 10, 20], 0, 999, 1), (1, false));
      expect(readerFindStep(const [3, 10, 20], 2, 999, 1), (0, true));
      expect(readerFindStep(const [3, 10, 20], 0, 0, -1), (2, true));
      expect(readerFindStep(const [3, 10, 20], 1, 0, -1), (0, false));
    });

    test('只有一处命中：往后/往前都还是它，绕回时标记出来（好让 UI 提示）', () {
      expect(readerFindStep(const [3], -1, 1, 1), (0, false));
      expect(readerFindStep(const [3], 0, 3, 1), (0, true));
      expect(readerFindStep(const [3], 0, 3, -1), (0, true));
    });

    test('页码算不出来的命中（null）被跳过，不会把人送到空白页', () {
      expect(readerFindStep(const [null, 10, null, 30], -1, 5, 1), (1, false));
      expect(readerFindStep(const [null, 10, null, 30], -1, 20, 1), (3, false));
      expect(readerFindStep(const [null, 10, null, 30], -1, 20, -1), (1, false));
    });

    test('current 越界（分页变了导致下标失效）时按「还没定位」处理', () {
      expect(readerFindStep(const [3, 10, 20], 99, 5, 1), (1, false));
      expect(readerFindStep(const [3, 10, 20], -5, 5, 1), (1, false));
    });
  });
}
