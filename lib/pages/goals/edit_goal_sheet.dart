import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/goals/goal_category_filter_sheet.dart';
import 'package:money_traker/pages/goals/widget/goal_ui.dart';
import 'package:money_traker/pages/widgets/amount_calculator_sheet.dart';
import 'package:money_traker/store/money_storage.dart';

class EditGoalSheet extends StatefulWidget {
  final Goal? goal;

  const EditGoalSheet({super.key, this.goal});

  @override
  State<EditGoalSheet> createState() => _EditGoalSheetState();
}

class _EditGoalSheetState extends State<EditGoalSheet> {
  final MoneyStorage _storage = MoneyStorage();

  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _target;

  GoalDirection _direction = GoalDirection.spendingLimit;
  GoalType _type = GoalType.monthly;

  int _monthStartDay = 1;
  int _repeatEveryDays = 14;
  DateTime _repeatStartDate = DateTime.now();
  DateTime _periodStart = DateTime.now();
  DateTime _periodEnd = DateTime.now();

  bool _isActive = true;
  bool _isMain = false;
  final Set<int> _excludedTagIds = {};

  bool _loadingTags = true;
  List<Tag> _expenseTags = [];

  @override
  void initState() {
    super.initState();

    final g = widget.goal;
    _name = TextEditingController(text: g?.name ?? '');
    _target = TextEditingController(
      text: g == null ? '' : g.targetAmount.toStringAsFixed(2),
    );

    if (g != null) {
      _direction = g.direction;
      _type = g.type;
      _monthStartDay = g.monthStartDay ?? 1;
      _repeatEveryDays = g.repeatEveryDays ?? 14;
      _repeatStartDate = g.repeatStartDate ?? DateTime.now();
      _periodStart = g.periodStart ?? DateTime.now();
      _periodEnd = g.periodEnd ?? DateTime.now();
      _isActive = g.isActive;
      _isMain = g.isMain;
      _excludedTagIds.addAll(g.excludedTagIds);
    }

    _loadTags();
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _loadTags() async {
    final tags = await _storage.getTags();
    tags.sort((a, b) {
      final byType = a.type.index.compareTo(b.type.index);
      if (byType != 0) return byType;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    if (!mounted) return;
    setState(() {
      _expenseTags = tags;
      _loadingTags = false;
    });
  }

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _periodStart : _periodEnd,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _periodStart = picked;
        if (_periodEnd.isBefore(_periodStart)) {
          _periodEnd = _periodStart;
        }
      } else {
        _periodEnd = picked;
        if (_periodEnd.isBefore(_periodStart)) {
          _periodStart = _periodEnd;
        }
      }
    });
  }

  Future<void> _pickRepeatStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _repeatStartDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() => _repeatStartDate = picked);
  }

  Future<void> _editCategories() async {
    if (_loadingTags) return;
    final next = await showGoalCategoryFilterSheet(
      context: context,
      tags: _expenseTags,
      excludedTagIds: _excludedTagIds,
    );
    if (next == null || !mounted) return;
    setState(() {
      _excludedTagIds
        ..clear()
        ..addAll(next);
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final target = double.parse(_target.text.trim().replaceAll(',', '.'));

    final createdAt = widget.goal?.createdAt ?? DateTime.now();

    final Goal goal = Goal(
      id: widget.goal?.id,
      name: _name.text.trim(),
      targetAmount: target,
      type: _type,
      direction: _direction,
      monthStartDay: _type == GoalType.monthly ? _monthStartDay : null,
      repeatEveryDays: _type == GoalType.repeatingDays
          ? _repeatEveryDays
          : null,
      repeatStartDate: _type == GoalType.repeatingDays
          ? _repeatStartDate
          : null,
      periodStart: _type == GoalType.fixedPeriod ? _periodStart : null,
      periodEnd: _type == GoalType.fixedPeriod ? _periodEnd : null,
      excludedTagIds: _excludedTagIds.toList()..sort(),
      isMain: _isMain,
      isActive: _isActive,
      createdAt: createdAt,
    );

    if (goal.id == null) {
      final newId = await _storage.addGoal(goal);
      if (_isMain) {
        await _storage.setMainGoal(newId);
      }
    } else {
      await _storage.updateGoal(goal);
      if (_isMain) {
        await _storage.setMainGoal(goal.id);
      } else {
        // If this goal used to be main, unset it.
        final currentMain = await _storage.getMainGoal();
        if (currentMain?.id == goal.id) {
          await _storage.setMainGoal(null);
        }
      }
    }

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  String _fmt(DateTime d) => DateFormat('d MMM yyyy').format(d);

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.92;
    final spending = _direction == GoalDirection.spendingLimit;
    final accent = spending ? spendingAccent : AppConstants.primaryColor;

    return SafeArea(
      child: SizedBox(
        height: maxHeight,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.goal == null ? 'Create goal' : 'Edit goal',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          spending
                              ? 'Stay under a spending cap for this cycle.'
                              : 'Save toward a target for this cycle.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Name',
                            hintText: 'e.g. Monthly budget',
                          ),
                          validator: (v) =>
                              (v ?? '').trim().isEmpty ? 'Enter a name' : null,
                        ),
                        const SizedBox(height: 14),
                        _DirectionPicker(
                          direction: _direction,
                          onChanged: (value) =>
                              setState(() => _direction = value),
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            final initial = double.tryParse(
                              _target.text.trim().replaceAll(',', '.'),
                            );
                            final v = await showAmountCalculatorSheet(
                              context,
                              title: 'Target Amount',
                              initialValue: initial,
                              allowZero: false,
                            );
                            if (v == null) return;
                            _target.text = v.toStringAsFixed(2);
                            if (mounted) setState(() {});
                          },
                          child: IgnorePointer(
                            child: TextFormField(
                              controller: _target,
                              decoration: InputDecoration(
                                labelText: spending
                                    ? 'Spending limit'
                                    : 'Savings target',
                                hintText: '0.00',
                                prefixIcon: Icon(
                                  Icons.payments_outlined,
                                  color: accent,
                                ),
                              ),
                              validator: (v) {
                                final parsed = double.tryParse(
                                  (v ?? '').trim().replaceAll(',', '.'),
                                );
                                if (parsed == null) return 'Enter a number';
                                if (parsed <= 0) return 'Must be > 0';
                                return null;
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Cycle',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        _CycleCard(
                          selected: _type == GoalType.monthly,
                          icon: Icons.calendar_month_rounded,
                          title: 'Monthly',
                          subtitle: 'Resets on a chosen day each month',
                          onTap: () => setState(() => _type = GoalType.monthly),
                        ),
                        if (_type == GoalType.monthly) ...[
                          const SizedBox(height: 8),
                          _InsetPanel(
                            child: Row(
                              children: [
                                const Expanded(child: Text('Starts on day')),
                                DropdownButton<int>(
                                  value: _monthStartDay,
                                  underline: const SizedBox.shrink(),
                                  items: [
                                    for (int i = 1; i <= 28; i++)
                                      DropdownMenuItem(
                                        value: i,
                                        child: Text('$i'),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _monthStartDay = v ?? 1),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        _CycleCard(
                          selected: _type == GoalType.repeatingDays,
                          icon: Icons.repeat_rounded,
                          title: 'Every X days',
                          subtitle: 'Repeats on a custom cycle',
                          onTap: () =>
                              setState(() => _type = GoalType.repeatingDays),
                        ),
                        if (_type == GoalType.repeatingDays) ...[
                          const SizedBox(height: 8),
                          _InsetPanel(
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    const Text('Every'),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 80,
                                      child: TextFormField(
                                        initialValue: _repeatEveryDays
                                            .toString(),
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          isDense: true,
                                        ),
                                        onChanged: (v) {
                                          final p = int.tryParse(v.trim());
                                          if (p == null) return;
                                          setState(
                                            () => _repeatEveryDays = p.clamp(
                                              1,
                                              3650,
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text('days'),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text('Starting from'),
                                    ),
                                    OutlinedButton(
                                      onPressed: _pickRepeatStart,
                                      child: Text(_fmt(_repeatStartDate)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        _CycleCard(
                          selected: _type == GoalType.fixedPeriod,
                          icon: Icons.event_rounded,
                          title: 'Fixed period',
                          subtitle: 'One-time, does not repeat',
                          onTap: () =>
                              setState(() => _type = GoalType.fixedPeriod),
                        ),
                        if (_type == GoalType.fixedPeriod) ...[
                          const SizedBox(height: 8),
                          _InsetPanel(
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => _pickDate(isStart: true),
                                    child: Text('Start ${_fmt(_periodStart)}'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => _pickDate(isStart: false),
                                    child: Text('End ${_fmt(_periodEnd)}'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        _ToggleTile(
                          value: _isActive,
                          title: 'Active',
                          subtitle:
                              'Paused goals stay saved but stop tracking.',
                          onChanged: (v) => setState(() => _isActive = v),
                        ),
                        const SizedBox(height: 8),
                        _ToggleTile(
                          value: _isMain,
                          title: 'Show as main goal',
                          subtitle: 'Highlighted on Total Money and Insights.',
                          onChanged: (v) => setState(() => _isMain = v),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Categories',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Choose which categories count toward this goal.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        _CategoryManageButton(
                          loading: _loadingTags,
                          excludedCount: _excludedTagIds.length,
                          totalCount: _expenseTags
                              .where((t) => t.id != null)
                              .length,
                          onTap: _editCategories,
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  decoration: const BoxDecoration(
                    color: AppConstants.surfaceColor,
                    border: Border(top: BorderSide(color: goalCardBorder)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      onPressed: _save,
                      child: Text(
                        widget.goal == null ? 'Create goal' : 'Save changes',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryManageButton extends StatelessWidget {
  final bool loading;
  final int excludedCount;
  final int totalCount;
  final VoidCallback onTap;

  const _CategoryManageButton({
    required this.loading,
    required this.excludedCount,
    required this.totalCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final included = (totalCount - excludedCount).clamp(0, totalCount);
    final subtitle = loading
        ? 'Loading categories...'
        : totalCount == 0
        ? 'No categories yet'
        : excludedCount == 0
        ? 'All $totalCount categories included'
        : '$included included · $excludedCount excluded';

    return Material(
      color: AppConstants.backgroundColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: loading ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppConstants.primarySurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.search_rounded,
                  color: AppConstants.primaryColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Search and choose',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppConstants.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectionPicker extends StatelessWidget {
  final GoalDirection direction;
  final ValueChanged<GoalDirection> onChanged;

  const _DirectionPicker({required this.direction, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DirectionOption(
            selected: direction == GoalDirection.spendingLimit,
            icon: Icons.trending_down_rounded,
            label: 'Spending limit',
            color: spendingAccent,
            surface: spendingSurface,
            onTap: () => onChanged(GoalDirection.spendingLimit),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _DirectionOption(
            selected: direction == GoalDirection.savingsTarget,
            icon: Icons.flag_rounded,
            label: 'Savings target',
            color: AppConstants.primaryColor,
            surface: AppConstants.primarySurface,
            onTap: () => onChanged(GoalDirection.savingsTarget),
          ),
        ),
      ],
    );
  }
}

class _DirectionOption extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final Color color;
  final Color surface;
  final VoidCallback onTap;

  const _DirectionOption({
    required this.selected,
    required this.icon,
    required this.label,
    required this.color,
    required this.surface,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? surface : AppConstants.backgroundColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? color.withValues(alpha: 0.35) : goalCardBorder,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? color : AppConstants.textTertiary),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: selected ? color : AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CycleCard extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CycleCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppConstants.primarySurface : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? AppConstants.primaryColor.withValues(alpha: 0.3)
                  : goalCardBorder,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : AppConstants.backgroundColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: selected
                      ? AppConstants.primaryColor
                      : AppConstants.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: selected
                    ? AppConstants.primaryColor
                    : AppConstants.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InsetPanel extends StatelessWidget {
  final Widget child;

  const _InsetPanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: AppConstants.backgroundColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: child,
    );
  }
}

class _ToggleTile extends StatelessWidget {
  final bool value;
  final String title;
  final String subtitle;
  final ValueChanged<bool> onChanged;

  const _ToggleTile({
    required this.value,
    required this.title,
    required this.subtitle,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppConstants.backgroundColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: SwitchListTile(
        value: value,
        onChanged: onChanged,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
    );
  }
}
