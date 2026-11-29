import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'board.dart';
import 'core.dart';

class Puzzle {
  final String fen, theme;
  final List<String> solution; // uci, starting with the player's move
  final int rating;
  Puzzle(this.fen, this.solution, this.theme, this.rating);
}

/// First press identifies the piece; the second reveals its destination.
(String, bool) advancePuzzleHint(
        String uci, String? currentFrom, bool arrowVisible) =>
    (uci.substring(0, 2), currentFrom == uci.substring(0, 2));

// Offline fallback puzzles.
final _builtIn = [
  Puzzle('r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4',
      ['h5f7'], 'Mate in 1', 600),
  Puzzle(
      '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1', ['d1d8'], 'Back-rank mate', 700),
  Puzzle('r3k2r/ppp2ppp/2n5/3q4/3P4/2N5/PP3PPP/R2QKB1R w KQkq - 0 1', ['c3d5'],
      'Win the queen', 800),
  Puzzle('r1b1kbnr/pppp1ppp/2n5/4p1q1/3PP3/5N2/PPP2PPP/RNBQKB1R w KQkq - 0 1',
      ['c1g5'], 'Win the queen', 900),
];

class PuzzlePage extends StatefulWidget {
  const PuzzlePage({super.key});
  @override
  State<PuzzlePage> createState() => _PuzzlePageState();
}

class _PuzzlePageState extends State<PuzzlePage> {
  Puzzle? p;
  String fen = startFen;
  PlayedMove? last;
  int step = 0, key = 0, solved = 0, streak = 0, builtInIdx = 0;
  String status = 'Loading puzzle…';
  Color statusColor = Colors.white70;
  bool loading = true, finished = false;
  List<Arrow> hint = [];
  String? hintFrom;
  bool hintArrow = false;

  @override
  void initState() {
    super.initState();
    next();
  }

  void _clearHint() {
    hint = [];
    hintFrom = null;
    hintArrow = false;
  }

  Future<void> next() async {
    setState(() {
      loading = true;
      finished = false;
      _clearHint();
    });
    Puzzle? np;
    try {
      final r = await http.get(Uri.parse('https://lichess.org/api/puzzle/next'),
          headers: {
            'Accept': 'application/json'
          }).timeout(const Duration(seconds: 10));
      final j = jsonDecode(r.body);
      final moves = parsePgn(j['game']['pgn'] as String);
      final themes = (j['puzzle']['themes'] as List).cast<String>();
      np = Puzzle(
          moves.last.fenAfter,
          (j['puzzle']['solution'] as List).cast<String>(),
          themes.isEmpty ? 'Find the best move' : themes.first,
          j['puzzle']['rating'] as int);
      last = moves.last;
    } catch (_) {
      np = _builtIn[builtInIdx++ % _builtIn.length];
      last = null;
    }
    if (!mounted) return;
    setState(() {
      p = np;
      fen = np!.fen;
      step = 0;
      key++;
      loading = false;
      status =
          '${whiteToMove(fen) ? 'White' : 'Black'} to move — find the best move!';
      statusColor = Colors.white;
    });
  }

  void onMove(String from, String to, String? promotion) {
    final pz = p;
    if (pz == null || finished) return;
    final m = applyMove(fen, {
      'from': from,
      'to': to,
      if (promotion != null) 'promotion': promotion,
    });
    if (m == null) return;
    final expected = pz.solution[step];
    final correct = m.uci == expected || m.mate;
    Sfx.forMove(m);
    setState(() {
      fen = m.fenAfter;
      last = m;
      key++;
      _clearHint();
    });
    if (!correct) {
      Sfx.play('illegal');
      setState(() {
        status = '${m.san} isn\'t it. Try again!';
        statusColor = const Color(0xFFFA412D);
        streak = 0;
      });
      Future.delayed(const Duration(milliseconds: 700), () {
        if (!mounted) return;
        setState(() {
          fen = m.fenBefore;
          last = null;
          key++;
        });
      });
      return;
    }
    step++;
    if (step >= pz.solution.length || m.mate) {
      Sfx.play('game-end');
      setState(() {
        finished = true;
        solved++;
        streak++;
        status = 'Solved! Nicely done.';
        statusColor = kGreen;
      });
      return;
    }
    setState(() {
      status = 'Correct! Keep going…';
      statusColor = kGreen;
    });
    Future.delayed(const Duration(milliseconds: 550), () {
      if (!mounted) return;
      final reply = applyUci(fen, pz.solution[step]);
      if (reply == null) return;
      Sfx.forMove(reply, opponent: true);
      setState(() {
        fen = reply.fenAfter;
        last = reply;
        step++;
        key++;
      });
    });
  }

  void showHint() {
    final pz = p;
    if (pz == null || finished) return;
    final u = pz.solution[step];
    setState(() {
      final nextHint = advancePuzzleHint(u, hintFrom, hintArrow);
      hintFrom = nextHint.$1;
      hintArrow = nextHint.$2;
      hint = hintArrow
          ? [
              Arrow(
                  u.substring(0, 2), u.substring(2, 4), const Color(0xCC81B64C))
            ]
          : [];
      status = hintArrow
          ? 'Now follow the green arrow.'
          : 'Start with the highlighted piece. Tap Hint again for its move.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 900;
    final flipped = p != null && !whiteToMove(p!.fen);
    final board = ChessBoard(
      fen: fen,
      lastMove: last,
      moveKey: key,
      flipped: flipped,
      arrows: hint,
      hintSquare: hintFrom,
      onMove: loading ? null : onMove,
    );
    final panel = _panel(includeActions: wide);
    return Padding(
      padding: EdgeInsets.all(wide ? 16 : 10),
      child: wide
          ? Row(children: [
              Expanded(child: Center(child: board)),
              const SizedBox(width: 20),
              SizedBox(width: 340, child: panel),
            ])
          : Column(children: [
              AspectRatio(aspectRatio: 1, child: board),
              const SizedBox(height: 10),
              Expanded(child: SingleChildScrollView(child: panel)),
              _actions(),
            ]),
    );
  }

  Widget _panel({required bool includeActions}) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Train',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (p != null)
            Text('${p!.theme}  ·  rating ${p!.rating}',
                style: const TextStyle(color: Colors.white60)),
          const SizedBox(height: 12),
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: statusColor.withValues(alpha: 0.6))),
            child: Text(status,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: statusColor)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            _stat('Solved', '$solved'),
            const SizedBox(width: 8),
            _stat('Streak', '$streak'),
          ]),
          if (includeActions) ...[
            const SizedBox(height: 16),
            _actions(),
          ],
        ],
      );

  Widget _actions() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: showHint,
                    icon: const Icon(Icons.lightbulb),
                    label: Text(hintFrom != null && !hintArrow
                        ? 'Show arrow'
                        : 'Hint'))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton.icon(
                    onPressed: next,
                    icon: const Icon(Icons.skip_next),
                    label: Text(finished ? 'Next puzzle' : 'Skip'))),
          ]),
        ),
      );

  Widget _stat(String l, String v) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: kPanel, borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            Text(l, style: const TextStyle(color: Colors.white54)),
            Text(v,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          ]),
        ),
      );
}
