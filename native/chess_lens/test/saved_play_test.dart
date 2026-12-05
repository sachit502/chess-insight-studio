import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chess_lens/core.dart';
import 'package:chess_lens/library.dart';
import 'package:chess_lens/analysis.dart';
import 'package:chess_lens/main.dart';
import 'package:chess_lens/play.dart';
import 'package:chess_lens/uci.dart';
import 'board_interaction_test.dart' show PieceImageOverrides;

SavedGame imported(String id, String pgn) =>
    SavedGame(id, 'pgn', GameInfo('Alice', 'Bob', '*', pgn, 'PGN', ''), 123);

class BrokenChannel implements UciChannel {
  final out = StreamController<String>.broadcast();
  @override
  Stream<String> get lines => out.stream;
  @override
  void send(String command) => throw StateError('worker died');
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    HttpOverrides.global = PieceImageOverrides();
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
    }
  });
  tearDown(() async {
    await GameLibrary.flush();
    HttpOverrides.global = null;
  });
  test('imported PGN survives a fresh preferences read', () async {
    await GameLibrary.save(imported('pgn-1', '1. e4 e5 2. Bc4 Nc6'));
    final stored = await SharedPreferences.getInstance();
    await stored.reload();
    final games = await GameLibrary.load();
    expect(games.single.game.pgn, '1. e4 e5 2. Bc4 Nc6');
    expect(games.single.id, 'pgn-1');
  });
  test('simultaneous saves keep all games', () async {
    await Future.wait([
      GameLibrary.save(imported('one', '1. e4')),
      GameLibrary.save(imported('two', '1. d4')),
      GameLibrary.save(imported('three', '1. c4'))
    ]);
    expect((await GameLibrary.load()).map((g) => g.id).toSet(),
        {'one', 'two', 'three'});
  });
  test('bot game updates by id without leaving old histories', () async {
    await GameLibrary.save(SavedGame(
        'bot-1', 'bot', GameInfo('You', 'Theo', '*', '1. e4', 'Bot', ''), 1));
    await GameLibrary.save(SavedGame('bot-1', 'bot',
        GameInfo('You', 'Theo', '*', '1. e4 e5', 'Bot', ''), 2));
    final all = await GameLibrary.load();
    expect(all.length, 1);
    expect(all.single.game.pgn, '1. e4 e5');
  });
  test('damaged primary storage recovers backup', () async {
    await GameLibrary.save(imported('keep', '1. e4 e5'));
    final p = await SharedPreferences.getInstance();
    await p.setString('saved_games_v1', 'broken');
    expect((await GameLibrary.load()).single.game.pgn, '1. e4 e5');
  });
  test('seven strengths differ and strongest bot chooses engine move', () {
    expect(kBots.length, 7);
    expect(kBots.first.rating, 250);
    expect(kBots.last.rating, 3000);
    for (var i = 1; i < kBots.length; i++) {
      expect(kBots[i].slipChance, lessThan(kBots[i - 1].slipChance));
    }
    for (var i = 0; i < 50; i++) {
      expect(chooseBotMove(startFen, kBots.last, 'e2e4', Random(i)), 'e2e4');
      expect(legalUcis(startFen),
          contains(chooseBotMove(startFen, kBots.first, 'e2e4', Random(i))));
    }
  });
  test('threefold repetition ends bot game in draw', () {
    expect(gameResult(parsePgn('1. Nf3 Nf6 2. Ng1 Ng8 3. Nf3 Nf6 4. Ng1 Ng8')),
        '1/2-1/2');
  });
  test('saved bot PGN replays the final board', () {
    final moves = parsePgn('1. e4 e5 2. Nf3 Nc6');
    expect(
        parsePgn(buildPgn(moves, white: 'You', black: 'Theo', result: '*'))
            .last
            .fenAfter,
        moves.last.fenAfter);
  });
  test('dead engine errors instead of hanging', () async {
    final channel = BrokenChannel();
    final pool = UciPool([channel]);
    await expectLater(
        pool.search(startFen, 10).timeout(const Duration(seconds: 1)),
        throwsStateError);
    await expectLater(pool.search(startFen, 10), throwsStateError);
    await channel.out.close();
  });
  testWidgets('disposing during account restore is safe', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GamesPage())));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  testWidgets('account survives failed game fetch', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: GamesPage())));
    await tester.pump();
    final dynamic state = tester.state(find.byType(GamesPage));
    state.ctl.text = 'Magnus';
    await tester.runAsync(() async {
      await state.addAccount();
    });
    await tester.pump();
    final p = await SharedPreferences.getInstance();
    expect(p.getStringList('accounts'), ['chess.com:Magnus']);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('takeback cancels delayed bot reply and saves rewind',
      (tester) async {
    final pending = Completer<EngineResult>();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PlayPage(evaluator: (_) => pending.future))));
    final dynamic state = tester.state(find.byType(PlayPage));
    await tester.runAsync(() async {
      state.start();
      state.onMove('e2', 'e4', null);
      state.takeback();
      await GameLibrary.flush();
    });
    await tester.pump();
    expect(state.fen, startFen);
    expect(state.moves.length, 0);
    pending.complete(EngineResult(0, null, 'e7e5', ['e7e5']));
    await tester.pump(const Duration(seconds: 1));
    expect(state.fen, startFen);
    expect(state.moves.length, 0);
    await tester.runAsync(() async {
      await GameLibrary.flush();
    });
    expect(parsePgn((await GameLibrary.load()).single.game.pgn), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('unfinished saved game resumes original board', (tester) async {
    final saved = SavedGame('resume', 'bot',
        GameInfo('You', 'Theo', '*', '1. e4 e5', 'Bot', ''), 1);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PlayPage(saved: saved))));
    final dynamic state = tester.state(find.byType(PlayPage));
    expect(state.fen, parsePgn('1. e4 e5').last.fenAfter);
    expect(state.moves.length, 2);
    expect(state.myTurn, isTrue);
    expect(state.id, 'resume');
    await tester.pumpWidget(const SizedBox());
  });
}
