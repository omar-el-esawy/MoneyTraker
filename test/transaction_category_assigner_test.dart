import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/sms_category_applier.dart';
import 'package:money_traker/services/transaction_category_assigner.dart';
import 'package:money_traker/sms/sms_category_plan.dart';

void main() {
  final earlier = DateTime(2026, 10, 1);
  final day = DateTime(2026, 10, 2);

  test(
    'changing a category removes the old allocation and adds the new one once',
    () async {
      final ledger = <int, Map<DateTime, double>>{
        1: {earlier: 100, day: 50},
      };
      var writes = 0;
      final assigner = TransactionCategoryAssigner.testing(
        ensureTag: ({required name, required type}) async {
          return Tag(id: name == 'Food' ? 1 : 2, name: name, type: type);
        },
        adjustCategorizedAmount:
            ({required date, required tagId, required delta}) async {
              final days = ledger.putIfAbsent(tagId, () => {});
              days[date] = (days[date] ?? 0) + delta;
            },
        setTransactionCategory: (id, {tagId, amount, allocations}) async {
          writes += 1;
          expect(id, 7);
          expect(tagId, 2);
          expect(amount, 150);
        },
        remember: (id) async => expect(id, 7),
      );

      await assigner.assign(
        transaction: TransactionEntity(
          id: 7,
          bank: 'CIB',
          amount: 150,
          type: TransactionType.debit,
          date: DateTime(2026, 10, 2, 15),
          rawSms: 'Purchase for 150',
          categoryTagId: 1,
          categoryAmount: 150,
          categoryAllocations: encodeCategoryAllocations([
            SmsCategorySlice(day: earlier, delta: 100),
            SmsCategorySlice(day: day, delta: 50),
          ]),
        ),
        name: 'Rent',
        type: TagType.expense,
      );

      expect(writes, 1);
      expect(ledger[1]![earlier], 0);
      expect(ledger[1]![day], 0);
      expect(ledger[2]![day], 150);
      expect(ledger[2]!.length, 1);
    },
  );

  test('the first category is added once', () async {
    final ledger = <int, double>{};
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 4, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            ledger[tagId] = (ledger[tagId] ?? 0) + delta;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {},
      remember: (id) async {},
    );

    await assigner.assign(
      transaction: TransactionEntity(
        id: 3,
        bank: 'CIB',
        amount: 80,
        type: TransactionType.credit,
        date: day,
        rawSms: 'Salary',
      ),
      name: 'Salary',
      type: TagType.income,
    );

    expect(ledger, {4: 80});
  });

  test('choosing the same category does not add the amount again', () async {
    var adjustments = 0;
    var writes = 0;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 4, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            adjustments += 1;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {
        writes += 1;
      },
      remember: (id) async {},
    );

    await assigner.assign(
      transaction: TransactionEntity(
        id: 3,
        bank: 'CIB',
        amount: 80,
        type: TransactionType.credit,
        date: day,
        rawSms: 'Salary',
        categoryTagId: 4,
        categoryAmount: 80,
      ),
      name: 'Salary',
      type: TagType.income,
    );

    expect(adjustments, 0);
    expect(writes, 0);
  });

  test(
    'clearing a category removes its allocation and writes nothing',
    () async {
      final ledger = <int, double>{1: 150};
      var wrote = false;
      final assigner = TransactionCategoryAssigner.testing(
        ensureTag: ({required name, required type}) async =>
            Tag(id: 1, name: name, type: type),
        adjustCategorizedAmount:
            ({required date, required tagId, required delta}) async {
              ledger[tagId] = (ledger[tagId] ?? 0) + delta;
            },
        setTransactionCategory: (id, {tagId, amount, allocations}) async {
          wrote = true;
          expect(tagId, isNull);
          expect(amount, isNull);
          expect(allocations, isNull);
        },
        remember: (id) async => expect(id, 7),
      );

      await assigner.clear(
        TransactionEntity(
          id: 7,
          bank: 'CIB',
          amount: 150,
          type: TransactionType.debit,
          date: day,
          rawSms: 'Purchase for 150',
          categoryTagId: 1,
          categoryAmount: 150,
          categoryAllocations: encodeCategoryAllocations([
            SmsCategorySlice(day: day, delta: 150),
          ]),
        ),
      );

      expect(ledger[1], 0);
      expect(wrote, isTrue);
    },
  );

  test(
    'a refund removes the amount from the category that was already spent',
    () async {
      final day = DateTime(2026, 11, 2);
      final earlier = DateTime(2026, 11, 1);
      final ledger = <DateTime, double>{earlier: 100};
      double? saved;
      final assigner = TransactionCategoryAssigner.testing(
        ensureTag: ({required name, required type}) async =>
            Tag(id: 7, name: name, type: type),
        adjustCategorizedAmount:
            ({required date, required tagId, required delta}) async {
              final dayKey = DateTime(date.year, date.month, date.day);
              ledger[dayKey] = (ledger[dayKey] ?? 0) + delta;
            },
        setTransactionCategory: (id, {tagId, amount, allocations}) async {
          saved = amount;
          expect(tagId, 7);
          expect(id, 4);
        },
        remember: (id) async => fail('a refund is not a hand-picked category'),
      );

      final tag = await assigner.refund(
        transaction: TransactionEntity(
          id: 4,
          bank: 'CIB',
          amount: 50,
          type: TransactionType.credit,
          date: DateTime(2026, 11, 2, 9),
          rawSms: 'Credited 50 from UBER',
        ),
        name: 'Uber',
        type: TagType.expense,
        opening: {earlier: 100},
      );

      expect(tag?.name, 'Uber');
      expect(saved, -50);
      expect(ledger[earlier], 50);
      expect(ledger[day], isNull);
    },
  );

  test('a refund does nothing when that category has no balance', () async {
    var writes = 0;
    var adjustments = 0;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 7, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            adjustments += 1;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {
        writes += 1;
      },
      remember: (id) async {},
    );

    final tag = await assigner.refund(
      transaction: TransactionEntity(
        id: 4,
        bank: 'CIB',
        amount: 50,
        type: TransactionType.credit,
        date: day,
        rawSms: 'Credited 50 from UBER',
      ),
      name: 'Uber',
      type: TagType.expense,
      opening: const {},
    );

    expect(tag, isNull);
    expect(writes, 0);
    expect(adjustments, 0);
  });

  test('refunding the same credit again does not subtract twice', () async {
    final spentOn = DateTime(2026, 11, 1);
    final ledger = <DateTime, double>{spentOn: 50};
    var adjustments = 0;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 7, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            adjustments += 1;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {},
      remember: (id) async {},
    );

    final tag = await assigner.refund(
      transaction: TransactionEntity(
        id: 4,
        bank: 'CIB',
        amount: 50,
        type: TransactionType.credit,
        date: DateTime(2026, 11, 2, 9),
        rawSms: 'Credited 50 from UBER',
        categoryTagId: 7,
        categoryAmount: -50,
        categoryAllocations: encodeCategoryAllocations([
          SmsCategorySlice(day: spentOn, delta: -50),
        ]),
      ),
      name: 'Uber',
      type: TagType.expense,
      opening: {spentOn: 50},
    );

    expect(tag?.id, 7);
    expect(adjustments, 0);
    expect(ledger[spentOn], 50);
  });

  test('choosing another category replaces a refund', () async {
    final spentOn = DateTime(2026, 11, 1);
    final ledger = <int, double>{7: 50, 8: 0};
    double? saved;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: name == 'Food' ? 8 : 7, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            ledger[tagId] = (ledger[tagId] ?? 0) + delta;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {
        saved = amount;
        expect(tagId, 8);
      },
      remember: (id) async {},
    );

    await assigner.assign(
      transaction: TransactionEntity(
        id: 4,
        bank: 'CIB',
        amount: 50,
        type: TransactionType.credit,
        date: DateTime(2026, 11, 2),
        rawSms: 'Credited 50 from UBER',
        categoryTagId: 7,
        categoryAmount: -50,
        categoryAllocations: encodeCategoryAllocations([
          SmsCategorySlice(day: spentOn, delta: -50),
        ]),
      ),
      name: 'Food',
      type: TagType.expense,
    );

    expect(saved, 50);
    expect(ledger[7], 100);
    expect(ledger[8], 50);
  });

  test('a chosen refund reduces only the selected day and category', () async {
    final day = DateTime(2026, 11, 1);
    final ledger = <DateTime, double>{day: 80};
    double? saved;
    var remembered = false;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 7, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            final key = DateTime(date.year, date.month, date.day);
            ledger[key] = (ledger[key] ?? 0) + delta;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {
        saved = amount;
      },
      remember: (id) async => remembered = true,
    );

    final tag = await assigner.refundOnDay(
      transaction: TransactionEntity(
        id: 4,
        bank: 'CIB',
        amount: 50,
        type: TransactionType.credit,
        date: DateTime(2026, 11, 3),
        rawSms: 'Credited 50',
      ),
      name: 'Uber',
      type: TagType.expense,
      day: day,
      available: 80,
    );

    expect(tag?.name, 'Uber');
    expect(saved, -50);
    expect(ledger[day], 30);
    expect(remembered, isTrue);
  });

  test('moving a recorded day moves a normal category with it', () async {
    final oldDay = DateTime(2026, 12, 20);
    final newDay = DateTime(2026, 12, 18);
    final ledger = <DateTime, double>{oldDay: 150};
    String? savedAllocations;
    var remembered = false;
    final assigner = TransactionCategoryAssigner.testing(
      ensureTag: ({required name, required type}) async =>
          Tag(id: 3, name: name, type: type),
      adjustCategorizedAmount:
          ({required date, required tagId, required delta}) async {
            final key = DateTime(date.year, date.month, date.day);
            ledger[key] = (ledger[key] ?? 0) + delta;
          },
      setTransactionCategory: (id, {tagId, amount, allocations}) async {
        savedAllocations = allocations;
        expect(tagId, 3);
        expect(amount, 150);
      },
      remember: (id) async => remembered = true,
    );

    await assigner.moveToDay(
      transaction: TransactionEntity(
        id: 11,
        bank: 'CIB',
        amount: 150,
        type: TransactionType.debit,
        date: DateTime(2026, 12, 20, 18, 10),
        rawSms: 'Purchase for 150',
        categoryTagId: 3,
        categoryAmount: 150,
        categoryAllocations: encodeCategoryAllocations([
          SmsCategorySlice(day: oldDay, delta: 150),
        ]),
      ),
      day: newDay,
    );

    expect(ledger[oldDay], 0);
    expect(ledger[newDay], 150);
    expect(savedAllocations, contains('${newDay.millisecondsSinceEpoch}'));
    expect(remembered, isFalse);
  });
}
