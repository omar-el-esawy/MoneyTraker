import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:money_traker/pages/insights/insights_period.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  String money(double value) => value.toStringAsFixed(2);

  test('net comparison describes the change against the previous period', () {
    final lower = netComparison(
      current: 1000,
      previous: 1240,
      comparedWith: 'last month',
      formatAmount: money,
    );
    expect(lower?.change, NetChange.lower);
    expect(lower?.label, '240.00 less than last month · 19%');

    final higher = netComparison(
      current: 1120,
      previous: 1000,
      comparedWith: 'last week',
      formatAmount: money,
    );
    expect(higher?.change, NetChange.higher);
    expect(higher?.label, '120.00 more than last week · 12%');

    expect(
      netComparison(
        current: -50,
        previous: -200,
        comparedWith: 'last month',
        formatAmount: money,
      )?.label,
      '150.00 more than last month · 75%',
    );

    expect(
      netComparison(
        current: 50,
        previous: 0,
        comparedWith: 'yesterday',
        formatAmount: money,
      )?.label,
      '50.00 more than yesterday',
    );

    expect(
      netComparison(
        current: 100,
        previous: 100,
        comparedWith: 'last month',
        formatAmount: money,
      )?.label,
      'Same as last month',
    );

    expect(
      netComparison(
        current: 0,
        previous: 0,
        comparedWith: 'last month',
        formatAmount: money,
      ),
      isNull,
    );
  });

  test(
    'category days add up to the slice, including untagged Others',
    () async {
      final db = await _openDb();
      addTearDown(db.close);

      final food = await _tag(db, 'Food', 'expense');
      final salary = await _tag(db, 'Salary', 'income');
      await _day(db, DateTime(2026, 3, 1, 9), 1000, note: 'start');
      final second = await _day(
        db,
        DateTime(2026, 3, 2, 18, 30),
        800,
        note: 'lunch',
      );
      final third = await _day(db, DateTime(2026, 3, 3, 8), 1000);
      await _entry(db, dayId: second, tagId: food, amount: 120);
      await _entry(db, dayId: third, tagId: salary, amount: 200);

      final period = await loadInsightsPeriod(
        db,
        start: DateTime(2026, 3, 1),
        end: DateTime(2026, 4, 1),
      );

      expect(period.income['Salary'], closeTo(200, 0.001));
      expect(period.expense['Food'], closeTo(120, 0.001));
      expect(period.expense['Others'], closeTo(80, 0.001));
      expect(period.net, closeTo(0, 0.001));
      _expectDaysMatch(period);

      final foodDays = period.daysFor(name: 'Food', income: false);
      expect(foodDays, hasLength(1));
      expect(foodDays.single.amount, closeTo(120, 0.001));
      expect(foodDays.single.note, 'lunch');
      expect(foodDays.single.sheetDelta, closeTo(-200, 0.001));
      expect(foodDays.single.autoBalance, isTrue);

      final others = period.daysFor(name: 'Others', income: false);
      expect(others, hasLength(1));
      expect(others.single.dayId, second);
      expect(others.single.amount, closeTo(80, 0.001));
    },
  );

  test('opening-day auto balance is left out and manual tags stay', () async {
    final db = await _openDb();
    addTearDown(db.close);

    final others = await _tag(db, 'Others', 'income');
    final salary = await _tag(db, 'Salary', 'income');
    final day = await _day(db, DateTime(2026, 3, 1, 9), 1000);
    await _entry(
      db,
      dayId: day,
      tagId: others,
      amount: 1000,
      autoBalanced: true,
    );
    await _entry(db, dayId: day, tagId: salary, amount: 40);

    final period = await loadInsightsPeriod(
      db,
      start: DateTime(2026, 3, 1),
      end: DateTime(2026, 4, 1),
    );

    expect(period.income.keys, ['Salary']);
    expect(period.income['Salary'], closeTo(40, 0.001));
    expect(period.expense, isEmpty);
    final line = period.daysFor(name: 'Salary', income: true).single;
    expect(line.autoBalance, isFalse);
    expect(line.sheetDelta, closeTo(1040, 0.001));
  });

  test(
    'Others days add up when another day is tagged above its change',
    () async {
      final db = await _openDb();
      addTearDown(db.close);

      final food = await _tag(db, 'Food', 'expense');
      await _day(db, DateTime(2026, 3, 1, 9), 500);
      final over = await _day(db, DateTime(2026, 3, 2, 9), 400);
      final bare = await _day(db, DateTime(2026, 3, 3, 9), 300);
      await _entry(db, dayId: over, tagId: food, amount: 150);

      final period = await loadInsightsPeriod(
        db,
        start: DateTime(2026, 3, 1),
        end: DateTime(2026, 4, 1),
      );

      expect(period.expense['Food'], closeTo(150, 0.001));
      expect(period.expense['Others'], closeTo(50, 0.001));
      expect(period.expenseTotal, closeTo(200, 0.001));
      _expectDaysMatch(period);

      final others = period.daysFor(name: 'Others', income: false);
      expect(others, hasLength(1));
      expect(others.single.dayId, bare);
      expect(others.single.amount, closeTo(50, 0.001));
    },
  );
}

void _expectDaysMatch(InsightsPeriodSnapshot period) {
  for (final entry in period.income.entries) {
    final sum = period
        .daysFor(name: entry.key, income: true)
        .fold<double>(0, (total, day) => total + day.amount);
    expect(sum, closeTo(entry.value, 0.001));
  }
  for (final entry in period.expense.entries) {
    final sum = period
        .daysFor(name: entry.key, income: false)
        .fold<double>(0, (total, day) => total + day.amount);
    expect(sum, closeTo(entry.value, 0.001));
  }
}

Future<Database> _openDb() {
  return databaseFactory.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 1,
      singleInstance: false,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE total_money_days (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date TEXT,
            totalAmount REAL,
            note TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            type TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE total_money_day_delta_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            dayId INTEGER NOT NULL,
            tagId INTEGER NOT NULL,
            amount REAL NOT NULL,
            autoBalanced INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    ),
  );
}

Future<int> _day(Database db, DateTime date, double total, {String? note}) {
  return db.insert('total_money_days', {
    'date': date.toIso8601String(),
    'totalAmount': total,
    'note': note,
  });
}

Future<int> _tag(Database db, String name, String type) {
  return db.insert('tags', {'name': name, 'type': type});
}

Future<void> _entry(
  Database db, {
  required int dayId,
  required int tagId,
  required double amount,
  bool autoBalanced = false,
}) {
  return db.insert('total_money_day_delta_entries', {
    'dayId': dayId,
    'tagId': tagId,
    'amount': amount,
    'autoBalanced': autoBalanced ? 1 : 0,
  });
}
