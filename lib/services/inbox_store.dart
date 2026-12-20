import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:money_traker/data/database_helper.dart';
import 'package:money_traker/services/dictionary_shortcut.dart';
import 'package:money_traker/sms/template_engine/sms_template_mobile_store.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/app_update.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/category_suggestions.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/prediction_history.dart';
import 'package:money_traker/services/held_money.dart';
import 'package:money_traker/services/manual_category_guard.dart';
import 'package:money_traker/services/sms_category_applier.dart';
import 'package:money_traker/services/transaction_category_assigner.dart';
import 'package:money_traker/sms/sms_category_plan.dart';
import 'package:money_traker/store/money_storage.dart';

class InboxStore extends ChangeNotifier {
  InboxStore._();
  static final InboxStore instance = InboxStore._();

  static const _itemsKey = 'inbox.items';
  static const _seenKey = 'inbox.seen_ids';
  static const _seededKey = 'inbox.seeded';
  static const _dismissedUpdatesKey = 'inbox.dismissed_update_ids';

  final _storage = MoneyStorage();
  final _db = DatabaseHelper.instance;

  List<InboxItem> items = const [];
  bool _loaded = false;
  bool _seeded = false;
  Set<int> _seen = {};
  Set<String> _dismissedUpdates = {};
  Future<void> _tail = Future<void>.value();

  int get unreadCount => unreadCountOf(items);

  Future<void> ensureLoaded() {
    return _serial(() async {
      if (_loaded) return;
      await _read();
      _loaded = true;
      notifyListeners();
    });
  }

  Future<List<TransactionEntity>> recordBankArrivals(
    List<TransactionEntity> transactions, {
    Set<int>? baselineIds,
  }) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final tags = await _loadTags();
      final usage = await _popularity();
      final history = await loadCategorySpendHistory();
      final plan = planBankArrivals(
        seeded: _seeded,
        seenIds: _seen,
        items: items,
        transactions: transactions,
        baselineIds: baselineIds,
        now: DateTime.now(),
        suggestionsFor: (transaction) => suggestionsForTransaction(
          transaction: transaction,
          tags: tags,
          usageByTagId: usage,
          history: history,
        ),
        categoryNameFor: (transaction) {
          final id = transaction.categoryTagId;
          if (id == null) return null;
          for (final tag in tags) {
            if (tag.id == id) return tag.name;
          }
          return null;
        },
        hasOtherCategoriesFor: (transaction) {
          final type = transaction.type == TransactionType.debit
              ? TagType.expense
              : TagType.income;
          final available = tags.where((tag) {
            final name = tag.name.trim().toLowerCase();
            return tag.type == type &&
                tag.id != null &&
                name.isNotEmpty &&
                name != 'others';
          });
          return available.length >
              suggestionsForTransaction(
                transaction: transaction,
                tags: tags,
                usageByTagId: usage,
                history: history,
              ).length;
        },
      );
      _seeded = plan.seeded;
      _seen = plan.seenIds;
      items = plan.items;
      await _write();
      notifyListeners();
      return plan.fresh;
    });
  }

  Future<void> syncUpdateOffer(UpdateOffer? offer) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final card = offer == null
          ? null
          : InboxItem(
              id: updateInboxId(offer.version, offer.buildNumber),
              kind: InboxKind.update,
              createdAt: DateTime.now(),
              read: false,
              version: offer.version,
              buildNumber: offer.buildNumber,
              downloadUrl: offer.downloadUrl,
              changelog: offer.changelog,
              force: offer.force,
            );
      items = planUpdateOffer(
        items,
        offer: card,
        dismissedIds: _dismissedUpdates,
      );
      await _write();
      notifyListeners();
    });
  }

  /// Removes the card from the inbox. A bank transfer stays in History.
  /// A dismissed update stays hidden until a newer version is offered.
  Future<void> deleteItem(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      items = removeInboxItem(items, itemId);
      if (item.kind == InboxKind.update) {
        _dismissedUpdates = {..._dismissedUpdates, item.id};
      }
      await _write();
      notifyListeners();
    });
  }

  Future<void> markAllRead() {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final next = markInboxRead(items);
      final changed =
          next.length != items.length ||
          next.asMap().entries.any(
            (entry) => entry.value.read != items[entry.key].read,
          );
      items = next;
      if (changed) await _write();
      notifyListeners();
    });
  }

  Future<void> chooseCategory(String itemId, SuggestedCategory choice) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      final name = choice.name.trim();
      final transactionId = item.transactionId;
      if (transactionId == null ||
          name.isEmpty ||
          name.toLowerCase() == 'others') {
        return;
      }
      final transaction = await _db.getTransactionById(transactionId);
      if (transaction == null) {
        throw StateError('Transaction is no longer saved');
      }
      if (item.held) {
        await HeldMoneyService.instance.unmarkInboxHeld(item);
      }
      final latest = await _db.getTransactionById(transactionId) ?? transaction;
      final handPicked = await _wasHandPicked(latest);
      final tag = await TransactionCategoryAssigner.instance.assign(
        transaction: latest,
        name: name,
        type: choice.type,
      );
      await _moveRefundCashBack(latest, handPicked: handPicked);
      final next = [...items];
      next[index] = chooseInboxCategory(item, tag.name);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<double> heldAvailable(InboxItem item) async {
    final sourceId = await HeldMoneyService.instance.sourceIdForInbox(item);
    if (sourceId == null) return 0;
    return HeldMoneyService.instance.heldOnSource(sourceId);
  }

  Future<void> markHeld(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      if (item.kind != InboxKind.transaction) return;
      if (item.held) return;
      final heldAmount = await HeldMoneyService.instance.markInboxHeld(item);
      final next = [...items];
      next[index] = chooseInboxHeld(item, heldAmount);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<void> unmarkHeld(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      if (!item.held) return;
      await HeldMoneyService.instance.unmarkInboxHeld(item);
      final next = [...items];
      next[index] = clearInboxHeld(item);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<void> skipCategory(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      final skipped = skipInboxCategory(item);
      if (identical(skipped, item)) return;
      final next = [...items];
      next[index] = skipped;
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<void> undoCategorySkip(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      final restored = undoInboxCategorySkip(item);
      if (identical(restored, item)) return;
      final next = [...items];
      next[index] = restored;
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<void> clearCategory(String itemId) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      final transactionId = item.transactionId;
      if (transactionId == null) return;
      final transaction = await _db.getTransactionById(transactionId);
      if (transaction == null) {
        throw StateError('Transaction is no longer saved');
      }
      final handPicked = await _wasHandPicked(transaction);
      await TransactionCategoryAssigner.instance.clear(transaction);
      await _moveRefundCashBack(transaction, handPicked: handPicked);
      final next = [...items];
      next[index] = clearInboxCategory(item);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  /// Moves a recorded bank transfer onto [day].
  /// The source balance stays the same. History, category, and the card date follow.
  Future<void> moveRecordedDay(String itemId, DateTime day) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      if (item.kind != InboxKind.transaction) return;
      final transactionId = item.transactionId;
      if (transactionId == null) return;
      final transaction = await _db.getTransactionById(transactionId);
      if (transaction == null) {
        throw StateError('Transaction is no longer saved');
      }
      if (sameRecordedDay(transaction.date, day)) return;

      final recordedAt = recordedAtOnDay(transaction.date, day);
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
      final change = await _storage.findRecordedSourceChange(
        operationKey: hash.isEmpty ? null : 'sms-template-v2:$hash',
        sourceId: application?.sourceId,
        delta: signed,
        createdAt: transaction.date,
      );
      final handPicked = await _wasHandPicked(transaction);
      final refunded =
          (transaction.categoryAmount ?? 0) < -categoryAmountEpsilon;
      final cashAlreadyOnRefundDay = refunded && handPicked;

      if (!cashAlreadyOnRefundDay) {
        await _applyHistoryShifts(
          moveRecordedCashShifts(
            delta: change?.ownedDelta ?? signed,
            from: transaction.date,
            to: recordedAt,
          ),
        );
      }
      final changeId = change?.id;
      if (changeId != null) {
        await _storage.updateMoneySourceChangeCreatedAt(changeId, recordedAt);
      }
      await _db.setTransactionDate(transactionId, recordedAt);
      final applicationId = application?.id;
      if (applicationId != null) {
        await SmsTemplateMobileStore.instance.updateOccurredAt(
          applicationId,
          recordedAt,
        );
      }

      final moved = transaction.copyWith(date: recordedAt);
      if (refunded && !handPicked && transaction.categoryTagId != null) {
        final tags = await _storage.getTags();
        Tag? tag;
        for (final candidate in tags) {
          if (candidate.id == transaction.categoryTagId) tag = candidate;
        }
        if (tag != null) {
          final opening = tag.id == null
              ? <DateTime, double>{}
              : await _storage.amountsForTag(tag.id!);
          final refundedTag = await TransactionCategoryAssigner.instance.refund(
            transaction: moved,
            name: tag.name,
            type: tag.type,
            opening: opening,
          );
          final next = [...items];
          next[index] = refundedTag == null
              ? item.copyWith(
                  occurredAt: recordedAt,
                  needsCategory: true,
                  clearChosenName: true,
                  refunded: false,
                  categorySkipped: false,
                )
              : item.copyWith(occurredAt: recordedAt);
          items = next;
          await _write();
          notifyListeners();
          return;
        }
      } else if (!refunded) {
        await TransactionCategoryAssigner.instance.moveToDay(
          transaction: transaction,
          day: recordedAt,
        );
      }

      final next = [...items];
      next[index] = item.copyWith(occurredAt: recordedAt);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<void> refundOnDay(String itemId, RefundTarget target) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return;
      final item = items[index];
      final transactionId = item.transactionId;
      if (transactionId == null) return;
      final transaction = await _db.getTransactionById(transactionId);
      if (transaction == null) {
        throw StateError('Transaction is no longer saved');
      }
      final dayId = await _storage.dayIdFor(target.day);
      if (dayId == null) {
        throw StateError('That day is not in History');
      }
      final rows = await _storage.getDeltaEntriesForDayDetailed(dayId);
      var available = 0.0;
      for (final row in rows) {
        if (row['tagId'] != target.tagId) continue;
        if (((row['autoBalanced'] as num?) ?? 0) > 0) continue;
        available += ((row['amount'] as num?) ?? 0).toDouble();
      }
      final handPicked = await _wasHandPicked(transaction);
      final tag = await TransactionCategoryAssigner.instance.refundOnDay(
        transaction: transaction,
        name: target.name,
        type: target.type,
        day: target.day,
        available: available,
      );
      if (tag == null) {
        throw StateError('That category has nothing left on that day');
      }
      await _applyHistoryShifts(
        undoRefundCashShifts(
          debit: transaction.type == TransactionType.debit,
          transactionDay: transaction.date,
          slices: sumCategorySlices(slicesFromTransaction(transaction)),
          handPicked: handPicked,
        ),
      );
      final updated = await _db.getTransactionById(transactionId);
      final taken = -((updated?.categoryAmount) ?? 0);
      await _applyHistoryShifts(
        refundCashShifts(
          debit: transaction.type == TransactionType.debit,
          amount: taken,
          from: transaction.date,
          to: target.day,
        ),
      );
      final next = [...items];
      next[index] = chooseInboxRefund(item, tag.name);
      items = next;
      await _write();
      notifyListeners();
    });
  }

  Future<List<RefundTarget>> refundTargets(InboxItem item) async {
    final type = refundCategoryType(item);
    if (type == null) return const [];
    return refundTargetsFor(type);
  }

  Future<List<RefundTarget>> refundTargetsFor(TagType type) async {
    final days = await _storage.getTotalMoneyDays();
    days.sort((a, b) => b.date.compareTo(a.date));
    final targets = <RefundTarget>[];
    for (final day in days) {
      final dayId = day.id;
      if (dayId == null) continue;
      final rows = await _storage.getDeltaEntriesForDayDetailed(dayId);
      for (final row in rows) {
        if (((row['autoBalanced'] as num?) ?? 0) > 0) continue;
        final amount = ((row['amount'] as num?) ?? 0).toDouble();
        if (amount <= 0.0001) continue;
        final tagType = TagTypeDb.fromDb(row['tagType'] as String);
        if (tagType != type) continue;
        final name = (row['tagName'] as String?)?.trim() ?? '';
        if (!_choosableCategory(name)) continue;
        final tagId = (row['tagId'] as num?)?.toInt();
        if (tagId == null) continue;
        targets.add(
          RefundTarget(
            day: DateTime(day.date.year, day.date.month, day.date.day),
            tagId: tagId,
            name: name,
            type: tagType,
            amount: amount,
          ),
        );
      }
    }
    return targets;
  }

  Future<List<SuggestedCategory>> categoriesFor(InboxItem item) async {
    final type = categoryTypeFor(item);
    if (type == null) return const [];
    final tags = await _storage.getTags(type: type);
    final usage = await _popularity();
    final history = await loadCategorySpendHistory();
    final ranked = suggestLikelyCategories(
      type: type,
      tags: tags,
      usageByTagId: usage,
      history: history,
      amount: item.amount,
      at: item.occurredAt ?? item.createdAt,
      limit: tags.length,
      fillFallbacks: false,
    );
    final seen = {for (final item in ranked) item.name.trim().toLowerCase()};
    return [
      ...ranked,
      for (final tag in tags)
        if (tag.id != null &&
            _choosableCategory(tag.name) &&
            seen.add(tag.name.trim().toLowerCase()))
          SuggestedCategory(
            tagId: tag.id,
            name: tag.name.trim(),
            type: tag.type,
          ),
    ];
  }

  /// Opens the dictionary of this transfer's bank on the message behind it.
  Future<DictionaryShortcut?> dictionaryFor(InboxItem item) async {
    final templates = SmsTemplateMobileStore.instance;
    final banks = await templates.getBanks();
    final id = item.transactionId;
    if (id == null) return null;
    final transaction = await _db.getTransactionById(id);
    if (transaction == null) return null;
    return dictionaryShortcutFor(
      bankName: transaction.bank,
      rawSms: transaction.rawSms,
      smsHash: transaction.smsHash,
      smsId: transaction.smsId,
      date: transaction.date,
      banks: banks,
      messages: await templates.getMessages(),
    );
  }

  /// Files this notification under the category its new dictionary word matched.
  /// Returns the category name when the card changes.
  Future<String?> applyLearnedCategory(
    String itemId, {
    required String bankId,
  }) {
    return _serial(() async {
      if (!_loaded) {
        await _read();
        _loaded = true;
      }
      final index = items.indexWhere((item) => item.id == itemId);
      if (index < 0) return null;
      final item = items[index];
      final rules = await _db.getSmsCategoryRules(bankId: bankId);
      final tags = await _storage.getTags();
      final transactionId = item.transactionId;
      if (transactionId == null) return null;
      final transaction = await _db.getTransactionById(transactionId);
      if (transaction == null || transaction.amount <= categoryAmountEpsilon) {
        return null;
      }
      if ((await ManualCategoryGuard.ids()).contains(transactionId)) {
        return null;
      }
      final choice = SmsCategoryApplier.instance.match(
        body: transaction.rawSms,
        debit: transaction.type == TransactionType.debit,
        rules: rules,
        tags: tags,
      );
      if (choice == null) return null;

      final String name;
      final bool refunded;
      if (choice.reduces) {
        final tagId = choice.tag.id;
        final opening = tagId == null
            ? <DateTime, double>{}
            : await _storage.amountsForTag(tagId);
        final tag = await TransactionCategoryAssigner.instance.refund(
          transaction: transaction,
          name: choice.tag.name,
          type: choice.tag.type,
          opening: opening,
        );
        if (tag == null) return null;
        name = tag.name;
        refunded = true;
      } else {
        final tag = await TransactionCategoryAssigner.instance.assign(
          transaction: transaction,
          name: choice.tag.name,
          type: choice.tag.type,
        );
        name = tag.name;
        refunded = false;
      }
      final next = [...items];
      next[index] = refunded
          ? chooseInboxRefund(item, name)
          : chooseInboxCategory(item, name);
      items = next;
      await _write();
      notifyListeners();
      return name;
    });
  }

  bool _choosableCategory(String name) {
    final trimmed = name.trim().toLowerCase();
    return trimmed.isNotEmpty && trimmed != 'others';
  }

  Future<bool> _wasHandPicked(TransactionEntity transaction) async {
    final id = transaction.id;
    if (id == null) return false;
    return (await ManualCategoryGuard.ids()).contains(id);
  }

  /// A hand-picked refund moved cash onto another day. Putting the transfer
  /// back in a normal category, or clearing it, returns that cash.
  /// [handPicked] is read before the category write, which marks the choice.
  Future<void> _moveRefundCashBack(
    TransactionEntity transaction, {
    required bool handPicked,
  }) async {
    await _applyHistoryShifts(
      undoRefundCashShifts(
        debit: transaction.type == TransactionType.debit,
        transactionDay: transaction.date,
        slices: sumCategorySlices(slicesFromTransaction(transaction)),
        handPicked: handPicked,
      ),
    );
  }

  Future<void> _applyHistoryShifts(List<HistoryCashShift> shifts) async {
    for (final shift in shifts) {
      await _storage.applyAmountDeltaToHistory(shift.day, shift.delta);
    }
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final run = _tail.then((_) => action());
    _tail = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<List<Tag>> _loadTags() async {
    try {
      return await _storage.getTags();
    } catch (e) {
      debugPrint('Inbox categories unavailable: $e');
      return const [];
    }
  }

  Future<Map<int, int>> _popularity() async {
    final usage = <int, int>{};
    try {
      final fromDays = await _storage.tagUsageCounts();
      final fromTransactions = await _db.transactionCategoryCounts();
      usage.addAll(fromDays);
      for (final entry in fromTransactions.entries) {
        usage[entry.key] = (usage[entry.key] ?? 0) + entry.value;
      }
    } catch (e) {
      debugPrint('Inbox category ranking unavailable: $e');
    }
    return usage;
  }

  Future<void> _read() async {
    final prefs = await SharedPreferences.getInstance();
    _seeded = prefs.getBool(_seededKey) ?? false;
    _seen = (prefs.getStringList(_seenKey) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .toSet();
    _dismissedUpdates = {
      for (final id
          in prefs.getStringList(_dismissedUpdatesKey) ?? const <String>[])
        if (id.isNotEmpty) id,
    };
    final raw = prefs.getString(_itemsKey);
    if (raw == null || raw.isEmpty) {
      items = const [];
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        items = const [];
        return;
      }
      items = [
        for (final item in decoded)
          if (item is Map) InboxItem.fromJson(Map<String, dynamic>.from(item)),
      ].where((item) => item.id.isNotEmpty).toList();
    } catch (e) {
      debugPrint('Inbox file was not valid: $e');
      items = const [];
    }
  }

  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seededKey, _seeded);
    final seen = [for (final id in _seen) '$id']..sort();
    await prefs.setStringList(_seenKey, seen);
    final dismissed = [..._dismissedUpdates]..sort();
    await prefs.setStringList(_dismissedUpdatesKey, dismissed);
    await prefs.setString(
      _itemsKey,
      jsonEncode([for (final item in items) item.toJson()]),
    );
  }
}
