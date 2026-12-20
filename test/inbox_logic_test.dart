import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_suggestions.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/notification_service.dart';

TransactionEntity _tx({
  required int id,
  required TransactionType type,
  int? categoryTagId,
  double? categoryAmount,
  String bank = 'CIB',
}) {
  return TransactionEntity(
    id: id,
    bank: bank,
    amount: 150,
    type: type,
    date: DateTime(2026, 10, id),
    rawSms: 'Purchase at the market for 150',
    categoryTagId: categoryTagId,
    categoryAmount: categoryAmount,
  );
}

void main() {
  final now = DateTime(2026, 10, 30, 12);

  test('the first snapshot does not notify for transfers already saved', () {
    final plan = planBankArrivals(
      seeded: false,
      seenIds: const {},
      items: const [],
      transactions: [_tx(id: 1, type: TransactionType.debit)],
      suggestionsFor: (_) => const [],
      now: now,
    );

    expect(plan.fresh, isEmpty);
    expect(plan.seeded, isTrue);
    expect(plan.seenIds, {1});
  });

  test('a transfer that arrives on the first sync is announced', () {
    final plan = planBankArrivals(
      seeded: false,
      seenIds: const {},
      items: const [],
      baselineIds: const {1},
      transactions: [
        _tx(id: 1, type: TransactionType.credit, categoryTagId: 3),
        _tx(id: 4, type: TransactionType.debit),
      ],
      suggestionsFor: (_) => const [
        SuggestedCategory(name: 'Food', type: TagType.expense),
        SuggestedCategory(name: 'Transport', type: TagType.expense),
        SuggestedCategory(name: 'Shopping', type: TagType.expense),
      ],
      now: now,
    );

    expect(plan.fresh.map((item) => item.id), [4]);
    expect(plan.items.single.needsCategory, isTrue);
    expect(plan.items.single.suggestions, hasLength(3));
  });

  test('a new uncategorized transfer asks for three categories', () {
    final plan = planBankArrivals(
      seeded: true,
      seenIds: const {1},
      items: const [],
      transactions: [
        _tx(id: 1, type: TransactionType.debit),
        _tx(id: 2, type: TransactionType.debit),
      ],
      suggestionsFor: (transaction) => suggestionsForTransaction(
        transaction: transaction,
        tags: const [
          Tag(id: 4, name: 'Food', type: TagType.expense),
          Tag(id: 5, name: 'Rent', type: TagType.expense),
          Tag(id: 6, name: 'Bills', type: TagType.expense),
          Tag(id: 7, name: 'Health', type: TagType.expense),
        ],
        usageByTagId: const {5: 4, 4: 1},
      ),
      hasOtherCategoriesFor: (_) => true,
      now: now,
    );

    expect(plan.fresh.map((item) => item.id), [2]);
    expect(plan.items, hasLength(1));
    final notice = plan.items.single;
    expect(notice.needsCategory, isTrue);
    expect(notice.debit, isTrue);
    expect(notice.suggestions.map((item) => item.name).toList(), [
      'Rent',
      'Food',
      'Bills',
    ]);
    expect(notice.hasOtherCategories, isTrue);
  });

  test('a transfer that already has a category does not ask again', () {
    final plan = planBankArrivals(
      seeded: true,
      seenIds: const {},
      items: const [],
      transactions: [
        _tx(id: 3, type: TransactionType.credit, categoryTagId: 9),
      ],
      suggestionsFor: (transaction) => suggestionsForTransaction(
        transaction: transaction,
        tags: const [],
        usageByTagId: const {},
      ),
      now: now,
    );

    expect(plan.items.single.needsCategory, isFalse);
    expect(plan.items.single.suggestions, isEmpty);
    expect(plan.items.single.debit, isFalse);
    expect(plan.items.single.refunded, isFalse);
  });

  test('an automatic category stays visible so it can be changed', () {
    final plan = planBankArrivals(
      seeded: true,
      seenIds: const {},
      items: const [],
      transactions: [
        _tx(
          id: 6,
          type: TransactionType.debit,
          categoryTagId: 4,
          categoryAmount: 100,
        ),
      ],
      suggestionsFor: (_) => const [],
      categoryNameFor: (_) => 'Uber',
      now: now,
    );

    final notice = plan.items.single;
    expect(notice.needsCategory, isFalse);
    expect(notice.refunded, isFalse);
    expect(notice.chosenName, 'Uber');
    expect(refundCategoryType(notice), TagType.income);
    final changed = chooseInboxCategory(notice, 'Food');
    expect(changed.chosenName, 'Food');
    expect(changed.refunded, isFalse);
    final refunded = chooseInboxRefund(changed, 'Uber');
    expect(refunded.refunded, isTrue);
    expect(refunded.chosenName, 'Uber');
  });

  test('a manual refund moves the cash onto the chosen day', () {
    final messageDay = DateTime(2026, 11, 3, 9);
    final refundDay = DateTime(2026, 11, 1);

    final credit = refundCashShifts(
      debit: false,
      amount: 50,
      from: messageDay,
      to: refundDay,
    );
    expect(credit.map((shift) => (shift.day, shift.delta)).toList(), [
      (DateTime(2026, 11, 3), -50.0),
      (DateTime(2026, 11, 1), 50.0),
    ]);

    final sameDay = refundCashShifts(
      debit: false,
      amount: 50,
      from: messageDay,
      to: DateTime(2026, 11, 3),
    );
    expect(sameDay, isEmpty);

    final debit = refundCashShifts(
      debit: true,
      amount: 20,
      from: messageDay,
      to: refundDay,
    );
    expect(debit.map((shift) => shift.delta).toList(), [20.0, -20.0]);
  });

  test('moving a recorded transfer takes its cash off the old day', () {
    final from = DateTime(2026, 12, 20, 18, 10);
    final to = DateTime(2026, 12, 18);

    expect(recordedAtOnDay(from, to), DateTime(2026, 12, 18, 18, 10));
    expect(sameRecordedDay(from, DateTime(2026, 12, 20)), isTrue);

    final debit = moveRecordedCashShifts(delta: -80, from: from, to: to);
    expect(debit.map((shift) => (shift.day, shift.delta)).toList(), [
      (DateTime(2026, 12, 20), 80.0),
      (DateTime(2026, 12, 18), -80.0),
    ]);

    final sameDay = moveRecordedCashShifts(
      delta: -80,
      from: from,
      to: DateTime(2026, 12, 20),
    );
    expect(sameDay, isEmpty);
  });

  test('changing the recorded day updates the notification date', () {
    final item = InboxItem(
      id: 'tx-9',
      kind: InboxKind.transaction,
      createdAt: now,
      read: true,
      occurredAt: DateTime(2026, 12, 20, 9),
      transactionId: 9,
    );

    final moved = item.copyWith(occurredAt: DateTime(2026, 12, 18, 9));
    expect(moved.occurredAt, DateTime(2026, 12, 18, 9));
    expect(moved.transactionId, 9);
  });

  test('only a hand-picked refund puts its cash back on the transfer day', () {
    final spentOn = DateTime(2026, 11, 1);
    final messageDay = DateTime(2026, 11, 3);
    final slices = {spentOn: -50.0};

    final manual = undoRefundCashShifts(
      debit: false,
      transactionDay: messageDay,
      slices: slices,
      handPicked: true,
    );
    expect(manual.map((shift) => (shift.day, shift.delta)).toList(), [
      (spentOn, -50.0),
      (messageDay, 50.0),
    ]);

    final automatic = undoRefundCashShifts(
      debit: false,
      transactionDay: messageDay,
      slices: slices,
      handPicked: false,
    );
    expect(automatic, isEmpty);
  });

  test('a refunded transfer says which category the money came back from', () {
    final plan = planBankArrivals(
      seeded: true,
      seenIds: const {},
      items: const [],
      transactions: [
        _tx(
          id: 8,
          type: TransactionType.credit,
          categoryTagId: 7,
          categoryAmount: -50,
        ),
      ],
      suggestionsFor: (_) => const [],
      categoryNameFor: (_) => 'Uber',
      now: now,
    );

    final notice = plan.items.single;
    expect(notice.refunded, isTrue);
    expect(notice.chosenName, 'Uber');
    expect(notice.needsCategory, isFalse);
    expect(
      inboxCategoryStatus(
        arabic: false,
        chosenName: notice.chosenName,
        refunded: notice.refunded,
      ),
      'Refunded from Uber',
    );
    expect(
      inboxCategoryStatus(
        arabic: true,
        chosenName: notice.chosenName,
        refunded: notice.refunded,
      ),
      'اترجعت من Uber',
    );
    expect(InboxItem.fromJson(notice.toJson()).refunded, isTrue);
  });

  test(
    'an update stays in the list until a newer check says the app is current',
    () {
      final offer = InboxItem(
        id: updateInboxId('2.1.0', 3),
        kind: InboxKind.update,
        createdAt: now,
        read: true,
        version: '2.1.0',
        buildNumber: 3,
        downloadUrl: 'https://example.com/app.apk',
      );
      final transfer = InboxItem(
        id: 'tx-1',
        kind: InboxKind.transaction,
        createdAt: now,
        read: false,
      );

      final kept = planUpdateOffer([transfer], offer: offer);
      expect(kept.map((item) => item.id), [offer.id, transfer.id]);

      final again = planUpdateOffer([
        offer.copyWith(read: true),
        transfer,
      ], offer: offer.copyWith(read: false));
      expect(again.first.read, isTrue);

      final current = planUpdateOffer(again);
      expect(current.map((item) => item.id), [transfer.id]);
    },
  );

  test('deleting a notification drops that card and keeps the rest', () {
    final first = InboxItem(
      id: 'tx-1',
      kind: InboxKind.transaction,
      createdAt: now,
      read: true,
    );
    final second = InboxItem(
      id: 'tx-2',
      kind: InboxKind.transaction,
      createdAt: now,
      read: true,
    );

    expect(removeInboxItem([first, second], 'tx-1').map((item) => item.id), [
      'tx-2',
    ]);
    expect(removeInboxItem([first, second], 'missing'), hasLength(2));
  });

  test('a dismissed update stays gone until a newer version is offered', () {
    final offer = InboxItem(
      id: updateInboxId('2.1.0', 3),
      kind: InboxKind.update,
      createdAt: now,
      read: true,
      version: '2.1.0',
      buildNumber: 3,
      downloadUrl: 'https://example.com/app.apk',
    );
    final newer = InboxItem(
      id: updateInboxId('2.2.0', 4),
      kind: InboxKind.update,
      createdAt: now,
      read: false,
      version: '2.2.0',
      buildNumber: 4,
      downloadUrl: 'https://example.com/app.apk',
    );
    final transfer = InboxItem(
      id: 'tx-1',
      kind: InboxKind.transaction,
      createdAt: now,
      read: true,
    );

    final dismissed = planUpdateOffer(
      [transfer],
      offer: offer,
      dismissedIds: {offer.id},
    );
    expect(dismissed.map((item) => item.id), [transfer.id]);

    final next = planUpdateOffer(
      dismissed,
      offer: newer,
      dismissedIds: {offer.id},
    );
    expect(next.map((item) => item.id), [newer.id, transfer.id]);
  });

  test('opening the inbox marks every card read', () {
    final items = [
      InboxItem(
        id: 'tx-1',
        kind: InboxKind.transaction,
        createdAt: now,
        read: false,
      ),
      InboxItem(
        id: 'update-2.1.0-1',
        kind: InboxKind.update,
        createdAt: now,
        read: true,
      ),
    ];

    final next = markInboxRead(items);
    expect(unreadCountOf(items), 1);
    expect(unreadCountOf(next), 0);
    expect(next.first.id, 'tx-1');
  });

  test('skipping a category is remembered and stops the prompt', () {
    final asking = InboxItem(
      id: 'tx-8',
      kind: InboxKind.transaction,
      createdAt: now,
      read: false,
      debit: true,
      needsCategory: true,
      suggestions: const [
        SuggestedCategory(name: 'Food', type: TagType.expense),
      ],
    );

    final skipped = skipInboxCategory(asking);
    final restored = InboxItem.fromJson(skipped.toJson());

    expect(restored.categorySkipped, isTrue);
    expect(restored.needsCategory, isFalse);
    expect(restored.chosenName, isNull);
    expect(restored.suggestions.single.name, 'Food');
  });

  test(
    'an older notification without a skip flag still asks for a category',
    () {
      final restored = InboxItem.fromJson({
        'id': 'tx-8',
        'kind': 'transaction',
        'createdAt': now.millisecondsSinceEpoch,
        'read': false,
        'needsCategory': true,
      });

      expect(restored.categorySkipped, isFalse);
      expect(restored.needsCategory, isTrue);
    },
  );

  test(
    'choosing a category replaces a skipped card and skipping never clears a saved one',
    () {
      final asking = InboxItem(
        id: 'tx-9',
        kind: InboxKind.transaction,
        createdAt: now,
        read: true,
        debit: false,
        needsCategory: true,
      );

      final skipped = skipInboxCategory(asking);
      final chosen = chooseInboxCategory(skipped, 'Salary');
      expect(chosen.categorySkipped, isFalse);
      expect(chosen.needsCategory, isFalse);
      expect(chosen.chosenName, 'Salary');

      final changed = chooseInboxCategory(chosen, 'Gift');
      expect(changed.chosenName, 'Gift');
      expect(skipInboxCategory(changed).chosenName, 'Gift');
      expect(skipInboxCategory(changed).categorySkipped, isFalse);

      final undone = undoInboxCategorySkip(skipped);
      expect(undone.categorySkipped, isFalse);
      expect(undone.needsCategory, isTrue);
      expect(undoInboxCategorySkip(changed).chosenName, 'Gift');
    },
  );

  test('clearing a saved category leaves the card with no category', () {
    final saved = InboxItem(
      id: 'tx-10',
      kind: InboxKind.transaction,
      createdAt: now,
      read: true,
      debit: true,
      needsCategory: false,
      chosenName: 'Food',
    );

    final cleared = clearInboxCategory(saved);

    expect(cleared.chosenName, isNull);
    expect(cleared.categorySkipped, isTrue);
    expect(cleared.needsCategory, isFalse);
  });

  test('a category picker follows the transfer direction', () {
    final expense = InboxItem(
      id: 'tx-1',
      kind: InboxKind.transaction,
      createdAt: now,
      read: false,
      debit: true,
    );
    final credited = InboxItem(
      id: 'tx-2',
      kind: InboxKind.transaction,
      createdAt: now,
      read: false,
      debit: false,
      suggestions: const [
        SuggestedCategory(name: 'Salary', type: TagType.income),
      ],
    );
    final update = InboxItem(
      id: 'update-1',
      kind: InboxKind.update,
      createdAt: now,
      read: false,
    );

    expect(categoryTypeFor(expense), TagType.expense);
    expect(categoryTypeFor(credited), TagType.income);
    expect(categoryTypeFor(update), isNull);
  });

  test('the phone notification names a refund', () {
    final refund = TransactionEntity(
      id: 4,
      bank: 'CIB',
      amount: 50,
      type: TransactionType.credit,
      date: DateTime(2026, 11, 2),
      rawSms: 'Credited 50 from UBER',
      categoryTagId: 7,
      categoryAmount: -50,
    );
    final deposit = TransactionEntity(
      id: 5,
      bank: 'CIB',
      amount: 50,
      type: TransactionType.credit,
      date: DateTime(2026, 11, 2),
      rawSms: 'Credited 50',
    );

    expect(
      syncNotificationAction(refund, categoryNames: const {7: 'Uber'}),
      'استرداد من Uber',
    );
    expect(syncNotificationAction(deposit), 'إيداع');
  });
}
