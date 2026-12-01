import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/sms/category_rule_sheet.dart';

void main() {
  const uber = Tag(id: 4, name: 'Uber', type: TagType.expense);

  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('a saved category is returned from the add-style picker', (
    tester,
  ) async {
    useTallScreen(tester);
    Tag? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await Navigator.of(context).push<Tag>(
                  MaterialPageRoute(
                    builder: (_) => const SmsCategoryPickerPage(
                      arabic: false,
                      word: 'TALABAT',
                      initialTags: [uber],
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

    expect(find.text('TALABAT'), findsOneWidget);
    expect(find.text('Search categories'), findsOneWidget);
    expect(find.text('Uber'), findsWidgets);

    await tester.ensureVisible(find.text('Uber').first);
    await tester.tap(find.text('Uber').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    expect(chosen?.id, 4);
    expect(chosen?.name, 'Uber');
  });

  testWidgets('a new name is created for the selected type', (tester) async {
    useTallScreen(tester);
    Tag? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                chosen = await Navigator.of(context).push<Tag>(
                  MaterialPageRoute(
                    builder: (_) => SmsCategoryPickerPage(
                      arabic: true,
                      word: 'مرتب',
                      initialTags: const [],
                      onCreate: ({required name, required type}) async {
                        return Tag(id: 9, name: name, type: type);
                      },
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
    expect(find.text('مرتب'), findsOneWidget);

    await tester.tap(find.text('دخل'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('New category'));
    await tester.tap(find.text('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Bonus');
    await tester.tap(find.widgetWithText(FilledButton, 'تم'));
    await tester.pumpAndSettle();

    expect(chosen?.name, 'Bonus');
    expect(chosen?.type, TagType.income);
    expect(chosen?.id, 9);
  });
}
