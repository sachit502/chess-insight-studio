import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chess_lens/board.dart';
import 'package:chess_lens/core.dart';

void main() {
  testWidgets('dragging e2 to e4 places the pawn without replaying travel',
      (tester) async {
    HttpOverrides.global = PieceImageOverrides();
    addTearDown(() => HttpOverrides.global = null);
    var fen = startFen;
    PlayedMove? last;
    var key = 0;
    await tester.pumpWidget(
        MaterialApp(home: StatefulBuilder(builder: (context, update) {
      return Center(
          child: SizedBox(
              width: 400,
              height: 400,
              child: ChessBoard(
                fen: fen,
                lastMove: last,
                moveKey: key,
                onMove: (from, to, promotion) {
                  final m = applyUci(fen, '$from$to');
                  if (m == null) return;
                  update(() {
                    fen = m.fenAfter;
                    last = m;
                    key++;
                  });
                },
              )));
    })));
    final board = tester.getTopLeft(find.byType(ChessBoard));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: board + const Offset(225, 325));
    await mouse.down(board + const Offset(225, 325));
    await mouse.moveTo(board + const Offset(225, 225));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    expect(parseBoard(fen)['e4'], 'wp');
    expect(parseBoard(fen).containsKey('e2'), false);
    final pawns = find.byWidgetPredicate((w) =>
        w is Image &&
        w.image is NetworkImage &&
        (w.image as NetworkImage).url.endsWith('/wp.png'));
    final positions = List.generate(
        pawns.evaluate().length, (i) => tester.getTopLeft(pawns.at(i)));
    expect(positions, contains(board + const Offset(200, 200)));
    expect(positions, isNot(contains(board + const Offset(200, 300))));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('step back after e4 e5 starts the black pawn at e5',
      (tester) async {
    HttpOverrides.global = PieceImageOverrides();
    addTearDown(() => HttpOverrides.global = null);
    final moves = parsePgn('1. e4 e5');
    final before = moves[1];
    Widget board(String fen, PlayedMove last, int key) => MaterialApp(
        home: Center(
            child: SizedBox(
                width: 400,
                height: 400,
                child: ChessBoard(fen: fen, lastMove: last, moveKey: key))));
    await tester.pumpWidget(board(before.fenAfter, before, 1));
    final origin = tester.getTopLeft(find.byType(ChessBoard));
    await tester.pumpWidget(board(moves[0].fenAfter, moves[0], 2));
    final pawns = find.byWidgetPredicate((w) =>
        w is Image &&
        w.image is NetworkImage &&
        (w.image as NetworkImage).url.endsWith('/bp.png'));
    final positions = List.generate(
        pawns.evaluate().length, (i) => tester.getTopLeft(pawns.at(i)));
    expect(positions, contains(origin + const Offset(200, 150)));
    expect(positions, isNot(contains(origin + const Offset(200, 50))));
    await tester.pump(const Duration(milliseconds: 420));
    final finalPositions = List.generate(
        pawns.evaluate().length, (i) => tester.getTopLeft(pawns.at(i)));
    expect(finalPositions, contains(origin + const Offset(200, 50)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a selected piece again hides its legal targets',
      (tester) async {
    HttpOverrides.global = PieceImageOverrides();
    addTearDown(() => HttpOverrides.global = null);
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 400,
                height: 400,
                child: ChessBoard(fen: startFen, onMove: (_, __, ___) {})))));
    int dots() => find.byWidgetPredicate((w) {
          if (w is! Container || w.decoration is! BoxDecoration) return false;
          return (w.decoration as BoxDecoration).shape == BoxShape.circle;
        }).evaluate().length;
    final origin = tester.getTopLeft(find.byType(ChessBoard));
    await tester.tapAt(origin + const Offset(225, 325));
    await tester.pump();
    expect(dots(), 2);
    await tester.tapAt(origin + const Offset(225, 325));
    await tester.pump();
    expect(dots(), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('promotion offers four pieces and returns the chosen knight',
      (tester) async {
    HttpOverrides.global = PieceImageOverrides();
    addTearDown(() => HttpOverrides.global = null);
    String? promotion;
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: 400,
                height: 400,
                child: ChessBoard(
                    fen: '7k/P7/8/8/8/8/8/4K3 w - - 0 1',
                    onMove: (from, to, choice) => promotion = choice)))));
    final origin = tester.getTopLeft(find.byType(ChessBoard));
    await tester.tapAt(origin + const Offset(25, 75));
    await tester.pump();
    await tester.tapAt(origin + const Offset(25, 25));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Choose your promotion'), findsOneWidget);
    final knight = find.byWidgetPredicate((w) =>
        w is Image &&
        w.image is NetworkImage &&
        (w.image as NetworkImage).url.endsWith('/wn.png'));
    expect(knight, findsOneWidget);
    await tester.tap(knight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(promotion, 'n');
    await tester.pumpWidget(const SizedBox());
  });
}

class PieceImageOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => PieceImageClient();
}

class PieceImageClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => PieceImageRequest();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class PieceImageRequest implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => PieceImageResponse();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class PieceImageResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFUlEQVR4nGP8////fwYGBgYmBigAAD34BADaOyqcAAAAAElFTkSuQmCC');
  @override
  int get statusCode => 200;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
