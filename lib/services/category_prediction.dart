import 'dart:math' as math;

import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_suggestions.dart';

/// One past categorized amount, used to score the next category.
class CategorySpendSample {
  final int tagId;
  final double amount;
  final DateTime at;

  const CategorySpendSample({
    required this.tagId,
    required this.amount,
    required this.at,
  });
}

/// Tuned mix of how often a category is used, how much it usually takes,
/// and when it usually happens.
class CategoryPredictionWeights {
  static const prior = 0.22;
  static const amount = 0.40;
  static const time = 0.38;
  static const priorWithoutAmount = 0.46;
  static const timeWithoutAmount = 0.54;
  static const recencyDays = 45.0;
  static const amountNearRatio = 0.08;
}

/// Ranks categories from past amounts and dates.
/// Falls back to the most-used names when there is no history yet.
List<SuggestedCategory> suggestLikelyCategories({
  required TagType type,
  required List<Tag> tags,
  required Map<int, int> usageByTagId,
  List<CategorySpendSample> history = const [],
  double? amount,
  DateTime? at,
  DateTime? now,
  int limit = 3,
  bool fillFallbacks = true,
}) {
  if (history.isEmpty) {
    final famous = suggestFamousCategories(
      type: type,
      tags: tags,
      usageByTagId: usageByTagId,
      limit: fillFallbacks ? limit : tags.length,
    );
    if (fillFallbacks) return famous.take(limit).toList();
    return [
      for (final item in famous)
        if (item.tagId != null) item,
    ];
  }

  final clock = now ?? DateTime.now();
  final when = at ?? clock;
  final spend = amount?.abs();
  final usable = tags.where((tag) {
    final name = tag.name.trim().toLowerCase();
    return tag.type == type &&
        tag.id != null &&
        name.isNotEmpty &&
        name != 'others';
  }).toList();

  final byTag = <int, List<CategorySpendSample>>{};
  for (final sample in history) {
    if (sample.amount.abs() <= 0) continue;
    byTag.putIfAbsent(sample.tagId, () => []).add(sample);
  }

  var totalWeight = 0.0;
  final weights = <int, double>{};
  for (final tag in usable) {
    final samples = byTag[tag.id!] ?? const <CategorySpendSample>[];
    var weight = 0.0;
    for (final sample in samples) {
      weight += _decay(sample.at, clock);
    }
    if (weight == 0) {
      weight = (usageByTagId[tag.id!] ?? 0) * 0.15;
    }
    weights[tag.id!] = weight;
    totalWeight += weight;
  }

  final scored =
      [
        for (final tag in usable)
          (
            tag: tag,
            score: _categoryScore(
              samples: byTag[tag.id!] ?? const <CategorySpendSample>[],
              prior: totalWeight <= 0
                  ? 0
                  : (weights[tag.id!] ?? 0) / totalWeight,
              amount: spend,
              at: when,
              now: clock,
            ),
          ),
      ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final byUse = (usageByTagId[b.tag.id!] ?? 0).compareTo(
          usageByTagId[a.tag.id!] ?? 0,
        );
        if (byUse != 0) return byUse;
        return a.tag.name.toLowerCase().compareTo(b.tag.name.toLowerCase());
      });

  final picked = <SuggestedCategory>[];
  final names = <String>{};
  for (final item in scored) {
    if (picked.length >= limit) break;
    final key = item.tag.name.trim().toLowerCase();
    if (!names.add(key)) continue;
    picked.add(
      SuggestedCategory(
        tagId: item.tag.id,
        name: item.tag.name.trim(),
        type: type,
      ),
    );
  }

  if (fillFallbacks) {
    final fallbacks = type == TagType.expense
        ? expenseCategoryFallbacks
        : incomeCategoryFallbacks;
    for (final name in fallbacks) {
      if (picked.length >= limit) break;
      if (!names.add(name.toLowerCase())) continue;
      picked.add(SuggestedCategory(name: name, type: type));
    }
  }
  return picked;
}

double categoryPredictionScore({
  required List<CategorySpendSample> samples,
  required double prior,
  double? amount,
  required DateTime at,
  DateTime? now,
}) {
  return _categoryScore(
    samples: samples,
    prior: prior,
    amount: amount,
    at: at,
    now: now ?? DateTime.now(),
  );
}

double _categoryScore({
  required List<CategorySpendSample> samples,
  required double prior,
  required double? amount,
  required DateTime at,
  required DateTime now,
}) {
  final time = _timeFit(samples, at, now);
  if (amount == null || amount <= 0) {
    return CategoryPredictionWeights.priorWithoutAmount * prior +
        CategoryPredictionWeights.timeWithoutAmount * time;
  }
  return CategoryPredictionWeights.prior * prior +
      CategoryPredictionWeights.amount * _amountFit(samples, amount) +
      CategoryPredictionWeights.time * time;
}

double _amountFit(List<CategorySpendSample> samples, double amount) {
  if (samples.isEmpty) return 0.42;
  final logs = <double>[];
  var near = false;
  for (final sample in samples) {
    final value = sample.amount.abs();
    logs.add(_logAmount(value));
    final scale = math.max(value, amount);
    if (scale > 0 &&
        (value - amount).abs() / scale <=
            CategoryPredictionWeights.amountNearRatio) {
      near = true;
    }
  }
  logs.sort();
  final median = _median(logs);
  final mad = _mad(logs, median);
  final spread = math.max(mad * 1.4826, 0.28);
  final z = (_logAmount(amount) - median).abs() / spread;
  var fit = math.exp(-0.5 * z * z);
  if (near) fit = math.max(fit, 0.93);
  return fit.clamp(0.0, 1.0);
}

double _timeFit(List<CategorySpendSample> samples, DateTime at, DateTime now) {
  if (samples.isEmpty) return 0.35;
  var total = 0.0;
  var weekday = 0.0;
  var month = 0.0;
  var hourWeight = 0.0;
  var hourTotal = 0.0;
  DateTime? last;
  final queryHasClock = at.hour != 0 || at.minute != 0;

  for (final sample in samples) {
    final weight = _decay(sample.at, now);
    total += weight;
    if (sample.at.weekday == at.weekday) weekday += weight;
    final dayGap = (sample.at.day - at.day).abs();
    final circularDay = math.min(dayGap, 30 - dayGap).clamp(0, 15);
    month += weight * math.exp(-circularDay / 3.0);
    if (last == null || sample.at.isAfter(last)) last = sample.at;
    if (sample.at.hour != 0 || sample.at.minute != 0) {
      hourTotal += weight;
      hourWeight += weight * math.exp(-_hourGap(sample.at, at) / 3.0);
    }
  }

  final weekdayShare = total <= 0 ? 0.0 : weekday / total;
  final weekdayScore = (0.12 + 0.88 * weekdayShare).clamp(0.0, 1.0);
  final monthScore = total <= 0 ? 0.35 : (month / total).clamp(0.0, 1.0);
  final daysSince = last == null
      ? 60.0
      : math.max(0.0, now.difference(last).inHours / 24.0);
  final recencyScore = math.exp(-daysSince / 12.0);
  var score = 0.50 * weekdayScore + 0.32 * monthScore + 0.18 * recencyScore;
  if (queryHasClock && hourTotal > 0) {
    score = 0.85 * score + 0.15 * (hourWeight / hourTotal);
  }
  return score.clamp(0.0, 1.0);
}

double _decay(DateTime at, DateTime now) {
  final days = now.difference(at).inHours / 24.0;
  if (days <= 0) return 1;
  return math.exp(-days / CategoryPredictionWeights.recencyDays);
}

double _logAmount(double amount) => math.log(amount.abs() + 1);

double _median(List<double> sorted) {
  if (sorted.isEmpty) return 0;
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2;
}

double _mad(List<double> sorted, double median) {
  if (sorted.isEmpty) return 0;
  final deviations = [for (final value in sorted) (value - median).abs()]
    ..sort();
  return _median(deviations);
}

double _hourGap(DateTime a, DateTime b) {
  final left = a.hour + a.minute / 60.0;
  final right = b.hour + b.minute / 60.0;
  final gap = (left - right).abs();
  return math.min(gap, 24 - gap);
}
