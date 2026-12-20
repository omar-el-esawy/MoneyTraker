import 'package:flutter/material.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/widgets/amount_calculator_sheet.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/pages/widgets/obscurable_amount.dart';
import 'package:money_traker/services/category_prediction.dart';

class CategoryAllocationResult {
  final int? tagId;
  final String? newCategoryName;
  final double amount;

  const CategoryAllocationResult({
    this.tagId,
    this.newCategoryName,
    required this.amount,
  });
}

/// History-page category choice, laid out like add and subtract.
class CategoryAllocationPage extends StatefulWidget {
  final TagType type;
  final List<Tag> categories;
  final Map<int, int> usageByTagId;
  final Map<int, double> existingAmounts;
  final List<CategorySpendSample> history;
  final DateTime? at;
  final double? hintAmount;
  final bool showAmounts;

  const CategoryAllocationPage({
    super.key,
    required this.type,
    required this.categories,
    this.usageByTagId = const {},
    this.existingAmounts = const {},
    this.history = const [],
    this.at,
    this.hintAmount,
    required this.showAmounts,
  });

  @override
  State<CategoryAllocationPage> createState() => _CategoryAllocationPageState();
}

class _CategoryAllocationPageState extends State<CategoryAllocationPage> {
  final TextEditingController _customCategoryController =
      TextEditingController();
  final FocusNode _customCategoryFocus = FocusNode();

  String? _selectedCategory;
  bool _usingCustomCategory = false;
  double? _amount;

  bool get _isIncome => widget.type == TagType.income;

  Color get _accent =>
      _isIncome ? const Color(0xFF16845B) : Theme.of(context).colorScheme.error;

  @override
  void dispose() {
    _customCategoryController.dispose();
    _customCategoryFocus.dispose();
    super.dispose();
  }

  Tag? _matchName(String name) {
    final key = name.trim().toLowerCase();
    for (final tag in widget.categories) {
      if (tag.name.trim().toLowerCase() == 'others') continue;
      if (tag.name.trim().toLowerCase() == key && tag.id != null) return tag;
    }
    return null;
  }

  void _selectSavedCategory(String? name) {
    setState(() {
      _selectedCategory = name;
      _usingCustomCategory = false;
      if (_amount == null && name != null) {
        final tag = _matchName(name);
        final existing = tag?.id == null
            ? null
            : widget.existingAmounts[tag!.id];
        if (existing != null && existing > 0) {
          _amount = existing;
        }
      }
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

  Future<void> _editAmount() async {
    final value = await showAmountCalculatorSheet(
      context,
      title: 'Amount',
      prefixText: _isIncome ? '+' : '-',
      initialValue: _amount,
      allowZero: false,
    );
    if (value == null || !mounted) return;
    setState(() => _amount = value);
  }

  void _finish() {
    final amount = _amount;
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enter an amount first.')));
      return;
    }

    if (_usingCustomCategory) {
      final customName = _customCategoryController.text.trim();
      if (customName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a category name first.')),
        );
        _customCategoryFocus.requestFocus();
        return;
      }
      final existing = _matchName(customName);
      Navigator.of(context).pop(
        existing != null
            ? CategoryAllocationResult(tagId: existing.id, amount: amount)
            : CategoryAllocationResult(
                newCategoryName: customName,
                amount: amount,
              ),
      );
      return;
    }

    final selected = _selectedCategory;
    if (selected == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Choose a category first.')));
      return;
    }
    final tag = _matchName(selected);
    if (tag == null) return;
    Navigator.of(
      context,
    ).pop(CategoryAllocationResult(tagId: tag.id, amount: amount));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = _accent;
    final title = _isIncome ? 'Add income' : 'Add expense';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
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
          Material(
            color: accent.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: _editAmount,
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
                      child: Icon(
                        _isIncome
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_upward_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Amount',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          _amount == null
                              ? Text(
                                  'Tap to enter',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: accent,
                                        fontWeight: FontWeight.w900,
                                      ),
                                )
                              : ObscurableAmount(
                                  amount:
                                      '${_isIncome ? '+' : '−'}${_amount!.toStringAsFixed(2)}',
                                  visible: widget.showAmounts,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: accent,
                                        fontWeight: FontWeight.w900,
                                      ),
                                ),
                        ],
                      ),
                    ),
                    Icon(Icons.calculate_outlined, color: accent),
                  ],
                ),
              ),
            ),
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
            'Search, or tap a suggestion to fill it in.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          CategoryPicker(
            categories: widget.categories,
            suggestionType: widget.type,
            usageByTagId: widget.usageByTagId,
            history: widget.history,
            amount: _amount ?? widget.hintAmount,
            at: widget.at,
            accent: accent,
            categoryIcon: _isIncome
                ? Icons.arrow_downward_rounded
                : Icons.arrow_upward_rounded,
            allowNone: false,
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
