import 'dart:math' as math;

/// One past move from one money source to another.
class TransferSample {
  final String from;
  final String to;
  final double amount;
  final DateTime at;

  const TransferSample({
    required this.from,
    required this.to,
    required this.amount,
    required this.at,
  });
}

class TransferPredictionWeights {
  static const prior = 0.24;
  static const amount = 0.38;
  static const time = 0.38;
  static const recencyDays = 45.0;
  static const amountNearRatio = 0.08;
}

/// Picks the destination this source usually sends money to.
/// Always returns a name when [targets] is not empty.
String? predictTransferDestination({
  required String from,
  required Iterable<String> targets,
  required List<TransferSample> history,
  required double amount,
  DateTime? at,
  DateTime? now,
}) {
  final names = [
    for (final name in targets)
      if (name.trim().isNotEmpty) name,
  ];
  if (names.isEmpty) return null;
  if (names.length == 1) return names.first;

  final clock = now ?? DateTime.now();
  final when = at ?? clock;
  final spend = amount.abs();
  final fromKey = from.trim().toLowerCase();

  final byTarget = <String, List<TransferSample>>{
    for (final name in names) name: <TransferSample>[],
  };
  final lookup = {for (final name in names) name.trim().toLowerCase(): name};

  for (final sample in history) {
    if (sample.amount.abs() <= 0) continue;
    final target = lookup[sample.to.trim().toLowerCase()];
    if (target == null) continue;
    byTarget[target]!.add(sample);
  }

  var fromWeight = 0.0;
  var anyWeight = 0.0;
  final fromWeights = <String, double>{};
  final anyWeights = <String, double>{};
  for (final name in names) {
    var mine = 0.0;
    var all = 0.0;
    for (final sample in byTarget[name]!) {
      final weight = _decay(sample.at, clock);
      all += weight;
      if (sample.from.trim().toLowerCase() == fromKey) mine += weight;
    }
    fromWeights[name] = mine;
    anyWeights[name] = all;
    fromWeight += mine;
    anyWeight += all;
  }

  String? best;
  var bestScore = -1.0;
  final ordered = [...names]
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  for (final name in ordered) {
    final samples = [
      for (final sample in byTarget[name]!)
        if (sample.from.trim().toLowerCase() == fromKey) sample,
    ];
    final fallbackSamples = byTarget[name]!;
    final used = samples.isNotEmpty ? samples : fallbackSamples;
    final prior = fromWeight > 0
        ? (fromWeights[name] ?? 0) / fromWeight
        : anyWeight > 0
        ? (anyWeights[name] ?? 0) / anyWeight
        : 0.0;
    final score =
        TransferPredictionWeights.prior * prior +
        TransferPredictionWeights.amount * _amountFit(used, spend) +
        TransferPredictionWeights.time * _timeFit(used, when, clock);
    if (score > bestScore) {
      bestScore = score;
      best = name;
    }
  }
  return best ?? ordered.first;
}

/// Reads the destination saved on a transfer-out note, such as "To Cash".
String? transferDestinationFromNote(String? note) {
  final trimmed = note?.trim() ?? '';
  if (trimmed.length < 4) return null;
  if (!trimmed.toLowerCase().startsWith('to ')) return null;
  final name = trimmed.substring(3).trim();
  return name.isEmpty ? null : name;
}

double _amountFit(List<TransferSample> samples, double amount) {
  if (samples.isEmpty) return 0.42;
  final logs = <double>[];
  var near = false;
  for (final sample in samples) {
    final value = sample.amount.abs();
    logs.add(_logAmount(value));
    final scale = math.max(value, amount);
    if (scale > 0 &&
        (value - amount).abs() / scale <=
            TransferPredictionWeights.amountNearRatio) {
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

double _timeFit(List<TransferSample> samples, DateTime at, DateTime now) {
  if (samples.isEmpty) return 0.35;
  var total = 0.0;
  var weekday = 0.0;
  var month = 0.0;
  DateTime? last;
  for (final sample in samples) {
    final weight = _decay(sample.at, now);
    total += weight;
    if (sample.at.weekday == at.weekday) weekday += weight;
    final dayGap = (sample.at.day - at.day).abs();
    final circularDay = math.min(dayGap, 30 - dayGap).clamp(0, 15);
    month += weight * math.exp(-circularDay / 3.0);
    if (last == null || sample.at.isAfter(last)) last = sample.at;
  }
  final weekdayShare = total <= 0 ? 0.0 : weekday / total;
  final weekdayScore = (0.12 + 0.88 * weekdayShare).clamp(0.0, 1.0);
  final monthScore = total <= 0 ? 0.35 : (month / total).clamp(0.0, 1.0);
  final daysSince = last == null
      ? 60.0
      : math.max(0.0, now.difference(last).inHours / 24.0);
  final recencyScore = math.exp(-daysSince / 12.0);
  return (0.50 * weekdayScore + 0.32 * monthScore + 0.18 * recencyScore).clamp(
    0.0,
    1.0,
  );
}

double _decay(DateTime at, DateTime now) {
  final days = now.difference(at).inHours / 24.0;
  if (days <= 0) return 1;
  return math.exp(-days / TransferPredictionWeights.recencyDays);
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
