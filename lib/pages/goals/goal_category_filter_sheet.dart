import 'package:flutter/material.dart';
import 'package:money_traker/constants/app_constants.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/goals/widget/goal_ui.dart';

enum _CategoryScope { all, included, excluded }

Future<Set<int>?> showGoalCategoryFilterSheet({
  required BuildContext context,
  required List<Tag> tags,
  required Set<int> excludedTagIds,
}) {
  return showModalBottomSheet<Set<int>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) =>
        GoalCategoryFilterSheet(tags: tags, excludedTagIds: excludedTagIds),
  );
}

class GoalCategoryFilterSheet extends StatefulWidget {
  final List<Tag> tags;
  final Set<int> excludedTagIds;

  const GoalCategoryFilterSheet({
    super.key,
    required this.tags,
    required this.excludedTagIds,
  });

  @override
  State<GoalCategoryFilterSheet> createState() =>
      _GoalCategoryFilterSheetState();
}

class _GoalCategoryFilterSheetState extends State<GoalCategoryFilterSheet> {
  final TextEditingController _search = TextEditingController();
  late final Set<int> _excluded;
  _CategoryScope _scope = _CategoryScope.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _excluded = {...widget.excludedTagIds};
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Tag> get _sortedTags {
    final tags = [...widget.tags.where((t) => t.id != null)];
    tags.sort((a, b) {
      final byType = a.type.index.compareTo(b.type.index);
      if (byType != 0) return byType;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return tags;
  }

  List<Tag> get _visible {
    final query = _query.trim().toLowerCase();
    return _sortedTags.where((tag) {
      final excluded = _excluded.contains(tag.id);
      if (_scope == _CategoryScope.included && excluded) return false;
      if (_scope == _CategoryScope.excluded && !excluded) return false;
      if (query.isEmpty) return true;
      final kind = tag.type == TagType.income ? 'income' : 'expense';
      return tag.name.toLowerCase().contains(query) || kind.contains(query);
    }).toList();
  }

  int get _includedCount =>
      _sortedTags.where((t) => !_excluded.contains(t.id)).length;

  int get _excludedCount =>
      _sortedTags.where((t) => _excluded.contains(t.id)).length;

  void _toggle(Tag tag) {
    final id = tag.id;
    if (id == null) return;
    setState(() {
      if (_excluded.contains(id)) {
        _excluded.remove(id);
      } else {
        _excluded.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.92;
    final visible = _visible;

    return SafeArea(
      child: SizedBox(
        height: maxHeight,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    Text(
                      'Categories',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Included categories count toward this goal. Excluded ones stay out.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (value) => setState(() => _query = value),
                      decoration: InputDecoration(
                        hintText: 'Search categories',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _search.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _ScopeChip(
                          label: 'All ${_sortedTags.length}',
                          selected: _scope == _CategoryScope.all,
                          onTap: () =>
                              setState(() => _scope = _CategoryScope.all),
                        ),
                        const SizedBox(width: 8),
                        _ScopeChip(
                          label: 'Included $_includedCount',
                          selected: _scope == _CategoryScope.included,
                          onTap: () =>
                              setState(() => _scope = _CategoryScope.included),
                        ),
                        const SizedBox(width: 8),
                        _ScopeChip(
                          label: 'Excluded $_excludedCount',
                          selected: _scope == _CategoryScope.excluded,
                          onTap: () =>
                              setState(() => _scope = _CategoryScope.excluded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (widget.tags.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          'No categories yet.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          _query.trim().isEmpty
                              ? 'No categories in this list.'
                              : 'No categories match “${_query.trim()}”.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      for (final tag in visible) ...[
                        _CategoryResultTile(
                          tag: tag,
                          excluded: _excluded.contains(tag.id),
                          onTap: () => _toggle(tag),
                        ),
                        const SizedBox(height: 8),
                      ],
                  ],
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
                    onPressed: () => Navigator.of(context).pop(_excluded),
                    child: const Text('Save categories'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? AppConstants.primarySurface : Colors.white,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? AppConstants.primaryColor.withValues(alpha: 0.28)
                    : goalCardBorder,
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: selected
                    ? AppConstants.primaryColor
                    : AppConstants.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryResultTile extends StatelessWidget {
  final Tag tag;
  final bool excluded;
  final VoidCallback onTap;

  const _CategoryResultTile({
    required this.tag,
    required this.excluded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final income = tag.type == TagType.income;
    final accent = excluded ? spendingAccent : AppConstants.primaryColor;
    final surface = excluded ? spendingSurface : AppConstants.primarySurface;

    return Material(
      color: excluded ? spendingSurface.withValues(alpha: 0.45) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: excluded
                  ? spendingAccent.withValues(alpha: 0.22)
                  : goalCardBorder,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  income
                      ? Icons.call_received_rounded
                      : Icons.call_made_rounded,
                  size: 18,
                  color: accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tag.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      income ? 'Income' : 'Expense',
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
                child: Text(
                  excluded ? 'Excluded' : 'Included',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
