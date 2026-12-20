import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/prediction_history.dart';

void main() {
  const food = Tag(id: 1, name: 'Food', type: TagType.expense);
  const rent = Tag(id: 2, name: 'Rent', type: TagType.expense);
  const coffee = Tag(id: 3, name: 'Coffee', type: TagType.expense);
  final now = DateTime(2026, 12, 20, 12);

  List<CategorySpendSample> history() => [
    for (var i = 0; i < 8; i++)
      CategorySpendSample(
        tagId: 1,
        amount: 80,
        at: now.subtract(Duration(days: i + 1)),
      ),
    CategorySpendSample(tagId: 2, amount: 4500, at: DateTime(2026, 12, 1)),
    CategorySpendSample(tagId: 2, amount: 4500, at: DateTime(2026, 11, 1)),
    CategorySpendSample(
      tagId: 3,
      amount: 35,
      at: now.subtract(const Duration(days: 2)),
    ),
    CategorySpendSample(
      tagId: 3,
      amount: 40,
      at: now.subtract(const Duration(days: 4)),
    ),
  ];

  test('a small amount prefers the category that usually takes that much', () {
    final picked = suggestLikelyCategories(
      type: TagType.expense,
      tags: const [food, rent, coffee],
      usageByTagId: const {1: 8, 2: 2, 3: 2},
      history: history(),
      amount: 38,
      at: now,
      now: now,
    );

    expect(picked.first.name, 'Coffee');
  });

  test('a large amount prefers the category that usually takes that much', () {
    final picked = suggestLikelyCategories(
      type: TagType.expense,
      tags: const [food, rent, coffee],
      usageByTagId: const {1: 8, 2: 2, 3: 2},
      history: history(),
      amount: 4500,
      at: DateTime(2026, 12, 1),
      now: now,
    );

    expect(picked.first.name, 'Rent');
  });

  test('the same weekday lifts a category that usually lands then', () {
    final friday = DateTime(2026, 12, 18, 12);
    final samples = [
      CategorySpendSample(
        tagId: 1,
        amount: 100,
        at: DateTime(2026, 12, 11, 12),
      ),
      CategorySpendSample(tagId: 1, amount: 100, at: DateTime(2026, 12, 4, 12)),
      CategorySpendSample(
        tagId: 3,
        amount: 100,
        at: DateTime(2026, 12, 16, 12),
      ),
      CategorySpendSample(
        tagId: 3,
        amount: 100,
        at: DateTime(2026, 12, 15, 12),
      ),
      CategorySpendSample(
        tagId: 3,
        amount: 100,
        at: DateTime(2026, 12, 14, 12),
      ),
    ];

    final picked = suggestLikelyCategories(
      type: TagType.expense,
      tags: const [food, coffee],
      usageByTagId: const {1: 2, 3: 3},
      history: samples,
      amount: 100,
      at: friday,
      now: friday,
    );

    expect(picked.first.name, 'Food');
  });

  test('with no history the old most-used ranking stays', () {
    final picked = suggestLikelyCategories(
      type: TagType.expense,
      tags: const [food, rent, coffee],
      usageByTagId: const {1: 2, 2: 9, 3: 4},
    );

    expect(picked.map((item) => item.name).toList(), [
      'Rent',
      'Coffee',
      'Food',
    ]);
  });

  test('manual leftovers stay after bank amounts on the same day', () {
    final merged = mergeCategorySpendHistory(
      transactions: [
        TransactionEntity(
          id: 1,
          bank: 'CIB',
          amount: 30,
          type: TransactionType.debit,
          date: DateTime(2026, 12, 18, 14),
          rawSms: 'spent',
          categoryTagId: 1,
          categoryAmount: 30,
        ),
      ],
      dayRows: [
        CategoryDaySpendRow(tagId: 1, amount: 80, day: DateTime(2026, 12, 18)),
      ],
    );

    expect(merged, hasLength(2));
    expect(merged.map((item) => item.amount).toList(), [30, 50]);
  });
}
