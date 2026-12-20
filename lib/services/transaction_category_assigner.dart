import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:money_traker/data/database_helper.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/manual_category_guard.dart';
import 'package:money_traker/services/sms_category_applier.dart';
import 'package:money_traker/sms/sms_category_plan.dart';
import 'package:money_traker/store/money_storage.dart';

typedef EnsureCategoryTag =
    Future<Tag> Function({required String name, required TagType type});

typedef AdjustCategoryAmount =
    Future<void> Function({
      required DateTime date,
      required int tagId,
      required double delta,
    });

typedef WriteTransactionCategory =
    Future<void> Function(
      int id, {
      int? tagId,
      double? amount,
      String? allocations,
    });

typedef RememberManualCategory = Future<void> Function(int id);

class TransactionCategoryAssigner {
  TransactionCategoryAssigner._()
    : this._bound(MoneyStorage(), DatabaseHelper.instance);

  TransactionCategoryAssigner._bound(MoneyStorage storage, DatabaseHelper db)
    : _ensureTag = storage.ensureTag,
      _adjustCategorizedAmount = storage.adjustCategorizedAmount,
      _setTransactionCategory = db.setTransactionCategory,
      _remember = ManualCategoryGuard.remember;

  @visibleForTesting
  TransactionCategoryAssigner.testing({
    required EnsureCategoryTag ensureTag,
    required AdjustCategoryAmount adjustCategorizedAmount,
    required WriteTransactionCategory setTransactionCategory,
    required RememberManualCategory remember,
  }) : _ensureTag = ensureTag,
       _adjustCategorizedAmount = adjustCategorizedAmount,
       _setTransactionCategory = setTransactionCategory,
       _remember = remember;

  static final TransactionCategoryAssigner instance =
      TransactionCategoryAssigner._();

  final EnsureCategoryTag _ensureTag;
  final AdjustCategoryAmount _adjustCategorizedAmount;
  final WriteTransactionCategory _setTransactionCategory;
  final RememberManualCategory _remember;

  Future<Tag> assign({
    required TransactionEntity transaction,
    required String name,
    required TagType type,
  }) async {
    final id = transaction.id;
    if (id == null) {
      throw StateError('Transaction has no id');
    }
    final tag = await _ensureTag(name: name, type: type);
    final tagId = tag.id;
    if (tagId == null) {
      throw StateError('Category was not saved');
    }
    final previousTagId = transaction.categoryTagId;
    final wasRefund =
        (transaction.categoryAmount ?? 0) < -categoryAmountEpsilon;
    if (previousTagId != tagId || wasRefund) {
      if (previousTagId != null) {
        await _reverseSlices(transaction, previousTagId);
      }
      final amount = transaction.amount.abs();
      final day = categoryDay(transaction.date);
      await _setTransactionCategory(
        id,
        tagId: tagId,
        amount: amount,
        allocations: encodeCategoryAllocations([
          SmsCategorySlice(day: day, delta: amount),
        ]),
      );
      await _adjustCategorizedAmount(date: day, tagId: tagId, delta: amount);
    }
    await _remember(id);
    return tag;
  }

  /// Refunds this transfer against one category on one day.
  /// The person picked both. Only that day's balance is reduced.
  Future<Tag?> refundOnDay({
    required TransactionEntity transaction,
    required String name,
    required TagType type,
    required DateTime day,
    required double available,
  }) async {
    final id = transaction.id;
    if (id == null) {
      throw StateError('Transaction has no id');
    }
    final tag = await _ensureTag(name: name, type: type);
    final tagId = tag.id;
    if (tagId == null) {
      throw StateError('Category was not saved');
    }
    final dayKey = categoryDay(day);
    final previousTagId = transaction.categoryTagId;
    final previous = sumCategorySlices(slicesFromTransaction(transaction));
    var room = available;
    if (previousTagId == tagId) {
      room -= previous[dayKey] ?? 0;
    }
    final take = math
        .min(transaction.amount.abs(), math.max(0.0, room))
        .toDouble();
    if (take <= categoryAmountEpsilon) return null;

    if (previousTagId != null) {
      await _reverseSlices(transaction, previousTagId);
    }
    await _adjustCategorizedAmount(date: dayKey, tagId: tagId, delta: -take);
    await _setTransactionCategory(
      id,
      tagId: tagId,
      amount: -take,
      allocations: encodeCategoryAllocations([
        SmsCategorySlice(day: dayKey, delta: -take),
      ]),
    );
    await _remember(id);
    return tag;
  }

  Future<void> _reverseSlices(TransactionEntity transaction, int tagId) async {
    final reversals = sumCategorySlices(
      slicesFromTransaction(transaction),
    ).entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    for (final reversal in reversals) {
      await _adjustCategorizedAmount(
        date: reversal.key,
        tagId: tagId,
        delta: -reversal.value,
      );
    }
  }

  /// Money came back to a category that was already spent.
  /// Removes only as much as that category still has, including earlier days.
  /// Returns null when there is nothing left to refund.
  Future<Tag?> refund({
    required TransactionEntity transaction,
    required String name,
    required TagType type,
    required Map<DateTime, double> opening,
  }) async {
    final id = transaction.id;
    if (id == null) {
      throw StateError('Transaction has no id');
    }
    final tag = await _ensureTag(name: name, type: type);
    final tagId = tag.id;
    if (tagId == null) {
      throw StateError('Category was not saved');
    }

    final previousTagId = transaction.categoryTagId;
    final previousSlices = sumCategorySlices(
      slicesFromTransaction(transaction),
    );
    if (previousTagId != null && previousTagId != tagId) {
      final reversals = previousSlices.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final reversal in reversals) {
        await _adjustCategorizedAmount(
          date: reversal.key,
          tagId: previousTagId,
          delta: -reversal.value,
        );
      }
    }

    final baseline = <DateTime, double>{};
    for (final entry in opening.entries) {
      final day = categoryDay(entry.key);
      final already = previousTagId == tagId ? (previousSlices[day] ?? 0) : 0.0;
      final value = entry.value - already;
      if (value > categoryAmountEpsilon) baseline[day] = value;
    }

    final plans = planSmsCategories(
      events: [
        SmsCategoryEvent(
          transactionId: id,
          day: categoryDay(transaction.date),
          tagId: tagId,
          amount: transaction.amount.abs(),
          addition: false,
        ),
      ],
      openingByTag: {tagId: baseline},
    );
    final slices = plans.isEmpty
        ? const <SmsCategorySlice>[]
        : plans.first.slices;
    final next = sumCategorySlices(slices);
    final prior = previousTagId == tagId
        ? previousSlices
        : <DateTime, double>{};
    final days = {...prior.keys, ...next.keys}.toList()..sort();
    for (final day in days) {
      final delta = (next[day] ?? 0) - (prior[day] ?? 0);
      if (delta.abs() <= categoryAmountEpsilon) continue;
      await _adjustCategorizedAmount(date: day, tagId: tagId, delta: delta);
    }

    if (next.isEmpty) {
      if (previousTagId != null) {
        await _setTransactionCategory(
          id,
          tagId: null,
          amount: null,
          allocations: null,
        );
      }
      return null;
    }

    final signed = next.values.fold<double>(0, (sum, value) => sum + value);
    await _setTransactionCategory(
      id,
      tagId: tagId,
      amount: signed,
      allocations: encodeCategoryAllocations(slices),
    );
    return tag;
  }

  /// Moves a normal category allocation onto [day].
  /// Refunds stay on the day they already reduced.
  Future<void> moveToDay({
    required TransactionEntity transaction,
    required DateTime day,
  }) async {
    final id = transaction.id;
    final tagId = transaction.categoryTagId;
    if (id == null || tagId == null) return;
    final amount = transaction.categoryAmount ?? 0;
    if (amount <= categoryAmountEpsilon) return;
    final nextDay = categoryDay(day);
    final previous = sumCategorySlices(slicesFromTransaction(transaction));
    if (previous.length == 1 && previous.containsKey(nextDay)) return;

    await _reverseSlices(transaction, tagId);
    await _adjustCategorizedAmount(date: nextDay, tagId: tagId, delta: amount);
    await _setTransactionCategory(
      id,
      tagId: tagId,
      amount: amount,
      allocations: encodeCategoryAllocations([
        SmsCategorySlice(day: nextDay, delta: amount),
      ]),
    );
  }

  Future<void> clear(TransactionEntity transaction) async {
    final id = transaction.id;
    if (id == null) {
      throw StateError('Transaction has no id');
    }
    final previousTagId = transaction.categoryTagId;
    if (previousTagId != null) {
      final reversals = sumCategorySlices(
        slicesFromTransaction(transaction),
      ).entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      for (final reversal in reversals) {
        await _adjustCategorizedAmount(
          date: reversal.key,
          tagId: previousTagId,
          delta: -reversal.value,
        );
      }
      await _setTransactionCategory(
        id,
        tagId: null,
        amount: null,
        allocations: null,
      );
    }
    await _remember(id);
  }
}
