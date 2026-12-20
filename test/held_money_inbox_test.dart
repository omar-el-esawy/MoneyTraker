import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:money_traker/data/database_helper.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/model/total_money_day.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/inbox_store.dart';
import 'package:money_traker/services/sms_source_applier.dart';
import 'package:money_traker/sms/template_engine/sms_template_mobile_store.dart';
import 'package:money_traker/store/money_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final databasesPath = await getDatabasesPath();
    await deleteDatabase(join(databasesPath, 'money_traker_sms.db'));
    await deleteDatabase(join(databasesPath, 'money_traker.db'));
  });

  test(
    'a held bank credit leaves history and the source held amount',
    () async {
      SharedPreferences.setMockInitialValues({});
      final money = MoneyStorage();
      final sms = DatabaseHelper.instance;
      final templates = SmsTemplateMobileStore.instance;
      final arrived = DateTime(2026, 12, 20, 18, 10);
      const hash = 'held-credit-hash';

      final sourceId = await money.addMoneySource(
        MoneySource(name: 'Card', amount: 1000),
      );
      await money.addTotalMoneyDay(
        TotalMoneyDay.create(date: DateTime(2026, 12, 20), totalAmount: 1000),
      );

      await SmsSourceApplier.instance.applySignedDeltaOnce(
        sourceId: sourceId,
        delta: 300,
        date: arrived,
        operationKey: 'sms-template-v2:$hash',
        note: 'SMS Templates • CIB',
      );
      final saved = await sms.upsertTransaction(
        TransactionEntity(
          bank: 'CIB',
          amount: 300,
          type: TransactionType.credit,
          date: arrived,
          rawSms: 'Credit for 300',
          smsHash: hash,
          ruleId: 'sms-template-v2:in',
        ),
      );
      await templates.insertApplication(
        SmsTemplateApplication(
          smsHash: hash,
          bankId: 'cib',
          bankName: 'CIB',
          templateId: 'in',
          sourceId: sourceId,
          sourceName: 'Card',
          amount: 300,
          delta: 300,
          beforeAmount: 1000,
          afterAmount: 1300,
          occurredAt: arrived,
          rawSms: 'Credit for 300',
          createdAt: DateTime(2026, 12, 20, 18, 11),
        ),
      );

      final item = InboxItem(
        id: 'tx-${saved.id}',
        kind: InboxKind.transaction,
        createdAt: DateTime(2026, 12, 20, 18, 11),
        read: true,
        occurredAt: arrived,
        transactionId: saved.id,
        bank: 'CIB',
        amount: 300,
        debit: false,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('inbox.seeded', true);
      await prefs.setStringList('inbox.seen_ids', ['${saved.id}']);
      await prefs.setString('inbox.items', jsonEncode([item.toJson()]));
      await InboxStore.instance.ensureLoaded();
      await InboxStore.instance.markHeld(item.id);

      final source = (await money.getMoneySources()).singleWhere(
        (entry) => entry.id == sourceId,
      );
      final days = await money.getTotalMoneyDays();
      final change = await money.sourceChangeForOperation(
        'sms-template-v2:$hash',
      );

      expect(source.amount, 1300);
      expect(source.hiddenAmount, 300);
      expect(source.visibleAmount, 1000);
      expect(days.single.totalAmount, 1000);
      expect(change?.heldDelta, 300);
      expect(InboxStore.instance.items.single.held, isTrue);
    },
  );
}
