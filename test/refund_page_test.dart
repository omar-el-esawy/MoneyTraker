import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/inbox/refund_page.dart';
import 'package:money_traker/services/inbox_logic.dart';

void main() {
  final uber = RefundTarget(
    day: DateTime(2026, 11, 1),
    tagId: 7,
    name: 'Uber',
    type: TagType.expense,
    amount: 80,
  );

  testWidgets('a day opens its categories and Done returns that refund', (
    tester,
  ) async {
    RefundTarget? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await Navigator.of(context).push<RefundTarget>(
                  MaterialPageRoute(
                    builder: (_) => RefundPage(
                      arabic: false,
                      amount: 50,
                      debit: false,
                      refunds: [uber],
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Refund amount'), findsOneWidget);
    expect(find.text('+50.00'), findsOneWidget);
    expect(find.text('Uber'), findsNothing);

    await tester.tap(find.textContaining('Nov'));
    await tester.pumpAndSettle();
    expect(find.text('Uber'), findsOneWidget);

    await tester.tap(find.text('Uber'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    expect(chosen, same(uber));
  });

  testWidgets('Done without a category asks for one', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RefundPage(
          arabic: false,
          amount: 50,
          debit: false,
          refunds: [],
        ),
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pump();

    expect(find.text('Choose a category first.'), findsOneWidget);
    expect(find.text('No day has a category this amount can refund.'), findsOneWidget);
  });
}
