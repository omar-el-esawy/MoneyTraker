import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/pages/total_money/quick_adjustment_details_page.dart';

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
  });

  testWidgets('manual subtract offers a refund', (tester) async {
    await pump(tester, isAdd: false);
    expect(find.text('Subtract money'), findsOneWidget);
    expect(find.text('Refund'), findsOneWidget);
  });
}
