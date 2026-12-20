import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/category_suggestions.dart';
import 'package:money_traker/sms/sms_category_plan.dart';

enum InboxKind { transaction, update }

class InboxItem {
  final String id;
  final InboxKind kind;
  final DateTime createdAt;
  final bool read;
  final DateTime? occurredAt;
  final int? transactionId;
  final String? bank;
  final double? amount;
  final bool? debit;
  final String? preview;
  final bool needsCategory;
  final List<SuggestedCategory> suggestions;
  final bool hasOtherCategories;
  final String? chosenName;
  final bool refunded;
  final bool categorySkipped;
  final bool held;
  final double heldAmount;
  final String? version;
  final int? buildNumber;
  final String? downloadUrl;
  final String? changelog;
  final bool force;

  const InboxItem({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.read,
    this.occurredAt,
    this.transactionId,
    this.bank,
    this.amount,
    this.debit,
    this.preview,
    this.needsCategory = false,
    this.suggestions = const [],
    this.hasOtherCategories = false,
    this.chosenName,
    this.refunded = false,
    this.categorySkipped = false,
    this.held = false,
    this.heldAmount = 0,
    this.version,
    this.buildNumber,
    this.downloadUrl,
    this.changelog,
    this.force = false,
  });

  InboxItem copyWith({
    bool? read,
    DateTime? occurredAt,
    bool? needsCategory,
    String? chosenName,
    bool clearChosenName = false,
    bool? refunded,
    bool? categorySkipped,
    bool? held,
    double? heldAmount,
  }) {
    return InboxItem(
      id: id,
      kind: kind,
      createdAt: createdAt,
      read: read ?? this.read,
      occurredAt: occurredAt ?? this.occurredAt,
      transactionId: transactionId,
      bank: bank,
      amount: amount,
      debit: debit,
      preview: preview,
      needsCategory: needsCategory ?? this.needsCategory,
      suggestions: suggestions,
      hasOtherCategories: hasOtherCategories,
      chosenName: clearChosenName ? null : (chosenName ?? this.chosenName),
      refunded: refunded ?? this.refunded,
      categorySkipped: categorySkipped ?? this.categorySkipped,
      held: held ?? this.held,
      heldAmount: heldAmount ?? this.heldAmount,
      version: version,
      buildNumber: buildNumber,
      downloadUrl: downloadUrl,
      changelog: changelog,
      force: force,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'read': read,
    'occurredAt': occurredAt?.millisecondsSinceEpoch,
    'transactionId': transactionId,
    'bank': bank,
    'amount': amount,
    'debit': debit,
    'preview': preview,
    'needsCategory': needsCategory,
    'suggestions': [for (final item in suggestions) item.toJson()],
    'hasOtherCategories': hasOtherCategories,
    'chosenName': chosenName,
    'refunded': refunded,
    'categorySkipped': categorySkipped,
    'held': held,
    'heldAmount': heldAmount,
    'version': version,
    'buildNumber': buildNumber,
    'downloadUrl': downloadUrl,
    'changelog': changelog,
    'force': force,
  };

  factory InboxItem.fromJson(Map<String, dynamic> json) {
    final suggestions = <SuggestedCategory>[];
    final rawSuggestions = json['suggestions'];
    if (rawSuggestions is List) {
      for (final item in rawSuggestions) {
        if (item is Map) {
          suggestions.add(
            SuggestedCategory.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    return InboxItem(
      id: json['id']?.toString() ?? '',
      kind: json['kind'] == InboxKind.update.name
          ? InboxKind.update
          : InboxKind.transaction,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as num?)?.toInt() ?? 0,
      ),
      read: json['read'] == true,
      occurredAt: json['occurredAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              (json['occurredAt'] as num).toInt(),
            ),
      transactionId: (json['transactionId'] as num?)?.toInt(),
      bank: json['bank']?.toString(),
      amount: (json['amount'] as num?)?.toDouble(),
      debit: json['debit'] is bool ? json['debit'] as bool : null,
      preview: json['preview']?.toString(),
      needsCategory: json['needsCategory'] == true,
      suggestions: suggestions,
      hasOtherCategories: json['hasOtherCategories'] == true,
      chosenName: json['chosenName']?.toString(),
      refunded: json['refunded'] == true,
      categorySkipped: json['categorySkipped'] == true,
      held: json['held'] == true,
      heldAmount: (json['heldAmount'] as num?)?.toDouble() ?? 0,
      version: json['version']?.toString(),
      buildNumber: (json['buildNumber'] as num?)?.toInt(),
      downloadUrl: json['downloadUrl']?.toString(),
      changelog: json['changelog']?.toString(),
      force: json['force'] == true,
    );
  }
}

class ArrivalPlan {
  final bool seeded;
  final Set<int> seenIds;
  final List<InboxItem> items;
  final List<TransactionEntity> fresh;

  const ArrivalPlan({
    required this.seeded,
    required this.seenIds,
    required this.items,
    required this.fresh,
  });
}

const inboxItemLimit = 40;

int unreadCountOf(List<InboxItem> items) =>
    items.where((item) => !item.read).length;

List<InboxItem> markInboxRead(List<InboxItem> items) {
  return [
    for (final item in items) item.read ? item : item.copyWith(read: true),
  ];
}

String smsPreview(String raw) {
  final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (line.length <= 90) return line;
  return '${line.substring(0, 87)}...';
}

String updateInboxId(String version, int? buildNumber) =>
    'update-$version-${buildNumber ?? 0}';

InboxItem transactionNotice({
  required TransactionEntity transaction,
  required List<SuggestedCategory> suggestions,
  bool hasOtherCategories = false,
  String? Function(TransactionEntity transaction)? categoryNameFor,
  required DateTime now,
}) {
  final id = transaction.id!;
  final needsCategory =
      transaction.categoryTagId == null && transaction.amount.abs() > 0;
  final refunded = (transaction.categoryAmount ?? 0) < -0.0001;
  final categoryName = categoryNameFor?.call(transaction)?.trim();
  return InboxItem(
    id: 'tx-$id',
    kind: InboxKind.transaction,
    createdAt: now,
    read: false,
    occurredAt: transaction.date,
    transactionId: id,
    bank: transaction.bank,
    amount: transaction.amount,
    debit: transaction.type == TransactionType.debit,
    preview: smsPreview(transaction.rawSms),
    needsCategory: needsCategory,
    suggestions: needsCategory ? suggestions : const [],
    hasOtherCategories: needsCategory && hasOtherCategories,
    chosenName: categoryName != null && categoryName.isNotEmpty
        ? categoryName
        : null,
    refunded: refunded,
  );
}

TagType? refundCategoryType(InboxItem item) {
  if (item.kind != InboxKind.transaction) return null;
  if (item.debit == true) return TagType.income;
  if (item.debit == false) return TagType.expense;
  return null;
}

class RefundTarget {
  final DateTime day;
  final int tagId;
  final String name;
  final TagType type;
  final double amount;

  const RefundTarget({
    required this.day,
    required this.tagId,
    required this.name,
    required this.type,
    required this.amount,
  });
}

InboxItem chooseInboxRefund(InboxItem item, String name) {
  return item.copyWith(
    needsCategory: false,
    categorySkipped: false,
    chosenName: name,
    refunded: true,
  );
}

class HistoryCashShift {
  final DateTime day;
  final double delta;

  const HistoryCashShift({required this.day, required this.delta});
}

/// Moves a manual refund's cash off [from] and onto [to].
/// A credit brings money in. A debit takes money out.
/// The same day is left alone, because that transfer already landed there.
List<HistoryCashShift> refundCashShifts({
  required bool debit,
  required double amount,
  required DateTime from,
  required DateTime to,
}) {
  if (amount <= categoryAmountEpsilon) return const [];
  final fromDay = categoryDay(from);
  final toDay = categoryDay(to);
  if (fromDay == toDay) return const [];
  final signed = debit ? -amount : amount;
  return [
    HistoryCashShift(day: fromDay, delta: -signed),
    HistoryCashShift(day: toDay, delta: signed),
  ];
}

/// Keeps the original clock time and moves the recorded transfer onto [day].
DateTime recordedAtOnDay(DateTime original, DateTime day) {
  return DateTime(
    day.year,
    day.month,
    day.day,
    original.hour,
    original.minute,
    original.second,
    original.millisecond,
    original.microsecond,
  );
}

bool sameRecordedDay(DateTime a, DateTime b) =>
    categoryDay(a) == categoryDay(b);

/// Moves a recorded transfer's cash from [from] onto [to].
/// [delta] is the signed source change: money out is negative.
List<HistoryCashShift> moveRecordedCashShifts({
  required double delta,
  required DateTime from,
  required DateTime to,
}) {
  if (delta.abs() <= categoryAmountEpsilon) return const [];
  final fromDay = categoryDay(from);
  final toDay = categoryDay(to);
  if (fromDay == toDay) return const [];
  return [
    HistoryCashShift(day: fromDay, delta: -delta),
    HistoryCashShift(day: toDay, delta: delta),
  ];
}

/// Puts a hand-picked refund's cash back on the transfer day.
/// An automatic refund never moved the cash, so it stays where it is.
List<HistoryCashShift> undoRefundCashShifts({
  required bool debit,
  required DateTime transactionDay,
  required Map<DateTime, double> slices,
  required bool handPicked,
}) {
  if (!handPicked) return const [];
  final shifts = <HistoryCashShift>[];
  for (final entry in slices.entries) {
    if (entry.value >= -categoryAmountEpsilon) continue;
    shifts.addAll(
      refundCashShifts(
        debit: debit,
        amount: -entry.value,
        from: entry.key,
        to: transactionDay,
      ),
    );
  }
  return shifts;
}

String inboxCategoryStatus({
  required bool arabic,
  required String? chosenName,
  required bool refunded,
}) {
  if (refunded) {
    if (chosenName == null || chosenName.trim().isEmpty) {
      return arabic ? 'المبلغ ده استرداد' : 'This amount was refunded';
    }
    return arabic
        ? 'اترجعت من ${chosenName.trim()}'
        : 'Refunded from ${chosenName.trim()}';
  }
  return arabic ? 'اتحفظت في $chosenName' : 'Saved in $chosenName';
}

TagType? categoryTypeFor(InboxItem item) {
  if (item.kind != InboxKind.transaction) return null;
  if (item.suggestions.isNotEmpty) return item.suggestions.first.type;
  if (item.debit == true) return TagType.expense;
  if (item.debit == false) return TagType.income;
  return null;
}

InboxItem chooseInboxCategory(InboxItem item, String name) {
  return item.copyWith(
    needsCategory: false,
    categorySkipped: false,
    chosenName: name,
    refunded: false,
    held: false,
    heldAmount: 0,
  );
}

InboxItem chooseInboxHeld(InboxItem item, double heldAmount) {
  return item.copyWith(
    needsCategory: false,
    categorySkipped: true,
    clearChosenName: true,
    refunded: false,
    held: true,
    heldAmount: heldAmount,
  );
}

InboxItem clearInboxHeld(InboxItem item) {
  return item.copyWith(
    needsCategory: true,
    categorySkipped: false,
    held: false,
    heldAmount: 0,
  );
}

/// Leaves the transfer uncategorized and stops asking on this card.
/// A category already saved on the card stays put.
InboxItem skipInboxCategory(InboxItem item) {
  if (item.chosenName != null) return item;
  return item.copyWith(
    needsCategory: false,
    categorySkipped: true,
    clearChosenName: true,
  );
}

/// Puts the category question back after the person chose no category.
InboxItem undoInboxCategorySkip(InboxItem item) {
  if (!item.categorySkipped) return item;
  return item.copyWith(needsCategory: true, categorySkipped: false);
}

/// Drops a saved category and leaves the card as "no category".
InboxItem clearInboxCategory(InboxItem item) {
  return item.copyWith(
    needsCategory: false,
    categorySkipped: true,
    clearChosenName: true,
    refunded: false,
  );
}

List<InboxItem> capInbox(List<InboxItem> items) {
  if (items.length <= inboxItemLimit) return items;
  return items.take(inboxItemLimit).toList();
}

/// Drops one card from the list. The transfer itself stays saved.
List<InboxItem> removeInboxItem(List<InboxItem> items, String id) {
  return [
    for (final item in items)
      if (item.id != id) item,
  ];
}

/// The first snapshot remembers transfers that were already saved.
/// [baselineIds] are the ids from before this sync, so a transfer that
/// arrives during that sync still shows up. An empty baseline means this
/// is the first import, and that history stays out of the bell.
ArrivalPlan planBankArrivals({
  required bool seeded,
  required Set<int> seenIds,
  required List<InboxItem> items,
  required List<TransactionEntity> transactions,
  required List<SuggestedCategory> Function(TransactionEntity transaction)
  suggestionsFor,
  bool Function(TransactionEntity transaction)? hasOtherCategoriesFor,
  String? Function(TransactionEntity transaction)? categoryNameFor,
  required DateTime now,
  Set<int>? baselineIds,
}) {
  final known = {
    for (final transaction in transactions)
      if (transaction.id != null) transaction.id!,
  };
  var remembered = seenIds;
  if (!seeded) {
    final baseline = baselineIds ?? known;
    if (baseline.isEmpty) {
      return ArrivalPlan(
        seeded: true,
        seenIds: known,
        items: items,
        fresh: const [],
      );
    }
    remembered = baseline;
  }

  final arrivals = transactions.where((transaction) {
    final id = transaction.id;
    return id != null && !remembered.contains(id);
  }).toList()..sort((a, b) => b.date.compareTo(a.date));

  if (arrivals.isEmpty) {
    return ArrivalPlan(
      seeded: true,
      seenIds: remembered,
      items: items,
      fresh: const [],
    );
  }

  final notices = [
    for (final transaction in arrivals)
      transactionNotice(
        transaction: transaction,
        suggestions: suggestionsFor(transaction),
        hasOtherCategories: hasOtherCategoriesFor?.call(transaction) ?? false,
        categoryNameFor: categoryNameFor,
        now: now,
      ),
  ];
  return ArrivalPlan(
    seeded: true,
    seenIds: {...remembered, ...known},
    items: capInbox([...notices, ...items]),
    fresh: arrivals,
  );
}

List<SuggestedCategory> suggestionsForTransaction({
  required TransactionEntity transaction,
  required List<Tag> tags,
  required Map<int, int> usageByTagId,
  List<CategorySpendSample> history = const [],
}) {
  if (transaction.categoryTagId != null || transaction.amount.abs() == 0) {
    return const [];
  }
  final type = transaction.type == TransactionType.debit
      ? TagType.expense
      : TagType.income;
  return suggestLikelyCategories(
    type: type,
    tags: tags,
    usageByTagId: usageByTagId,
    history: history,
    amount: transaction.amount.abs(),
    at: transaction.date,
  );
}

/// [offer] null means the installed app is current, so update cards go away.
/// The same offer keeps its read state.
/// A dismissed offer stays gone until a newer version is offered.
List<InboxItem> planUpdateOffer(
  List<InboxItem> items, {
  InboxItem? offer,
  Set<String> dismissedIds = const {},
}) {
  final rest = [
    for (final item in items)
      if (item.kind != InboxKind.update) item,
  ];
  if (offer == null) return rest;
  if (dismissedIds.contains(offer.id)) return rest;
  for (final item in items) {
    if (item.id == offer.id) return capInbox([item, ...rest]);
  }
  return capInbox([offer, ...rest]);
}
