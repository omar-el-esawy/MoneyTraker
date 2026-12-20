import 'package:flutter/material.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/goals/edit_goal_sheet.dart';
import 'package:money_traker/pages/goals/goal_category_filter_sheet.dart';
import 'package:money_traker/pages/goals/logic/goal_engine.dart';
import 'package:money_traker/pages/goals/widget/goal_ui.dart';
import 'package:money_traker/pages/goals/widget/zoomable_goal_chart.dart';
import 'package:money_traker/pages/widgets/obscurable_amount.dart';
import 'package:money_traker/store/money_storage.dart';

class GoalDetailPageView extends StatefulWidget {
  final Goal goal;
  final bool showAmounts;

  const GoalDetailPageView({
    super.key,
    required this.goal,
    this.showAmounts = true,
  });

  @override
  State<GoalDetailPageView> createState() => _GoalDetailPageViewState();
}

class _GoalDetailPageViewState extends State<GoalDetailPageView> {
  final MoneyStorage _storage = MoneyStorage();
  bool _loading = true;
  late Goal _goal;
  GoalProgress? _progress;
  List<Tag> _tags = [];

  @override
  void initState() {
    super.initState();
    _goal = widget.goal;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);

    try {
      var goal = _goal;
      if (goal.id != null) {
        final goals = await _storage.getGoals(includeInactive: true);
        for (final saved in goals) {
          if (saved.id == goal.id) {
            goal = saved;
            break;
          }
        }
      }

      final engine = GoalEngine(_storage);
      final progress = await engine.computeProgress(goal);
      final tags = await _storage.getTags();
      tags.sort((a, b) {
        final byType = a.type.index.compareTo(b.type.index);
        if (byType != 0) return byType;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

      if (!mounted) return;
      setState(() {
        _goal = goal;
        _progress = progress;
        _tags = tags;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading goal progress: $e');
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _edit() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => EditGoalSheet(goal: _goal),
    );
    await _load();
  }

  Future<void> _editCategories() async {
    final next = await showGoalCategoryFilterSheet(
      context: context,
      tags: _tags,
      excludedTagIds: _goal.excludedTagIds.toSet(),
    );
    if (next == null) return;
    final updated = _goal.copyWith(excludedTagIds: next.toList()..sort());
    await _storage.updateGoal(updated);
    await _load();
  }

  Future<void> _toggleActive() async {
    final updated = _goal.copyWith(isActive: !_goal.isActive);
    await _storage.updateGoal(updated);
    await _load();
  }

  Future<void> _delete() async {
    if (_goal.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete goal'),
        content: Text('Delete "${_goal.name}"? This cannot be undone.'),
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
    await _storage.deleteGoal(_goal.id!);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor,
      appBar: AppBar(
        title: Text(_goal.name),
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _loading ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit goal',
          ),
          PopupMenuButton<String>(
            enabled: !_loading,
            tooltip: 'More',
            onSelected: (v) {
              if (v == 'toggle') _toggleActive();
              if (v == 'delete') _delete();
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'toggle',
                child: Text(_goal.isActive ? 'Pause' : 'Resume'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              color: AppConstants.primaryColor,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _HeroCard(
                    goal: _goal,
                    progress: _progress,
                    showAmounts: widget.showAmounts,
                  ),
                  const SizedBox(height: 12),
                  _StatsRow(
                    goal: _goal,
                    progress: _progress,
                    showAmounts: widget.showAmounts,
                  ),
                  const SizedBox(height: 12),
                  _CategoriesCard(
                    tags: _tags,
                    excludedTagIds: _goal.excludedTagIds.toSet(),
                    onManage: _editCategories,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                    decoration: goalCardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Text(
                            'This cycle',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        ZoomableGoalChart(goal: _goal),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final Goal goal;
  final GoalProgress? progress;
  final bool showAmounts;

  const _HeroCard({
    required this.goal,
    required this.progress,
    required this.showAmounts,
  });

  @override
  Widget build(BuildContext context) {
    final accent = goalAccent(goal);
    final pct = clampedGoalPercent(progress);
    final percent = goalPercentLabel(progress);
    final remaining = progress?.remaining ?? goal.targetAmount;
    final over = remaining < -0.004;
    final statusColor = progress?.statusIsWarning == true
        ? warningAccent
        : onTrackAccent;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: goalCardDecoration(paused: !goal.isActive),
      child: Column(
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
                child: Icon(goalIcon(goal), color: accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goalKindLabel(goal),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      goalCycleLabel(goal),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!goal.isActive)
                _Pill(label: 'Paused', color: AppConstants.textSecondary)
              else if (goal.isMain)
                _Pill(label: 'Main', color: accent),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: 148,
            height: 148,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: showAmounts ? pct : 0,
                    strokeWidth: 11,
                    strokeCap: StrokeCap.round,
                    backgroundColor: accent.withValues(alpha: 0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      showAmounts ? accent : const Color(0xFFE5E7EB),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ObscurableAmount(
                      amount: '$percent%',
                      visible: showAmounts,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: showAmounts
                            ? accent
                            : AppConstants.textSecondary,
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSpendingGoal(goal) ? 'used' : 'saved',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          ObscurableAmount(
            amount: progress == null
                ? '0.00 of ${goalMoney.format(goal.targetAmount)}'
                : '${goalMoney.format(progress!.progress)} of ${goalMoney.format(goal.targetAmount)}',
            visible: showAmounts,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppConstants.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          if (progress != null)
            ObscurableAmount(
              amount: goalRemainingLabel(progress!),
              visible: showAmounts,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: showAmounts && over
                    ? warningAccent
                    : AppConstants.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (progress != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                progress!.statusLabelFor(showAmounts: showAmounts),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  final Goal goal;
  final GoalProgress? progress;
  final bool showAmounts;

  const _StatsRow({
    required this.goal,
    required this.progress,
    required this.showAmounts,
  });

  @override
  Widget build(BuildContext context) {
    final daysLeft = progress?.daysRemaining ?? 0;
    final cycleLabel = progress == null
        ? '—'
        : goalCycleRangeLabel(progress!.cycle);

    String paceLabel;
    String paceValue;
    if (progress == null) {
      paceLabel = isSpendingGoal(goal) ? 'Daily limit' : 'Needed / day';
      paceValue = '—';
    } else if (isSpendingGoal(goal)) {
      paceLabel = 'Daily limit';
      paceValue = goalMoney.format(progress!.spendingPace.dailyAllowance);
    } else {
      paceLabel = 'Needed / day';
      final remaining = progress!.remaining;
      final days = daysLeft < 1 ? 1 : daysLeft;
      paceValue = remaining <= 0 ? 'Done' : goalMoney.format(remaining / days);
    }

    return Row(
      children: [
        Expanded(
          child: _StatTile(
            label: 'Days left',
            value: '$daysLeft',
            icon: Icons.schedule_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: paceLabel,
            value: paceValue,
            icon: Icons.speed_rounded,
            obscure: paceValue != '—' && paceValue != 'Done',
            showAmounts: showAmounts,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatTile(
            label: 'Cycle',
            value: cycleLabel,
            icon: Icons.date_range_rounded,
            compact: true,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final bool obscure;
  final bool showAmounts;
  final bool compact;

  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    this.obscure = false,
    this.showAmounts = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w800,
      color: AppConstants.textPrimary,
      fontSize: compact ? 12 : 14,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: goalCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppConstants.textTertiary),
          const SizedBox(height: 8),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          if (obscure)
            ObscurableAmount(amount: value, visible: showAmounts, style: style)
          else
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
        ],
      ),
    );
  }
}

class _CategoriesCard extends StatelessWidget {
  final List<Tag> tags;
  final Set<int> excludedTagIds;
  final VoidCallback onManage;

  const _CategoriesCard({
    required this.tags,
    required this.excludedTagIds,
    required this.onManage,
  });

  @override
  Widget build(BuildContext context) {
    final known = tags.where((t) => t.id != null).toList();
    final excluded = known.where((t) => excludedTagIds.contains(t.id)).toList();
    final includedCount = known.length - excluded.length;
    final preview = excluded.take(3).map((t) => t.name).join(', ');
    final extra = excluded.length > 3 ? ' +${excluded.length - 3}' : '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onManage,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: goalCardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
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
                        Text(
                          'Categories',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          known.isEmpty
                              ? 'No categories yet'
                              : excluded.isEmpty
                              ? 'All $includedCount included'
                              : '$includedCount included · ${excluded.length} excluded',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    'Search',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppConstants.primaryColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              if (excluded.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Excluded: $preview$extra',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: spendingAccent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }
}
