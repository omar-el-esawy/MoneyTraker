import 'package:flutter/material.dart';
import 'package:money_traker/pages/widgets/obscurable_amount.dart';
import 'package:money_traker/pages/widgets/recent_day_selector.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';
import 'package:money_traker/services/transfer_prediction.dart';

class TransferDetailsResult {
  final String toSource;
  final DateTime selectedDate;

  const TransferDetailsResult({
    required this.toSource,
    required this.selectedDate,
  });
}

class TransferDetailsPage extends StatefulWidget {
  final String fromSource;
  final double amount;
  final Map<String, double> targets;
  final List<TransferSample> history;
  final bool showAmounts;

  const TransferDetailsPage({
    super.key,
    required this.fromSource,
    required this.amount,
    required this.targets,
    this.history = const [],
    required this.showAmounts,
  });

  @override
  State<TransferDetailsPage> createState() => _TransferDetailsPageState();
}

class _TransferDetailsPageState extends State<TransferDetailsPage> {
  static const Color _accent = Color(0xFF2563EB);

  final TextEditingController _searchController = TextEditingController();
  late DateTime _selectedDate;
  String _query = '';
  String? _toSource;
  String? _predictedTo;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _applyPrediction();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _applyPrediction() {
    _predictedTo = predictTransferDestination(
      from: widget.fromSource,
      targets: widget.targets.keys,
      history: widget.history,
      amount: widget.amount,
      at: _selectedDate,
    );
    _toSource ??= _predictedTo;
  }

  void _finish() {
    final toSource = _toSource;
    if (toSource == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose where to send the money.')),
      );
      return;
    }
    Navigator.of(context).pop(
      TransferDetailsResult(toSource: toSource, selectedDate: _selectedDate),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final query = _query.trim().toLowerCase();
    final names = widget.targets.keys.toList()
      ..sort((a, b) {
        final aPredicted = a == _predictedTo;
        final bPredicted = b == _predictedTo;
        if (aPredicted != bPredicted) return aPredicted ? -1 : 1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    final visible = names
        .where((name) => query.isEmpty || name.toLowerCase().contains(query))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transfer money'),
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
          icon: const Icon(Icons.swap_horiz_rounded),
          label: const Text('Transfer'),
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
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
              color: _accent.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _accent.withValues(alpha: 0.18)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: _accent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.swap_horiz_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.fromSource,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.amount.toStringAsFixed(2),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: _accent,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (_toSource != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'To $_toSource',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          RecentDaySelector(
            selectedDate: _selectedDate,
            accent: _accent,
            onSelected: (day) => setState(() {
              _selectedDate = day;
              final previous = _predictedTo;
              _applyPrediction();
              if (_toSource == null || _toSource == previous) {
                _toSource = _predictedTo;
              }
            }),
          ),
          const SizedBox(height: 28),
          Text(
            'Send to',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Pick the source that receives this money.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              hintText: 'Search sources',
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
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No sources match “${_query.trim()}”.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var index = 0; index < visible.length; index++)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
                child: SelectableOptionTile(
                  title: visible[index],
                  subtitle: _transferSubtitle(visible[index]),
                  icon: Icons.account_balance_wallet_outlined,
                  selected: _toSource == visible[index],
                  accent: _accent,
                  onTap: () => setState(() => _toSource = visible[index]),
                ),
              ),
        ],
      ),
    );
  }

  String _transferSubtitle(String name) {
    final amount = widget.showAmounts
        ? (widget.targets[name] ?? 0).toStringAsFixed(2)
        : kHiddenAmount;
    if (name == _predictedTo) return 'Expected · $amount';
    return amount;
  }
}
