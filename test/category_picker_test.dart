import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/pages/widgets/category_picker.dart';

void main() {
  testWidgets('suggestion text fills a new category name', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    var usedCustom = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CategoryPicker(
            categories: const [],
            suggestionType: TagType.expense,
            accent: const Color(0xFF16845B),
            categoryIcon: Icons.arrow_upward_rounded,
            allowNone: false,
            selectedName: null,
            usingCustom: false,
            customController: controller,
            customFocus: focus,
            onSelectSaved: (_) {},
            onSelectCustom: () => usedCustom = true,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Food'));
    await tester.pump();

    expect(controller.text, 'Food');
    expect(usedCustom, isTrue);

    controller.dispose();
    focus.dispose();
  });

  testWidgets('search hides categories that do not match', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CategoryPicker(
            categories: const [
              Tag(id: 1, name: 'Rent', type: TagType.expense),
              Tag(id: 2, name: 'Coffee', type: TagType.expense),
            ],
            suggestionType: TagType.expense,
            accent: const Color(0xFF16845B),
            categoryIcon: Icons.arrow_upward_rounded,
            selectedName: null,
            usingCustom: false,
            customController: controller,
            customFocus: focus,
            onSelectSaved: (_) {},
            onSelectCustom: () {},
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'rent');
    await tester.pump();

    expect(find.text('Rent'), findsNWidgets(2));
    expect(find.text('Coffee'), findsNothing);
    expect(find.text('Use “rent”'), findsNothing);

    controller.dispose();
    focus.dispose();
  });
}
