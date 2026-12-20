import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';

Goal _goal({
  required GoalType type,
  GoalDirection direction = GoalDirection.spendingLimit,
  double targetAmount = 100,
  int? monthStartDay,
  int? repeatEveryDays,
  DateTime? repeatStartDate,
  DateTime? periodStart,
  DateTime? periodEnd,
}) {
  return Goal(
    name: 'Test',
    targetAmount: targetAmount,
    type: type,
    direction: direction,
    monthStartDay: monthStartDay,
    repeatEveryDays: repeatEveryDays,
    repeatStartDate: repeatStartDate,
    periodStart: periodStart,
    periodEnd: periodEnd,
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  test('repeating goal stays on its first cycle before the start date', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 10),
    );

    final cycle = goal.currentCycle(now: DateTime(2026, 10, 24));

    expect(cycle.range.start, DateTime(2026, 11, 10));
    expect(cycle.range.end, DateTime(2026, 12, 10));
  });

  test('repeating goal advances after the start date', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      repeatEveryDays: 14,
      repeatStartDate: DateTime(2026, 10, 1),
    );

    final cycle = goal.currentCycle(now: DateTime(2026, 10, 24));

    expect(cycle.range.start, DateTime(2026, 10, 15));
    expect(cycle.range.end, DateTime(2026, 10, 29));
  });

  test('monthly goal uses the previous window before the start day', () {
    final goal = _goal(type: GoalType.monthly, monthStartDay: 10);

    final cycle = goal.currentCycle(now: DateTime(2026, 10, 5));

    expect(cycle.range.start, DateTime(2026, 9, 10));
    expect(cycle.range.end, DateTime(2026, 10, 10));
  });

  test('fixed period includes the end date and survives an inverted range', () {
    final goal = _goal(
      type: GoalType.fixedPeriod,
      periodStart: DateTime(2026, 11, 10),
      periodEnd: DateTime(2026, 11, 1),
    );

    final cycle = goal.currentCycle(now: DateTime(2026, 10, 24));

    expect(cycle.range.start, DateTime(2026, 11, 10));
    expect(cycle.range.end.isAfter(cycle.range.start), isTrue);
  });

  test('spending limit matches insights when the drop has no category', () {
    final expense = insightsStyleExpense(
      balanceDrops: 10000,
      taggedExpenses: 0,
    );

    expect(expense, 10000);
  });

  test('spending limit matches insights and does not add categories twice', () {
    final expense = insightsStyleExpense(
      balanceDrops: 10000,
      taggedExpenses: 10000,
    );

    expect(expense, 10000);
  });

  test('spending limit keeps categorized spending above the balance drop', () {
    final expense = insightsStyleExpense(
      balanceDrops: 4000,
      taggedExpenses: 10000,
    );

    expect(expense, 10000);
  });

  test('income does not reduce the insights expense total', () {
    final expense = insightsStyleExpense(
      balanceDrops: 10000,
      taggedExpenses: 0,
    );

    expect(uncategorizedGap(50000, 0), 50000);
    expect(expense, 10000);
  });

  test('an excluded category is removed from the insights expense total', () {
    final expense = insightsStyleExpense(
      balanceDrops: 10000,
      taggedExpenses: 10000,
      excludedExpenses: 10000,
    );

    expect(expense, 0);
  });

  test('the spending chart keeps excluded categories off each day', () {
    final series = spendingGoalSeries([
      GoalSpendingDayInput(
        date: DateTime(2026, 12, 1),
        drop: 3000,
        taggedExpenses: 3000,
        excludedExpenses: 2500,
      ),
      GoalSpendingDayInput(
        date: DateTime(2026, 12, 2),
        drop: 400,
        taggedExpenses: 400,
        excludedExpenses: 0,
      ),
    ]);

    expect(series.expense, 900);
    expect(series.days, hasLength(2));
    expect(series.days[0].dailyDelta, 500);
    expect(series.days[1].dailyDelta, 400);
    expect(series.days[1].progress, 900);
  });

  test('the spending chart still counts a drop with no category', () {
    final series = spendingGoalSeries([
      GoalSpendingDayInput(
        date: DateTime(2026, 12, 1),
        drop: 800,
        taggedExpenses: 0,
        excludedExpenses: 0,
      ),
    ]);

    expect(series.expense, 800);
    expect(series.days.single.dailyDelta, 800);
  });

  test('the spending chart puts categorized spending on its own day', () {
    final series = spendingGoalSeries([
      GoalSpendingDayInput(
        date: DateTime(2026, 12, 1),
        drop: 0,
        taggedExpenses: 100,
        excludedExpenses: 0,
      ),
      GoalSpendingDayInput(
        date: DateTime(2026, 12, 2),
        drop: 100,
        taggedExpenses: 0,
        excludedExpenses: 0,
      ),
    ]);

    expect(series.expense, 100);
    expect(series.days[0].dailyDelta, 100);
    expect(series.days[1].dailyDelta, 0);
    expect(series.days[1].progress, 100);
  });

  test('a categorized decrease is not counted twice', () {
    final day = goalDayContribution(
      netChange: -10,
      tags: const [GoalTaggedAmount(tagId: 1, income: false, amount: 10)],
      excludedTagIds: const {},
    );

    expect(day.expense, 10);
    expect(day.income, 0);
  });

  test('savings still treats an uncategorized balance drop as spending', () {
    final day = goalDayContribution(
      netChange: -10,
      tags: const [],
      excludedTagIds: const {},
    );

    expect(day.expense, 10);
    expect(day.deltaFor(GoalDirection.savingsTarget), -10);
  });

  test('an excluded category stays out of the savings goal', () {
    final day = goalDayContribution(
      netChange: -10,
      tags: const [GoalTaggedAmount(tagId: 1, income: false, amount: 10)],
      excludedTagIds: const {1},
    );

    expect(day.expense, 0);
  });

  test('a 30-day spending goal allows 200 a day and flags day-9 overage', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;
    final pace = computeSpendingPace(
      targetAmount: goal.targetAmount,
      cycle: cycle,
      spent: 2000,
      now: now,
    );

    expect(pace.cycleDays, 30);
    expect(pace.dayNumber, 9);
    expect(pace.daysRemaining, 22);
    expect(pace.dailyAllowance, 200);
    expect(pace.expectedByToday, 1800);
    expect(pace.overage, 200);
    expect(pace.dailyLeft, closeTo(4000 / 22, 0.0000001));
    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 2000, now: now),
      'Over pace · ${compactGoalAmount(4000 / 22)}/day left',
    );
  });

  test('a 30-day spending goal stays on track at the cumulative allowance', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 1800, now: now),
      'On track',
    );
    expect(
      spendingStatusIsWarning(
        goal: goal,
        cycle: cycle,
        progress: 1800,
        now: now,
      ),
      isFalse,
    );
  });

  test('a monthly spending goal uses the actual cycle length', () {
    final goal = _goal(
      type: GoalType.monthly,
      targetAmount: 6000,
      monthStartDay: 1,
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;
    final pace = computeSpendingPace(
      targetAmount: goal.targetAmount,
      cycle: cycle,
      spent: 2000,
      now: now,
    );

    expect(pace.cycleDays, 30);
    expect(pace.dayNumber, 9);
    expect(pace.dailyAllowance, 200);
    expect(pace.overage, 200);
  });

  test('a February monthly goal divides the limit by 28 days', () {
    final goal = _goal(
      type: GoalType.monthly,
      targetAmount: 6000,
      monthStartDay: 1,
    );
    final now = DateTime(2026, 2, 9);
    final cycle = goal.currentCycle(now: now).range;
    final pace = computeSpendingPace(
      targetAmount: goal.targetAmount,
      cycle: cycle,
      spent: 2000,
      now: now,
    );

    expect(pace.cycleDays, 28);
    expect(pace.dayNumber, 9);
    expect(pace.dailyAllowance, closeTo(6000 / 28, 0.0000001));
    expect(pace.daysRemaining, 20);
    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 2000, now: now),
      'Over pace · 200/day left',
    );
  });

  test('savings goals keep reached and in-progress labels', () {
    final goal = _goal(
      type: GoalType.monthly,
      direction: GoalDirection.savingsTarget,
      targetAmount: 6000,
      monthStartDay: 1,
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 2000, now: now),
      'In progress',
    );
    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 6000, now: now),
      'Reached',
    );
  });

  test('hidden amounts keep Over pace without the daily hint', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(
        goal: goal,
        cycle: cycle,
        progress: 2000,
        now: now,
        showAmounts: false,
      ),
      'Over pace',
    );
  });

  test('spending past the full budget drops the daily catch-up hint', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 7000, now: now),
      'Over budget · 1000 over',
    );
    expect(
      spendingStatusIsWarning(
        goal: goal,
        cycle: cycle,
        progress: 7000,
        now: now,
      ),
      isTrue,
    );
  });

  test('lowering the budget below what is already spent shows over budget', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 1500,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 2000, now: now),
      'Over budget · 500 over',
    );
  });

  test('hidden amounts keep Over budget without the overage figure', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 9);
    final cycle = goal.currentCycle(now: now).range;

    expect(
      goalStatusLabel(
        goal: goal,
        cycle: cycle,
        progress: 7000,
        now: now,
        showAmounts: false,
      ),
      'Over budget',
    );
  });

  test('day 29 over pace uses the remaining days including today', () {
    final goal = _goal(
      type: GoalType.repeatingDays,
      targetAmount: 6000,
      repeatEveryDays: 30,
      repeatStartDate: DateTime(2026, 11, 1),
    );
    final now = DateTime(2026, 11, 29);
    final cycle = goal.currentCycle(now: now).range;
    final pace = computeSpendingPace(
      targetAmount: goal.targetAmount,
      cycle: cycle,
      spent: 5900,
      now: now,
    );

    expect(pace.dayNumber, 29);
    expect(pace.daysRemaining, 2);
    expect(pace.dailyLeft, 50);
    expect(
      goalStatusLabel(goal: goal, cycle: cycle, progress: 5900, now: now),
      'Over pace · 50/day left',
    );
  });
}
