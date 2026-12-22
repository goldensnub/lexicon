import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// On-device database. Local-first: everything works offline; the tables are
/// shaped so they can later sync to Appwrite (one row per user + lang + word).
class LocalDb {
  LocalDb._(this.db);
  final Database db;

  static Future<LocalDb> open({String name = 'lexichroma.db'}) async {
    final path = p.join(await getDatabasesPath(), name);
    final db = await openDatabase(path, version: 2, onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE collection (
          lang TEXT NOT NULL,
          word TEXT NOT NULL,
          status TEXT NOT NULL,          -- seen | saved | known
          origin TEXT NOT NULL,          -- daily | bonus
          first_seen TEXT NOT NULL,      -- day key
          updated_at TEXT NOT NULL,      -- ISO timestamp
          PRIMARY KEY (lang, word)
        )''');
      await db.execute('''
        CREATE TABLE bonus_assignments (
          lang TEXT NOT NULL,
          day_key TEXT NOT NULL,
          word TEXT NOT NULL,
          position INTEGER NOT NULL,
          PRIMARY KEY (lang, day_key, word)
        )''');
      await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await _createActivity(db);
    }, onUpgrade: (db, from, to) async {
      if (from < 2) await _createActivity(db);
    });
    return LocalDb._(db);
  }

  /// Event log behind streaks, the weekly bar and (later) the weekly painting:
  /// a day is "painted" when it has at least one activity.
  static Future<void> _createActivity(Database db) async {
    await db.execute('''
      CREATE TABLE activity (
        day_key TEXT NOT NULL,
        lang TEXT NOT NULL,
        word TEXT NOT NULL,
        action TEXT NOT NULL,          -- saved | known (practice later)
        at TEXT NOT NULL               -- ISO timestamp
      )''');
    await db.execute('CREATE INDEX activity_day ON activity (day_key)');
  }

  Future<String?> getSetting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) => db.insert(
        'settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
}
