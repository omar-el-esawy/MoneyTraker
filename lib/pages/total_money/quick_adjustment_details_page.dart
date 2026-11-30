import 'package:flutter/material.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/pages/widgets/recent_day_selector.dart';

class QuickAdjustmentDetailsResult {
  final String? categoryName;
  final DateTime selectedDate;

  const QuickAdjustmentDetailsResult({
    required this.categoryName,
    required this.selectedDate,
  });
}

class QuickAdjustmentDetailsPage extends StatefulWidget {
  final bool isAdd;
  final String sourceName;
  final double amount;
  final List<Tag> categories;
  final Map<int, int> usageByTagId;

  const QuickAdjustmentDetailsPage({
    super.key,
    required this.isAdd,
    required this.sourceName,
    required this.amount,
    required this.categories,
    this.usageByTagId = const {},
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
    });
    _customCategoryFocus.unfocus();
  }

  void _selectCustomCategory() {
    setState(() {
      _selectedCategory = null;
      _usingCustomCategory = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _customCategoryFocus.requestFocus();
    });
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
        categoryName: categoryName,
        selectedDate: _selectedDate,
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
          const SizedBox(height: 24),
          RecentDaySelector(
            selectedDate: _selectedDate,
            accent: accent,
            onSelected: (day) => setState(() => _selectedDate = day),
          ),
          const SizedBox(height: 28),
          Text(
            'Category',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Optional — search, pick one, or just press Done.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          CategoryPicker(
            categories: widget.categories,
            suggestionType: widget.isAdd ? TagType.income : TagType.expense,
            usageByTagId: widget.usageByTagId,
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
      ),
    );
  }
}
