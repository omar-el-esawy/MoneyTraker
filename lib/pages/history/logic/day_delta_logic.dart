import 'package:money_traker/model/total_money_day.dart';

/// Returns today - previous.
/// The first saved day has no previous snapshot. Its balance change stays 0.
/// Categories the user adds on that day are shown on their own.
double dayDelta(List<TotalMoneyDay> sortedAscDays, int sortedIndex) {
  if (sortedIndex <= 0 || sortedIndex >= sortedAscDays.length) return 0;
  final prev = sortedAscDays[sortedIndex - 1];
  final cur = sortedAscDays[sortedIndex];
  return cur.totalAmount - prev.totalAmount;
}

