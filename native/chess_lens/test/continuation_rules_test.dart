import 'package:flutter_test/flutter_test.dart';
import 'package:chess_lens/core.dart';

void main() {
  test(
      'after a white queen blunder, the black reply wins nine points from white',
      () {
    final move = applyUci('3r3k/8/8/8/8/8/4Q3/4K3 w - - 0 1', 'e2d2');
    expect(move, isNotNull);
    if (move == null) return;
    final evidence = continuationEvidence(move, ['d8d2']);
    expect(evidence.moves.single.san, 'Rxd2');
    expect(evidence.materialLost, 9);
    expect(evidence.opponentMates, isFalse);
  });

  test('a black blunder is explained from black perspective, not white', () {
    final move = applyUci('7k/4q3/8/8/8/8/8/3R3K b - - 0 1', 'e7d7');
    expect(move, isNotNull);
    if (move == null) return;
    final evidence = continuationEvidence(move, ['d1d7']);
    expect(evidence.materialLost, 9);
    expect(evidence.moves.single.san, 'Rxd7');
  });

  test(
      'recaptures are subtracted rather than claiming every capture wins material',
      () {
    final move = applyUci('3r2k1/8/8/8/8/2P5/4Q3/6K1 w - - 0 1', 'e2d3');
    expect(move, isNotNull);
    if (move == null) return;
    final evidence =
        continuationEvidence(move, ['d8d3', 'g1f1', 'd3d4', 'c3d4']);
    expect(evidence.moves.length, 4);
    expect(evidence.materialLost, 4);
  });

  test('Fool mate refutation belongs to the opponent of the g4 mover', () {
    final move = parsePgn('1. f3 e5 2. g4').last;
    final evidence = continuationEvidence(move, ['d8h4']);
    expect(evidence.opponentMates, isTrue);
    expect(evidence.moves.single.mate, isTrue);
  });
}
