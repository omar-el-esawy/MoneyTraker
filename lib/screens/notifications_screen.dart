import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/pages/app_update_prompt.dart';
import 'package:money_traker/pages/inbox/refund_page.dart';
import 'package:money_traker/pages/sms_templates/sms_template_wizard_page.dart';
import 'package:money_traker/pages/widgets/recent_day_selector.dart';
import 'package:money_traker/sms/sms_category_plan.dart';
import 'package:money_traker/services/app_update.dart';
import 'package:money_traker/services/app_update_logic.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_suggestions.dart';
import 'package:money_traker/services/dictionary_shortcut.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/inbox_store.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _money = NumberFormat('#,##0.00');
  final _when = DateFormat('d MMM, HH:mm');

  bool _loading = true;
  String? _savingId;
  Set<String> _openedUnread = const {};

  bool get _arabic => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    InboxStore.instance.addListener(_onInbox);
    _open();
  }

  @override
  void dispose() {
    InboxStore.instance.removeListener(_onInbox);
    super.dispose();
  }

  void _onInbox() {
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    await InboxStore.instance.ensureLoaded();
    if (!mounted) return;
    setState(() {
      _openedUnread = {
        for (final item in InboxStore.instance.items)
          if (!item.read) item.id,
      };
      _loading = false;
    });
    await InboxStore.instance.markAllRead();
  }

  Future<void> _choose(InboxItem item, SuggestedCategory choice) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.chooseCategory(item.id, choice);
    } catch (e) {
      debugPrint('Category choice failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر حفظ التصنيف.' : 'Could not save that category.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _undoSkip(InboxItem item) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.undoCategorySkip(item.id);
    } catch (e) {
      debugPrint('Undoing no category failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر التراجع.' : 'Could not undo that choice.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _clearCategory(InboxItem item) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.clearCategory(item.id);
    } catch (e) {
      debugPrint('Clearing category failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر حفظ الاختيار.' : 'Could not save that choice.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _markHeld(InboxItem item) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.markHeld(item.id);
    } catch (e) {
      debugPrint('Holding money failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            item.debit == true
                ? (_arabic
                      ? 'مفيش فلوس Held على المصدر ده.'
                      : 'This source has no held money.')
                : (_arabic
                      ? 'متعذر تعليم الفلوس دي Held.'
                      : 'Could not mark that money as held.'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _unmarkHeld(InboxItem item) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.unmarkHeld(item.id);
    } catch (e) {
      debugPrint('Undoing held money failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر التراجع.' : 'Could not undo that choice.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _skip(InboxItem item) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.skipCategory(item.id);
    } catch (e) {
      debugPrint('Skipping category failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر حفظ الاختيار.' : 'Could not save that choice.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _refund(InboxItem item, RefundTarget target) async {
    if (_savingId != null) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.refundOnDay(item.id, target);
    } catch (e) {
      debugPrint('Refund failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic
                ? 'التصنيف ده مفيهوش مبلغ كفاية في اليوم ده.'
                : 'That category does not have enough on that day.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<RefundTarget?> _pickRefund(InboxItem item) async {
    try {
      final refunds = await InboxStore.instance.refundTargets(item);
      if (!mounted) return null;
      return Navigator.of(context).push<RefundTarget>(
        MaterialPageRoute(
          builder: (_) => RefundPage(
            arabic: _arabic,
            amount: (item.amount ?? 0).abs(),
            debit: item.debit == true,
            refunds: refunds,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Refund page failed: $e');
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر تحميل التصنيفات.' : 'Could not load categories.',
          ),
        ),
      );
      return null;
    }
  }

  Future<void> _startRefund(InboxItem item) async {
    if (_savingId != null) return;
    final target = await _pickRefund(item);
    if (!mounted || target == null) return;
    await _refund(item, target);
  }

  Future<DictionaryShortcut?> _dictionaryShortcut(InboxItem item) async {
    try {
      final shortcut = await InboxStore.instance.dictionaryFor(item);
      if (!mounted) return null;
      if (shortcut == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _arabic ? 'مفيش قاموس للبنك ده.' : 'No dictionary for this bank.',
            ),
          ),
        );
      }
      return shortcut;
    } catch (e) {
      debugPrint('Dictionary shortcut failed: $e');
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر فتح القاموس.' : 'Could not open the dictionary.',
          ),
        ),
      );
      return null;
    }
  }

  Future<void> _openDictionary(InboxItem item) async {
    if (_savingId != null) return;
    final shortcut = await _dictionaryShortcut(item);
    if (!mounted || shortcut == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SmsDictionaryWordPage(
          bank: shortcut.bank,
          initialMessage: shortcut.message,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    try {
      final name = await InboxStore.instance.applyLearnedCategory(
        item.id,
        bankId: shortcut.bank.id,
      );
      if (!mounted) return;
      if (name == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _arabic
                  ? 'الكلمة اتحفظت، بس الإشعار ده لسه من غير تصنيف.'
                  : 'The word was saved, but this notification is still uncategorized.',
            ),
          ),
        );
        return;
      }
    } catch (e) {
      debugPrint('Applying learned category failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic
                ? 'الكلمة اتحفظت، بس متعذر تصنيف الإشعار ده.'
                : 'The word was saved, but this notification could not be categorized.',
          ),
        ),
      );
    }
  }

  Future<void> _openCategoryPicker(InboxItem item) async {
    if (_savingId != null) return;
    final type = categoryTypeFor(item);
    if (type == null) return;
    try {
      final categories = await InboxStore.instance.categoriesFor(item);
      if (!mounted) return;
      final choice = await showModalBottomSheet<_CategoryChoice>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => _CategoryPicker(
          arabic: _arabic,
          type: type,
          categories: categories,
          currentName: item.chosenName,
          onOpenRefund: () => _pickRefund(item),
        ),
      );
      if (!mounted || choice == null) return;
      if (choice.clear) {
        await _clearCategory(item);
      } else if (choice.refund != null) {
        await _refund(item, choice.refund!);
      } else if (choice.category != null) {
        await _choose(item, choice.category!);
      }
    } catch (e) {
      debugPrint('Category picker failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر تحميل التصنيفات.' : 'Could not load categories.',
          ),
        ),
      );
    }
  }

  Future<void> _changeDay(InboxItem item) async {
    if (_savingId != null) return;
    final current = item.occurredAt ?? item.createdAt;
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _RecordedDaySheet(
        arabic: _arabic,
        selectedDate: categoryDay(current),
        accent: item.debit == true
            ? AppConstants.errorColor
            : AppConstants.primaryColor,
      ),
    );
    if (!mounted || picked == null) return;
    if (sameRecordedDay(picked, current)) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.moveRecordedDay(item.id, picked);
    } catch (e) {
      debugPrint('Changing recorded day failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _arabic ? 'متعذر تغيير اليوم.' : 'Could not change that day.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _delete(InboxItem item) async {
    if (_savingId != null) return;
    final arabic = _arabic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(arabic ? 'حذف الإشعار' : 'Delete notification'),
        content: Text(
          item.kind == InboxKind.update
              ? (arabic
                    ? 'إشعار التحديث ده هيتشال من القائمة.'
                    : 'This update notification will be removed from the list.')
              : (arabic
                    ? 'الإشعار ده هيتشال من القائمة. التحويل نفسه هيفضل محفوظ.'
                    : 'This notification will be removed from the list. The transfer itself stays saved.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(arabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppConstants.errorColor,
            ),
            child: Text(arabic ? 'حذف' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _savingId = item.id);
    try {
      await InboxStore.instance.deleteItem(item.id);
    } catch (e) {
      debugPrint('Deleting notification failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            arabic
                ? 'متعذر حذف الإشعار.'
                : 'Could not delete that notification.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _openUpdate(InboxItem item) async {
    final url = item.downloadUrl;
    final version = item.version;
    if (url == null || url.isEmpty || version == null || version.isEmpty) {
      return;
    }
    await showOptionalUpdateDialog(
      context,
      UpdateOffer(
        version: version,
        buildNumber: item.buildNumber,
        force: item.force,
        downloadUrl: url,
        changelog: item.changelog ?? '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arabic = _arabic;
    final items = InboxStore.instance.items;
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppConstants.backgroundColor,
        appBar: AppBar(title: Text(arabic ? 'الإشعارات' : 'Notifications')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : items.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    arabic
                        ? 'مفيش إشعارات. تحويلات البنك والتحديثات بتظهر هنا.'
                        : 'No notifications yet. Bank transfers and app updates show up here.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _card(items[index]),
              ),
      ),
    );
  }

  Widget _card(InboxItem item) {
    final arabic = _arabic;
    final fresh = _openedUnread.contains(item.id);
    return Slidable(
      key: ValueKey(item.id),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.28,
        children: [
          SlidableAction(
            onPressed: (_) => _delete(item),
            backgroundColor: AppConstants.errorColor,
            foregroundColor: Colors.white,
            icon: Icons.delete,
            label: arabic ? 'حذف' : 'Delete',
          ),
        ],
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppConstants.surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: fresh
                ? AppConstants.primaryLight
                : AppConstants.dividerColor,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: item.kind == InboxKind.update
              ? _updateBody(item)
              : _transactionBody(item),
        ),
      ),
    );
  }

  Widget _deleteButton(InboxItem item) {
    final arabic = _arabic;
    return IconButton(
      tooltip: arabic ? 'حذف الإشعار' : 'Delete notification',
      visualDensity: VisualDensity.compact,
      onPressed: _savingId == null ? () => _delete(item) : null,
      icon: const Icon(Icons.delete_outline, size: 20),
      color: AppConstants.textSecondary,
    );
  }

  Widget _transactionBody(InboxItem item) {
    final arabic = _arabic;
    final debit = item.debit == true;
    final amount = item.amount ?? 0;
    final when = item.occurredAt ?? item.createdAt;
    final bank = item.bank ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              debit ? Icons.arrow_upward : Icons.arrow_downward,
              color: debit
                  ? AppConstants.errorColor
                  : AppConstants.primaryLight,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                debit
                    ? (arabic ? 'فلوس خرجت' : 'Money out')
                    : (arabic ? 'فلوس وصلت' : 'Money in'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Tooltip(
              message: arabic ? 'تغيير اليوم' : 'Change day',
              child: TextButton(
                onPressed: _savingId == null ? () => _changeDay(item) : null,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _when.format(when),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.edit_calendar_outlined,
                      size: 16,
                      color: AppConstants.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            _deleteButton(item),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${debit ? '-' : '+'}${_money.format(amount.abs())}${bank.isEmpty ? '' : ' · $bank'}',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: debit ? AppConstants.errorColor : AppConstants.primaryColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        if ((item.preview ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            item.preview!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        if (item.held) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  item.debit == true
                      ? (arabic ? 'اتخصم من الـ Held' : 'Taken from held')
                      : (arabic ? 'Held aside' : 'Held aside'),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: AppConstants.primaryColor,
                  ),
                ),
              ),
              TextButton(
                onPressed: _savingId == null ? () => _unmarkHeld(item) : null,
                child: Text(arabic ? 'تراجع' : 'Undo'),
              ),
            ],
          ),
        ] else if (item.refunded || item.chosenName != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  inboxCategoryStatus(
                    arabic: arabic,
                    chosenName: item.chosenName,
                    refunded: item.refunded,
                  ),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: item.refunded
                        ? AppConstants.accentColor
                        : AppConstants.primaryColor,
                  ),
                ),
              ),
              TextButton(
                onPressed: _savingId == null
                    ? () => _openCategoryPicker(item)
                    : null,
                child: Text(arabic ? 'تعديل' : 'Edit'),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              avatar: const Icon(Icons.visibility_off_outlined, size: 18),
              label: Text(
                debit
                    ? (arabic ? 'من الـ Held' : 'From held')
                    : (arabic ? 'Held aside' : 'Held aside'),
              ),
              onPressed: _savingId == null ? () => _markHeld(item) : null,
            ),
          ),
        ] else if (item.categorySkipped) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  arabic ? 'من غير تصنيف' : 'No category',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: AppConstants.textSecondary,
                  ),
                ),
              ),
              TextButton(
                onPressed: _savingId == null ? () => _undoSkip(item) : null,
                child: Text(arabic ? 'تراجع' : 'Undo'),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              avatar: const Icon(Icons.visibility_off_outlined, size: 18),
              label: Text(
                debit
                    ? (arabic ? 'من الـ Held' : 'From held')
                    : (arabic ? 'Held aside' : 'Held aside'),
              ),
              onPressed: _savingId == null ? () => _markHeld(item) : null,
            ),
          ),
        ] else if (item.needsCategory) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  arabic
                      ? 'مفيش قاعدة تصنيف للتحويل ده.'
                      : 'No category rule for this transfer.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: _savingId == null
                    ? () => _openDictionary(item)
                    : null,
                child: Text(arabic ? 'القاموس' : 'Dictionary'),
              ),
            ],
          ),
          Text(
            arabic ? 'اختار واحدة:' : 'Pick one:',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in item.suggestions)
                ActionChip(
                  label: Text(choice.name),
                  onPressed: _savingId == null
                      ? () => _choose(item, choice)
                      : null,
                  backgroundColor: AppConstants.primarySurface,
                  side: const BorderSide(color: AppConstants.primaryLight),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(arabic ? 'تصنيف مخصص' : 'Custom category'),
                onPressed: _savingId == null
                    ? () => _openCategoryPicker(item)
                    : null,
              ),
              ActionChip(
                avatar: const Icon(Icons.undo, size: 18),
                label: Text(arabic ? 'استرداد' : 'Refund'),
                onPressed: _savingId == null ? () => _startRefund(item) : null,
              ),
              ActionChip(
                label: Text(arabic ? 'من غير تصنيف' : 'No category'),
                onPressed: _savingId == null ? () => _skip(item) : null,
              ),
              ActionChip(
                avatar: const Icon(Icons.visibility_off_outlined, size: 18),
                label: Text(
                  debit
                      ? (arabic ? 'من الـ Held' : 'From held')
                      : (arabic ? 'Held aside' : 'Held aside'),
                ),
                onPressed: _savingId == null ? () => _markHeld(item) : null,
              ),
            ],
          ),
        ],
        if (_savingId == item.id) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(
            minHeight: 3,
            color: AppConstants.primaryColor,
            backgroundColor: AppConstants.primarySurface,
          ),
        ],
      ],
    );
  }

  Widget _updateBody(InboxItem item) {
    final arabic = _arabic;
    final version = item.version == null
        ? ''
        : releaseLabel(item.version!, item.buildNumber);
    final changelog = item.changelog?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.system_update_alt,
              color: AppConstants.primaryColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.force
                    ? (arabic ? 'لازم تحدّث التطبيق' : 'Update required')
                    : (arabic ? 'في تحديث جديد' : 'Update available'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            _deleteButton(item),
          ],
        ),
        if (version.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            arabic ? 'آخر إصدار هو $version.' : 'The latest is $version.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
        if (changelog.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(changelog, style: Theme.of(context).textTheme.bodyMedium),
        ],
        if ((item.downloadUrl ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: () => _openUpdate(item),
              style: FilledButton.styleFrom(
                backgroundColor: AppConstants.primaryColor,
                foregroundColor: Colors.white,
              ),
              child: Text(arabic ? 'تحديث' : 'Update'),
            ),
          ),
        ],
      ],
    );
  }
}

class _RecordedDaySheet extends StatefulWidget {
  final bool arabic;
  final DateTime selectedDate;
  final Color accent;

  const _RecordedDaySheet({
    required this.arabic,
    required this.selectedDate,
    required this.accent,
  });

  @override
  State<_RecordedDaySheet> createState() => _RecordedDaySheetState();
}

class _RecordedDaySheetState extends State<_RecordedDaySheet> {
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = DateTime(today.year - 3);
    var selected = categoryDay(widget.selectedDate);
    if (selected.isAfter(today)) selected = today;
    if (selected.isBefore(first)) selected = first;
    _selectedDate = selected;
  }

  @override
  Widget build(BuildContext context) {
    final arabic = widget.arabic;
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              arabic
                  ? 'سجل التحويل في يوم تاني'
                  : 'Record this transfer on another day',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              arabic
                  ? 'الرسالة نفسها تفضل بتاريخ وصولها. المبلغ والتصنيف هيتسجلوا في اليوم اللي تختاره.'
                  : 'The message keeps the day it arrived. The amount and category move to the day you pick.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            RecentDaySelector(
              selectedDate: _selectedDate,
              accent: widget.accent,
              arabic: arabic,
              onSelected: (day) => setState(() => _selectedDate = day),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context, _selectedDate),
              style: FilledButton.styleFrom(
                backgroundColor: widget.accent,
                foregroundColor: Colors.white,
              ),
              child: Text(arabic ? 'حفظ اليوم' : 'Save day'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChoice {
  final SuggestedCategory? category;
  final RefundTarget? refund;
  final bool clear;

  const _CategoryChoice.category(this.category) : refund = null, clear = false;

  const _CategoryChoice.refund(this.refund) : category = null, clear = false;

  const _CategoryChoice.clear() : category = null, refund = null, clear = true;
}

class _CategoryPicker extends StatefulWidget {
  final bool arabic;
  final TagType type;
  final List<SuggestedCategory> categories;
  final String? currentName;
  final Future<RefundTarget?> Function() onOpenRefund;

  const _CategoryPicker({
    required this.arabic,
    required this.type,
    required this.categories,
    required this.onOpenRefund,
    this.currentName,
  });

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _openRefund() async {
    final target = await widget.onOpenRefund();
    if (!mounted || target == null) return;
    Navigator.pop(context, _CategoryChoice.refund(target));
  }

  void _saveCustom() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (name.toLowerCase() == 'others') {
      setState(() {
        _error = widget.arabic ? 'اسم Others محجوز.' : '"Others" is reserved.';
      });
      return;
    }
    Navigator.pop(
      context,
      _CategoryChoice.category(
        SuggestedCategory(name: name, type: widget.type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arabic = widget.arabic;
    final current = widget.currentName;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                current == null
                    ? (arabic ? 'اختار تصنيف' : 'Choose a category')
                    : (arabic ? 'غيّر التصنيف' : 'Change category'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _openRefund,
                  child: Text(arabic ? 'ده استرداد' : 'This is a refund'),
                ),
              ),
              if (current != null) ...[
                const SizedBox(height: 8),
                Text(
                  arabic
                      ? 'التصنيف الحالي: $current'
                      : 'Current category: $current',
                ),
              ],
              const SizedBox(height: 12),
              if (widget.categories.isEmpty && current == null)
                Text(
                  arabic
                      ? 'مفيش تصنيفات محفوظة. اكتب اسم جديد.'
                      : 'No saved categories yet. Type a new name.',
                  style: Theme.of(context).textTheme.bodyMedium,
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in widget.categories)
                      ActionChip(
                        label: Text(category.name),
                        onPressed: () => Navigator.pop(
                          context,
                          _CategoryChoice.category(category),
                        ),
                      ),
                    if (current != null)
                      ActionChip(
                        label: Text(arabic ? 'من غير تصنيف' : 'No category'),
                        onPressed: () => Navigator.pop(
                          context,
                          const _CategoryChoice.clear(),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: arabic ? 'تصنيف جديد' : 'Custom category',
                  errorText: _error,
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _saveCustom(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _name.text.trim().isEmpty ? null : _saveCustom,
                style: FilledButton.styleFrom(
                  backgroundColor: AppConstants.primaryColor,
                  foregroundColor: Colors.white,
                ),
                child: Text(arabic ? 'حفظ' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
