import 'package:sqflite/sqflite.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';

enum InsightsRange { day, week, month }

extension InsightsRangeUi on InsightsRange {
  String get label {
    switch (this) {
      case InsightsRange.day:
        return 'Day';
      case InsightsRange.week:
        return 'Week';
      case InsightsRange.month:
        return 'Month';
    }
  }

  /// Name of the period immediately before the one on screen.
  String comparedWith({required bool includesToday}) {
    switch (this) {
      case InsightsRange.day:
        return includesToday ? 'yesterday' : 'the previous day';
      case InsightsRange.week:
        return includesToday ? 'last week' : 'the previous week';
      case InsightsRange.month:
        return includesToday ? 'last month' : 'the previous month';
    }
  }
}

enum NetChange { higher, lower, same }

class NetComparison {
  final NetChange change;
  final String label;

  const NetComparison({required this.change, required this.label});
}

/// How the current net compares with the previous period.
/// Returns null when both periods are empty, so the summary can stay quiet.
NetComparison? netComparison({
  required double current,
  required double previous,
  required String comparedWith,
  required String Function(double value) formatAmount,
}) {
  if (current.abs() < 0.005 && previous.abs() < 0.005) return null;

  final delta = current - previous;
  if (delta.abs() < 0.005) {
    return NetComparison(
      change: NetChange.same,
      label: 'Same as $comparedWith',
    );
  }

  final higher = delta > 0;
  final amount = formatAmount(delta.abs());
  final direction = higher ? 'more' : 'less';
  final percent = _changePercent(delta.abs(), previous.abs());
  final suffix = percent == null ? '' : ' · $percent%';
  return NetComparison(
    change: higher ? NetChange.higher : NetChange.lower,
    label: '$amount $direction than $comparedWith$suffix',
  );
}

String? _changePercent(double change, double baseline) {
  if (baseline < 0.01) return null;
  final pct = change / baseline * 100;
  if (pct < 0.05 || pct > 999) return null;
  if (pct >= 10) return '${pct.round()}';
  final text = pct.toStringAsFixed(1);
  if (text.endsWith('.0')) return text.substring(0, text.length - 2);
  return text;
}

String shareLabel(double part, double total) {
  if (total <= 0) return '0%';
  final pct = part / total * 100;
  if (pct >= 10) return '${pct.round()}%';
  return '${pct.toStringAsFixed(1)}%';
}

class InsightsCategoryDay {
  final int dayId;
  final DateTime date;
  final String? note;
  final double amount;
  final double sheetDelta;
  final bool autoBalance;

  const InsightsCategoryDay({
    required this.dayId,
    required this.date,
    required this.note,
    required this.amount,
    required this.sheetDelta,
    required this.autoBalance,
  });
}

class InsightsPeriodSnapshot {
  final Map<String, double> income;
  final Map<String, double> expense;
  final Map<String, List<InsightsCategoryDay>> incomeDays;
  final Map<String, List<InsightsCategoryDay>> expenseDays;

  const InsightsPeriodSnapshot({
    required this.income,
    required this.expense,
    required this.incomeDays,
    required this.expenseDays,
  });

  static const empty = InsightsPeriodSnapshot(
    income: <String, double>{},
    expense: <String, double>{},
    incomeDays: <String, List<InsightsCategoryDay>>{},
    expenseDays: <String, List<InsightsCategoryDay>>{},
  );

  double get incomeTotal => _sum(income);
  double get expenseTotal => _sum(expense);
  double get net => incomeTotal - expenseTotal;

  List<InsightsCategoryDay> daysFor({
    required String name,
    required bool income,
  }) {
    final source = income ? incomeDays : expenseDays;
    return source[name] ?? const [];
  }
}

double _sum(Map<String, double> values) =>
    values.values.fold(0.0, (total, value) => total + value);

class _DayAcc {
  _DayAcc({
    required this.id,
    required this.date,
    required this.note,
    required this.delta,
    required this.opening,
  });

  final int id;
  final DateTime date;
  final String? note;
  final double delta;
  final bool opening;
  final Map<String, double> income = {};
  final Map<String, double> expense = {};
  double allIncome = 0;
  double allExpense = 0;

  double get sheetDelta => opening ? allIncome - allExpense : delta;
  bool get autoBalance => !opening;
}

/// Category totals for [start, end), plus the days that make each total.
///
/// Untagged movement is added to Others. When some days are tagged above
/// their own change, that extra is kept on those categories and the period
/// remainder is spread across days that still have untagged movement, so the
/// listed Others days add up to the Others slice.
Future<InsightsPeriodSnapshot> loadInsightsPeriod(
  Database db, {
  required DateTime start,
  required DateTime end,
}) async {
  final dayRows = await db.query(
    'total_money_days',
    where: 'date >= ? AND date < ?',
    whereArgs: [start.toIso8601String(), end.toIso8601String()],
    columns: const ['id', 'date', 'totalAmount', 'note'],
    orderBy: 'date ASC',
  );
  if (dayRows.isEmpty) return InsightsPeriodSnapshot.empty;

  final firstDate = DateTime.parse(dayRows.first['date'] as String);
  final prevRows = await db.query(
    'total_money_days',
    where: 'date < ?',
    whereArgs: [firstDate.toIso8601String()],
    columns: const ['totalAmount'],
    orderBy: 'date DESC',
    limit: 1,
  );

  double? prevTotal = prevRows.isNotEmpty
      ? (prevRows.first['totalAmount'] as num).toDouble()
      : null;

  final buckets = <_DayAcc>[];
  final byId = <int, _DayAcc>{};
  for (final row in dayRows) {
    final total = (row['totalAmount'] as num).toDouble();
    final opening = prevTotal == null;
    final noteRaw = (row['note'] as String?)?.trim();
    final bucket = _DayAcc(
      id: row['id'] as int,
      date: DateTime.parse(row['date'] as String),
      note: (noteRaw == null || noteRaw.isEmpty) ? null : noteRaw,
      delta: opening ? 0.0 : total - prevTotal,
      opening: opening,
    );
    buckets.add(bucket);
    byId[bucket.id] = bucket;
    prevTotal = total;
  }

  final dayIds = buckets.map((day) => day.id).toList();
  final placeholders = List.filled(dayIds.length, '?').join(',');
  final entries = await db.rawQuery('''
    SELECT e.dayId, e.amount, e.autoBalanced, t.name, t.type
    FROM total_money_day_delta_entries e
    JOIN tags t ON t.id = e.tagId
    WHERE e.dayId IN ($placeholders)
  ''', dayIds);

  for (final row in entries) {
    final day = byId[row['dayId'] as int];
    if (day == null) continue;
    final amount = (row['amount'] as num).toDouble();
    if (amount <= 0) continue;
    final autoBalanced = ((row['autoBalanced'] as num?) ?? 0) > 0;
    final name = row['name'] as String;
    final type = TagTypeDb.fromDb(row['type'] as String);
    if (type == TagType.income) {
      day.allIncome += amount;
    } else {
      day.allExpense += amount;
    }
    if (day.opening && autoBalanced) continue;
    final parts = type == TagType.income ? day.income : day.expense;
    parts[name] = (parts[name] ?? 0) + amount;
  }

  final incomeTotals = <String, double>{};
  final expenseTotals = <String, double>{};
  final incomeDays = <String, List<InsightsCategoryDay>>{};
  final expenseDays = <String, List<InsightsCategoryDay>>{};

  _collect(
    buckets: buckets,
    incomeSide: true,
    totals: incomeTotals,
    days: incomeDays,
  );
  _collect(
    buckets: buckets,
    incomeSide: false,
    totals: expenseTotals,
    days: expenseDays,
  );

  final income = _sortedTotals(incomeTotals);
  final expense = _sortedTotals(expenseTotals);
  return InsightsPeriodSnapshot(
    income: income,
    expense: expense,
    incomeDays: _sortedDays(income, incomeDays),
    expenseDays: _sortedDays(expense, expenseDays),
  );
}

void _collect({
  required List<_DayAcc> buckets,
  required bool incomeSide,
  required Map<String, double> totals,
  required Map<String, List<InsightsCategoryDay>> days,
}) {
  var movement = 0.0;
  var tagged = 0.0;
  for (final day in buckets) {
    final parts = incomeSide ? day.income : day.expense;
    tagged += _sum(parts);
    if (incomeSide) {
      if (day.delta > 0) movement += day.delta;
    } else if (day.delta < 0) {
      movement += day.delta.abs();
    }
  }

  final gap = uncategorizedGap(movement, tagged);
  final untagged = <int, double>{};
  var untaggedSum = 0.0;
  for (final day in buckets) {
    final move = incomeSide
        ? (day.delta > 0 ? day.delta : 0.0)
        : (day.delta < 0 ? day.delta.abs() : 0.0);
    final parts = incomeSide ? day.income : day.expense;
    final left = uncategorizedGap(move, _sum(parts));
    untagged[day.id] = left;
    untaggedSum += left;
  }
  final scale = untaggedSum > 0 ? gap / untaggedSum : 0.0;

  for (final day in buckets) {
    final parts = incomeSide ? day.income : day.expense;
    final names = {...parts.keys};
    final extra = (untagged[day.id] ?? 0) * scale;
    if (extra > 0.0001) names.add('Others');
    for (final name in names) {
      var amount = parts[name] ?? 0;
      if (name == 'Others') amount += extra;
      if (amount <= 0.0001) continue;
      totals[name] = (totals[name] ?? 0) + amount;
      (days[name] ??= []).add(
        InsightsCategoryDay(
          dayId: day.id,
          date: day.date,
          note: day.note,
          amount: amount,
          sheetDelta: day.sheetDelta,
          autoBalance: day.autoBalance,
        ),
      );
    }
  }
}

Map<String, double> _sortedTotals(Map<String, double> values) {
  final entries = values.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return {for (final entry in entries) entry.key: entry.value};
}

Map<String, List<InsightsCategoryDay>> _sortedDays(
  Map<String, double> totals,
  Map<String, List<InsightsCategoryDay>> days,
) {
  final sorted = <String, List<InsightsCategoryDay>>{};
  for (final name in totals.keys) {
    final list = days[name];
    if (list == null) continue;
    list.sort((a, b) => b.date.compareTo(a.date));
    sorted[name] = list;
  }
  return sorted;
}
