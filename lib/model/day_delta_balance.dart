import 'dart:math' as math;

class DayDeltaAutoBalance {
  final double income;
  final double expenses;

  const DayDeltaAutoBalance({required this.income, required this.expenses});
}

/// Fills the leftover that has no category so the day still adds up.
///
/// Named income and expense amounts stay as they were entered.
/// If those named amounts already explain more income than the day's change,
/// the extra becomes red Others. If they explain too little income, the
/// missing part becomes green Others.
DayDeltaAutoBalance calculateDayDeltaAutoBalance({
  required double delta,
  required double manualIncome,
  required double manualExpenses,
}) {
  return DayDeltaAutoBalance(
    income: math.max(0.0, manualExpenses + delta - manualIncome),
    expenses: math.max(0.0, manualIncome - delta - manualExpenses),
  );
}
