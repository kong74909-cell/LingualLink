import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// Something the API answered earlier, and when.
typedef Saved = ({Object? data, DateTime at});

/// A change made while the API could not be reached, waiting to be sent.
/// [day] is the phone's date at that moment, such as 2026-12-24.
typedef PendingChange = ({int id, Map<String, dynamic> change, String day});

/// What the phone keeps for use without a connection, for each member.
///
/// Reading and saving answers never fails: without them the app works as if
/// it had never been online. Only [add] throws, because a lost change must
/// not look saved.
abstract interface class OfflineStore {
  static const profile = 'profile';
  static const library = 'library';
  static const missions = 'missions';
  static const course = 'course';
  static const announcements = 'announcements';

  /// [member] signed in. Nothing is kept for them before this.
  void open(String member);

  Future<Saved?> read(String member, String key);
  Future<void> write(String member, String key, Object? data);

  /// Oldest first, the order in which they have to be sent.
  Future<List<PendingChange>> pending(String member);
  Future<PendingChange> add(
    String member,
    Map<String, dynamic> change,
    String day,
  );
  Future<void> remove(PendingChange change);

  /// [member] signed out: deletes everything of theirs, and ignores answers
  /// that arrive later. [keepPending] is for a session that ended by itself.
  Future<void> clear(String member, {bool keepPending = false});
}

class SqliteOfflineStore implements OfflineStore {
  SqliteOfflineStore(this._db);
  final Database _db;
  final _open = <String>{};

  /// Null when the phone cannot open it; the app then works online only.
  static Future<SqliteOfflineStore?> start({
    DatabaseFactory? factory,
    String path = 'lingualink_offline.db',
  }) async {
    try {
      final db = await (factory ?? databaseFactory).openDatabase(
        path,
        options: OpenDatabaseOptions(version: 1, onCreate: _create),
      );
      return SqliteOfflineStore(db);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _create(Database db, int _) async {
    await db.execute(
      'create table answers (member text not null, name text not null, '
      'body text not null, saved_at integer not null, '
      'primary key (member, name))',
    );
    await db.execute(
      'create table changes (id integer primary key autoincrement, '
      'member text not null, body text not null, day text not null)',
    );
  }

  @override
  void open(String member) => _open.add(member);

  @override
  Future<Saved?> read(String member, String key) async {
    try {
      final rows = await _db.query(
        'answers',
        where: 'member = ? and name = ?',
        whereArgs: [member, key],
      );
      if (rows.isEmpty) return null;
      return (
        data: jsonDecode(rows.single['body'] as String),
        at: DateTime.fromMillisecondsSinceEpoch(rows.single['saved_at'] as int),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String member, String key, Object? data) async {
    if (!_open.contains(member)) return;
    try {
      await _db.insert('answers', {
        'member': member,
        'name': key,
        'body': jsonEncode(data),
        'saved_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {
      // The older copy, if any, is still there.
    }
  }

  @override
  Future<List<PendingChange>> pending(String member) async {
    try {
      final rows = await _db.query(
        'changes',
        where: 'member = ?',
        whereArgs: [member],
        orderBy: 'id',
      );
      return [
        for (final row in rows)
          (
            id: row['id'] as int,
            change: jsonDecode(row['body'] as String) as Map<String, dynamic>,
            day: row['day'] as String,
          ),
      ];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<PendingChange> add(
    String member,
    Map<String, dynamic> change,
    String day,
  ) async {
    if (!_open.contains(member)) throw StateError('Signed out');
    final id = await _db.insert('changes', {
      'member': member,
      'body': jsonEncode(change),
      'day': day,
    });
    return (id: id, change: change, day: day);
  }

  @override
  Future<void> remove(PendingChange change) async {
    try {
      await _db.delete('changes', where: 'id = ?', whereArgs: [change.id]);
    } catch (_) {
      // It is sent once more, which the API recognises.
    }
  }

  @override
  Future<void> clear(String member, {bool keepPending = false}) async {
    _open.remove(member);
    try {
      await _db.delete('answers', where: 'member = ?', whereArgs: [member]);
      if (keepPending) return;
      await _db.delete('changes', where: 'member = ?', whereArgs: [member]);
    } catch (_) {
      // Another member never sees it: everything is read by member.
    }
  }
}
