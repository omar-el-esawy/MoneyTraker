import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:money_traker/data/database_helper.dart';
import 'package:money_traker/domain/entities/transaction_entity.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/model/total_money_day.dart';
import 'package:money_traker/services/inbox_logic.dart';
import 'package:money_traker/services/inbox_store.dart';
import 'package:money_traker/services/sms_category_applier.dart';
import 'package:money_traker/services/sms_source_applier.dart';
import 'package:money_traker/services/transaction_category_assigner.dart';
import 'package:money_traker/sms/sms_category_plan.dart';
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
    'a notification can move a recorded transfer onto another day',
    () async {
      SharedPreferences.setMockInitialValues({});
      final money = MoneyStorage();
      final sms = DatabaseHelper.instance;
      final templates = SmsTemplateMobileStore.instance;
      final arrived = DateTime(2026, 12, 20, 18, 10);
      final chosen = DateTime(2026, 12, 18);
      const hash = 'move-day-hash';

      final sourceId = await money.addMoneySource(
        MoneySource(name: 'Card', amount: 1000),
      );
      await money.addTotalMoneyDay(
        TotalMoneyDay.create(date: DateTime(2026, 12, 18), totalAmount: 1000),
      );
      await money.addTotalMoneyDay(
        TotalMoneyDay.create(date: DateTime(2026, 12, 19), totalAmount: 1000),
      );
      await money.addTotalMoneyDay(
        TotalMoneyDay.create(date: DateTime(2026, 12, 20), totalAmount: 1000),
      );

      final applied = await SmsSourceApplier.instance.applySignedDeltaOnce(
        sourceId: sourceId,
        delta: -150,
        date: arrived,
        operationKey: 'sms-template-v2:$hash',
        note: 'SMS Templates • CIB',
      );
      expect(applied?.delta, -150);

      final saved = await sms.upsertTransaction(
        TransactionEntity(
          bank: 'CIB',
          amount: 150,
          type: TransactionType.debit,
          date: arrived,
          rawSms: 'Purchase for 150',
          smsHash: hash,
          ruleId: 'sms-template-v2:food',
        ),
      );
      await TransactionCategoryAssigner.instance.assign(
        transaction: saved,
        name: 'Food',
        type: TagType.expense,
      );
      await templates.insertApplication(
        SmsTemplateApplication(
          smsHash: hash,
          bankId: 'cib',
          bankName: 'CIB',
          templateId: 'food',
          sourceId: sourceId,
          sourceName: 'Card',
          amount: 150,
          delta: -150,
          beforeAmount: 1000,
          afterAmount: 850,
          occurredAt: arrived,
          rawSms: 'Purchase for 150',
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
        amount: 150,
        debit: true,
        chosenName: 'Food',
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('inbox.seeded', true);
      await prefs.setStringList('inbox.seen_ids', ['${saved.id}']);
      await prefs.setString('inbox.items', jsonEncode([item.toJson()]));
      await InboxStore.instance.ensureLoaded();
      await InboxStore.instance.moveRecordedDay(item.id, chosen);

      final moved = await sms.getTransactionById(saved.id!);
      final application = await templates.getActiveApplicationByHash(hash);
      final source = (await money.getMoneySources()).singleWhere(
        (entry) => entry.id == sourceId,
      );
      final change = await money.sourceChangeForOperation(
        'sms-template-v2:$hash',
      );
      final days = {
        for (final day in await money.getTotalMoneyDays())
          categoryDay(day.date): day.totalAmount,
      };
      final food = await money.amountsForTag(
        (await money.getTags(
          type: TagType.expense,
        )).firstWhere((tag) => tag.name == 'Food').id!,
      );

      expect(moved?.date, DateTime(2026, 12, 18, 18, 10));
      expect(application?.occurredAt, DateTime(2026, 12, 18, 18, 10));
      expect(change?.createdAt, DateTime(2026, 12, 18, 18, 10));
      expect(source.amount, 850);
      expect(days[DateTime(2026, 12, 18)], 850);
      expect(days[DateTime(2026, 12, 19)], 850);
      expect(days[DateTime(2026, 12, 20)], 850);
      expect(food[DateTime(2026, 12, 20)] ?? 0, 0);
      expect(food[DateTime(2026, 12, 18)], 150);
      expect(
        InboxStore.instance.items.single.occurredAt,
        DateTime(2026, 12, 18, 18, 10),
      );
      expect(
        sumCategorySlices(slicesFromTransaction(moved!))[DateTime(
          2026,
          12,
          18,
        )],
        150,
      );
    },
  );
}
