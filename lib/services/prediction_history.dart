import 'package:flutter/foundation.dart';

import 'package:money_traker/data/database_helper.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/money_source_change.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/transfer_prediction.dart';
import 'package:money_traker/store/money_storage.dart';

const _amountEpsilon = 0.0000001;

/// Past category amounts from bank transfers and daily tagging.
Future<List<CategorySpendSample>> loadCategorySpendHistory() async {
  try {
    final storage = MoneyStorage();
    final db = DatabaseHelper.instance;
    final transactions = await db.getAllTransactions();
    final days = await storage.categoryDaySpendRows();
    return mergeCategorySpendHistory(
      transactions: transactions,
      dayRows: [
        for (final row in days)
          CategoryDaySpendRow(
            tagId: row.tagId,
            amount: row.amount,
            day: row.day,
          ),
      ],
    );
  } catch (error) {
    debugPrint('Category prediction history unavailable: $error');
    return const [];
  }
}

/// Past transfers between money sources.
Future<List<TransferSample>> loadTransferHistory() async {
  try {
    final storage = MoneyStorage();
    final sources = await storage.getMoneySources();
    final names = {
      for (final source in sources)
        if (source.id != null) source.id!: source.name,
    };
    final changes = await storage.getTransferOutChanges();
    return [
      for (final change in changes)
        if (_transferSample(change, names) case final sample?) sample,
    ];
  } catch (error) {
    debugPrint('Transfer prediction history unavailable: $error');
    return const [];
  }
}

@visibleForTesting
List<CategorySpendSample> mergeCategorySpendHistory({
  required List<TransactionEntity> transactions,
  required List<CategoryDaySpendRow> dayRows,
}) {
  final samples = <CategorySpendSample>[];
  final covered = <String, double>{};

  for (final transaction in transactions) {
    final tagId = transaction.categoryTagId;
    if (tagId == null) continue;
    final amount = (transaction.categoryAmount ?? transaction.amount).abs();
    if (amount <= _amountEpsilon) continue;
    samples.add(
      CategorySpendSample(tagId: tagId, amount: amount, at: transaction.date),
    );
    final key = _dayTagKey(tagId, transaction.date);
    covered[key] = (covered[key] ?? 0) + amount;
  }

  for (final row in dayRows) {
    if (row.amount <= _amountEpsilon) continue;
    final key = _dayTagKey(row.tagId, row.day);
    final leftover = row.amount - (covered[key] ?? 0);
    if (leftover <= _amountEpsilon) continue;
    samples.add(
      CategorySpendSample(tagId: row.tagId, amount: leftover, at: row.day),
    );
  }
  return samples;
}

class CategoryDaySpendRow {
  final int tagId;
  final double amount;
  final DateTime day;

  const CategoryDaySpendRow({
    required this.tagId,
    required this.amount,
    required this.day,
  });
}

TransferSample? _transferSample(
  MoneySourceChange change,
  Map<int, String> names,
) {
  final from = names[change.sourceId];
  final to = transferDestinationFromNote(change.note);
  if (from == null || to == null) return null;
  final amount = change.deltaAmount.abs();
  if (amount <= _amountEpsilon) return null;
  return TransferSample(
    from: from,
    to: to,
    amount: amount,
    at: change.createdAt,
  );
}

String _dayTagKey(int tagId, DateTime at) =>
    '$tagId-${at.year}-${at.month}-${at.day}';
