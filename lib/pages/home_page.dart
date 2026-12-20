import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/mission.dart';
import 'package:money_traker/pages/total_money/total_money_page.dart';
import 'package:money_traker/pages/history/history_page.dart';
import 'package:money_traker/pages/insights/insights_page.dart';
import 'package:money_traker/pages/settings/settings_page.dart';
import 'package:money_traker/store/amount_visibility_store.dart';
import 'package:money_traker/store/money_storage.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/model/money_source_change.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/model/total_money_day.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:money_traker/data/transaction_repository.dart';
import 'package:money_traker/pages/app_update_prompt.dart';
import 'package:money_traker/pages/first_launch_restore.dart';
import 'package:money_traker/pages/widgets/notification_bell.dart';
import 'package:money_traker/services/app_update.dart';
import 'package:money_traker/services/backup_service.dart';
import 'package:money_traker/services/inbox_store.dart';
import 'package:money_traker/services/notification_service.dart';
import 'package:money_traker/services/sms_template_sync_service.dart';
import 'package:money_traker/services/sync_service.dart';
import 'package:money_traker/tour/app_tour.dart';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const HomePage();
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  int _selectedIndex = 0;

  final MoneyStorage _storage = MoneyStorage();
  List<MoneySource> _sources = [];
  List<TotalMoneyDay> _historyDays = [];
  bool _isLoading = true;
  bool _showAmounts = true;

  bool _isSmsSyncing = false;

  Mission? _mission;

  final AppTourAnchors _tourAnchors = AppTourAnchors();
  List<AppTourStep> _tourSteps = const [];
  bool _tourVisible = false;
  int _tourIndex = 0;
  bool _tourCheckStarted = false;
  bool _allowSmsSync = false;
  Completer<void>? _backupAccessResume;
  int _insightsRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InboxStore.instance.addListener(_onInboxChanged);
    unawaited(InboxStore.instance.ensureLoaded());
    _initData();
  }

  void _onInboxChanged() {
    if (mounted) setState(() {});
  }

  List<MoneySource> _webPreviewSources() {
    const names = [
      'Cash',
      'Bank',
      'Wallet',
      'Savings',
      'Salary',
      'Emergency',
      'Travel',
      'Family',
      'Vodafone Cash',
      'USD',
      'Gold',
      'Office',
      'Side work',
      'Goals',
    ];
    return [
      for (var i = 0; i < names.length; i++)
        MoneySource(id: i + 1, name: names[i], amount: 800 + (i * 350)),
    ];
  }

  Widget _notificationBell() {
    return NotificationBell(
      unreadCount: InboxStore.instance.unreadCount,
      onPressed: _openNotifications,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final pending = _backupAccessResume;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
    if (_allowSmsSync) _syncSms();
  }

  @override
  void dispose() {
    InboxStore.instance.removeListener(_onInboxChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _initData() async {
    var showAmounts = _showAmounts;
    var publishBackup = true;
    try {
      showAmounts = await AmountVisibilityStore.load();
      if (!mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      publishBackup = await settleFirstLaunchRestore(
        context,
        waitForSettingsReturn: () {
          final completer = Completer<void>();
          _backupAccessResume = completer;
          return completer.future;
        },
      );
      if (!mounted) return;

      final loadedSources = await _storage.getMoneySources();
      if (loadedSources.isEmpty) {
        // Web preview only. Mobile still starts empty.
        _sources = kIsWeb ? _webPreviewSources() : [];
      } else {
        _sources = loadedSources;
      }

      _historyDays = await _storage.getTotalMoneyDays();
      // Load the latest mission if exists
      final missions = await _storage.getMissions();
      if (missions.isNotEmpty) {
        _mission = missions.last;
      }
      if (publishBackup) {
        await _addOrUpdateTodayHistory();
        unawaited(BackupService.instance.writeAutomaticBackup());
      }
    } catch (e, stack) {
      // Use debugPrint for safer logging in production builds.
      debugPrint('Error in _initData: $e\n$stack');
      if (kIsWeb && _sources.isEmpty) {
        _sources = _webPreviewSources();
      }
    }
    if (!mounted) return;
    setState(() {
      _showAmounts = showAmounts;
      _isLoading = false;
    });
    _allowSmsSync = true;
    unawaited(_syncSms());
    final checked = AppUpdateService.lastSuccessfulCheck;
    if (checked != null) {
      await InboxStore.instance.syncUpdateOffer(checked.offer);
    }
    final offer = AppUpdateService.takePendingOffer();
    if (offer != null && mounted) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await showOptionalUpdateDialog(context, offer);
    }
    if (publishBackup && mounted) _scheduleTourIfNeeded();
  }

  void _setShowAmounts(bool value) {
    setState(() => _showAmounts = value);
    unawaited(AmountVisibilityStore.save(value));
  }

  void _scheduleTourIfNeeded() {
    if (_tourCheckStarted) return;
    _tourCheckStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (!mounted || _tourVisible) return;
        final seen = await AppTourStore.hasSeen();
        if (!mounted || seen || _tourVisible) return;
        _startTour();
      } catch (e, stack) {
        debugPrint('Tour check failed: $e\n$stack');
      }
    });
  }

  void _startTour() {
    final steps = AppTourSteps.compose(
      _tourAnchors,
      hasSources: _sources.isNotEmpty,
      hasHistoryDays: _historyDays.isNotEmpty,
    );
    setState(() {
      _tourSteps = steps;
      _tourIndex = 0;
      _tourVisible = true;
      _selectedIndex = steps.first.tab;
    });
  }

  void _showTourStep(int index) {
    if (index < 0 || index >= _tourSteps.length) return;
    setState(() {
      _tourIndex = index;
      _selectedIndex = _tourSteps[index].tab;
    });
    if (_selectedIndex == AppTourSteps.historyTab) {
      _reloadHistoryDaysOnly();
    }
  }

  void _tourNext() {
    if (_tourIndex >= _tourSteps.length - 1) {
      _finishTour();
      return;
    }
    _showTourStep(_tourIndex + 1);
  }

  void _tourBack() {
    if (_tourIndex == 0) return;
    _showTourStep(_tourIndex - 1);
  }

  Future<void> _finishTour() async {
    if (!mounted) return;
    setState(() {
      _tourVisible = false;
      _tourSteps = const [];
      _tourIndex = 0;
    });
    try {
      await AppTourStore.markSeen();
    } catch (e, stack) {
      debugPrint('Tour save failed: $e\n$stack');
    }
  }

  /// Apply a delta to historical total days starting from [effectiveDate].
  /// This will ensure a TotalMoneyDay exists for [effectiveDate] (creating one
  /// if needed) and then add [delta] to that day and all subsequent recorded days.
  Future<int?> _applyDeltaToHistory(
    DateTime effectiveDate,
    double delta,
  ) async {
    final dateOnly = DateTime(
      effectiveDate.year,
      effectiveDate.month,
      effectiveDate.day,
    );

    // Refresh the cached history from storage.
    _historyDays = await _storage.getTotalMoneyDays();
    _historyDays.sort((a, b) => a.date.compareTo(b.date));

    // Find an existing entry for the chosen date.
    final existingIndex = _historyDays.indexWhere(
      (d) =>
          d.date.year == dateOnly.year &&
          d.date.month == dateOnly.month &&
          d.date.day == dateOnly.day,
    );

    if (existingIndex == -1) {
      // Determine a sensible base total for the new day. Prefer the previous day's
      // total if available, otherwise fall back to the current total across sources.
      double baseTotal;
      final previousDays = _historyDays
          .where((d) => d.date.isBefore(dateOnly))
          .toList();
      if (previousDays.isNotEmpty) {
        previousDays.sort((a, b) => a.date.compareTo(b.date));
        baseTotal = previousDays.last.totalAmount;
      } else if (_historyDays.isNotEmpty) {
        // No previous day but there are later days; use the first known day's total as base.
        baseTotal = _historyDays.first.totalAmount;
      } else {
        // No history at all — use current owned total across sources.
        baseTotal = _getOwnedTotalMoney();
      }

      final newDay = TotalMoneyDay.create(
        date: dateOnly,
        totalAmount: baseTotal + delta,
      );
      await _storage.addTotalMoneyDay(newDay);
    } else {
      // Update the existing day by adding the delta.
      final day = _historyDays[existingIndex];
      final updated = TotalMoneyDay(
        id: day.id,
        date: day.date,
        totalAmount: day.totalAmount + delta,
        note: day.note,
      );
      await _storage.updateTotalMoneyDay(updated);
    }

    // Now refresh and apply the delta to all subsequent days (strictly after the chosen date).
    _historyDays = await _storage.getTotalMoneyDays();
    _historyDays.sort((a, b) => a.date.compareTo(b.date));

    for (final day in _historyDays) {
      final dayOnly = DateTime(day.date.year, day.date.month, day.date.day);
      if (!dayOnly.isAfter(dateOnly)) continue; // only subsequent days
      final updated = TotalMoneyDay(
        id: day.id,
        date: day.date,
        totalAmount: day.totalAmount + delta,
        note: day.note,
      );
      await _storage.updateTotalMoneyDay(updated);
    }

    // Refresh the in-memory cache once more so the UI can read the updated values.
    _historyDays = await _storage.getTotalMoneyDays();

    // Return the id for the effective date.
    final finalDay = _historyDays.firstWhere(
      (d) =>
          d.date.year == dateOnly.year &&
          d.date.month == dateOnly.month &&
          d.date.day == dateOnly.day,
      orElse: () => TotalMoneyDay.create(date: dateOnly, totalAmount: 0.0),
    );
    if (finalDay.id != null) {
      await _storage.rebuildAutoBalanceFromDate(dateOnly);
    }
    return finalDay.id;
  }

  Future<void> _addMoneySource(
    String name,
    double amount, {
    DateTime? effectiveDate,
  }) async {
    final newSource = MoneySource.create(name: name, amount: amount);
    final insertedId = await _storage.addMoneySource(newSource);
    final persistedSource = MoneySource(
      id: insertedId,
      name: name,
      amount: amount,
    );

    await _storage.addMoneySourceChange(
      MoneySourceChange(
        sourceId: insertedId,
        deltaAmount: amount,
        resultingAmount: amount,
        createdAt: effectiveDate ?? DateTime.now(),
        type: MoneySourceChangeType.created,
      ),
    );

    setState(() {
      _sources.add(persistedSource);
    });
    // If the change is being backdated to an older day, update history from that day;
    // otherwise update today as usual.
    if (effectiveDate == null) {
      await _addOrUpdateTodayHistory();
    } else {
      await _applyDeltaToHistory(effectiveDate, amount);
    }
  }

  Future<void> _editMoneySource(
    int id,
    String newName,
    double newAmount, {
    DateTime? effectiveDate,
  }) async {
    final index = _sources.indexWhere((e) => e.id == id);
    if (index != -1) {
      final oldSource = _sources[index];
      final nextHidden = oldSource.hiddenAmount > newAmount
          ? newAmount
          : oldSource.hiddenAmount;
      final updatedSource = oldSource.copyWith(
        name: newName,
        amount: newAmount,
        hiddenAmount: nextHidden,
      );
      setState(() {
        _sources[index] = updatedSource;
      });
      await _storage.updateMoneySource(updatedSource);
      final heldDelta = nextHidden - oldSource.hiddenAmount;
      await _storage.addMoneySourceChange(
        MoneySourceChange(
          sourceId: id,
          deltaAmount: newAmount - oldSource.amount,
          resultingAmount: newAmount,
          createdAt: effectiveDate ?? DateTime.now(),
          type: MoneySourceChangeType.edited,
          note: oldSource.name == newName
              ? null
              : 'Renamed from ${oldSource.name}',
          heldDelta: heldDelta,
        ),
      );
      final ownedDelta = updatedSource.visibleAmount - oldSource.visibleAmount;
      if (effectiveDate == null) {
        await _addOrUpdateTodayHistory();
      } else if (ownedDelta.abs() > 0.0000001) {
        await _applyDeltaToHistory(effectiveDate, ownedDelta);
      }
    }
  }

  Future<void> _deleteMoneySource(int id) async {
    _sources.removeWhere((source) => source.id == id);
    await _storage.deleteMoneySource(id.toString());
    await _addOrUpdateTodayHistory();
    setState(() {});
  }

  double _getOwnedTotalMoney() {
    return _sources.fold(0.0, (sum, source) => sum + source.visibleAmount);
  }

  Future<void> _setHiddenAmount(String name, double hidden) async {
    final index = _sources.indexWhere((source) => source.name == name);
    if (index == -1) return;
    final source = _sources[index];
    if (source.id == null) return;

    var next = hidden;
    if (next < 0) next = 0;
    if (next > source.amount) next = source.amount;
    if ((next - source.hiddenAmount).abs() < 0.0000001) return;

    final updated = source.copyWith(hiddenAmount: next);
    setState(() {
      _sources[index] = updated;
    });
    await _storage.updateMoneySource(updated);
    await _storage.applyAmountDeltaToHistory(
      DateTime.now(),
      source.hiddenAmount - next,
    );
    _historyDays = await _storage.getTotalMoneyDays();
  }

  Future<int?> _addOrUpdateTodayHistory() async {
    final today = DateTime.now();
    final total = _getOwnedTotalMoney();

    // Ensure history is sorted by date
    _historyDays.sort((a, b) => a.date.compareTo(b.date));

    if (_historyDays.isNotEmpty) {
      final lastDay = _historyDays.last.date;
      final daysGap = today
          .difference(DateTime(lastDay.year, lastDay.month, lastDay.day))
          .inDays;

      // If there is a gap, fill it with the last known amount
      if (daysGap > 1) {
        for (int i = 1; i < daysGap; i++) {
          final gapDate = DateTime(
            lastDay.year,
            lastDay.month,
            lastDay.day,
          ).add(Duration(days: i));
          final gapDay = TotalMoneyDay.create(
            date: gapDate,
            totalAmount: _historyDays.last.totalAmount,
          );
          await _storage.addTotalMoneyDay(gapDay);
        }
      }
    }

    final existingDay = _historyDays.firstWhere(
      (day) =>
          day.date.year == today.year &&
          day.date.month == today.month &&
          day.date.day == today.day,
      orElse: () => TotalMoneyDay.create(date: today, totalAmount: 0.0),
    );

    int? todayDayId;
    if (existingDay.id == null) {
      final newDay = TotalMoneyDay.create(date: today, totalAmount: total);
      todayDayId = await _storage.addTotalMoneyDay(newDay);
    } else {
      final updatedDay = TotalMoneyDay(
        id: existingDay.id,
        date: today,
        totalAmount: total,
        note: existingDay.note,
      );
      await _storage.updateTotalMoneyDay(updatedDay);
      todayDayId = existingDay.id;
    }

    _historyDays = await _storage.getTotalMoneyDays();

    if (todayDayId == null) {
      final todayRow = _historyDays.firstWhere(
        (day) =>
            day.date.year == today.year &&
            day.date.month == today.month &&
            day.date.day == today.day,
        orElse: () => TotalMoneyDay.create(date: today, totalAmount: 0.0),
      );
      todayDayId = todayRow.id;
    }

    if (todayDayId != null) {
      await _storage.rebuildAutoBalanceForDay(todayDayId);
    }
    return todayDayId;
  }

  Future<void> _addMission(Mission mission) async {
    await _storage.addMission(mission);
    setState(() {
      _mission = mission;
    });
  }

  Future<void> _reloadAllData() async {
    setState(() {
      _isLoading = true;
    });
    await _initData();
  }

  Future<void> _reloadHistoryDaysOnly() async {
    try {
      final days = await _storage.getTotalMoneyDays();
      if (!mounted) return;
      setState(() {
        _historyDays = days;
      });
    } catch (e) {
      // Ignore errors; history will refresh on full reload.
    }
  }

  Future<void> _adjustMoneySourceByName(
    String name,
    double delta, {
    String? categoryName,
    double? categoryAmount,
    DateTime? effectiveDate,
    int? refundTagId,
    String? refundName,
    bool held = false,
    bool fromHeld = false,
  }) async {
    final idx = _sources.indexWhere((s) => s.name == name);
    if (idx == -1) return;
    final src = _sources[idx];
    if (src.id == null) return;

    final afterAmount = src.amount + delta;
    var nextHidden = src.hiddenAmount;
    var heldDelta = 0.0;
    if (held && delta > 0) {
      heldDelta = delta;
      nextHidden = src.hiddenAmount + delta;
    } else if (fromHeld && delta < 0) {
      final take = src.hiddenAmount < -delta ? src.hiddenAmount : -delta;
      heldDelta = -take;
      nextHidden = src.hiddenAmount - take;
    }
    if (nextHidden > afterAmount) {
      final overflow = nextHidden - (afterAmount < 0 ? 0 : afterAmount);
      heldDelta -= overflow;
      nextHidden = afterAmount < 0 ? 0 : afterAmount;
    }
    if (nextHidden < 0) nextHidden = 0;

    final updated = src.copyWith(amount: afterAmount, hiddenAmount: nextHidden);
    setState(() {
      _sources[idx] = updated;
    });
    await _storage.updateMoneySource(updated);
    await _storage.addMoneySourceChange(
      MoneySourceChange(
        sourceId: src.id!,
        deltaAmount: delta,
        resultingAmount: updated.amount,
        createdAt: effectiveDate ?? DateTime.now(),
        type: delta >= 0
            ? MoneySourceChangeType.add
            : MoneySourceChangeType.subtract,
        note: held
            ? 'Held aside'
            : fromHeld
            ? 'From held aside'
            : refundName == null
            ? null
            : 'Refund from $refundName',
        heldDelta: heldDelta,
      ),
    );
    final ownedDelta = delta - heldDelta;
    int? targetDayId;
    if (effectiveDate == null) {
      targetDayId = await _addOrUpdateTodayHistory();
    } else if (ownedDelta.abs() > 0.0000001) {
      targetDayId = await _applyDeltaToHistory(effectiveDate, ownedDelta);
    } else {
      targetDayId = await _applyDeltaToHistory(effectiveDate, 0);
    }

    if (targetDayId == null) return;
    if (ownedDelta.abs() <= 0.0000001) {
      await _storage.rebuildAutoBalanceForDay(targetDayId);
      return;
    }

    if (refundTagId != null && delta.abs() > 0) {
      await _storage.adjustCategorizedAmount(
        date: effectiveDate ?? DateTime.now(),
        tagId: refundTagId,
        delta: -ownedDelta.abs(),
      );
      return;
    }

    final normalizedCategory = categoryName?.trim();
    if (normalizedCategory != null && normalizedCategory.isNotEmpty) {
      final tagType = delta >= 0 ? TagType.income : TagType.expense;
      final tag = await _storage.ensureTag(
        name: normalizedCategory,
        type: tagType,
      );
      final amountToCategorize = (categoryAmount ?? ownedDelta.abs()).abs();
      if (amountToCategorize > 0.0000001 && tag.id != null) {
        final existing = await _storage.getDeltaEntriesForDay(targetDayId);
        final current = existing
            .where((e) => e.tagId == tag.id && !e.autoBalanced)
            .fold<double>(0.0, (sum, e) => sum + e.amount);

        await _storage.upsertDeltaEntry(
          dayId: targetDayId,
          tagId: tag.id!,
          amount: current + amountToCategorize,
          autoBalanced: false,
        );
      }
    }

    await _storage.rebuildAutoBalanceForDay(targetDayId);
  }

  Future<void> _transferBetweenSources({
    required String from,
    required String to,
    required double amount,
    DateTime? effectiveDate,
  }) async {
    if (from == to) return;
    if (amount <= 0) return;

    final fromIdx = _sources.indexWhere((s) => s.name == from);
    final toIdx = _sources.indexWhere((s) => s.name == to);
    if (fromIdx == -1 || toIdx == -1) return;

    final fromSrc = _sources[fromIdx];
    final toSrc = _sources[toIdx];
    if (fromSrc.id == null || toSrc.id == null) return;

    // Prevent negative values.
    if (fromSrc.amount < amount) return;

    final updatedFrom = fromSrc.copyWith(amount: fromSrc.amount - amount);
    final updatedTo = toSrc.copyWith(amount: toSrc.amount + amount);

    setState(() {
      _sources[fromIdx] = updatedFrom;
      _sources[toIdx] = updatedTo;
    });

    await _storage.updateMoneySource(updatedFrom);
    await _storage.updateMoneySource(updatedTo);
    await _storage.addMoneySourceChange(
      MoneySourceChange(
        sourceId: fromSrc.id!,
        deltaAmount: -amount,
        resultingAmount: updatedFrom.amount,
        createdAt: effectiveDate ?? DateTime.now(),
        type: MoneySourceChangeType.transferOut,
        note: 'To ${toSrc.name}',
      ),
    );
    await _storage.addMoneySourceChange(
      MoneySourceChange(
        sourceId: toSrc.id!,
        deltaAmount: amount,
        resultingAmount: updatedTo.amount,
        createdAt: effectiveDate ?? DateTime.now(),
        type: MoneySourceChangeType.transferIn,
        note: 'From ${fromSrc.name}',
      ),
    );
    await _addOrUpdateTodayHistory();
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).pushNamed('/notifications');
    if (!mounted) return;
    final sources = await _storage.getMoneySources();
    final history = await _storage.getTotalMoneyDays();
    if (!mounted) return;
    setState(() {
      _sources = sources;
      _historyDays = history;
      _insightsRevision++;
    });
  }

  Future<void> _syncSms() async {
    if (_isSmsSyncing) return;
    if (!mounted) return;
    setState(() => _isSmsSyncing = true);

    try {
      final before = await TransactionRepository.instance.getAll();
      await SyncService.instance.sync();
      await SmsTemplateSyncService.instance.sync();
      final updated = await TransactionRepository.instance.getAll();
      final fresh = await InboxStore.instance.recordBankArrivals(
        updated,
        baselineIds: {
          for (final transaction in before)
            if (transaction.id != null) transaction.id!,
        },
      );
      final sources = await _storage.getMoneySources();
      final history = await _storage.getTotalMoneyDays();

      if (!mounted) return;
      setState(() {
        _sources = sources;
        _historyDays = history;
        _isSmsSyncing = false;
      });

      if (fresh.isNotEmpty) {
        final tags = await _storage.getTags();
        await NotificationService.instance.sendSyncNotification(
          newCount: fresh.length,
          newTransactions: fresh,
          categoryNames: {
            for (final tag in tags)
              if (tag.id != null) tag.id!: tag.name,
          },
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSmsSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppConstants.backgroundColor,
        body: Center(
          child: Image.asset(
            AppConstants.splashImage,
            width: 180,
            height: 180,
            fit: BoxFit.contain,
          ),
        ),
      );
    }

    final pages = [
      TotalMoneyPage(
        showAmounts: _showAmounts,
        onShowAmountsChanged: _setShowAmounts,
        moneySources: {for (var s in _sources) s.name: s.amount},
        hiddenAmounts: {for (var s in _sources) s.name: s.hiddenAmount},
        onSetHiddenAmount: _setHiddenAmount,
        sourceIds: {
          for (var s in _sources.where((s) => s.id != null)) s.name: s.id!,
        },
        onAddSource: _addMoneySource,
        onEditSource:
            (name, newName, newAmount, {DateTime? effectiveDate}) async {
              final source = _sources.firstWhere(
                (s) => s.name == name,
                orElse: () => MoneySource.create(name: '', amount: 0.0),
              );
              if (source.id != null) {
                await _editMoneySource(
                  source.id!,
                  newName,
                  newAmount,
                  effectiveDate: effectiveDate,
                );
              }
            },
        onDeleteSource: (name) async {
          final source = _sources.firstWhere(
            (s) => s.name == name,
            orElse: () => MoneySource.create(name: '', amount: 0.0),
          );
          if (source.id != null) {
            await _deleteMoneySource(source.id!);
          }
        },
        onQuickAdd:
            (
              name,
              delta, {
              categoryName,
              categoryAmount,
              DateTime? effectiveDate,
              int? refundTagId,
              String? refundName,
              bool held = false,
            }) => _adjustMoneySourceByName(
              name,
              delta,
              categoryName: categoryName,
              categoryAmount: categoryAmount,
              effectiveDate: effectiveDate,
              refundTagId: refundTagId,
              refundName: refundName,
              held: held,
            ),
        onQuickSubtract:
            (
              name,
              delta, {
              categoryName,
              categoryAmount,
              DateTime? effectiveDate,
              int? refundTagId,
              String? refundName,
              bool fromHeld = false,
            }) => _adjustMoneySourceByName(
              name,
              -delta,
              categoryName: categoryName,
              categoryAmount: categoryAmount,
              effectiveDate: effectiveDate,
              refundTagId: refundTagId,
              refundName: refundName,
              fromHeld: fromHeld,
            ),
        onTransfer: (from, to, amount, {DateTime? effectiveDate}) =>
            _transferBetweenSources(
              from: from,
              to: to,
              amount: amount,
              effectiveDate: effectiveDate,
            ),
        mission: _mission,
        onAddMission: _addMission,
        headerAction: _notificationBell(),
      ),
      HistoryPage(
        historyDays: _historyDays,
        showAmounts: _showAmounts,
        headerAction: _notificationBell(),
      ),
      InsightsPage(
        showAmounts: _showAmounts,
        dataRevision: _insightsRevision,
        headerAction: _notificationBell(),
      ),
      SettingsPage(
        onDataImported: _reloadAllData,
        onReplayTour: _startTour,
        headerAction: _notificationBell(),
      ),
    ];

    return AppTourScope(
      anchors: _tourAnchors,
      child: Stack(
        children: [
          Scaffold(
            body: SafeArea(child: pages[_selectedIndex]),
            bottomNavigationBar: SafeArea(
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Container(
                key: _tourAnchors.bottomNav,
                decoration: BoxDecoration(
                  color: AppConstants.surfaceColor,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: NavigationBarTheme(
                    data: NavigationBarThemeData(
                      backgroundColor: AppConstants.surfaceColor,
                      labelTextStyle: WidgetStateProperty.resolveWith((states) {
                        final selected = states.contains(WidgetState.selected);
                        return TextStyle(
                          fontSize: 12,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected
                              ? AppConstants.primaryColor
                              : AppConstants.textTertiary,
                        );
                      }),
                      iconTheme: WidgetStateProperty.resolveWith((states) {
                        final selected = states.contains(WidgetState.selected);
                        return IconThemeData(
                          color: selected
                              ? AppConstants.primaryColor
                              : AppConstants.textTertiary,
                          size: selected ? 22 : 20,
                        );
                      }),
                      indicatorColor: AppConstants.primarySurface,
                    ),
                    child: NavigationBar(
                      selectedIndex: _selectedIndex,
                      labelBehavior:
                          NavigationDestinationLabelBehavior.alwaysShow,
                      height: 68,
                      destinations: const [
                        NavigationDestination(
                          icon: FaIcon(FontAwesomeIcons.wallet),
                          selectedIcon: FaIcon(FontAwesomeIcons.wallet),
                          label: 'Total',
                        ),
                        NavigationDestination(
                          icon: FaIcon(FontAwesomeIcons.moneyCheckDollar),
                          selectedIcon: FaIcon(
                            FontAwesomeIcons.moneyCheckDollar,
                          ),
                          label: 'History',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.insights_outlined),
                          selectedIcon: Icon(Icons.insights),
                          label: 'Insights',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings),
                          label: 'Settings',
                        ),
                      ],
                      onDestinationSelected: (index) {
                        if (_tourVisible) return;
                        setState(() {
                          _selectedIndex = index;
                        });

                        // History notes are edited inside HistoryPage and saved to DB.
                        // When leaving and returning, refresh the in-memory list so the UI
                        // reflects the latest saved notes without needing an app restart.
                        if (index == 1) {
                          _reloadHistoryDaysOnly();
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_tourVisible && _tourSteps.isNotEmpty)
            Positioned.fill(
              child: AppTourOverlay(
                step: _tourSteps[_tourIndex],
                index: _tourIndex,
                total: _tourSteps.length,
                onNext: _tourNext,
                onBack: _tourBack,
                onSkip: _finishTour,
              ),
            ),
        ],
      ),
    );
  }
}
