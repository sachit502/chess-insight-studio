import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chess_lens/analysis.dart';
import 'package:chess_lens/board.dart';
import 'package:chess_lens/core.dart';
import 'dart:io';
import 'board_interaction_test.dart' show PieceImageOverrides;

void main() {
  setUp(() => HttpOverrides.global = PieceImageOverrides());
  tearDown(() => HttpOverrides.global = null);

  Future<EngineResult> engine(String fen) async =>
      EngineResult(0.35, null, whiteToMove(fen) ? 'e2e4' : 'e7e5', []);

  Future<void> openReview(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
        home: AnalysisPage(
            game: GameInfo('White', 'Black', '*', '1. h4 e5', 'PGN', ''),
            evaluator: engine)));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Best rewinds h4 before e4 and accepts a black variation reply',
      (tester) async {
    await openReview(tester);
    final dynamic state = tester.state(find.byType(AnalysisPage));
    state.go(1);
    await tester.pump();
    expect(state.cur.cls, MoveClass.excellent);
    final Future<void> best = state.showBest();
    await tester.pump();
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).fen, startFen);
    await tester.pump(const Duration(milliseconds: 440));
    await best;
    await tester.pump();
    final bestFen = parsePgn('1. e4').single.fenAfter;
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).fen, bestFen);
    await state.userMove('e7', 'e5', null);
    await tester.pump();
    expect(state.varBase, 0);
    expect(state.variation.length, 2);
    expect(state.variation[0].move.uci, 'e2e4');
    expect(state.variation[1].move.uci, 'e7e5');
    expect(
        parseBoard(
            tester.widget<ChessBoard>(find.byType(ChessBoard)).fen)['e4'],
        'wp');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Back then Next from Best restores the recorded h4 move',
      (tester) async {
    await openReview(tester);
    final dynamic state = tester.state(find.byType(AnalysisPage));
    state.go(1);
    await tester.pump();
    final Future<void> best = state.showBest();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 440));
    await best;
    state.back();
    await tester.pump();
    expect(state.boardFen, startFen);
    state.fwd();
    await tester.pump();
    expect(state.preview, isNull);
    expect(state.boardFen, parsePgn('1. h4').single.fenAfter);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('phone can scroll from grade counts to Start Review',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openReview(tester);
    final outer = find.byType(ListView).first;
    await tester.drag(outer, const Offset(0, -470));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(find.text('Best'), const Offset(0, -420));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Start Review').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Start Review'));
    await tester.pump();
    final dynamic state = tester.state(find.byType(AnalysisPage));
    expect(state.pos, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
