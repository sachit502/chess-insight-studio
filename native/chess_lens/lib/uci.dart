import 'dart:async';
import 'package:flutter/foundation.dart';

/// One finished UCI search, scores from White's point of view in pawns.
typedef UciResult = ({double? cp, int? mate, String best, List<String> line});

/// Reads `info ... score ... pv ...` and `bestmove` lines for a search of a
/// position where [whiteToMove] says who moves; UCI scores are side-to-move.
class UciParser {
  UciParser(this.whiteToMove);
  final bool whiteToMove;
  double? cp;
  int? mate;
  List<String> line = [];

  /// Returns the result once `bestmove` arrives, otherwise null.
  UciResult? feed(String raw) {
    final l = raw.trim();
    if (l.startsWith('info') && l.contains(' score ') && !l.contains(' multipv 2')) {
      final t = l.split(RegExp(r'\s+'));
      final i = t.indexOf('score');
      if (i >= 0 && i + 2 < t.length) {
        final v = int.tryParse(t[i + 2]);
        final sign = whiteToMove ? 1 : -1;
        if (v != null && t[i + 1] == 'cp') {
          cp = sign * v / 100.0;
          mate = null;
        } else if (v != null && t[i + 1] == 'mate') {
          mate = sign * v;
          cp = null;
        }
      }
      final p = t.indexOf('pv');
      if (p >= 0) line = t.sublist(p + 1);
    } else if (l.startsWith('bestmove')) {
      final t = l.split(RegExp(r'\s+'));
      final best = t.length > 1 && t[1] != '(none)' ? t[1] : '';
      return (cp: cp, mate: mate, best: best, line: line.isEmpty && best.isNotEmpty ? [best] : line);
    }
    return null;
  }
}

/// A running engine: send commands, receive output lines.
abstract class UciChannel {
  void send(String cmd);
  Stream<String> get lines;
}

/// Runs one search at a time per engine, spreading positions over a pool.
class UciPool {
  UciPool(this.channels) : _busy = List.filled(channels.length, Future.value());
  final List<UciChannel> channels;
  final List<Future<void>> _busy;
  var _next = 0;

  Future<UciResult> search(String fen, int depth, {Duration timeout = const Duration(seconds: 25)}) {
    final i = _next++ % channels.length;
    final done = Completer<UciResult>();
    final run = _busy[i].then((_) async {
      final ch = channels[i];
      final parser = UciParser(fen.split(' ')[1] == 'w');
      final sub = ch.lines.listen((l) {
        final r = parser.feed(l);
        if (r != null && !done.isCompleted) done.complete(r);
      });
      debugPrint('uci start $i $fen');
      ch.send('position fen $fen');
      ch.send('go depth $depth');
      try {
        await done.future.timeout(timeout);
        debugPrint('uci done $i');
      } catch (e) {
        ch.send('stop');
        if (!done.isCompleted) done.completeError(e);
      } finally {
        await sub.cancel();
      }
    });
    _busy[i] = run.catchError((_) {});
    return done.future;
  }
}
