import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:money_traker/model/day_delta_balance.dart';
import 'package:money_traker/model/mission.dart';
import 'package:money_traker/model/money_source.dart';
import 'package:money_traker/model/total_money_day.dart';
import 'package:money_traker/model/total_money_day_delta_entry.dart';
import 'package:money_traker/model/tag.dart';
import 'package:money_traker/model/goal.dart';
import 'package:money_traker/model/money_source_change.dart';

class MoneySourceDeltaResult {
  final int sourceId;
  final bool newlyApplied;
  final double beforeAmount;
  final double afterAmount;
  final double delta;

  const MoneySourceDeltaResult({
    required this.sourceId,
    required this.newlyApplied,
    required this.beforeAmount,
    required this.afterAmount,
    required this.delta,
  });
}

class MoneyStorage {
  static final MoneyStorage _instance = MoneyStorage._internal();
  static Database? _database;

  MoneyStorage._internal();

  factory MoneyStorage() => _instance;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'money_traker.db');

    return await openDatabase(
      path,
      version: 11,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE missions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            targetAmount REAL,
            startDate TEXT,
            endDate TEXT,
            spentAmount REAL
          )
        ''');
        await db.execute('''
          CREATE TABLE money_sources (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            amount REAL,
            hiddenAmount REAL NOT NULL DEFAULT 0
          )
        ''');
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
          CREATE UNIQUE INDEX idx_tags_name_type ON tags(name, type)
        ''');

        await db.execute('''
          CREATE TABLE total_money_day_delta_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            dayId INTEGER NOT NULL,
            tagId INTEGER NOT NULL,
            amount REAL NOT NULL,
            autoBalanced INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY(dayId) REFERENCES total_money_days(id) ON DELETE CASCADE,
            FOREIGN KEY(tagId) REFERENCES tags(id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE UNIQUE INDEX idx_delta_day_tag ON total_money_day_delta_entries(dayId, tagId)
        ''');

        await db.execute('''
          CREATE TABLE goals (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            targetAmount REAL NOT NULL,
            type TEXT NOT NULL,
            direction TEXT NOT NULL,
            monthStartDay INTEGER,
            repeatEveryDays INTEGER,
            repeatStartDate TEXT,
            periodStart TEXT,
            periodEnd TEXT,
            excludedTagIds TEXT,
            isMain INTEGER NOT NULL DEFAULT 0,
            isActive INTEGER NOT NULL DEFAULT 1,
            createdAt TEXT NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_goals_active_createdAt ON goals(isActive, createdAt)',
        );
        await db.execute('CREATE INDEX idx_goals_isMain ON goals(isMain)');

        await db.execute('''
          CREATE TABLE money_source_changes (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            sourceId INTEGER NOT NULL,
            deltaAmount REAL NOT NULL,
            resultingAmount REAL NOT NULL,
            createdAt TEXT NOT NULL,
            type TEXT NOT NULL,
            note TEXT,
            operationKey TEXT,
            heldDelta REAL NOT NULL DEFAULT 0,
            FOREIGN KEY(sourceId) REFERENCES money_sources(id) ON DELETE CASCADE
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_source_changes_source_created ON money_source_changes(sourceId, createdAt)',
        );
        await db.execute(
          'CREATE UNIQUE INDEX idx_source_changes_operation_key '
          'ON money_source_changes(operationKey) WHERE operationKey IS NOT NULL',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // IMPORTANT: Never drop tables here. Always migrate forward while keeping data.
        // Add migrations incrementally as you bump the DB version.

        if (oldVersion < 2) {
          // Example reserved for older migrations if you had any.
          // (No-op in this project right now.)
        }

        if (oldVersion < 3) {
          // v3 introduced the "note" column on total_money_days.
          await db.execute('ALTER TABLE total_money_days ADD COLUMN note TEXT');
        }

        if (oldVersion < 4) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS tags (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              type TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE UNIQUE INDEX IF NOT EXISTS idx_tags_name_type ON tags(name, type)
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS total_money_day_delta_entries (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              dayId INTEGER NOT NULL,
              tagId INTEGER NOT NULL,
              amount REAL NOT NULL,
              autoBalanced INTEGER NOT NULL DEFAULT 0,
              FOREIGN KEY(dayId) REFERENCES total_money_days(id) ON DELETE CASCADE,
              FOREIGN KEY(tagId) REFERENCES tags(id) ON DELETE CASCADE
            )
          ''');
          await db.execute('''
            CREATE UNIQUE INDEX IF NOT EXISTS idx_delta_day_tag ON total_money_day_delta_entries(dayId, tagId)
          ''');
        }

        if (oldVersion < 5) {
          await db.execute(
            'ALTER TABLE total_money_day_delta_entries ADD COLUMN autoBalanced INTEGER NOT NULL DEFAULT 0',
          );
        }

        if (oldVersion < 6) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS goals (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              targetAmount REAL NOT NULL,
              type TEXT NOT NULL,
              direction TEXT NOT NULL,
              monthStartDay INTEGER,
              repeatEveryDays INTEGER,
              repeatStartDate TEXT,
              periodStart TEXT,
              periodEnd TEXT,
              excludedTagIds TEXT,
              isMain INTEGER NOT NULL DEFAULT 0,
              isActive INTEGER NOT NULL DEFAULT 1,
              createdAt TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_goals_active_createdAt ON goals(isActive, createdAt)',
          );
        }

        // v7: introduce "main goal" toggle.
        if (oldVersion < 7) {
          // Make this migration safe to run even if earlier versions already created
          // the column (some builds shipped v6 goals with isMain included).
          final cols = await db.rawQuery("PRAGMA table_info('goals')");
          final hasIsMain = cols.any((c) => (c['name'] as String?) == 'isMain');
          if (!hasIsMain) {
            await db.execute(
              'ALTER TABLE goals ADD COLUMN isMain INTEGER NOT NULL DEFAULT 0',
            );
          }
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_goals_isMain ON goals(isMain)',
          );
        }

        if (oldVersion < 8) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS money_source_changes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              sourceId INTEGER NOT NULL,
              deltaAmount REAL NOT NULL,
              resultingAmount REAL NOT NULL,
              createdAt TEXT NOT NULL,
              type TEXT NOT NULL,
              note TEXT,
              FOREIGN KEY(sourceId) REFERENCES money_sources(id) ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_source_changes_source_created ON money_source_changes(sourceId, createdAt)',
          );
        }

        if (oldVersion < 9) {
          final columns = await db.rawQuery(
            "PRAGMA table_info('money_source_changes')",
          );
          final hasOperationKey = columns.any(
            (column) => column['name'] == 'operationKey',
          );
          if (!hasOperationKey) {
            await db.execute(
              'ALTER TABLE money_source_changes ADD COLUMN operationKey TEXT',
            );
          }
          await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS '
            'idx_source_changes_operation_key '
            'ON money_source_changes(operationKey) '
            'WHERE operationKey IS NOT NULL',
          );
        }

        if (oldVersion < 10) {
          final columns = await db.rawQuery(
            "PRAGMA table_info('money_sources')",
          );
          final hasHiddenAmount = columns.any(
            (column) => column['name'] == 'hiddenAmount',
          );
          if (!hasHiddenAmount) {
            await db.execute(
              'ALTER TABLE money_sources ADD COLUMN hiddenAmount REAL NOT NULL DEFAULT 0',
            );
          }
        }

        if (oldVersion < 11) {
          final changeColumns = await db.rawQuery(
            "PRAGMA table_info('money_source_changes')",
          );
          final hasHeldDelta = changeColumns.any(
            (column) => column['name'] == 'heldDelta',
          );
          if (!hasHeldDelta) {
            await db.execute(
              'ALTER TABLE money_source_changes ADD COLUMN heldDelta REAL NOT NULL DEFAULT 0',
            );
          }
          await _convertHistoryToOwnedMoney(db);
        }
      },
    );
  }

  // ---------------- Goals ----------------

  Future<int> addGoal(Goal goal) async {
    final db = await database;
    final map = goal.toMap();
    map.remove('id');
    return db.insert('goals', map);
  }

  Future<void> updateGoal(Goal goal) async {
    final db = await database;
    if (goal.id == null) throw Exception('updateGoal requires an id');
    await db.update(
      'goals',
      goal.toMap(),
      where: 'id = ?',
      whereArgs: [goal.id],
    );
  }

  Future<void> deleteGoal(int id) async {
    final db = await database;
    await db.delete('goals', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Goal>> getGoals({bool includeInactive = true}) async {
    final db = await database;
    final rows = await db.query(
      'goals',
      where: includeInactive ? null : 'isActive = 1',
      orderBy: 'createdAt DESC',
    );
    return rows.map(Goal.fromMap).toList();
  }

  Future<Goal?> getMainGoal() async {
    final db = await database;
    final rows = await db.query(
      'goals',
      where: 'isMain = 1',
      orderBy: 'createdAt DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Goal.fromMap(rows.first);
  }

  Future<void> setMainGoal(int? goalId) async {
    final db = await database;
    await db.transaction((txn) async {
      // Clear any existing main goal.
      await txn.update('goals', {'isMain': 0}, where: 'isMain = 1');
      if (goalId != null) {
        await txn.update(
          'goals',
          {'isMain': 1},
          where: 'id = ?',
          whereArgs: [goalId],
        );
      }
    });
  }

  // Mission CRUD
  Future<int> addMission(Mission mission) async {
    final db = await database;
    final map = mission.toMap();
    map.remove('id'); // Remove id for auto-increment
    return await db.insert('missions', map);
  }

  Future<List<Mission>> getMissions() async {
    final db = await database;
    final result = await db.query('missions');
    return result.map((map) => Mission.fromMap(map)).toList();
  }

  Future<void> updateMission(Mission mission) async {
    final db = await database;
    await db.update(
      'missions',
      mission.toMap(),
      where: 'id = ?',
      whereArgs: [mission.id],
    );
  }

  Future<void> deleteMission(String id) async {
    final db = await database;
    await db.delete('missions', where: 'id = ?', whereArgs: [int.parse(id)]);
  }

  // MoneySource CRUD
  Future<int> addMoneySource(MoneySource source) async {
    final db = await database;
    final map = source.toMap();
    map.remove('id'); // Remove id for auto-increment
    return await db.insert('money_sources', map);
  }

  Future<List<MoneySource>> getMoneySources() async {
    final db = await database;
    final result = await db.query('money_sources');
    return result.map((map) => MoneySource.fromMap(map)).toList();
  }

  Future<void> updateMoneySource(MoneySource source) async {
    final db = await database;
    await db.update(
      'money_sources',
      source.toMap(),
      where: 'id = ?',
      whereArgs: [source.id],
    );
  }

  Future<MoneySourceDeltaResult?> applySourceDeltaOnce({
    required int sourceId,
    required double delta,
    required DateTime date,
    required String operationKey,
    String? note,
  }) async {
    final db = await database;
    final result = await db.transaction((txn) async {
      final existingRows = await txn.query(
        'money_source_changes',
        where: 'operationKey = ?',
        whereArgs: [operationKey],
        limit: 1,
      );
      if (existingRows.isNotEmpty) {
        final existing = MoneySourceChange.fromMap(existingRows.first);
        if (existing.sourceId != sourceId ||
            (existing.deltaAmount - delta).abs() > 0.0000001) {
          throw StateError(
            'Money operation key was reused with different values',
          );
        }
        return MoneySourceDeltaResult(
          sourceId: existing.sourceId,
          newlyApplied: false,
          beforeAmount: existing.resultingAmount - existing.deltaAmount,
          afterAmount: existing.resultingAmount,
          delta: existing.deltaAmount,
        );
      }

      final sourceRows = await txn.query(
        'money_sources',
        where: 'id = ?',
        whereArgs: [sourceId],
        limit: 1,
      );
      if (sourceRows.isEmpty) return null;
      final source = MoneySource.fromMap(sourceRows.first);
      final beforeAmount = source.amount;
      if (delta.abs() < 0.0001) {
        return MoneySourceDeltaResult(
          sourceId: sourceId,
          newlyApplied: false,
          beforeAmount: beforeAmount,
          afterAmount: beforeAmount,
          delta: 0,
        );
      }

      final afterAmount = beforeAmount + delta;
      var nextHidden = source.hiddenAmount;
      var overflowHeld = 0.0;
      if (nextHidden > afterAmount) {
        overflowHeld = nextHidden - (afterAmount < 0 ? 0 : afterAmount);
        nextHidden = afterAmount < 0 ? 0 : afterAmount;
      }
      await txn.update(
        'money_sources',
        source.copyWith(amount: afterAmount, hiddenAmount: nextHidden).toMap(),
        where: 'id = ?',
        whereArgs: [sourceId],
      );
      final change = MoneySourceChange(
        sourceId: sourceId,
        deltaAmount: delta,
        resultingAmount: afterAmount,
        createdAt: date,
        type: delta < 0
            ? MoneySourceChangeType.subtract
            : MoneySourceChangeType.add,
        note: note,
        operationKey: operationKey,
        heldDelta: overflowHeld > 0 ? -overflowHeld : 0,
      );
      final map = change.toMap()..remove('id');
      await txn.insert('money_source_changes', map);
      await _applyAmountDeltaToHistoryTxn(txn, date, delta + overflowHeld);
      return MoneySourceDeltaResult(
        sourceId: sourceId,
        newlyApplied: true,
        beforeAmount: beforeAmount,
        afterAmount: afterAmount,
        delta: delta,
      );
    });
    if (result != null && result.newlyApplied) {
      await rebuildAutoBalanceFromDate(date);
    }
    return result;
  }

  Future<MoneySourceDeltaResult?> sourceDeltaForOperation(
    String operationKey,
  ) async {
    final change = await sourceChangeForOperation(operationKey);
    if (change == null) return null;
    return MoneySourceDeltaResult(
      sourceId: change.sourceId,
      newlyApplied: false,
      beforeAmount: change.resultingAmount - change.deltaAmount,
      afterAmount: change.resultingAmount,
      delta: change.deltaAmount,
    );
  }

  Future<MoneySourceChange?> sourceChangeForOperation(
    String operationKey,
  ) async {
    final db = await database;
    final rows = await db.query(
      'money_source_changes',
      where: 'operationKey = ?',
      whereArgs: [operationKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MoneySourceChange.fromMap(rows.first);
  }

  /// Finds the source change written when this bank transfer was recorded.
  Future<MoneySourceChange?> findRecordedSourceChange({
    String? operationKey,
    int? sourceId,
    required double delta,
    required DateTime createdAt,
  }) async {
    if (operationKey != null && operationKey.isNotEmpty) {
      final keyed = await sourceChangeForOperation(operationKey);
      if (keyed != null) return keyed;
    }
    final db = await database;
    final rows = await db.query(
      'money_source_changes',
      where: sourceId == null ? null : 'sourceId = ?',
      whereArgs: sourceId == null ? null : [sourceId],
    );
    MoneySourceChange? fallback;
    for (final row in rows) {
      final change = MoneySourceChange.fromMap(row);
      if ((change.deltaAmount - delta).abs() > 0.0001) continue;
      if (!_sameRecordedInstant(change.createdAt, createdAt)) continue;
      final note = change.note ?? '';
      if (note.startsWith('SMS Templates')) return change;
      fallback ??= change;
    }
    return fallback;
  }

  Future<void> updateMoneySourceChangeCreatedAt(
    int id,
    DateTime createdAt,
  ) async {
    final db = await database;
    await db.update(
      'money_source_changes',
      {'createdAt': createdAt.toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateMoneySourceChangeHeld(
    int id, {
    required double heldDelta,
    String? note,
  }) async {
    final db = await database;
    await db.update(
      'money_source_changes',
      {'heldDelta': heldDelta, 'note': note},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  bool _sameRecordedInstant(DateTime a, DateTime b) {
    return a.year == b.year &&
        a.month == b.month &&
        a.day == b.day &&
        a.hour == b.hour &&
        a.minute == b.minute &&
        a.second == b.second &&
        a.millisecond == b.millisecond;
  }

  Future<void> deleteMoneySource(String id) async {
    final db = await database;
    final parsedId = int.parse(id);
    await db.delete(
      'money_source_changes',
      where: 'sourceId = ?',
      whereArgs: [parsedId],
    );
    await db.delete('money_sources', where: 'id = ?', whereArgs: [parsedId]);
  }

  Future<int> addMoneySourceChange(MoneySourceChange change) async {
    final db = await database;
    final map = change.toMap();
    map.remove('id');
    return db.insert('money_source_changes', map);
  }

  Future<List<MoneySourceChange>> getMoneySourceChanges(int sourceId) async {
    final db = await database;
    final rows = await db.query(
      'money_source_changes',
      where: 'sourceId = ?',
      whereArgs: [sourceId],
      orderBy: 'createdAt DESC, id DESC',
    );
    return rows.map(MoneySourceChange.fromMap).toList();
  }

  Future<void> deleteMoneySourceChange(int changeId) async {
    final db = await database;
    await db.delete(
      'money_source_changes',
      where: 'id = ?',
      whereArgs: [changeId],
    );
  }

  // TotalMoneyDay CRUD
  Future<int> addTotalMoneyDay(TotalMoneyDay day) async {
    final db = await database;
    final map = day.toMap();
    map.remove('id'); // Remove id for auto-increment
    return await db.insert('total_money_days', map);
  }

  Future<List<TotalMoneyDay>> getTotalMoneyDays() async {
    final db = await database;
    final result = await db.query('total_money_days');
    return result.map((map) => TotalMoneyDay.fromMap(map)).toList();
  }

  Future<void> applyAmountDeltaToHistory(
    DateTime effectiveDate,
    double delta,
  ) async {
    if (delta.abs() <= 0.0000001) return;
    final db = await database;
    await db.transaction(
      (txn) => _applyAmountDeltaToHistoryTxn(txn, effectiveDate, delta),
    );
    await rebuildAutoBalanceFromDate(effectiveDate);
  }

  Future<void> _applyAmountDeltaToHistoryTxn(
    Transaction txn,
    DateTime effectiveDate,
    double delta,
  ) async {
    if (delta.abs() <= 0.0000001) return;
    final dateOnly = DateTime(
      effectiveDate.year,
      effectiveDate.month,
      effectiveDate.day,
    );
    final dayRows = await txn.query('total_money_days');
    final days = dayRows.map(TotalMoneyDay.fromMap).toList();
    days.sort((a, b) => a.date.compareTo(b.date));

    final existingIndex = days.indexWhere(
      (d) =>
          d.date.year == dateOnly.year &&
          d.date.month == dateOnly.month &&
          d.date.day == dateOnly.day,
    );

    if (existingIndex == -1) {
      double baseTotal;
      final previousDays = days
          .where((d) => d.date.isBefore(dateOnly))
          .toList();
      if (previousDays.isNotEmpty) {
        previousDays.sort((a, b) => a.date.compareTo(b.date));
        baseTotal = previousDays.last.totalAmount;
      } else if (days.isNotEmpty) {
        baseTotal = days.first.totalAmount;
      } else {
        final sourceRows = await txn.query('money_sources');
        final sourceTotal = _ownedTotalFromSourceRows(sourceRows);
        baseTotal = sourceTotal - delta;
      }
      final day = TotalMoneyDay.create(
        date: dateOnly,
        totalAmount: baseTotal + delta,
      ).toMap()..remove('id');
      await txn.insert('total_money_days', day);
    } else {
      final day = days[existingIndex];
      await txn.update(
        'total_money_days',
        {'totalAmount': day.totalAmount + delta},
        where: 'id = ?',
        whereArgs: [day.id],
      );
    }

    final refreshedRows = await txn.query('total_money_days');
    for (final row in refreshedRows) {
      final day = TotalMoneyDay.fromMap(row);
      final dayOnly = DateTime(day.date.year, day.date.month, day.date.day);
      if (!dayOnly.isAfter(dateOnly)) continue;
      await txn.update(
        'total_money_days',
        {'totalAmount': day.totalAmount + delta},
        where: 'id = ?',
        whereArgs: [day.id],
      );
    }
  }

  Future<void> updateTotalMoneyDay(TotalMoneyDay day) async {
    final db = await database;
    if (day.id == null) {
      throw Exception('updateTotalMoneyDay requires an id');
    }

    // Protect notes from being accidentally wiped by callers that update only totals.
    // If the incoming note is null, treat it as "unchanged" and preserve the stored value.
    String? noteToWrite = day.note;
    if (noteToWrite == null) {
      final existing = await db.query(
        'total_money_days',
        columns: const ['note'],
        where: 'id = ?',
        whereArgs: [day.id],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        noteToWrite = existing.first['note'] as String?;
      }
    }

    await db.update(
      'total_money_days',
      {
        'id': day.id,
        'date': day.date.toIso8601String(),
        'totalAmount': day.totalAmount,
        'note': noteToWrite,
      },
      where: 'id = ?',
      whereArgs: [day.id],
    );
  }

  Future<void> deleteTotalMoneyDay(String id) async {
    final db = await database;
    await db.delete(
      'total_money_days',
      where: 'id = ?',
      whereArgs: [int.parse(id)],
    );
  }

  Future<void> clearTotalMoneyDayNote(int dayId) async {
    final db = await database;
    await db.update(
      'total_money_days',
      {'note': null},
      where: 'id = ?',
      whereArgs: [dayId],
    );
  }

  // ---------------- Tags ----------------
  Future<Tag> ensureTag({required String name, required TagType type}) async {
    final db = await database;
    final normalized = name.trim();
    if (normalized.isEmpty) throw Exception('Tag name can\'t be empty');

    final existing = await db.query(
      'tags',
      where: 'name = ? AND type = ?',
      whereArgs: [normalized, type.dbValue],
      limit: 1,
    );
    if (existing.isNotEmpty) return Tag.fromMap(existing.first);

    final id = await db.insert('tags', {
      'name': normalized,
      'type': type.dbValue,
    });
    return Tag(id: id, name: normalized, type: type);
  }

  Future<List<Tag>> getTags({TagType? type}) async {
    final db = await database;
    final rows = await db.query(
      'tags',
      where: type == null ? null : 'type = ?',
      whereArgs: type == null ? null : [type.dbValue],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Tag.fromMap).toList();
  }

  Future<void> deleteTag(int id) async {
    final db = await database;
    await db.delete('tags', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> renameTag({required int id, required String newName}) async {
    final db = await database;
    final normalized = newName.trim();
    if (normalized.isEmpty) {
      throw Exception('Tag name can\'t be empty');
    }

    await db.update(
      'tags',
      {'name': normalized},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ---------------- Delta entries ----------------
  Future<List<TotalMoneyDayDeltaEntry>> getDeltaEntriesForDay(int dayId) async {
    final db = await database;
    final rows = await db.query(
      'total_money_day_delta_entries',
      where: 'dayId = ?',
      whereArgs: [dayId],
    );
    return rows.map(TotalMoneyDayDeltaEntry.fromMap).toList();
  }

  Future<List<Map<String, dynamic>>> getDeltaEntriesForDayDetailed(
    int dayId,
  ) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT e.id, e.dayId, e.tagId, e.amount, e.autoBalanced, t.name AS tagName, t.type AS tagType
      FROM total_money_day_delta_entries e
      JOIN tags t ON t.id = e.tagId
      WHERE e.dayId = ?
    ''',
      [dayId],
    );
    return rows;
  }

  Future<Map<int, DayDeltaCategorySummary>> getDeltaSummariesForDays(
    List<int> dayIds,
  ) async {
    if (dayIds.isEmpty) return {};

    final db = await database;
    final placeholders = List.filled(dayIds.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT
        e.dayId AS dayId,
        SUM(CASE WHEN t.type = 'income' THEN e.amount ELSE 0 END) AS incomeTotal,
        SUM(CASE WHEN t.type = 'expense' THEN e.amount ELSE 0 END) AS expenseTotal,
        COUNT(*) AS categoryCount
      FROM total_money_day_delta_entries e
      JOIN tags t ON t.id = e.tagId
      WHERE e.dayId IN ($placeholders)
      GROUP BY e.dayId
    ''', dayIds);

    final out = <int, DayDeltaCategorySummary>{};
    for (final row in rows) {
      final dayId = row['dayId'] as int;
      out[dayId] = DayDeltaCategorySummary(
        dayId: dayId,
        totalIncome: ((row['incomeTotal'] as num?) ?? 0).toDouble(),
        totalExpenses: ((row['expenseTotal'] as num?) ?? 0).toDouble(),
        totalCategories: (row['categoryCount'] as int?) ?? 0,
      );
    }
    return out;
  }

  /// Rewrites Others for [date] and the next saved day.
  /// Changing one total can change the following day's difference.
  Future<void> rebuildAutoBalanceFromDate(DateTime date) async {
    final days = await getTotalMoneyDays();
    days.sort((a, b) => a.date.compareTo(b.date));
    final index = days.indexWhere(
      (day) =>
          day.date.year == date.year &&
          day.date.month == date.month &&
          day.date.day == date.day,
    );
    if (index < 0) return;
    final dayId = days[index].id;
    if (dayId != null) await rebuildAutoBalanceForDay(dayId);
    if (index + 1 >= days.length) return;
    final nextId = days[index + 1].id;
    if (nextId != null) await rebuildAutoBalanceForDay(nextId);
  }

  /// Removes automatic Others from a day and keeps the categories the user saved.
  Future<void> clearAutoBalanceForDay(int dayId) async {
    final rows = await getDeltaEntriesForDayDetailed(dayId);
    final snap = <int, double>{};
    for (final row in rows) {
      if (((row['autoBalanced'] as num?) ?? 0) > 0) continue;
      final amount = ((row['amount'] as num?) ?? 0).toDouble();
      if (amount <= 0.0000001) continue;
      final tagId = row['tagId'] as int;
      snap[tagId] = (snap[tagId] ?? 0) + amount;
    }
    await replaceDeltaEntriesForDay(dayId: dayId, tagIdToAmount: snap);
  }

  /// Writes the auto-balance Others rows for one day from its current total.
  /// Named categories stay. A day with no categories still gets Others.
  Future<void> rebuildAutoBalanceForDay(int dayId) async {
    final days = await getTotalMoneyDays();
    days.sort((a, b) => a.date.compareTo(b.date));
    final index = days.indexWhere((day) => day.id == dayId);
    if (index < 0) return;
    if (index == 0) {
      await clearAutoBalanceForDay(dayId);
      return;
    }
    final delta = days[index].totalAmount - days[index - 1].totalAmount;
    final rows = await getDeltaEntriesForDayDetailed(dayId);
    final incomeOthers = await ensureTag(name: 'Others', type: TagType.income);
    final expenseOthers = await ensureTag(
      name: 'Others',
      type: TagType.expense,
    );
    if (incomeOthers.id == null || expenseOthers.id == null) return;
    await _reconcileOneDay(
      dayId: dayId,
      delta: delta,
      rows: [for (final row in rows) Map<String, Object?>.from(row)],
      incomeOthersId: incomeOthers.id!,
      expenseOthersId: expenseOthers.id!,
    );
  }

  /// Rewrites each day's income and expense tags so they match that day's
  /// current money change. Adding money and then removing it clears the tag.
  Future<void> reconcileTaggedDays(List<TotalMoneyDay> days) async {
    if (days.isEmpty) return;
    final sorted = [...days]..sort((a, b) => a.date.compareTo(b.date));
    final ids = [
      for (final day in sorted)
        if (day.id != null) day.id!,
    ];
    if (ids.isEmpty) return;

    final db = await database;
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT e.dayId, e.tagId, e.amount, e.autoBalanced, t.type AS tagType
      FROM total_money_day_delta_entries e
      JOIN tags t ON t.id = e.tagId
      WHERE e.dayId IN ($placeholders)
    ''', ids);

    final byDay = <int, List<Map<String, Object?>>>{};
    for (final row in rows) {
      byDay.putIfAbsent(row['dayId'] as int, () => []).add(row);
    }

    final incomeOthers = await ensureTag(name: 'Others', type: TagType.income);
    final expenseOthers = await ensureTag(
      name: 'Others',
      type: TagType.expense,
    );
    if (incomeOthers.id == null || expenseOthers.id == null) return;

    for (var i = 0; i < sorted.length; i++) {
      final day = sorted[i];
      final dayId = day.id;
      if (dayId == null) continue;
      if (i == 0) {
        await clearAutoBalanceForDay(dayId);
        continue;
      }
      final existing = byDay[dayId] ?? const <Map<String, Object?>>[];
      final delta = day.totalAmount - sorted[i - 1].totalAmount;
      await _reconcileOneDay(
        dayId: dayId,
        delta: delta,
        rows: existing,
        incomeOthersId: incomeOthers.id!,
        expenseOthersId: expenseOthers.id!,
      );
    }
  }

  Future<void> _reconcileOneDay({
    required int dayId,
    required double delta,
    required List<Map<String, Object?>> rows,
    required int incomeOthersId,
    required int expenseOthersId,
  }) async {
    const eps = 0.0000001;
    final manual = <int, double>{};
    final manualType = <int, String>{};
    for (final row in rows) {
      if (((row['autoBalanced'] as num?) ?? 0) > 0) continue;
      final amount = ((row['amount'] as num?) ?? 0).toDouble();
      if (amount <= eps) continue;
      final tagId = row['tagId'] as int;
      if (tagId == incomeOthersId || tagId == expenseOthersId) continue;
      manual[tagId] = (manual[tagId] ?? 0) + amount;
      manualType[tagId] = row['tagType'] as String? ?? TagType.expense.dbValue;
    }

    var manualIncome = 0.0;
    var manualExpense = 0.0;
    for (final entry in manual.entries) {
      if (manualType[entry.key] == TagType.income.dbValue) {
        manualIncome += entry.value;
      } else {
        manualExpense += entry.value;
      }
    }

    final autoBalance = calculateDayDeltaAutoBalance(
      delta: delta,
      manualIncome: manualIncome,
      manualExpenses: manualExpense,
    );
    final autoIncome = autoBalance.income;
    final autoExpense = autoBalance.expenses;
    final snap = Map<int, double>.from(manual);
    final autoIds = <int>{};
    if (autoIncome > eps) {
      snap[incomeOthersId] = autoIncome;
      autoIds.add(incomeOthersId);
    }
    if (autoExpense > eps) {
      snap[expenseOthersId] = autoExpense;
      autoIds.add(expenseOthersId);
    }
    await replaceDeltaEntriesForDay(
      dayId: dayId,
      tagIdToAmount: snap,
      autoBalancedTagIds: autoIds,
    );
  }

  Future<List<MoneySourceChange>> getTransferOutChanges() async {
    final db = await database;
    final rows = await db.query(
      'money_source_changes',
      where: 'type = ?',
      whereArgs: [MoneySourceChangeType.transferOut.dbValue],
      orderBy: 'createdAt DESC, id DESC',
    );
    return rows.map(MoneySourceChange.fromMap).toList();
  }

  Future<List<({int tagId, double amount, DateTime day})>>
  categoryDaySpendRows() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT e.tagId AS tagId, e.amount AS amount, d.date AS date
      FROM total_money_day_delta_entries e
      JOIN total_money_days d ON d.id = e.dayId
      WHERE IFNULL(e.autoBalanced, 0) = 0
    ''');
    final spends = <({int tagId, double amount, DateTime day})>[];
    for (final row in rows) {
      final tagId = (row['tagId'] as num?)?.toInt();
      final parsed = DateTime.tryParse(row['date'] as String? ?? '');
      if (tagId == null || parsed == null) continue;
      spends.add((
        tagId: tagId,
        amount: (row['amount'] as num?)?.toDouble() ?? 0,
        day: DateTime(parsed.year, parsed.month, parsed.day),
      ));
    }
    return spends;
  }

  Future<Map<int, int>> tagUsageCounts() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT tagId AS tagId, COUNT(*) AS uses
      FROM total_money_day_delta_entries
      WHERE IFNULL(autoBalanced, 0) = 0
      GROUP BY tagId
    ''');
    final counts = <int, int>{};
    for (final row in rows) {
      final tagId = (row['tagId'] as num?)?.toInt();
      if (tagId == null) continue;
      counts[tagId] = (row['uses'] as num?)?.toInt() ?? 0;
    }
    return counts;
  }

  Future<Map<DateTime, double>> amountsForTag(int tagId) async {
    final db = await database;
    final rows = await db.rawQuery(
      '''
      SELECT d.date AS date, e.amount AS amount
      FROM total_money_day_delta_entries e
      JOIN total_money_days d ON d.id = e.dayId
      WHERE e.tagId = ?
    ''',
      [tagId],
    );
    final totals = <DateTime, double>{};
    for (final row in rows) {
      final parsed = DateTime.tryParse(row['date'] as String? ?? '');
      if (parsed == null) continue;
      final day = DateTime(parsed.year, parsed.month, parsed.day);
      totals[day] =
          (totals[day] ?? 0) + ((row['amount'] as num?)?.toDouble() ?? 0);
    }
    return totals;
  }

  Future<int?> dayIdFor(DateTime date) async {
    final days = await getTotalMoneyDays();
    for (final day in days) {
      if (day.date.year == date.year &&
          day.date.month == date.month &&
          day.date.day == date.day) {
        return day.id;
      }
    }
    return null;
  }

  /// Adds [delta] to one category on that day, then rewrites Others
  /// so the day still matches its change. The first category on a day
  /// creates Others too.
  Future<void> adjustCategorizedAmount({
    required DateTime date,
    required int tagId,
    required double delta,
  }) async {
    if (delta.abs() < 0.0000001) return;
    final dayId = await dayIdFor(date);
    if (dayId == null) return;

    final rows = await getDeltaEntriesForDay(dayId);
    var current = 0.0;
    for (final row in rows) {
      if (row.tagId == tagId && !row.autoBalanced) current += row.amount;
    }
    final next = current + delta;
    await upsertDeltaEntry(
      dayId: dayId,
      tagId: tagId,
      amount: next < 0 ? 0 : next,
      autoBalanced: false,
    );
    await rebuildAutoBalanceForDay(dayId);
  }

  Future<void> upsertDeltaEntry({
    required int dayId,
    required int tagId,
    required double amount,
    bool autoBalanced = false,
  }) async {
    final db = await database;
    // If amount is 0, delete to keep DB clean.
    if (amount.abs() < 0.0000001) {
      await db.delete(
        'total_money_day_delta_entries',
        where: 'dayId = ? AND tagId = ?',
        whereArgs: [dayId, tagId],
      );
      return;
    }

    await db.insert(
      'total_money_day_delta_entries',
      {
        'dayId': dayId,
        'tagId': tagId,
        'amount': amount,
        'autoBalanced': autoBalanced ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> replaceDeltaEntriesForDay({
    required int dayId,
    required Map<int, double> tagIdToAmount,
    Set<int> autoBalancedTagIds = const {},
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'total_money_day_delta_entries',
        where: 'dayId = ?',
        whereArgs: [dayId],
      );
      for (final entry in tagIdToAmount.entries) {
        final amount = entry.value;
        if (amount.abs() < 0.0000001) continue;
        await txn.insert('total_money_day_delta_entries', {
          'dayId': dayId,
          'tagId': entry.key,
          'amount': amount,
          'autoBalanced': autoBalancedTagIds.contains(entry.key) ? 1 : 0,
        });
      }
    });
  }

  // ---------------- Backup ----------------
  static const int backupSchemaVersion = 7;

  Future<Map<String, dynamic>> exportBackupJson() async {
    final db = await database;
    final missions = await db.query('missions');
    final sources = await db.query('money_sources');
    final days = await db.query('total_money_days');
    final tags = await db.query('tags');
    final deltaEntries = await db.query('total_money_day_delta_entries');
    final goals = await db.query('goals');
    final sourceChanges = await db.query('money_source_changes');

    return {
      'schemaVersion': backupSchemaVersion,
      'historyOwned': true,
      'exportedAt': DateTime.now().toIso8601String(),
      'missions': missions,
      'money_sources': sources,
      'total_money_days': days,
      'tags': tags,
      'total_money_day_delta_entries': deltaEntries,
      'goals': goals,
      'money_source_changes': sourceChanges,
    };
  }

  Future<void> importBackupJson(
    Map<String, dynamic> json, {
    bool replace = true,
  }) async {
    final schemaVersion = json['schemaVersion'];
    if (schemaVersion is! int ||
        schemaVersion < 1 ||
        schemaVersion > backupSchemaVersion) {
      throw Exception('Unsupported backup schemaVersion: $schemaVersion');
    }

    final missions = (json['missions'] as List?)?.cast<Map>() ?? const [];
    final sources = (json['money_sources'] as List?)?.cast<Map>() ?? const [];
    final days = (json['total_money_days'] as List?)?.cast<Map>() ?? const [];
    final tags = (json['tags'] as List?)?.cast<Map>() ?? const [];
    final deltaEntries =
        (json['total_money_day_delta_entries'] as List?)?.cast<Map>() ??
        const [];
    final goals = (json['goals'] as List?)?.cast<Map>() ?? const [];
    final sourceChanges =
        (json['money_source_changes'] as List?)?.cast<Map>() ?? const [];

    final db = await database;

    await db.transaction((txn) async {
      if (replace) {
        await txn.delete('missions');
        await txn.delete('money_source_changes');
        await txn.delete('money_sources');
        await txn.delete('total_money_days');
        await txn.delete('tags');
        await txn.delete('total_money_day_delta_entries');
        await txn.delete('goals');
        await txn.delete('sqlite_sequence');
      }

      for (final m in missions) {
        await txn.insert(
          'missions',
          m.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final s in sources) {
        await txn.insert(
          'money_sources',
          s.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final d in days) {
        await txn.insert(
          'total_money_days',
          d.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      // v1 backups might not have tags/entries.
      for (final t in tags) {
        await txn.insert(
          'tags',
          t.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final e in deltaEntries) {
        await txn.insert(
          'total_money_day_delta_entries',
          e.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // v1/v2 backups might not have goals.
      for (final g in goals) {
        await txn.insert(
          'goals',
          g.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final c in sourceChanges) {
        await txn.insert(
          'money_source_changes',
          c.map((k, v) => MapEntry(k.toString(), v)),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      if (json['historyOwned'] != true) {
        await _convertHistoryToOwnedMoney(txn);
      }
    });
  }

  double _ownedTotalFromSourceRows(List<Map<String, Object?>> sourceRows) {
    return sourceRows.fold<double>(0, (sum, row) {
      final amount = (row['amount'] as num?)?.toDouble() ?? 0;
      final hidden = (row['hiddenAmount'] as num?)?.toDouble() ?? 0;
      final owned = amount - hidden;
      return sum + (owned < 0 ? 0 : owned);
    });
  }

  /// Older history stored the real balance. Owned history drops held money.
  Future<void> _convertHistoryToOwnedMoney(DatabaseExecutor db) async {
    final sourceRows = await db.query('money_sources');
    final held = sourceRows.fold<double>(
      0,
      (sum, row) => sum + ((row['hiddenAmount'] as num?)?.toDouble() ?? 0),
    );
    if (held.abs() <= 0.0000001) return;
    final days = await db.query('total_money_days');
    for (final day in days) {
      final id = day['id'];
      final total = (day['totalAmount'] as num?)?.toDouble() ?? 0;
      await db.update(
        'total_money_days',
        {'totalAmount': total - held},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }
}
