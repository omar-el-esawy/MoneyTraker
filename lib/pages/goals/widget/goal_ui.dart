import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';

const Color goalCardBorder = Color(0xFFE6E8EC);
const Color spendingAccent = Color(0xFFC62828);
const Color spendingSurface = Color(0xFFFFEBEE);
const Color warningAccent = Color(0xFFC62828);
const Color onTrackAccent = Color(0xFF2E7D32);

final NumberFormat goalMoney = NumberFormat('#,##0.00');

bool isSpendingGoal(Goal goal) => goal.direction == GoalDirection.spendingLimit;

Color goalAccent(Goal goal) =>
    isSpendingGoal(goal) ? spendingAccent : AppConstants.primaryColor;

Color goalSurface(Goal goal) =>
    isSpendingGoal(goal) ? spendingSurface : AppConstants.primarySurface;

IconData goalIcon(Goal goal) =>
    isSpendingGoal(goal) ? Icons.trending_down_rounded : Icons.flag_rounded;

String goalKindLabel(Goal goal) =>
    isSpendingGoal(goal) ? 'Spending limit' : 'Savings target';

String goalCycleLabel(Goal goal) {
  switch (goal.type) {
    case GoalType.monthly:
      return 'Monthly · day ${goal.monthStartDay ?? 1}';
    case GoalType.repeatingDays:
      return 'Every ${goal.repeatEveryDays ?? 0} days';
    case GoalType.fixedPeriod:
      final start = goal.periodStart;
      final end = goal.periodEnd;
      if (start == null || end == null) return 'Fixed period';
      return '${DateFormat.MMMd().format(start)} – ${DateFormat.MMMd().format(end)}';
  }
}

String goalCycleRangeLabel(DateTimeRange cycle) {
  final start = cycle.start;
  final end = cycle.end.subtract(const Duration(days: 1));
  if (start.year == end.year && start.month == end.month && start.day == end.day) {
    return DateFormat.MMMd().format(start);
  }
  return '${DateFormat.MMMd().format(start)} – ${DateFormat.MMMd().format(end)}';
}

BoxDecoration goalCardDecoration({bool paused = false}) {
  return BoxDecoration(
    color: AppConstants.surfaceColor,
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: goalCardBorder),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: paused ? 0.02 : 0.04),
        blurRadius: 16,
        offset: const Offset(0, 6),
      ),
    ],
  );
}

String goalRemainingLabel(GoalProgress progress) {
  final remaining = progress.remaining;
  if (isSpendingGoal(progress.goal)) {
    if (remaining < -0.004) {
      return 'Over by ${goalMoney.format(remaining.abs())}';
    }
    return '${goalMoney.format(remaining)} left to spend';
  }
  if (remaining <= 0.004) return 'Target reached';
  return '${goalMoney.format(remaining)} left to save';
}

double clampedGoalPercent(GoalProgress? progress) {
  if (progress == null) return 0;
  final pct = progress.percent;
  if (pct.isNaN || pct.isInfinite) return 0;
  return pct.clamp(0.0, 1.0);
}

int goalPercentLabel(GoalProgress? progress) {
  if (progress == null) return 0;
  final pct = progress.percent;
  if (pct.isNaN || pct.isInfinite) return 0;
  return (pct * 100).round();
}
