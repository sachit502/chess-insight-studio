import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'analysis.dart';

/// A game kept on the device: bot games, imported PGNs and reviewed games.
class SavedGame {
  final String id, kind; // kind: bot | pgn
  final GameInfo game;
  final int savedAt;
  SavedGame(this.id, this.kind, this.game, this.savedAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'savedAt': savedAt,
        'white': game.white,
        'black': game.black,
        'result': game.result,
        'pgn': game.pgn,
        'site': game.site,
        'date': game.date,
        'whiteElo': game.whiteElo,
        'blackElo': game.blackElo,
        'termination': game.termination,
      };

  static SavedGame? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return SavedGame(
        j['id'] as String,
        j['kind'] as String? ?? 'pgn',
        GameInfo(
            j['white'] as String,
            j['black'] as String,
            j['result'] as String? ?? '*',
            j['pgn'] as String,
            j['site'] as String? ?? 'PGN',
            j['date'] as String? ?? '',
            whiteElo: j['whiteElo'] as String?,
            blackElo: j['blackElo'] as String?,
            termination: j['termination'] as String?),
        (j['savedAt'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

const _key = 'saved_games_v1';
const _backupKey = 'saved_games_backup_v1';

/// Saved games survive restarts; a broken entry is skipped, never fatal.
class GameLibrary {
  static final changes = ValueNotifier<int>(0);
  static Future<void> _pending = Future.value();
  static Future<List<SavedGame>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key) ?? p.getString(_backupKey);
    if (raw == null) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map(SavedGame.fromJson)
          .whereType<SavedGame>()
          .toList();
      list.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return list;
    } catch (_) {
      final backup = p.getString(_backupKey);
      if (backup == null) return [];
      try {
        return (jsonDecode(backup) as List)
            .map(SavedGame.fromJson)
            .whereType<SavedGame>()
            .toList();
      } catch (_) {
        return [];
      }
    }
  }

  /// Inserts or replaces by id (an unfinished bot game updates in place).
  static Future<void> save(SavedGame g) => _enqueue(() async {
        final all = await load();
        all.removeWhere((e) =>
            e.id == g.id || (g.kind == 'pgn' && e.game.pgn == g.game.pgn));
        all.insert(0, g);
        await _write(all);
      });

  static Future<void> remove(String id) => _enqueue(() async {
        final all = await load();
        all.removeWhere((e) => e.id == id);
        await _write(all);
      });

  static Future<void> flush() => _pending;

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.catchError((Object _) {});
    return next;
  }

  static Future<void> _write(List<SavedGame> all) async {
    final p = await SharedPreferences.getInstance();
    final encoded = jsonEncode(all.map((e) => e.toJson()).toList());
    if (!await p.setString(_key, encoded))
      throw StateError('Could not save game');
    await p.setString(_backupKey, encoded);
    changes.value++;
  }
}

String newGameId() => DateTime.now().microsecondsSinceEpoch.toString();
