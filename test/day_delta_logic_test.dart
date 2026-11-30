import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/total_money_day.dart';
import 'package:money_traker/pages/history/logic/day_delta_logic.dart';

void main() {
  test('the first day has no balance change until a later day exists', () {
    final days = [
      TotalMoneyDay.create(date: DateTime(2026, 11, 1), totalAmount: 1000),
      TotalMoneyDay.create(date: DateTime(2026, 11, 2), totalAmount: 1062),
    ];

    expect(dayDelta(days, 0), 0);
    expect(dayDelta(days, 1), 62);
  });
}
