import 'package:flutter_test/flutter_test.dart';

import 'package:fengling_share/src/pages/lottery_page.dart';

void main() {
  test('空奖项池不显示「抽奖中」，只有真正在转才显示', () {
    expect(lotteryReelPool(const [], spinning: false), ['暂无可抽奖项']);
    expect(lotteryReelPool(const [], spinning: true), ['抽奖中']);
    expect(lotteryReelPool(const ['Aevum天卡'], spinning: false), [
      'Aevum天卡',
    ]);
  });
}
