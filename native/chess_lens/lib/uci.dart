import 'dart:async';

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
    if (l.startsWith('info') &&
        l.contains(' score ') &&
        !l.contains(' multipv 2')) {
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
      return (
        cp: cp,
        mate: mate,
        best: best,
        line: line.isEmpty && best.isNotEmpty ? [best] : line
      );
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
  UciPool(this.channels)
      : _busy = List.filled(channels.length, Future.value()),
        _failed = List.filled(channels.length, false);
  final List<UciChannel> channels;
  final List<Future<void>> _busy;
  final List<bool> _failed;
  var _next = 0;

  Future<UciResult> search(String fen, int depth,
      {Duration timeout = const Duration(seconds: 25)}) {
    final i = _next++ % channels.length;
    final task = _busy[i].then<UciResult>((_) async {
      if (_failed[i]) throw StateError('Engine unavailable');
      final channel = channels[i];
      final parsed = Completer<UciResult>();
      final parser = UciParser(fen.split(' ')[1] == 'w');
      final sub = channel.lines.listen((l) {
        final result = parser.feed(l);
        if (result != null && !parsed.isCompleted) parsed.complete(result);
      }, onError: (Object error) {
        if (!parsed.isCompleted) parsed.completeError(error);
      }, onDone: () {
        if (!parsed.isCompleted)
          parsed.completeError(StateError('Engine stopped'));
      });
      // Attach the timeout before sending: synchronous send failures must not
      // strand callers, and stream errors always have a listener.
      final response = parsed.future.timeout(timeout);
      try {
        channel.send('position fen $fen');
        channel.send('go depth $depth');
        return await response;
      } catch (error) {
        if (!parsed.isCompleted) parsed.completeError(error);
        _failed[i] = true;
        try {
          channel.send('stop');
        } catch (_) {}
        // Consume the response if send itself threw before awaiting it.
        try {
          await response;
        } catch (_) {}
        rethrow;
      } finally {
        await sub.cancel();
      }
    });
    _busy[i] = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }
}
