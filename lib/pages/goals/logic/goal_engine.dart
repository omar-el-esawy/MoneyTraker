import 'package:flutter/material.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/store/money_storage.dart';

class GoalProgress {
  final Goal goal;
  final DateTimeRange cycle;
  final double totalIncome;
  final double totalExpenses;

  const GoalProgress({
    required this.goal,
    required this.cycle,
    required this.totalIncome,
    required this.totalExpenses,
  });

  double get progress {
    switch (goal.direction) {
      case GoalDirection.spendingLimit:
        return totalExpenses;
      case GoalDirection.savingsTarget:
        return totalIncome - totalExpenses;
    }
  }

  double get remaining => goal.targetAmount - progress;

  double get percent =>
      goal.targetAmount <= 0 ? 0 : (progress / goal.targetAmount);

  int get daysRemaining => goalDaysRemaining(cycle, DateTime.now());

  GoalSpendingPace get spendingPace => computeSpendingPace(
    targetAmount: goal.targetAmount,
    cycle: cycle,
    spent: progress,
  );

  String get statusLabel => statusLabelFor();

  bool get statusIsWarning =>
      spendingStatusIsWarning(goal: goal, cycle: cycle, progress: progress);

  String statusLabelFor({DateTime? now, bool showAmounts = true}) {
    return goalStatusLabel(
      goal: goal,
      cycle: cycle,
      progress: progress,
      now: now,
      showAmounts: showAmounts,
    );
  }
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

int goalCycleDays(DateTimeRange cycle) {
  final days = _dateOnly(cycle.end).difference(_dateOnly(cycle.start)).inDays;
  return days < 1 ? 1 : days;
}

int goalDayNumber(DateTimeRange cycle, DateTime now) {
  final start = _dateOnly(cycle.start);
  final end = _dateOnly(cycle.end);
  final today = _dateOnly(now);
  final total = goalCycleDays(cycle);
  if (today.isBefore(start)) return 0;
  if (!today.isBefore(end)) return total;
  return today.difference(start).inDays + 1;
}

int goalDaysRemaining(DateTimeRange cycle, DateTime now) {
  final diff = _dateOnly(cycle.end).difference(_dateOnly(now)).inDays;
  return diff < 0 ? 0 : diff;
}

String compactGoalAmount(double amount) {
  final cents = (amount.abs() * 100).round();
  final value = cents / 100.0;
  if (cents % 100 == 0) return value.round().toString();
  return value.toStringAsFixed(2);
}

class GoalSpendingPace {
  final int cycleDays;
  final int dayNumber;
  final int daysRemaining;
  final double targetAmount;
  final double dailyAllowance;
  final double expectedByToday;
  final double spent;
  final double overage;

  const GoalSpendingPace({
    required this.cycleDays,
    required this.dayNumber,
    required this.daysRemaining,
    required this.targetAmount,
    required this.dailyAllowance,
    required this.expectedByToday,
    required this.spent,
    required this.overage,
  });

  double get remaining => targetAmount - spent;

  bool get isOverLimit => overage >= 0.005;

  bool get isOverBudget => remaining <= -0.005;

  bool get isWarning => isOverBudget || isOverLimit;

  double get dailyLeft {
    final days = daysRemaining < 1 ? 1 : daysRemaining;
    final left = remaining < 0 ? 0.0 : remaining;
    return left / days;
  }

  String statusLabel({bool showAmounts = true}) {
    if (isOverBudget) {
      if (!showAmounts) return 'Over budget';
      return 'Over budget · ${compactGoalAmount(-remaining)} over';
    }
    if (!isOverLimit) return 'On track';
    if (!showAmounts) return 'Over pace';
    return 'Over pace · ${compactGoalAmount(dailyLeft)}/day left';
  }
}

GoalSpendingPace computeSpendingPace({
  required double targetAmount,
  required DateTimeRange cycle,
  required double spent,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final cycleDays = goalCycleDays(cycle);
  final dayNumber = goalDayNumber(cycle, at);
  final dailyAllowance = targetAmount / cycleDays;
  final expectedByToday = dailyAllowance * dayNumber;
  final rawOverage = spent - expectedByToday;
  return GoalSpendingPace(
    cycleDays: cycleDays,
    dayNumber: dayNumber,
    daysRemaining: goalDaysRemaining(cycle, at),
    targetAmount: targetAmount,
    dailyAllowance: dailyAllowance,
    expectedByToday: expectedByToday,
    spent: spent,
    overage: rawOverage < 0 ? 0 : rawOverage,
  );
}

String goalStatusLabel({
  required Goal goal,
  required DateTimeRange cycle,
  required double progress,
  DateTime? now,
  bool showAmounts = true,
}) {
  if (goal.direction == GoalDirection.savingsTarget) {
    return progress >= goal.targetAmount ? 'Reached' : 'In progress';
  }
  return computeSpendingPace(
    targetAmount: goal.targetAmount,
    cycle: cycle,
    spent: progress,
    now: now,
  ).statusLabel(showAmounts: showAmounts);
}

bool spendingStatusIsWarning({
  required Goal goal,
  required DateTimeRange cycle,
  required double progress,
  DateTime? now,
}) {
  if (goal.direction != GoalDirection.spendingLimit) return false;
  return computeSpendingPace(
    targetAmount: goal.targetAmount,
    cycle: cycle,
    spent: progress,
    now: now,
  ).isWarning;
}

class GoalDayPoint {
  final DateTime date;
  final double dailyDelta;
  final double progress;

  const GoalDayPoint({
    required this.date,
    required this.dailyDelta,
    required this.progress,
  });
}

class GoalTaggedAmount {
  final int tagId;
  final bool income;
  final double amount;
  final bool autoBalanced;

  const GoalTaggedAmount({
    required this.tagId,
    required this.income,
    required this.amount,
    this.autoBalanced = false,
  });
}

class GoalDayContribution {
  final double income;
  final double expense;

  const GoalDayContribution({required this.income, required this.expense});

  double deltaFor(GoalDirection direction) {
    return direction == GoalDirection.spendingLimit
        ? expense
        : income - expense;
  }
}

/// The part of a balance drop that has no expense category yet.
/// Insights adds this to the Others slice.
double uncategorizedGap(double movement, double tagged) {
  final gap = movement - tagged;
  return gap > 0 ? gap : 0;
}

/// The Expenses number Insights shows for the same days.
/// Categorized spending is kept, and any drop with no category is included.
/// Income does not reduce it. Excluded categories are taken back out.
double insightsStyleExpense({
  required double balanceDrops,
  required double taggedExpenses,
  double excludedExpenses = 0,
}) {
  final shown = taggedExpenses + uncategorizedGap(balanceDrops, taggedExpenses);
  final expense = shown - excludedExpenses;
  return expense > 0 ? expense : 0;
}

/// One calendar day of spending, before excluded categories are removed.
class GoalSpendingDayInput {
  final DateTime date;
  final double drop;
  final double taggedExpenses;
  final double excludedExpenses;

  const GoalSpendingDayInput({
    required this.date,
    required this.drop,
    required this.taggedExpenses,
    required this.excludedExpenses,
  });
}

/// Daily spending for a spending-limit goal.
///
/// Each day keeps its included categories and its share of uncategorized
/// drops. Excluded categories stay off that day, so the chart matches the
/// goal total instead of the raw balance drop.
({double expense, List<GoalDayPoint> days}) spendingGoalSeries(
  List<GoalSpendingDayInput> days,
) {
  var balanceDrops = 0.0;
  var taggedExpenses = 0.0;
  var excludedExpenses = 0.0;
  var untaggedSum = 0.0;
  final untagged = <double>[];

  for (final day in days) {
    balanceDrops += day.drop;
    taggedExpenses += day.taggedExpenses;
    excludedExpenses += day.excludedExpenses;
    final left = uncategorizedGap(day.drop, day.taggedExpenses);
    untagged.add(left);
    untaggedSum += left;
  }

  final expense = insightsStyleExpense(
    balanceDrops: balanceDrops,
    taggedExpenses: taggedExpenses,
    excludedExpenses: excludedExpenses,
  );
  final gap = uncategorizedGap(balanceDrops, taggedExpenses);
  final scale = untaggedSum > 0 ? gap / untaggedSum : 0.0;

  final points = <GoalDayPoint>[];
  var cumulative = 0.0;
  for (var i = 0; i < days.length; i++) {
    final day = days[i];
    final included = day.taggedExpenses - day.excludedExpenses;
    var daily = included + untagged[i] * scale;
    if (daily < 0) daily = 0;
    cumulative += daily;
    points.add(
      GoalDayPoint(date: day.date, dailyDelta: daily, progress: cumulative),
    );
  }

  if (points.isNotEmpty) {
    final remainder = expense - cumulative;
    if (remainder.abs() > 0.0000001 && remainder.abs() < 0.01) {
      final last = points.removeLast();
      final daily = last.dailyDelta + remainder;
      points.add(
        GoalDayPoint(
          date: last.date,
          dailyDelta: daily < 0 ? 0 : daily,
          progress: expense,
        ),
      );
    } else if (remainder.abs() <= 0.0000001) {
      final last = points.removeLast();
      points.add(
        GoalDayPoint(
          date: last.date,
          dailyDelta: last.dailyDelta,
          progress: expense,
        ),
      );
    }
  }

  return (expense: expense, days: points);
}

/// Savings goals still use the day's net change. Tagged rows explain part of
/// [netChange], and anything left over was never given a category.
GoalDayContribution goalDayContribution({
  required double netChange,
  required List<GoalTaggedAmount> tags,
  required Set<int> excludedTagIds,
}) {
  var explainedIncome = 0.0;
  var explainedExpense = 0.0;
  var countedIncome = 0.0;
  var countedExpense = 0.0;

  for (final tag in tags) {
    if (tag.income) {
      explainedIncome += tag.amount;
    } else {
      explainedExpense += tag.amount;
    }
    if (excludedTagIds.contains(tag.tagId)) continue;
    if (tag.income) {
      countedIncome += tag.amount;
    } else {
      countedExpense += tag.amount;
    }
  }

  final gap = netChange - (explainedIncome - explainedExpense);
  if (gap > 0.0000001) countedIncome += gap;
  if (gap < -0.0000001) countedExpense += -gap;
  return GoalDayContribution(income: countedIncome, expense: countedExpense);
}

class _DayBucket {
  _DayBucket(this.date);

  final DateTime date;
  int? id;
  double total = 0;
}

class _SpendingDayAcc {
  _SpendingDayAcc(this.date);

  final DateTime date;
  double drop = 0;
  double tagged = 0;
  double excluded = 0;
}

class GoalEngine {
  final MoneyStorage _storage;

  GoalEngine(this._storage);

  Future<GoalProgress> computeProgress(Goal goal, {DateTime? asOf}) async {
    final series = await buildSeries(goal, asOf: asOf);
    return GoalProgress(
      goal: goal,
      cycle: series.cycle,
      totalIncome: series.totalIncome,
      totalExpenses: series.totalExpenses,
    );
  }

  Future<
    ({
      DateTimeRange cycle,
      double totalIncome,
      double totalExpenses,
      List<GoalDayPoint> days,
    })
  >
  buildSeries(Goal goal, {DateTime? asOf}) async {
    final cycle = goal.currentCycle(now: asOf).range;
    final excludedIds = goal.excludedTagIds.toSet();
    final ordered = await _calendarDays();
    final cycleIds = <int>[
      for (final day in ordered)
        if (_inCycle(day.date, cycle) && day.id != null) day.id!,
    ];
    final tagsByDay = await _tagsByDay(cycleIds);

    final points = <GoalDayPoint>[];
    var totalIncome = 0.0;
    var totalExpenses = 0.0;
    var cumulative = 0.0;

    if (goal.direction == GoalDirection.spendingLimit) {
      final spending = await _spendingLikeInsights(cycle, excludedIds);
      return (
        cycle: cycle,
        totalIncome: 0.0,
        totalExpenses: spending.expense,
        days: spending.days,
      );
    } else {
      for (var i = 0; i < ordered.length; i++) {
        final day = ordered[i];
        if (!_inCycle(day.date, cycle)) continue;

        final tags = day.id == null
            ? const <GoalTaggedAmount>[]
            : (tagsByDay[day.id] ?? const <GoalTaggedAmount>[]);
        final GoalDayContribution contribution;
        if (i == 0) {
          contribution = _openingDayContribution(tags, excludedIds);
        } else {
          contribution = goalDayContribution(
            netChange: day.total - ordered[i - 1].total,
            tags: tags,
            excludedTagIds: excludedIds,
          );
        }
        totalIncome += contribution.income;
        totalExpenses += contribution.expense;
        final daily = contribution.deltaFor(goal.direction);
        cumulative += daily;
        points.add(
          GoalDayPoint(date: day.date, dailyDelta: daily, progress: cumulative),
        );
      }
    }

    return (
      cycle: cycle,
      totalIncome: totalIncome,
      totalExpenses: totalExpenses,
      days: points,
    );
  }

  GoalDayContribution _openingDayContribution(
    List<GoalTaggedAmount> tags,
    Set<int> excludedTagIds,
  ) {
    var income = 0.0;
    var expense = 0.0;
    for (final tag in tags) {
      if (tag.autoBalanced) continue;
      if (excludedTagIds.contains(tag.tagId)) continue;
      if (tag.income) {
        income += tag.amount;
      } else {
        expense += tag.amount;
      }
    }
    return GoalDayContribution(income: income, expense: expense);
  }

  Future<List<_DayBucket>> _calendarDays() async {
    final days = await _storage.getTotalMoneyDays();
    days.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });

    final ordered = <_DayBucket>[];
    for (final day in days) {
      if (day.id == null) continue;
      final key = DateTime(day.date.year, day.date.month, day.date.day);
      if (ordered.isEmpty || ordered.last.date != key) {
        ordered.add(_DayBucket(key));
      }
      final bucket = ordered.last;
      bucket.id = day.id;
      bucket.total = day.totalAmount;
    }
    return ordered;
  }

  Future<Map<int, List<GoalTaggedAmount>>> _tagsByDay(List<int> dayIds) async {
    if (dayIds.isEmpty) return {};
    final db = await _storage.database;
    final placeholders = List.filled(dayIds.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT e.dayId, e.tagId, e.amount, e.autoBalanced, t.type
      FROM total_money_day_delta_entries e
      JOIN tags t ON t.id = e.tagId
      WHERE e.dayId IN ($placeholders)
    ''', dayIds);

    final out = <int, List<GoalTaggedAmount>>{};
    for (final row in rows) {
      final dayId = row['dayId'] as int;
      final type = TagTypeDb.fromDb(row['type'] as String);
      out
          .putIfAbsent(dayId, () => [])
          .add(
            GoalTaggedAmount(
              tagId: row['tagId'] as int,
              income: type == TagType.income,
              amount: (row['amount'] as num).toDouble(),
              autoBalanced: ((row['autoBalanced'] as num?) ?? 0) > 0,
            ),
          );
    }
    return out;
  }

  Future<({double expense, List<GoalDayPoint> days})> _spendingLikeInsights(
    DateTimeRange cycle,
    Set<int> excludedIds,
  ) async {
    final db = await _storage.database;
    final start = DateTime(
      cycle.start.year,
      cycle.start.month,
      cycle.start.day,
    );
    final end = DateTime(cycle.end.year, cycle.end.month, cycle.end.day);
    final rows = await db.query(
      'total_money_days',
      where: 'date >= ? AND date < ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      columns: const ['id', 'date', 'totalAmount'],
      orderBy: 'date ASC',
    );
    if (rows.isEmpty) return (expense: 0.0, days: const <GoalDayPoint>[]);

    final prevRows = await db.query(
      'total_money_days',
      where: 'date < ?',
      whereArgs: [rows.first['date'] as String],
      columns: const ['totalAmount'],
      orderBy: 'date DESC',
      limit: 1,
    );
    double? previous = prevRows.isNotEmpty
        ? (prevRows.first['totalAmount'] as num).toDouble()
        : null;

    final byDate = <DateTime, _SpendingDayAcc>{};
    final dateById = <int, DateTime>{};
    final dayIds = <int>[];
    int? openingDayId;
    for (final row in rows) {
      final id = row['id'] as int;
      final current = (row['totalAmount'] as num).toDouble();
      final parsed = DateTime.parse(row['date'] as String);
      final day = DateTime(parsed.year, parsed.month, parsed.day);
      dayIds.add(id);
      dateById[id] = day;
      var drop = 0.0;
      if (previous == null) openingDayId = id;
      final delta = previous == null ? 0.0 : current - previous;
      if (delta < 0) drop = delta.abs();
      previous = current;
      final acc = byDate.putIfAbsent(day, () => _SpendingDayAcc(day));
      acc.drop += drop;
    }

    final tagsByDay = await _tagsByDay(dayIds);
    for (final entry in tagsByDay.entries) {
      final date = dateById[entry.key];
      if (date == null) continue;
      final acc = byDate.putIfAbsent(date, () => _SpendingDayAcc(date));
      for (final tag in entry.value) {
        if (tag.income) continue;
        if (entry.key == openingDayId && tag.autoBalanced) continue;
        acc.tagged += tag.amount;
        if (excludedIds.contains(tag.tagId)) acc.excluded += tag.amount;
      }
    }

    final dates = byDate.keys.toList()..sort();
    return spendingGoalSeries([
      for (final date in dates)
        GoalSpendingDayInput(
          date: date,
          drop: byDate[date]!.drop,
          taggedExpenses: byDate[date]!.tagged,
          excludedExpenses: byDate[date]!.excluded,
        ),
    ]);
  }

  bool _inCycle(DateTime day, DateTimeRange cycle) {
    final start = DateTime(
      cycle.start.year,
      cycle.start.month,
      cycle.start.day,
    );
    final end = DateTime(cycle.end.year, cycle.end.month, cycle.end.day);
    return !day.isBefore(start) && day.isBefore(end);
  }
}
