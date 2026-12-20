import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/model/money_source_change.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/transaction_category_assigner.dart';
import 'package:money_traker/sms/template_engine/sms_template_mobile_store.dart';
import 'package:money_traker/store/money_storage.dart';
import 'package:money_traker/data/database_helper.dart';

/// How much of a spend can come out of held-aside money.
double heldTakeForSpend({required double hidden, required double spend}) {
  if (hidden <= 0 || spend <= 0) return 0;
  return spend < hidden ? spend : hidden;
}

/// Owned history ignores the held part of a source change.
double ownedHistoryDelta({required double delta, required double heldDelta}) {
  return delta - heldDelta;
}

class HeldMoneyService {
  HeldMoneyService._();
  static final HeldMoneyService instance = HeldMoneyService._();

  final _storage = MoneyStorage();
  final _db = DatabaseHelper.instance;

  Future<double> heldOnSource(int sourceId) async {
    final sources = await _storage.getMoneySources();
    for (final source in sources) {
      if (source.id == sourceId) return source.hiddenAmount;
    }
    return 0;
  }

  Future<int?> sourceIdForInbox(InboxItem item) async {
    final recorded = await recordedChangeForInbox(item);
    return recorded?.sourceId;
  }

  Future<MoneySourceChange?> recordedChangeForInbox(InboxItem item) async {
    final transactionId = item.transactionId;
    if (transactionId == null) return null;
    final transaction = await _db.getTransactionById(transactionId);
    if (transaction == null) return null;
    final hash = transaction.smsHash?.trim() ?? '';
    final application = hash.isEmpty
        ? null
        : await SmsTemplateMobileStore.instance.getActiveApplicationByHash(
            hash,
          );
    final signed =
        application?.delta ??
        (transaction.type == TransactionType.debit
            ? -transaction.amount.abs()
            : transaction.amount.abs());
    return _storage.findRecordedSourceChange(
      operationKey: hash.isEmpty ? null : 'sms-template-v2:$hash',
      sourceId: application?.sourceId,
      delta: signed,
      createdAt: transaction.date,
    );
  }

  /// Marks a recorded bank transfer as held, or as spend taken from held.
  /// History loses that amount, and any category on the transfer is cleared
  /// when the whole movement is held.
  Future<double> markInboxHeld(InboxItem item) async {
    final transactionId = item.transactionId;
    if (transactionId == null) {
      throw StateError('Transaction is no longer saved');
    }
    final transaction = await _db.getTransactionById(transactionId);
    if (transaction == null) {
      throw StateError('Transaction is no longer saved');
    }
    final change = await recordedChangeForInbox(item);
    if (change == null || change.id == null) {
      throw StateError('This transfer is not linked to a money source');
    }
    if (change.heldDelta.abs() > 0.0000001) return change.heldDelta.abs();

    final sources = await _storage.getMoneySources();
    MoneySource? source;
    for (final candidate in sources) {
      if (candidate.id == change.sourceId) source = candidate;
    }
    if (source == null || source.id == null) {
      throw StateError('This transfer is not linked to a money source');
    }

    final debit = change.deltaAmount < 0;
    final movement = change.deltaAmount.abs();
    late final double heldDelta;
    late final double nextHidden;
    if (debit) {
      final take = heldTakeForSpend(
        hidden: source.hiddenAmount,
        spend: movement,
      );
      if (take <= 0.0000001) {
        throw StateError('This source has no held money');
      }
      heldDelta = -take;
      nextHidden = source.hiddenAmount - take;
    } else {
      final room = source.amount - source.hiddenAmount;
      final hold = movement < room ? movement : room;
      if (hold <= 0.0000001) {
        throw StateError('This source cannot hold more money');
      }
      heldDelta = hold;
      nextHidden = source.hiddenAmount + hold;
    }

    await _storage.updateMoneySource(
      source.copyWith(hiddenAmount: nextHidden < 0 ? 0 : nextHidden),
    );
    await _storage.updateMoneySourceChangeHeld(
      change.id!,
      heldDelta: heldDelta,
      note: debit ? 'From held aside' : 'Held aside',
    );
    await _storage.applyAmountDeltaToHistory(transaction.date, -heldDelta);

    final ownedLeft = ownedHistoryDelta(
      delta: change.deltaAmount,
      heldDelta: heldDelta,
    );
    if (ownedLeft.abs() <= 0.0000001 && transaction.categoryTagId != null) {
      await TransactionCategoryAssigner.instance.clear(transaction);
    }
    return heldDelta.abs();
  }

  Future<void> unmarkInboxHeld(InboxItem item) async {
    final transactionId = item.transactionId;
    if (transactionId == null) return;
    final transaction = await _db.getTransactionById(transactionId);
    if (transaction == null) return;
    final change = await recordedChangeForInbox(item);
    if (change == null || change.id == null) return;
    if (change.heldDelta.abs() <= 0.0000001) return;

    final sources = await _storage.getMoneySources();
    MoneySource? source;
    for (final candidate in sources) {
      if (candidate.id == change.sourceId) source = candidate;
    }
    if (source == null) return;

    var nextHidden = source.hiddenAmount - change.heldDelta;
    if (nextHidden < 0) nextHidden = 0;
    if (nextHidden > source.amount) nextHidden = source.amount;
    await _storage.updateMoneySource(source.copyWith(hiddenAmount: nextHidden));
    await _storage.updateMoneySourceChangeHeld(
      change.id!,
      heldDelta: 0,
      note: change.note,
    );
    await _storage.applyAmountDeltaToHistory(
      transaction.date,
      change.heldDelta,
    );
  }
}
