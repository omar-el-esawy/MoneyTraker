import 'package:flutter/material.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';
import 'package:money_traker/pages/goals/widget/goal_ui.dart';
import 'package:money_traker/pages/widgets/obscurable_amount.dart';
import 'package:money_traker/store/money_storage.dart';
import 'edit_goal_sheet.dart';
import 'goal_detail_view.dart';

enum _GoalFilter { all, spending, savings, paused }

class GoalsPage extends StatefulWidget {
  final bool showAmounts;

  const GoalsPage({super.key, this.showAmounts = true});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  final MoneyStorage _storage = MoneyStorage();

  bool _loading = true;
  List<Goal> _goals = [];
  final Map<int, GoalProgress> _progress = {};
  _GoalFilter _filter = _GoalFilter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);

    final goals = await _storage.getGoals(includeInactive: true);
    final engine = GoalEngine(_storage);

    _progress.clear();
    for (final g in goals.where((g) => g.id != null)) {
      _progress[g.id!] = await engine.computeProgress(g);
    }

    if (!mounted) return;
    setState(() {
      _goals = goals;
      _loading = false;
    });
  }

  Future<void> _createGoal() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => const EditGoalSheet(),
    );
    await _load();
  }

  Future<void> _editGoal(Goal goal) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => EditGoalSheet(goal: goal),
    );
    await _load();
  }

  Future<void> _toggleActive(Goal goal) async {
    final updated = goal.copyWith(isActive: !goal.isActive);
    await _storage.updateGoal(updated);
    await _load();
  }

  Future<void> _deleteGoal(Goal goal) async {
    if (goal.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete goal'),
        content: Text('Delete "${goal.name}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: spendingAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _storage.deleteGoal(goal.id!);
    await _load();
  }

  List<Goal> get _sortedGoals {
    final indexed = _goals.asMap().entries.toList();
    indexed.sort((a, b) {
      final ga = a.value;
      final gb = b.value;
      if (ga.isMain != gb.isMain) return ga.isMain ? -1 : 1;
      if (ga.isActive != gb.isActive) return ga.isActive ? -1 : 1;
      return a.key.compareTo(b.key);
    });
    return [for (final e in indexed) e.value];
  }

  List<Goal> get _visibleGoals {
    return _sortedGoals.where((g) {
      switch (_filter) {
        case _GoalFilter.all:
          return true;
        case _GoalFilter.spending:
          return g.isActive && g.direction == GoalDirection.spendingLimit;
        case _GoalFilter.savings:
          return g.isActive && g.direction == GoalDirection.savingsTarget;
        case _GoalFilter.paused:
          return !g.isActive;
      }
    }).toList();
  }

  int get _activeCount => _goals.where((g) => g.isActive).length;
  int get _pausedCount => _goals.length - _activeCount;

  int get _overLimitCount {
    var count = 0;
    for (final g in _goals) {
      if (!g.isActive || g.id == null) continue;
      if (_progress[g.id!]?.statusIsWarning == true) count++;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor,
      appBar: AppBar(
        title: const Text('Goals'),
        actions: [
          IconButton(
            onPressed: _createGoal,
            icon: const Icon(Icons.add_rounded),
            tooltip: 'New goal',
          ),
        ],
      ),
      floatingActionButton: _goals.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _createGoal,
              backgroundColor: AppConstants.primaryColor,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New goal'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _goals.isEmpty
          ? _EmptyGoals(onCreate: _createGoal)
          : RefreshIndicator(
              color: AppConstants.primaryColor,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                children: [
                  _SummaryHeader(
                    activeCount: _activeCount,
                    pausedCount: _pausedCount,
                    overLimitCount: _overLimitCount,
                  ),
                  const SizedBox(height: 14),
                  _FilterRow(
                    filter: _filter,
                    onChanged: (value) => setState(() => _filter = value),
                  ),
                  const SizedBox(height: 14),
                  if (_visibleGoals.isEmpty)
                    _FilteredEmpty(filter: _filter)
                  else
                    for (var i = 0; i < _visibleGoals.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      Builder(
                        builder: (context) {
                          final goal = _visibleGoals[i];
                          return _GoalCard(
                            goal: goal,
                            progress: goal.id == null
                                ? null
                                : _progress[goal.id!],
                            showAmounts: widget.showAmounts,
                            onOpen: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => GoalDetailPageView(
                                    goal: goal,
                                    showAmounts: widget.showAmounts,
                                  ),
                                ),
                              );
                              await _load();
                            },
                            onEdit: () => _editGoal(goal),
                            onToggle: () => _toggleActive(goal),
                            onDelete: () => _deleteGoal(goal),
                          );
                        },
                      ),
                    ],
                ],
              ),
            ),
    );
  }
}

class _SummaryHeader extends StatelessWidget {
  final int activeCount;
  final int pausedCount;
  final int overLimitCount;

  const _SummaryHeader({
    required this.activeCount,
    required this.pausedCount,
    required this.overLimitCount,
  });

  @override
  Widget build(BuildContext context) {
    final parts = <String>[
      '$activeCount active',
      if (pausedCount > 0) '$pausedCount paused',
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: goalCardDecoration(),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppConstants.primarySurface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.flag_rounded,
              color: AppConstants.primaryColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your goals',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  parts.join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (overLimitCount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: spendingSurface,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                overLimitCount == 1 ? '1 over limit' : '$overLimitCount over limit',
                style: const TextStyle(
                  color: spendingAccent,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppConstants.primarySurface,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'On track',
                style: TextStyle(
                  color: AppConstants.primaryColor,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilterRow extends StatelessWidget {
  final _GoalFilter filter;
  final ValueChanged<_GoalFilter> onChanged;

  const _FilterRow({required this.filter, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const items = [
      (_GoalFilter.all, 'All'),
      (_GoalFilter.spending, 'Spending'),
      (_GoalFilter.savings, 'Savings'),
      (_GoalFilter.paused, 'Paused'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final item in items) ...[
            if (item != items.first) const SizedBox(width: 8),
            ChoiceChip(
              label: Text(item.$2),
              selected: filter == item.$1,
              onSelected: (_) => onChanged(item.$1),
              selectedColor: AppConstants.primarySurface,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: filter == item.$1
                    ? AppConstants.primaryColor
                    : AppConstants.textSecondary,
              ),
              side: BorderSide(
                color: filter == item.$1
                    ? AppConstants.primaryColor.withValues(alpha: 0.25)
                    : goalCardBorder,
              ),
              backgroundColor: Colors.white,
              showCheckmark: false,
            ),
          ],
        ],
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final Goal goal;
  final GoalProgress? progress;
  final bool showAmounts;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _GoalCard({
    required this.goal,
    required this.progress,
    required this.showAmounts,
    required this.onOpen,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final accent = goalAccent(goal);
    final pct = clampedGoalPercent(progress);
    final percentText = '${goalPercentLabel(progress)}%';
    final remaining = progress?.remaining ?? goal.targetAmount;
    final over = remaining < -0.004;
    final statusColor = progress?.statusIsWarning == true
        ? warningAccent
        : onTrackAccent;

    return Opacity(
      opacity: goal.isActive ? 1 : 0.72,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onOpen,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 16),
            decoration: goalCardDecoration(paused: !goal.isActive),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: goalSurface(goal),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(goalIcon(goal), size: 20, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            goal.name,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${goalKindLabel(goal)} · ${goalCycleLabel(goal)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: ObscurableAmount(
                        amount: percentText,
                        visible: showAmounts,
                        style: TextStyle(
                          color: showAmounts ? accent : AppConstants.textSecondary,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Goal actions',
                      onSelected: (v) {
                        if (v == 'edit') onEdit();
                        if (v == 'toggle') onToggle();
                        if (v == 'delete') onDelete();
                      },
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(goal.isActive ? 'Pause' : 'Resume'),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                      ],
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: showAmounts ? pct : 0,
                          minHeight: 8,
                          backgroundColor: accent.withValues(alpha: 0.12),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            showAmounts ? accent : const Color(0xFFE5E7EB),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ObscurableAmount(
                              amount: progress == null
                                  ? '0.00 of ${goalMoney.format(goal.targetAmount)}'
                                  : '${goalMoney.format(progress!.progress)} of ${goalMoney.format(goal.targetAmount)}',
                              visible: showAmounts,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: AppConstants.textPrimary,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ),
                          if (progress != null)
                            Text(
                              '${progress!.daysRemaining}d left',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: AppConstants.textSecondary),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: progress == null
                                ? const SizedBox.shrink()
                                : ObscurableAmount(
                                    amount: goalRemainingLabel(progress!),
                                    visible: showAmounts,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: showAmounts && over
                                              ? warningAccent
                                              : AppConstants.textSecondary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                          ),
                          if (!goal.isActive)
                            const _Badge(label: 'Paused', color: Color(0xFF6B7280))
                          else if (goal.isMain)
                            _Badge(label: 'Main', color: accent),
                        ],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          progress!.statusLabelFor(showAmounts: showAmounts),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: statusColor,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ],
                    ],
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

class _Badge extends StatelessWidget {
  final String label;
  final Color color;

  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
    );
  }
}

class _EmptyGoals extends StatelessWidget {
  final VoidCallback onCreate;

  const _EmptyGoals({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: const BoxDecoration(
                color: AppConstants.primarySurface,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.flag_rounded,
                size: 38,
                color: AppConstants.primaryColor,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'No goals yet',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Set a spending limit or a savings target and track it through the cycle.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create goal'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilteredEmpty extends StatelessWidget {
  final _GoalFilter filter;

  const _FilteredEmpty({required this.filter});

  @override
  Widget build(BuildContext context) {
    final message = switch (filter) {
      _GoalFilter.spending => 'No active spending limits.',
      _GoalFilter.savings => 'No active savings targets.',
      _GoalFilter.paused => 'No paused goals.',
      _GoalFilter.all => 'No goals to show.',
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const Icon(Icons.filter_alt_off_outlined, color: Color(0xFF9CA3AF)),
          const SizedBox(height: 10),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
