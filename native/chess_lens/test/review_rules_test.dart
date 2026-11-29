import 'package:flutter_test/flutter_test.dart';
import 'package:chess_lens/core.dart';
import 'package:chess_lens/uci.dart';
import 'package:chess_lens/puzzles.dart';

void main() {
  test('after e4 e5, back moves the black pawn e5 to e7', () {
    final moves = parsePgn('1. e4 e5');
    final transition = boardTransition(
      moves[1].fenAfter,
      moves[0].fenAfter,
      moves[1],
      moves[0],
    );
    expect(moves[1].piece, 'p');
    expect(transition?.from, 'e5');
    expect(transition?.to, 'e7');
    expect(transition?.fenAfter, moves[0].fenAfter);
  });
  test('forward e4 moves e2 to e4', () {
    final move = parsePgn('1. e4').single;
    expect(boardTransition(startFen, move.fenAfter, null, move)?.uci, 'e2e4');
  });
  test('a jump across several moves has no unrelated transition', () {
    final moves = parsePgn('1. e4 e5');
    expect(
      boardTransition(startFen, moves.last.fenAfter, null, moves.last),
      isNull,
    );
  });
  test('failed engine responses never become an equal evaluation', () {
    expect(
      () => parseEngineResponse({'success': false}),
      throwsA(isA<EngineUnavailable>()),
    );
  });
  test('missing engine scores are not interpreted as zero', () {
    expect(
      () => parseEngineResponse({'success': true, 'bestmove': 'bestmove e2e4'}),
      throwsA(isA<EngineUnavailable>()),
    );
  });
  test('real engine score and best move survive parsing', () {
    final result = parseEngineResponse({
      'success': true,
      'evaluation': 0.39,
      'mate': null,
      'bestmove': 'bestmove e2e4 ponder e7e5',
      'continuation': 'e2e4 e7e5',
    });
    expect(result.cp, 0.39);
    expect(result.best, 'e2e4');
    expect(result.line, ['e2e4', 'e7e5']);
  });
  test('cloud evaluation keeps white-positive centipawns', () {
    final r = parseCloudEval({
      'pvs': [
        {'moves': 'g8f6 g1f3 f6d5 d2d4', 'cp': 51, 'mate': null},
      ],
    });
    expect(r.cp, 0.51);
    expect(r.mate, isNull);
    expect(r.best, 'g8f6');
    expect(r.line, ['g8f6', 'g1f3', 'f6d5', 'd2d4']);
  });
  test('cloud evaluation mate is kept as a mate score', () {
    final r = parseCloudEval({
      'pvs': [
        {'moves': 'a1a8', 'mate': 1},
      ],
    });
    expect(r.mate, 1);
    expect(r.cp, 100.0);
    expect(r.best, 'a1a8');
  });
  test('cloud evaluation without a usable line is unavailable', () {
    expect(
      () => parseCloudEval({
        'error': 'No cloud evaluation available for that position',
      }),
      throwsA(isA<EngineUnavailable>()),
    );
    expect(
      () => parseCloudEval({'pvs': []}),
      throwsA(isA<EngineUnavailable>()),
    );
    expect(
      () => parseCloudEval({
        'pvs': [
          {'moves': 'e2e4', 'mate': null, 'cp': null},
        ],
      }),
      throwsA(isA<EngineUnavailable>()),
    );
  });
  test('lichess export identifies the app and rejects impossible names', () {
    final r = lichessGamesRequest('DrNykterstein');
    expect(r.url.path, '/api/games/user/DrNykterstein');
    expect(r.url.queryParameters['max'], '20');
    expect(r.headers['Accept'], 'application/x-ndjson');
    expect(r.headers['User-Agent'], contains('ChessLens'));
    expect(() => lichessGamesRequest(''), throwsA(isA<String>()));
    expect(() => lichessGamesRequest('not a name'), throwsA(isA<String>()));
  });
  test('routine e4 centre control has no arrows', () {
    expect(tacticalLines(parsePgn('1. e4').single), isEmpty);
  });
  test('a knight fork draws only its king and queen targets', () {
    final m = applyUci('8/3q1k2/8/8/8/5N2/8/4K3 w - - 0 1', 'f3e5');
    expect(m, isNotNull);
    if (m == null) return;
    expect(tacticalLines(m).toSet(), {('e5', 'd7'), ('e5', 'f7')});
  });
  test('a bishop pin draws the pinned knight and king line', () {
    final m = applyUci('4k3/3n4/8/8/8/8/8/4KB2 w - - 0 1', 'f1b5');
    expect(m, isNotNull);
    if (m == null) return;
    expect(tacticalLines(m), [('b5', 'd7'), ('d7', 'e8')]);
  });
  test('an unknown early move is not automatically a book move', () {
    expect(isBookSequence(parsePgn('1. h4')), false);
  });
  test('promotion preserves the UCI suffix', () {
    final m = applyUci('7k/P7/8/8/8/8/8/4K3 w - - 0 1', 'a7a8q');
    expect(m?.uci, 'a7a8q');
    expect(m?.piece, 'p');
    expect(m?.promotion, 'q');
  });
  test('verified e4 e5 opening is book', () {
    expect(isBookSequence(parsePgn('1. e4 e5')), true);
  });
  test('a one-pawn loss is not labelled good', () {
    final m = parsePgn('1. h4').single;
    final grade = classify(
      m,
      EngineResult(1.0, null, 'e2e4', []),
      EngineResult(0.0, null, 'e7e5', []),
      0,
    );
    expect(grade, MoveClass.mistake);
  });
  test('a near-best move is excellent instead of good', () {
    final m = parsePgn('1. d4').single;
    expect(
      classify(
        m,
        EngineResult(0.4, null, 'e2e4', []),
        EngineResult(0.35, null, 'e7e5', []),
        0,
      ),
      MoveClass.excellent,
    );
  });

  test('on-device engine score with black to move is flipped to white view', () {
    final p = UciParser(false);
    expect(
      p.feed(
        'info depth 14 seldepth 18 multipv 1 score cp 35 nodes 1 pv e7e5 g1f3',
      ),
      isNull,
    );
    final r = engineFromUci(p.feed('bestmove e7e5 ponder g1f3')!);
    expect(r.cp, -0.35);
    expect(r.best, 'e7e5');
    expect(r.line, ['e7e5', 'g1f3']);
  });

  test('on-device engine mate for white to move stays positive', () {
    final p = UciParser(true);
    p.feed('info depth 3 score mate 2 pv d1h5 g7g6 h5e5');
    final r = engineFromUci(p.feed('bestmove d1h5')!);
    expect(r.mate, 2);
    expect(r.cp, 100.0);
  });

  test('on-device engine with no move is unavailable', () {
    final p = UciParser(true);
    expect(
      () => engineFromUci(p.feed('bestmove (none)')!),
      throwsA(isA<EngineUnavailable>()),
    );
  });

  test('only great and brilliant trigger the move celebration animation', () {
    expect(shouldCelebrateMove(MoveClass.great), isTrue);
    expect(shouldCelebrateMove(MoveClass.brilliant), isTrue);
    for (final c in MoveClass.values) {
      if (c != MoveClass.great && c != MoveClass.brilliant) {
        expect(
          shouldCelebrateMove(c),
          isFalse,
          reason: '${c.name} must not animate',
        );
      }
    }
    expect(shouldCelebrateMove(null), isFalse);
  });

  test('Best is hidden for strong moves and shown after weaker moves', () {
    for (final c in [
      MoveClass.best,
      MoveClass.brilliant,
      MoveClass.great,
      MoveClass.forced,
      MoveClass.book,
    ]) {
      expect(shouldShowBest(c), isFalse, reason: '${c.name} must hide Best');
    }
    for (final c in [
      MoveClass.excellent,
      MoveClass.good,
      MoveClass.inaccuracy,
      MoveClass.mistake,
      MoveClass.miss,
      MoveClass.blunder,
    ]) {
      expect(shouldShowBest(c), isTrue, reason: '${c.name} must offer Best');
    }
    expect(shouldShowBest(null), isFalse);
  });

  test('Bishop opening e4 e5 Bc4 is book', () {
    expect(isBookSequence(parsePgn('1. e4 e5 2. Bc4')), isTrue);
  });

  test('large raw score changes in a won position are not blunders', () {
    final move = parsePgn('1. h4').single;
    expect(
      classify(
        move,
        EngineResult(12, null, 'e2e4', []),
        EngineResult(8, null, 'e7e5', []),
        0,
      ),
      MoveClass.inaccuracy,
    );
  });

  test('a moderate winning-chance loss is a mistake rather than a blunder', () {
    final move = parsePgn('1. h4').single;
    expect(
      classify(
        move,
        EngineResult(0, null, 'e2e4', []),
        EngineResult(-1.8, null, 'e7e5', []),
        0,
      ),
      MoveClass.mistake,
    );
  });

  test('allowing forced mate is a blunder', () {
    final move = parsePgn('1. f3 e5 2. g4').last;
    expect(
      classify(
        move,
        EngineResult(0, null, 'g2g3', []),
        EngineResult(-100, -1, 'd8h4', ['d8h4']),
        2,
      ),
      MoveClass.blunder,
    );
  });

  test(
    'Only move means exactly one legal move, not only one engine suggestion',
    () {
      const fen = '7k/8/5K2/8/8/8/8/7R b - - 0 1';
      final move = applyUci(fen, 'h8g8');
      expect(move, isNotNull);
      if (move == null) return;
      expect(
        classify(
          move,
          EngineResult(-1, null, 'h8g8', []),
          EngineResult(-1, null, 'h1h8', []),
          0,
        ),
        MoveClass.forced,
      );
      expect(MoveClass.forced.isBad, isFalse);
    },
  );

  test('promotion is detected so the board can offer all four pieces', () {
    const fen = '7k/P7/8/8/8/8/8/4K3 w - - 0 1';
    expect(isPromotionMove(fen, 'a7', 'a8'), isTrue);
    expect(isPromotionMove(startFen, 'e2', 'e4'), isFalse);
  });

  test('terminal results also work for user variations', () {
    final mate = parsePgn('1. f3 e5 2. g4 Qh4#').last.fenAfter;
    expect(terminalResult(mate), '0-1');
    expect(terminalResult('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1'), '1/2-1/2');
    expect(terminalResult(startFen), isNull);
    expect(terminalResult(startFen, recordedResult: '1-0'), '1-0');
  });

  test('training hints reveal the piece before the arrow', () {
    final first = advancePuzzleHint('e2e4', null, false);
    expect(first, ('e2', false));
    final second = advancePuzzleHint('e2e4', first.$1, first.$2);
    expect(second, ('e2', true));
  });
}
