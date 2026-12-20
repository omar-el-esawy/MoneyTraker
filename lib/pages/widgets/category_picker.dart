import 'package:flutter/material.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/category_suggestions.dart';

/// Searchable category list with tappable names that fill the choice.
class CategoryPicker extends StatefulWidget {
  final List<Tag> categories;
  final TagType suggestionType;
  final Map<int, int> usageByTagId;
  final List<CategorySpendSample> history;
  final double? amount;
  final DateTime? at;
  final Color accent;
  final IconData categoryIcon;
  final bool allowNone;
  final String? selectedName;
  final bool usingCustom;
  final TextEditingController customController;
  final FocusNode customFocus;
  final ValueChanged<String?> onSelectSaved;
  final VoidCallback onSelectCustom;

  const CategoryPicker({
    super.key,
    required this.categories,
    required this.suggestionType,
    this.usageByTagId = const {},
    this.history = const [],
    this.amount,
    this.at,
    required this.accent,
    required this.categoryIcon,
    this.allowNone = true,
    required this.selectedName,
    required this.usingCustom,
    required this.customController,
    required this.customFocus,
    required this.onSelectSaved,
    required this.onSelectCustom,
  });

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.customController.addListener(_onCustomChanged);
  }

  @override
  void dispose() {
    widget.customController.removeListener(_onCustomChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onCustomChanged() {
    if (mounted) setState(() {});
  }

  bool _isOthers(Tag tag) => tag.name.trim().toLowerCase() == 'others';

  Tag? _matchName(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    for (final tag in widget.categories) {
      if (_isOthers(tag)) continue;
      if (tag.name.trim().toLowerCase() == key) return tag;
    }
    return null;
  }

  void _fillCustom(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    widget.customController.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    widget.onSelectCustom();
  }

  void _applySuggestion(SuggestedCategory suggestion) {
    final match = _matchName(suggestion.name);
    if (match != null) {
      widget.onSelectSaved(match.name);
      return;
    }
    _fillCustom(suggestion.name);
  }

  bool _suggestionSelected(SuggestedCategory suggestion) {
    final key = suggestion.name.trim().toLowerCase();
    if (widget.usingCustom) {
      return widget.customController.text.trim().toLowerCase() == key;
    }
    return widget.selectedName?.trim().toLowerCase() == key;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final query = _query.trim().toLowerCase();
    final saved = widget.categories.where((tag) => !_isOthers(tag)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final visible = saved
        .where((tag) => query.isEmpty || tag.name.toLowerCase().contains(query))
        .toList();
    final suggestions =
        suggestLikelyCategories(
          type: widget.suggestionType,
          tags: saved,
          usageByTagId: widget.usageByTagId,
          history: widget.history,
          amount: widget.amount,
          at: widget.at,
        ).where((item) {
          if (query.isEmpty) return true;
          return item.name.toLowerCase().contains(query);
        }).toList();
    final showUseQuery = query.isNotEmpty && _matchName(_query) == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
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
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: colors.surfaceContainerLow,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Suggestions',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap a name to fill the category.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final suggestion in suggestions)
                _SuggestionText(
                  label: suggestion.name,
                  selected: _suggestionSelected(suggestion),
                  accent: widget.accent,
                  onTap: () => _applySuggestion(suggestion),
                ),
            ],
          ),
        ],
        if (showUseQuery) ...[
          const SizedBox(height: 10),
          _SuggestionText(
            label: 'Use “${_query.trim()}”',
            selected: false,
            accent: widget.accent,
            onTap: () => _fillCustom(_query),
          ),
        ],
        const SizedBox(height: 14),
        if (widget.allowNone)
          SelectableOptionTile(
            title: 'No category',
            icon: Icons.do_not_disturb_alt_outlined,
            selected: !widget.usingCustom && widget.selectedName == null,
            accent: widget.accent,
            onTap: () => widget.onSelectSaved(null),
          ),
        Padding(
          padding: EdgeInsets.only(top: widget.allowNone ? 8 : 0),
          child: SelectableOptionTile(
            title: 'New category',
            icon: Icons.add_rounded,
            selected: widget.usingCustom,
            accent: widget.accent,
            onTap: widget.onSelectCustom,
          ),
        ),
        if (widget.usingCustom) ...[
          const SizedBox(height: 12),
          TextField(
            controller: widget.customController,
            focusNode: widget.customFocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Category name',
              hintText: 'e.g. Salary, Food, Transport',
              prefixIcon: Icon(Icons.edit_outlined),
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (visible.isEmpty && query.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'No categories match “${_query.trim()}”.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        for (final category in visible)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectableOptionTile(
              title: category.name,
              icon: widget.categoryIcon,
              selected:
                  !widget.usingCustom && widget.selectedName == category.name,
              accent: widget.accent,
              onTap: () => widget.onSelectSaved(category.name),
            ),
          ),
      ],
    );
  }
}

class _SuggestionText extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _SuggestionText({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: accent,
            fontWeight: FontWeight.w800,
            decoration: selected
                ? TextDecoration.none
                : TextDecoration.underline,
            decorationColor: accent.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

class SelectableOptionTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const SelectableOptionTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.09)
          : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? accent : colors.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected
                      ? accent.withValues(alpha: 0.14)
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: selected ? accent : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: selected ? accent : colors.outlineVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
