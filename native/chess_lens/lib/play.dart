import 'dart:math';
import 'package:flutter/material.dart';
import 'analysis.dart';
import 'board.dart';
import 'core.dart';
import 'library.dart';
import 'package:chess/chess.dart' as ch;
import 'puzzles.dart' show advancePuzzleHint;

class Bot {
  final String name, style;
  final int rating;
  final IconData icon;
  const Bot(this.name, this.rating, this.style, this.icon);

  /// Chance the bot plays a random move instead of the engine's choice.
  double get slipChance => rating >= 2600
      ? 0
      : (0.62 - (rating - 250) / 2000 * 0.6).clamp(0.02, 0.62);
}

const kBots = [
  Bot('Pip', 250, 'Just learned how the pieces move', Icons.child_care),
  Bot('Rosa', 600, 'Likes grabbing loose pieces', Icons.local_florist),
  Bot('Theo', 1000, 'Solid club beginner', Icons.school),
  Bot('Nadia', 1400, 'Tricky tactician', Icons.bolt),
  Bot('Viktor', 1800, 'Strong club player', Icons.military_tech),
  Bot('Grandmaster', 2300, 'Rarely slips', Icons.workspace_premium),
  Bot('Stockfish', 3000, 'Full strength engine', Icons.memory),
];

/// Picks the bot's move; [rng] and [best] are injectable for tests.
String chooseBotMove(String fen, Bot bot, String? best, Random rng) {
  final moves = legalUcis(fen);
  if (moves.isEmpty) return '';
  if (best != null &&
      moves.contains(best) &&
      rng.nextDouble() >= bot.slipChance) {
    return best;
  }
  // Weaker bots favour captures when they slip, like real beginners.
  final captures =
      moves.where((u) => parseBoard(fen)[u.substring(2, 4)] != null).toList();
  if (captures.isNotEmpty && rng.nextBool()) {
    return captures[rng.nextInt(captures.length)];
  }
  return moves[rng.nextInt(moves.length)];
}

List<String> legalUcis(String fen) {
  final out = <String>[];
  final b = parseBoard(fen);
  final turn = fen.split(' ')[1];
  for (final sq in b.keys) {
    final piece = b[sq];
    if (piece == null || piece[0] != turn) continue;
    for (final t in legalTargets(fen, sq)) {
      out.add(isPromotionMove(fen, sq, t) ? '$sq${t}q' : '$sq$t');
    }
  }
  return out;
}

String buildPgn(List<PlayedMove> moves,
    {required String white,
    required String black,
    required String result,
    String? whiteElo,
    String? blackElo,
    String? termination}) {
  final d = DateTime.now();
  final date =
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
  final b = StringBuffer()
    ..writeln('[Event "ChessLens bot game"]')
    ..writeln('[Date "$date"]')
    ..writeln('[White "$white"]')
    ..writeln('[Black "$black"]')
    ..writeln('[Result "$result"]');
  if (whiteElo != null) b.writeln('[WhiteElo "$whiteElo"]');
  if (blackElo != null) b.writeln('[BlackElo "$blackElo"]');
  if (termination != null) b.writeln('[Termination "$termination"]');
  b.writeln();
  for (var i = 0; i < moves.length; i++) {
    if (i.isEven) b.write('${i ~/ 2 + 1}. ');
    b.write('${moves[i].san} ');
  }
  b.write(result);
  return b.toString();
}

/// Replay the entire move history so threefold repetition is not lost in FEN.
String? gameResult(List<PlayedMove> moves) {
  final g = ch.Chess();
  for (final m in moves) {
    g.move({
      'from': m.from,
      'to': m.to,
      if (m.promotion != null) 'promotion': m.promotion
    });
  }
  if (g.in_checkmate) return whiteToMove(g.fen) ? '0-1' : '1-0';
  if (g.in_draw) return '1/2-1/2';
  return null;
}

class PlayPage extends StatefulWidget {
  final SavedGame? saved;
  final Future<EngineResult> Function(String fen)? evaluator;
  const PlayPage({super.key, this.saved, this.evaluator});
  @override
  State<PlayPage> createState() => _PlayPageState();
}

class _PlayPageState extends State<PlayPage> {
  Bot bot = kBots[2];
  bool playWhite = true;
  bool started = false, thinking = false;
  String fen = startFen;
  final moves = <PlayedMove>[];
  int key = 0, takebacks = 0, hints = 0;
  String id = newGameId();
  String? result, termination;
  List<Arrow> hintArrows = [];
  String? hintFrom;
  bool hintArrow = false;
  final rng = Random();
  int generation = 0;
  String? problem;

  @override
  void initState() {
    super.initState();
    final saved = widget.saved;
    if (saved == null) return;
    final g = saved.game;
    playWhite = g.white == 'You';
    final name = playWhite ? g.black : g.white;
    bot = kBots.where((b) => b.name == name).firstOrNull ?? kBots[2];
    id = saved.id;
    moves.addAll(parsePgn(g.pgn));
    fen = moves.lastOrNull?.fenAfter ?? startFen;
    started = true;
    result = g.result == '*' ? null : g.result;
    termination = g.termination;
    if (result == null && !myTurn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _botMove();
      });
    }
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<EngineResult> _evaluate(String at) =>
      (widget.evaluator ?? evaluate)(at);

  bool get myTurn => whiteToMove(fen) == playWhite;
  String get me => 'You';

  void start() {
    generation++;
    setState(() {
      started = true;
      thinking = false;
      problem = null;
      fen = startFen;
      moves.clear();
      id = newGameId();
      result = null;
      termination = null;
      takebacks = 0;
      hints = 0;
      key++;
      _clearHint();
    });
    _save();
    if (!playWhite) _botMove();
  }

  void _clearHint() {
    hintArrows = [];
    hintFrom = null;
    hintArrow = false;
  }

  void _apply(PlayedMove m, {bool opponent = false}) {
    Sfx.forMove(m, opponent: opponent);
    setState(() {
      fen = m.fenAfter;
      moves.add(m);
      key++;
      _clearHint();
    });
    final r = gameResult(moves);
    if (r != null) {
      final g = parseFenGame(fen);
      _finish(r, g);
    } else {
      _save();
    }
  }

  String parseFenGame(String f) {
    final p = ch.Chess.fromFEN(f);
    if (p.in_checkmate) return 'Checkmate';
    return p.in_stalemate ? 'Stalemate' : 'Draw';
  }

  void _finish(String r, String how) {
    Sfx.play('game-end');
    setState(() {
      result = r;
      termination = how;
    });
    _save();
  }

  Future<void> _save() async {
    final snapshot =
        SavedGame(id, 'bot', game, DateTime.now().millisecondsSinceEpoch);
    try {
      await GameLibrary.save(snapshot);
    } catch (_) {
      if (mounted)
        setState(() => problem = 'Could not save this game. Try again.');
    }
  }

  GameInfo get game {
    final white = playWhite ? me : bot.name;
    final black = playWhite ? bot.name : me;
    final res = result ?? '*';
    return GameInfo(
        white,
        black,
        res,
        buildPgn(moves,
            white: white,
            black: black,
            result: res,
            whiteElo: playWhite ? null : '${bot.rating}',
            blackElo: playWhite ? '${bot.rating}' : null,
            termination: termination),
        'Bot',
        '',
        whiteElo: playWhite ? null : '${bot.rating}',
        blackElo: playWhite ? '${bot.rating}' : null,
        termination: termination);
  }

  void onMove(String from, String to, String? promotion) {
    if (!started || result != null || !myTurn || thinking) return;
    final m = applyMove(fen, {
      'from': from,
      'to': to,
      if (promotion != null) 'promotion': promotion,
    });
    if (m == null) return;
    _apply(m);
    if (result == null) _botMove();
  }

  Future<void> _botMove() async {
    final at = fen;
    final token = generation;
    setState(() {
      thinking = true;
      problem = null;
    });
    String? best;
    try {
      best = (await _evaluate(at).timeout(const Duration(seconds: 18))).best;
    } catch (_) {
      if (mounted && token == generation)
        setState(() {
          thinking = false;
          problem = 'The computer could not move. Retry to continue.';
        });
      return;
    }
    await Future.delayed(Duration(milliseconds: 250 + rng.nextInt(450)));
    if (!mounted || token != generation || fen != at || result != null) return;
    final u = chooseBotMove(at, bot, best, rng);
    final m = applyUci(at, u);
    setState(() => thinking = false);
    if (m != null) {
      _apply(m, opponent: true);
    } else {
      setState(
          () => problem = 'The computer could not move. Retry to continue.');
    }
  }

  void takeback() {
    if (moves.isEmpty) return;
    generation++;
    setState(() {
      thinking = false;
      problem = null;
      // Undo back to the most recent position where it is your move.
      do {
        moves.removeLast();
      } while (
          moves.isNotEmpty && whiteToMove(moves.last.fenAfter) != playWhite);
      fen = moves.isEmpty ? startFen : moves.last.fenAfter;
      result = null;
      termination = null;
      takebacks++;
      key++;
      _clearHint();
    });
    _save();
    if (!myTurn) _botMove();
  }

  Future<void> hint() async {
    if (!myTurn || result != null || thinking) return;
    final at = fen;
    String best;
    try {
      best = (await _evaluate(at)).best;
    } catch (_) {
      if (mounted) setState(() => problem = 'Hint unavailable. Please retry.');
      return;
    }
    if (!mounted || fen != at || best.length < 4) return;
    setState(() {
      final n = advancePuzzleHint(best, hintFrom, hintArrow);
      if (n.$1 == hintFrom && !hintArrow) hints++;
      hintFrom = n.$1;
      hintArrow = n.$2;
      hintArrows = hintArrow
          ? [
              Arrow(best.substring(0, 2), best.substring(2, 4),
                  const Color(0xCC81B64C))
            ]
          : [];
    });
  }

  void resign() {
    if (result != null || moves.isEmpty) return;
    generation++;
    setState(() => thinking = false);
    _finish(playWhite ? '0-1' : '1-0', 'Resignation');
  }

  Future<void> analyze() async {
    await _save();
    if (!mounted) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => AnalysisPage(game: game, flipped: !playWhite)));
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 900;
    final board = ChessBoard(
      fen: fen,
      lastMove: moves.lastOrNull,
      moveKey: key,
      flipped: !playWhite,
      arrows: hintArrows,
      hintSquare: hintFrom,
      onMove: started && result == null && myTurn && !thinking ? onMove : null,
    );
    final panel = started ? _gamePanel() : _setup();
    return Padding(
      padding: EdgeInsets.all(wide ? 16 : 10),
      child: wide
          ? Row(children: [
              Expanded(child: Center(child: board)),
              const SizedBox(width: 20),
              SizedBox(width: 360, child: SingleChildScrollView(child: panel)),
            ])
          : LayoutBuilder(builder: (context, c) {
              final boardSize = min(c.maxWidth, max(160.0, c.maxHeight - 210));
              return Column(children: [
                SizedBox(width: boardSize, height: boardSize, child: board),
                const SizedBox(height: 10),
                Expanded(child: SingleChildScrollView(child: panel)),
                if (started) _actions(),
              ]);
            }),
    );
  }

  Widget _setup() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Play a bot',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          for (final b in kBots)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: b == bot ? kGreen.withValues(alpha: 0.22) : kPanel,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                          color: b == bot ? kGreen : Colors.transparent)),
                  leading: CircleAvatar(
                      backgroundColor: kPanel2,
                      child: Icon(b.icon, color: kGreen)),
                  title: Text('${b.name}  (≈${b.rating})',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(b.style),
                  onTap: () => setState(() => bot = b),
                ),
              ),
            ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Play White')),
              ButtonSegment(value: false, label: Text('Play Black')),
            ],
            selected: {playWhite},
            onSelectionChanged: (s) => setState(() => playWhite = s.first),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: kGreen,
                padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: start,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Start game',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ),
        ],
      );

  Widget _gamePanel() {
    final status = result != null
        ? '${termination ?? 'Game over'} · $result'
        : thinking
            ? '${bot.name} is thinking…'
            : 'Your move';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
              backgroundColor: kPanel2, child: Icon(bot.icon, color: kGreen)),
          title: Text('${bot.name} (≈${bot.rating})',
              style:
                  const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          subtitle: Text('Takebacks $takebacks · Hints $hints'),
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: (result != null ? kGreen : Colors.white)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12)),
          child: Text(status,
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        if (problem != null) ...[
          const SizedBox(height: 8),
          Text(problem ?? '', style: const TextStyle(color: Colors.redAccent)),
          if (!myTurn && result == null)
            TextButton.icon(
                onPressed: _botMove,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry')),
        ],
        const SizedBox(height: 10),
        Text(
          [
            for (var i = 0; i < moves.length; i++)
              '${i.isEven ? '${i ~/ 2 + 1}. ' : ''}${moves[i].san}'
          ].join(' '),
          style: const TextStyle(color: Colors.white70),
        ),
        if (MediaQuery.of(context).size.width > 900) ...[
          const SizedBox(height: 12),
          _actions(),
        ],
      ],
    );
  }

  Widget _actions() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (result == null) ...[
              OutlinedButton.icon(
                  onPressed: takeback,
                  icon: const Icon(Icons.undo),
                  label: const Text('Takeback')),
              OutlinedButton.icon(
                  onPressed: hint,
                  icon: const Icon(Icons.lightbulb),
                  label: Text(
                      hintFrom != null && !hintArrow ? 'Show arrow' : 'Hint')),
              OutlinedButton.icon(
                  onPressed: resign,
                  icon: const Icon(Icons.flag),
                  label: const Text('Resign')),
            ],
            FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: kGreen),
                onPressed: moves.isEmpty ? null : analyze,
                icon: const Icon(Icons.analytics),
                label: const Text('Analyze')),
            TextButton.icon(
                onPressed: () {
                  generation++;
                  _save();
                  setState(() {
                    started = false;
                    thinking = false;
                  });
                },
                icon: const Icon(Icons.add),
                label: const Text('New game')),
          ]),
        ),
      );
}
