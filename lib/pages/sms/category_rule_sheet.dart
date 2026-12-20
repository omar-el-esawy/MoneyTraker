import 'package:flutter/material.dart';

import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/services/category_prediction.dart';
import 'package:money_traker/services/prediction_history.dart';
import 'package:money_traker/sms/sms_strings.dart';
import 'package:money_traker/store/money_storage.dart';

Future<Tag?> showSmsCategoryPicker({
  required BuildContext context,
  required bool arabic,
  required String word,
}) {
  return Navigator.of(context).push<Tag>(
    MaterialPageRoute(
      builder: (_) => SmsCategoryPickerPage(arabic: arabic, word: word),
    ),
  );
}

/// Category choice for a dictionary word or a message rule.
/// Laid out like add and subtract: search, suggestions, then the saved list.
class SmsCategoryPickerPage extends StatefulWidget {
  final bool arabic;
  final String word;
  final List<Tag>? initialTags;
  final Map<int, int> usageByTagId;
  final Future<Tag> Function({required String name, required TagType type})?
  onCreate;

  const SmsCategoryPickerPage({
    super.key,
    required this.arabic,
    required this.word,
    this.initialTags,
    this.usageByTagId = const {},
    this.onCreate,
  });

  @override
  State<SmsCategoryPickerPage> createState() => _SmsCategoryPickerPageState();
}

class _SmsCategoryPickerPageState extends State<SmsCategoryPickerPage> {
  final _custom = TextEditingController();
  final _customFocus = FocusNode();

  List<Tag> _tags = const [];
  Map<int, int> _usage = const {};
  List<CategorySpendSample> _history = const [];
  TagType _type = TagType.expense;
  String? _selectedName;
  bool _usingCustom = false;
  bool _loading = true;
  bool _saving = false;

  SmsStrings get _s => SmsStrings(widget.arabic);

  bool get _isIncome => _type == TagType.income;

  Color get _accent =>
      _isIncome ? const Color(0xFF16845B) : Theme.of(context).colorScheme.error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialTags;
    if (initial != null) {
      _tags = initial;
      _usage = widget.usageByTagId;
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _custom.dispose();
    _customFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final storage = MoneyStorage();
    final tags = await storage.getTags();
    var usage = widget.usageByTagId;
    if (usage.isEmpty) {
      try {
        usage = await storage.tagUsageCounts();
      } catch (error) {
        debugPrint('Category usage unavailable: $error');
      }
    }
    final history = await loadCategorySpendHistory();
    if (!mounted) return;
    setState(() {
      _tags = tags;
      _usage = usage;
      _history = history;
      _loading = false;
    });
  }

  List<Tag> get _ofType => [
    for (final tag in _tags)
      if (tag.type == _type && tag.id != null) tag,
  ];

  Tag? _matchName(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty || key == 'others') return null;
    for (final tag in _ofType) {
      if (tag.name.trim().toLowerCase() == 'others') continue;
      if (tag.name.trim().toLowerCase() == key) return tag;
    }
    return null;
  }

  void _setType(TagType type) {
    if (_type == type) return;
    setState(() {
      _type = type;
      _selectedName = null;
    });
  }

  void _selectSaved(String? name) {
    setState(() {
      _selectedName = name;
      _usingCustom = false;
    });
    _customFocus.unfocus();
  }

  void _selectCustom() {
    setState(() {
      _selectedName = null;
      _usingCustom = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _customFocus.requestFocus();
    });
  }

  Future<void> _finish() async {
    if (_saving) return;
    final s = _s;
    if (_usingCustom) {
      final name = _custom.text.trim();
      if (name.isEmpty) {
        _ask(s.ar ? 'اكتب اسم التصنيف.' : 'Enter a category name first.');
        _customFocus.requestFocus();
        return;
      }
      if (name.toLowerCase() == 'others') {
        _ask(s.ar ? 'اسم Others محجوز.' : '"Others" is reserved.');
        return;
      }
      final existing = _matchName(name);
      if (existing != null) {
        Navigator.of(context).pop(existing);
        return;
      }
      setState(() => _saving = true);
      try {
        final created = widget.onCreate == null
            ? await MoneyStorage().ensureTag(name: name, type: _type)
            : await widget.onCreate!(name: name, type: _type);
        if (!mounted) return;
        Navigator.of(context).pop(created);
      } catch (error) {
        debugPrint('Saving category failed: $error');
        if (!mounted) return;
        _ask(s.ar ? 'متعذر حفظ التصنيف.' : 'Could not save that category.');
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }

    final selected = _selectedName;
    if (selected == null) {
      _ask(s.ar ? 'اختار تصنيف.' : 'Choose a category first.');
      return;
    }
    final tag = _matchName(selected);
    if (tag == null) return;
    Navigator.of(context).pop(tag);
  }

  void _ask(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = _s;
    final accent = _accent;
    final word = widget.word.trim();

    return Directionality(
      textDirection: s.ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.pickCategory),
          actions: [
            TextButton(
              onPressed: _loading || _saving ? null : _finish,
              child: Text(
                s.ar ? 'تم' : 'Done',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _loading || _saving ? null : _finish,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(s.ar ? 'تم' : 'Done'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              minimumSize: const Size.fromHeight(52),
            ),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Material(
                    color: accent.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.ar ? 'الكلمة' : 'Word',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            word,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.pickCategoryHint(word),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SelectableOptionTile(
                    title: s.expenses,
                    icon: Icons.arrow_upward_rounded,
                    selected: !_isIncome,
                    accent: accent,
                    onTap: () => _setType(TagType.expense),
                  ),
                  const SizedBox(height: 8),
                  SelectableOptionTile(
                    title: s.income,
                    icon: Icons.arrow_downward_rounded,
                    selected: _isIncome,
                    accent: accent,
                    onTap: () => _setType(TagType.income),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    s.ar ? 'التصنيف' : 'Category',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.ar
                        ? 'دور، أو دوس على اقتراح عشان يتملى.'
                        : 'Search, or tap a suggestion to fill it in.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  CategoryPicker(
                    categories: _ofType,
                    suggestionType: _type,
                    usageByTagId: _usage,
                    history: _history,
                    at: DateTime.now(),
                    accent: accent,
                    categoryIcon: _isIncome
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    allowNone: false,
                    selectedName: _selectedName,
                    usingCustom: _usingCustom,
                    customController: _custom,
                    customFocus: _customFocus,
                    onSelectSaved: _selectSaved,
                    onSelectCustom: _selectCustom,
                  ),
                ],
              ),
      ),
    );
  }
}
