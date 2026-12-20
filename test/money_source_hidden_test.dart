import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/services/held_money.dart';

void main() {
  test('held aside stays out of the visible balance', () {
    final source = MoneySource(name: 'Bank', amount: 10000, hiddenAmount: 3000);

    expect(source.visibleAmount, 7000);

    final afterDeposit = source.copyWith(amount: 11000);
    expect(afterDeposit.hiddenAmount, 3000);
    expect(afterDeposit.visibleAmount, 8000);

    final cleared = source.copyWith(hiddenAmount: 0);
    expect(cleared.visibleAmount, 10000);
  });

  test('older sources without a held amount count the full balance', () {
    final source = MoneySource.fromMap({
      'id': 1,
      'name': 'Cash',
      'amount': 50.0,
    });

    expect(source.hiddenAmount, 0);
    expect(source.visibleAmount, 50);
    expect(source.toMap()['hiddenAmount'], 0);
  });

  test('held movements drop out of the owned history change', () {
    expect(ownedHistoryDelta(delta: 3000, heldDelta: 3000), 0);
    expect(ownedHistoryDelta(delta: -500, heldDelta: -200), -300);
    expect(heldTakeForSpend(hidden: 300, spend: 500), 300);
    expect(heldTakeForSpend(hidden: 300, spend: 120), 120);
  });
}
