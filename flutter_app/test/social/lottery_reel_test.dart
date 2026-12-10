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

  test('权重换算概率：整十取整、小概率保留一位、无权重给占位', () {
    expect(lotteryPrizeChance(1, 3), '33%');
    expect(lotteryPrizeChance(1, 1000), '0.1%');
    expect(lotteryPrizeChance(1, 4), '25%');
    expect(lotteryPrizeChance(0, 10), '—');
    expect(lotteryPrizeChance(3, 0), '—');
  });
}
