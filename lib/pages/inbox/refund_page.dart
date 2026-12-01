import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/services/inbox_logic.dart';

/// Picks the day and category a manual refund comes out of.
/// Laid out like the history category page: amount card, then selectable rows.
class RefundPage extends StatefulWidget {
  final bool arabic;
  final double amount;
  final bool debit;
  final List<RefundTarget> refunds;

  const RefundPage({
    super.key,
    required this.arabic,
    required this.amount,
    required this.debit,
    required this.refunds,
  });

  @override
  State<RefundPage> createState() => _RefundPageState();
}

class _RefundPageState extends State<RefundPage> {
  final _search = TextEditingController();
  final _money = NumberFormat('#,##0.00');
  String _query = '';
  DateTime? _day;
  RefundTarget? _selected;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Color get _accent => widget.debit
      ? Theme.of(context).colorScheme.error
      : const Color(0xFF16845B);

  Map<DateTime, List<RefundTarget>> get _byDay {
    final grouped = <DateTime, List<RefundTarget>>{};
    for (final target in widget.refunds) {
      final day = DateTime(target.day.year, target.day.month, target.day.day);
      grouped.putIfAbsent(day, () => []).add(target);
    }
    return grouped;
  }

  String _dayLabel(DateTime day) {
    return DateFormat.yMMMEd(
      Localizations.localeOf(context).toString(),
    ).format(day);
  }

  String _moneyLabel(double amount) => _money.format(amount);

  bool _dayVisible(DateTime day, List<RefundTarget> targets, String query) {
    if (query.isEmpty) return true;
    if (_dayLabel(day).toLowerCase().contains(query)) return true;
    return targets.any((target) => target.name.toLowerCase().contains(query));
  }

  List<RefundTarget> _categoriesFor(
    DateTime day,
    List<RefundTarget> targets,
    String query,
  ) {
    if (query.isEmpty || _dayLabel(day).toLowerCase().contains(query)) {
      return targets;
    }
    return [
      for (final target in targets)
        if (target.name.toLowerCase().contains(query)) target,
    ];
  }

  String _daySubtitle(List<RefundTarget> targets) {
    final total = targets.fold<double>(0, (sum, target) => sum + target.amount);
    final count = targets.length;
    final amount = _moneyLabel(total);
    if (widget.arabic) {
      final label = count == 1 ? 'تصنيف' : 'تصنيفات';
      return '$count $label · $amount';
    }
    final label = count == 1 ? 'category' : 'categories';
    return '$count $label · $amount';
  }

  void _selectDay(DateTime day) {
    setState(() {
      _day = day;
      if (_selected != null &&
          DateTime(
                _selected!.day.year,
                _selected!.day.month,
                _selected!.day.day,
              ) !=
              day) {
        _selected = null;
      }
    });
  }

  void _finish() {
    final selected = _selected;
    if (selected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.arabic
                ? 'اختار التصنيف الأول.'
                : 'Choose a category first.',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop(selected);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final arabic = widget.arabic;
    final accent = _accent;
    final query = _query.trim().toLowerCase();
    final days = _byDay;
    final signed = '${widget.debit ? '−' : '+'}${_moneyLabel(widget.amount.abs())}';

    return Directionality(
      textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(arabic ? 'استرداد' : 'Refund'),
          actions: [
            TextButton(
              onPressed: _finish,
              child: Text(
                arabic ? 'تم' : 'Done',
                style: const TextStyle(fontWeight: FontWeight.w800),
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
            label: Text(arabic ? 'تم' : 'Done'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              minimumSize: const Size.fromHeight(52),
            ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Material(
              color: accent.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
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
                      child: const Icon(
                        Icons.undo_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            arabic ? 'مبلغ الاسترداد' : 'Refund amount',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            signed,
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
            ),
            const SizedBox(height: 8),
            Text(
              arabic
                  ? 'الفلوس تتحرك مع اليوم اللي هتختاره، في حدود رصيد التصنيف.'
                  : 'The money moves with the day you choose, up to what that category still has.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),
            Text(
              arabic ? 'اليوم والتصنيف' : 'Day and category',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              arabic
                  ? 'اختار اليوم، وبعدين التصنيف اللي في اليوم ده.'
                  : 'Choose the day, then the category on that day.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: arabic ? 'ابحث عن يوم أو تصنيف' : 'Search days or categories',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: arabic ? 'مسح البحث' : 'Clear search',
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                filled: true,
                fillColor: colors.surfaceContainerLow,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (days.isEmpty)
              Text(
                arabic
                    ? 'مفيش يوم فيه تصنيف يرجع له المبلغ.'
                    : 'No day has a category this amount can refund.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else ...[
              for (final entry in days.entries)
                if (_dayVisible(entry.key, entry.value, query)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SelectableOptionTile(
                      title: _dayLabel(entry.key),
                      subtitle: _daySubtitle(entry.value),
                      icon: Icons.calendar_today_rounded,
                      selected: _day == entry.key,
                      accent: accent,
                      onTap: () => _selectDay(entry.key),
                    ),
                  ),
                  if (_day == entry.key)
                    for (final target in _categoriesFor(
                      entry.key,
                      entry.value,
                      query,
                    ))
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: 18,
                          top: 8,
                        ),
                        child: SelectableOptionTile(
                          title: target.name,
                          subtitle: _moneyLabel(target.amount),
                          icon: target.type == TagType.income
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded,
                          selected: _selected == target,
                          accent: accent,
                          onTap: () => setState(() {
                            _day = entry.key;
                            _selected = target;
                          }),
                        ),
                      ),
                ],
              if (days.entries.every(
                (entry) => !_dayVisible(entry.key, entry.value, query),
              ))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    arabic
                        ? 'مفيش نتيجة لـ “${_query.trim()}”.'
                        : 'No days match “${_query.trim()}”.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
