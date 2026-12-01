import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_traker/pages/sms_templates/sms_template_wizard_page.dart';
import 'package:money_traker/services/dictionary_shortcut.dart';
import 'package:money_traker/sms/template_engine/sms_template_mobile_store.dart';

void main() {
  final cib = SmsTemplateBank(
    id: 'sms_v2_cib',
    name: 'CIB',
    senders: const ['CIB'],
    createdAt: DateTime(2026, 1, 1),
  );
  final nbe = SmsTemplateBank(
    id: 'sms_v2_nbe',
    name: 'NBE',
    senders: const ['NBE'],
    createdAt: DateTime(2026, 1, 1),
  );
  const talabat = 'تم خصم 250.50 لدى TALABAT';
  final stored = SmsTemplateStoredMessage(
    hash: 'hash-talabat',
    sender: 'CIB',
    body: talabat,
    date: DateTime(2026, 12, 1, 12, 10),
    bankId: cib.id,
    status: SmsTemplateMessageStatus.parsed,
    copiedAt: DateTime(2026, 12, 1, 12, 10),
  );

  test('a saved message opens that bank dictionary on the same message', () {
    final shortcut = dictionaryShortcutFor(
      bankName: 'CIB',
      rawSms: talabat,
      smsHash: 'hash-talabat',
      smsId: '9',
      date: stored.date,
      banks: [nbe, cib],
      messages: [stored],
    );

    expect(shortcut?.bank.id, cib.id);
    expect(shortcut?.message.hash, 'hash-talabat');
    expect(shortcut?.message.body, talabat);
  });

  test('the bank name is enough when the message was not saved', () {
    final shortcut = dictionaryShortcutFor(
      bankName: 'NBE',
      rawSms: 'Salary received',
      smsHash: null,
      smsId: null,
      date: DateTime(2026, 12, 1),
      banks: [cib, nbe],
      messages: const [],
    );

    expect(shortcut?.bank.id, nbe.id);
    expect(shortcut?.message.body, 'Salary received');
    expect(shortcut?.message.bankId, nbe.id);
  });

  test('no matching bank has no dictionary shortcut', () {
    expect(
      dictionaryShortcutFor(
        bankName: 'HSBC',
        rawSms: 'Debit 10',
        smsHash: null,
        smsId: null,
        date: DateTime(2026, 12, 1),
        banks: [cib],
        messages: const [],
      ),
      isNull,
    );
  });

  testWidgets('the dictionary opens with the notification message selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SmsDictionaryWordPage(bank: cib, initialMessage: stored),
      ),
    );

    expect(find.text('Select the words'), findsOneWidget);
    expect(find.textContaining('TALABAT'), findsOneWidget);
    expect(find.text('Choose a message'), findsNothing);
  });
}
