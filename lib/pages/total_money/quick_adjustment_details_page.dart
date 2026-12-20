import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/inbox/refund_page.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/pages/widgets/recent_day_selector.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/inbox_store.dart';

class QuickAdjustmentDetailsResult {
  final String? categoryName;
  final DateTime selectedDate;
  final RefundTarget? refund;
  final bool held;

  const QuickAdjustmentDetailsResult({
    required this.categoryName,
    required this.selectedDate,
    this.refund,
    this.held = false,
  });
}

/// What a finished add or subtract should write, including a chosen refund.
class QuickAdjustmentSave {
  final String? categoryName;
  final double? categoryAmount;
  final DateTime? effectiveDate;
  final int? refundTagId;
  final String? refundName;
  final bool held;

  const QuickAdjustmentSave({
    this.categoryName,
    this.categoryAmount,
    this.effectiveDate,
    this.refundTagId,
    this.refundName,
    this.held = false,
  });
}

QuickAdjustmentSave quickAdjustmentSave({
  required double amount,
  required QuickAdjustmentDetailsResult details,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final selected = DateTime(
    details.selectedDate.year,
    details.selectedDate.month,
    details.selectedDate.day,
  );
  final today = DateTime(clock.year, clock.month, clock.day);
  final refund = details.held ? null : details.refund;
  final isToday =
      selected.year == today.year &&
      selected.month == today.month &&
      selected.day == today.day;
  return QuickAdjustmentSave(
    categoryName: details.held || refund != null ? null : details.categoryName,
    categoryAmount:
        details.held || refund != null || details.categoryName == null
        ? null
        : amount,
    effectiveDate: isToday ? null : selected,
    refundTagId: refund?.tagId,
    refundName: refund?.name,
    held: details.held,
  );
}

class QuickAdjustmentDetailsPage extends StatefulWidget {
  final bool isAdd;
  final String sourceName;
  final double amount;
  final List<Tag> categories;
  final Map<int, int> usageByTagId;
  final List<CategorySpendSample> history;
  final double heldAvailable;

  const QuickAdjustmentDetailsPage({
    super.key,
    required this.isAdd,
    required this.sourceName,
    required this.amount,
    required this.categories,
    this.usageByTagId = const {},
    this.history = const [],
    this.heldAvailable = 0,
  });

  @override
  State<QuickAdjustmentDetailsPage> createState() =>
      _QuickAdjustmentDetailsPageState();
}

class _QuickAdjustmentDetailsPageState
    extends State<QuickAdjustmentDetailsPage> {
  final TextEditingController _customCategoryController =
      TextEditingController();
  final FocusNode _customCategoryFocus = FocusNode();

  late DateTime _selectedDate;
  String? _selectedCategory;
  bool _usingCustomCategory = false;
  RefundTarget? _refund;
  bool _held = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _customCategoryController.dispose();
    _customCategoryFocus.dispose();
    super.dispose();
  }

  void _selectSavedCategory(String? name) {
    setState(() {
      _selectedCategory = name;
      _usingCustomCategory = false;
      if (name != null) _refund = null;
    });
    _customCategoryFocus.unfocus();
  }

  void _selectCustomCategory() {
    setState(() {
      _selectedCategory = null;
      _usingCustomCategory = true;
      _refund = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _customCategoryFocus.requestFocus();
    });
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _pickRefund() async {
    final refunds = await InboxStore.instance.refundTargetsFor(
      widget.isAdd ? TagType.expense : TagType.income,
    );
    if (!mounted) return;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final target = await Navigator.of(context).push<RefundTarget>(
      MaterialPageRoute(
        builder: (_) => RefundPage(
          arabic: arabic,
          amount: widget.amount,
          debit: !widget.isAdd,
          refunds: refunds,
        ),
      ),
    );
    if (!mounted || target == null) return;
    setState(() {
      _refund = target;
      _selectedDate = DateTime(
        target.day.year,
        target.day.month,
        target.day.day,
      );
      _selectedCategory = null;
      _usingCustomCategory = false;
    });
    _customCategoryFocus.unfocus();
  }

  void _finish() {
    final customName = _customCategoryController.text.trim();
    if (_usingCustomCategory && customName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a category name first.')),
      );
      _customCategoryFocus.requestFocus();
      return;
    }

    String? categoryName = _selectedCategory;
    if (_usingCustomCategory) {
      final key = customName.toLowerCase();
      final match = widget.categories.where(
        (tag) => tag.name.trim().toLowerCase() == key,
      );
      categoryName = match.isEmpty ? customName : match.first.name;
    }

    Navigator.of(context).pop(
      QuickAdjustmentDetailsResult(
        categoryName: _held || _refund != null ? null : categoryName,
        selectedDate: _selectedDate,
        refund: _held ? null : _refund,
        held: _held,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = widget.isAdd ? const Color(0xFF16845B) : colors.error;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isAdd ? 'Add money' : 'Subtract money'),
        actions: [
          TextButton(
            onPressed: _finish,
            child: const Text(
              'Done',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: _finish,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Done'),
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            minimumSize: const Size.fromHeight(52),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent.withValues(alpha: 0.18)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    widget.isAdd ? Icons.add_rounded : Icons.remove_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.sourceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.isAdd ? '+' : '−'}${widget.amount.toStringAsFixed(2)}',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (widget.isAdd || widget.heldAvailable > 0.0000001)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.visibility_off_outlined, color: accent),
              title: Text(widget.isAdd ? 'Held aside' : 'Take from held'),
              subtitle: Text(
                widget.isAdd
                    ? 'Keep this money out of your total, history, and categories.'
                    : 'Use held money on this source first. Held left: ${widget.heldAvailable.toStringAsFixed(2)}',
              ),
              value: _held,
              activeThumbColor: accent,
              onChanged: (value) => setState(() {
                _held = value;
                if (value) {
                  _refund = null;
                  _selectedCategory = null;
                  _usingCustomCategory = false;
                }
              }),
            ),
          if (widget.isAdd || widget.heldAvailable > 0.0000001)
            const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _held ? null : _pickRefund,
            icon: const Icon(Icons.undo_rounded),
            label: Text(_refund == null ? 'Refund' : 'Change refund'),
            style: OutlinedButton.styleFrom(
              foregroundColor: accent,
              minimumSize: const Size.fromHeight(48),
              side: BorderSide(color: accent.withValues(alpha: 0.45)),
            ),
          ),
          if (_refund != null) ...[
            const SizedBox(height: 8),
            SelectableOptionTile(
              title: _refund!.name,
              subtitle:
                  '${DateFormat.yMMMd().format(_refund!.day)} · ${_refund!.amount.toStringAsFixed(2)}',
              icon: Icons.undo_rounded,
              selected: true,
              accent: accent,
              onTap: _pickRefund,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _refund = null),
                child: const Text('Remove refund'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          RecentDaySelector(
            selectedDate: _selectedDate,
            accent: accent,
            onSelected: (day) => setState(() {
              _selectedDate = day;
              final refund = _refund;
              if (refund != null && !_sameDay(refund.day, day)) {
                _refund = null;
              }
            }),
          ),
          if (!_held) ...[
            const SizedBox(height: 28),
            Text(
              'Category',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _refund == null
                  ? 'Optional — search, pick one, or just press Done.'
                  : widget.isAdd
                  ? 'Refund from ${_refund!.name}. That expense comes down, and this money lands on that day.'
                  : 'Refund of ${_refund!.name}. That income comes down, and this money leaves on that day.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            CategoryPicker(
              categories: widget.categories,
              suggestionType: widget.isAdd ? TagType.income : TagType.expense,
              usageByTagId: widget.usageByTagId,
              history: widget.history,
              amount: widget.amount,
              at: _selectedDate,
              accent: accent,
              categoryIcon: widget.isAdd
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              selectedName: _selectedCategory,
              usingCustom: _usingCustomCategory,
              customController: _customCategoryController,
              customFocus: _customCategoryFocus,
              onSelectSaved: _selectSavedCategory,
              onSelectCustom: _selectCustomCategory,
            ),
          ],
        ],
      ),
    );
  }
}
