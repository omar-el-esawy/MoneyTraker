import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/total_money/quick_adjustment_details_page.dart';
import 'package:money_traker/services/inbox_logic.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required bool isAdd}) {
    return tester.pumpWidget(
      MaterialApp(
        home: QuickAdjustmentDetailsPage(
          isAdd: isAdd,
          sourceName: 'Cash',
          amount: 50,
          categories: const [],
        ),
      ),
    );
  }

  testWidgets('manual add offers a refund', (tester) async {
    await pump(tester, isAdd: true);
    expect(find.text('Add money'), findsOneWidget);
    expect(find.text('Refund'), findsOneWidget);
    expect(find.text('Held aside'), findsOneWidget);
  });

  testWidgets('manual subtract offers a refund', (tester) async {
    await pump(tester, isAdd: false);
    expect(find.text('Subtract money'), findsOneWidget);
    expect(find.text('Refund'), findsOneWidget);
  });

  test('a chosen refund is saved against that category and day', () {
    final uberDay = DateTime(2026, 11, 1);
    final save = quickAdjustmentSave(
      amount: 50,
      now: DateTime(2026, 12, 20),
      details: QuickAdjustmentDetailsResult(
        categoryName: null,
        selectedDate: uberDay,
        refund: RefundTarget(
          day: uberDay,
          tagId: 7,
          name: 'Uber',
          type: TagType.expense,
          amount: 80,
        ),
      ),
    );

    expect(save.refundTagId, 7);
    expect(save.refundName, 'Uber');
    expect(save.categoryName, isNull);
    expect(save.categoryAmount, isNull);
    expect(save.effectiveDate, uberDay);
  });

  test('a refund on today stays on today', () {
    final today = DateTime(2026, 12, 20);
    final save = quickAdjustmentSave(
      amount: 50,
      now: today,
      details: QuickAdjustmentDetailsResult(
        categoryName: null,
        selectedDate: today,
        refund: RefundTarget(
          day: today,
          tagId: 7,
          name: 'Uber',
          type: TagType.expense,
          amount: 80,
        ),
      ),
    );

    expect(save.refundTagId, 7);
    expect(save.effectiveDate, isNull);
  });

  test('held money skips the category and the refund', () {
    final today = DateTime(2026, 12, 20);
    final save = quickAdjustmentSave(
      amount: 50,
      now: today,
      details: QuickAdjustmentDetailsResult(
        categoryName: 'Gift',
        selectedDate: today,
        held: true,
        refund: RefundTarget(
          day: today,
          tagId: 7,
          name: 'Uber',
          type: TagType.expense,
          amount: 80,
        ),
      ),
    );

    expect(save.held, isTrue);
    expect(save.categoryName, isNull);
    expect(save.refundTagId, isNull);
  });
}
