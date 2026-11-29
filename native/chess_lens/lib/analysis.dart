import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chess/chess.dart' as ch;
import 'board.dart';
import 'core.dart';

class Node {
  final PlayedMove? move; // null for start position
  final String fen;
  EngineResult? eval;
  MoveClass? cls;
  bool failed = false;
  final bool variation;
  Node(this.fen, this.move, {this.variation = false});
}

class GameInfo {
  final String white, black, result, pgn, site, date;
  final String? whiteElo, blackElo;
  final String? termination, timeClass;
  GameInfo(
    this.white,
    this.black,
    this.result,
    this.pgn,
    this.site,
    this.date, {
    this.whiteElo,
    this.blackElo,
    this.termination,
    this.timeClass,
  });
}

class AnalysisPage extends StatefulWidget {
  final GameInfo game;
  final bool flipped;
  final Future<EngineResult> Function(String fen)? evaluator;
  const AnalysisPage(
      {super.key, required this.game, this.flipped = false, this.evaluator});
  @override
  State<AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<AnalysisPage> {
  final main = <Node>[];
  int? varBase;
  final variation = <Node>[];
  int pos = 0;
  int analysed = 0;
  bool done = false;
  bool reviewing = true;
  final requests = <Node, Future<bool>>{};
  EngineResult? previewEval;

  late bool flipped = widget.flipped;
  int moveKey = 0;
  List<FlyBadge>? fly;
  int flyId = 0;
  // preview of best move / explanation line
  List<PlayedMove>? preview;
  int previewIdx = 0;
  bool bestAnimating = false;
  String? previewTitle;
  String? explainText;
  final focus = FocusNode();

  List<Node> get line =>
      varBase == null ? main : [...main.take(varBase! + 1), ...variation];
  Node get cur => line[pos];

  @override
  void initState() {
    super.initState();
    final moves = parsePgn(widget.game.pgn);
    main.add(Node(moves.isEmpty ? startFen : moves.first.fenBefore, null));
    for (final m in moves) {
      main.add(Node(m.fenAfter, m));
    }
    _analyse();
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<bool> _ensure(Node node) {
    if (node.eval != null) return Future.value(true);
    return requests[node] ??=
        // Block body: returning the removed future would make whenComplete
        // wait on itself and stall the analysis forever.
        _loadNode(node).whenComplete(() {
      requests.remove(node);
    });
  }

  Future<bool> _loadNode(Node node) async {
    try {
      final result = await (widget.evaluator ?? evaluate)(node.fen);
      if (!mounted) return false;
      setState(() {
        node.eval = result;
        node.failed = false;
        _refreshGrades();
      });
      return true;
    } catch (_) {
      if (mounted) setState(() => node.failed = true);
      return false;
    }
  }

  void _refreshGrades() {
    analysed = main.where((n) => n.eval != null).length;
    for (var i = 1; i < main.length; i++) {
      final before = main[i - 1].eval, after = main[i].eval, m = main[i].move;
      if (before == null || after == null || m == null) continue;
      final prior = i >= 2 ? main[i - 2].eval : null;
      final previousMove = main[i - 1].move;
      final prevLoss = prior != null && previousMove != null
          ? moveLoss(previousMove, prior, before)
          : 0.0;
      main[i].cls =
          isBookSequence(main.skip(1).take(i).map((n) => n.move!).toList())
              ? MoveClass.book
              : classify(m, before, after, i - 1, prevOpponentLoss: prevLoss);
    }
    done = analysed == main.length;
  }

  Future<void> _analyse() async {
    if (mounted) setState(() => reviewing = true);
    final queue = main.where((n) => n.eval == null).toList();
    Future<void> worker() async {
      while (queue.isNotEmpty && mounted) {
        await _ensure(queue.removeAt(0));
      }
    }

    // Four parallel requests keep a 40-move game well under a minute; positions
    // that failed get one more automatic pass so grades fill in without clicks.
    await Future.wait(List.generate(4, (_) => worker()));
    final failed = main.where((n) => n.eval == null).toList();
    if (failed.isNotEmpty && mounted) {
      queue.addAll(failed);
      await Future.wait(List.generate(2, (_) => worker()));
    }
    if (mounted) setState(() => reviewing = false);
  }

  Future<void> _updatePreviewEval() async {
    final fen = boardFen;
    setState(() => previewEval = null);
    try {
      final result = await (widget.evaluator ?? evaluate)(fen);
      if (mounted && preview != null && boardFen == fen)
        setState(() => previewEval = result);
    } catch (_) {}
  }

  double accuracy(bool white) {
    final losses = <double>[];
    for (var i = 1; i < main.length; i++) {
      if (whiteToMove(main[i - 1].fen) == white &&
          main[i].eval != null &&
          main[i - 1].eval != null) {
        losses.add(moveLoss(main[i].move!, main[i - 1].eval!, main[i].eval!));
      }
    }
    if (losses.isEmpty) return 100;
    return losses.map(accuracyFromLoss).reduce((a, b) => a + b) / losses.length;
  }

  void go(int p) {
    if (p < 0 || p >= line.length) return;
    final forward = p == pos + 1;
    setState(() {
      preview = null;
      explainText = null;
      fly = null;
      if (varBase != null && p <= varBase!) {
        varBase = null;
        variation.clear();
      }
      pos = p;
      moveKey++;
    });
    final m = cur.move;
    if (m != null && forward) Sfx.forMove(m);
    if (m != null && !forward) Sfx.play('move-self');
    _maybeFly();
    _endFly();
  }

  void _maybeFly() {
    final c = cur.cls;
    final m = cur.move;
    // Only Great and Brilliant get the pill-to-circle celebration.
    if (m == null || !shouldCelebrateMove(c)) return;
    setState(
      () => fly = [
        FlyBadge(c!.label, m.san, moveBadgeAsset(c), m.to, c.color, ++flyId),
      ],
    );
  }

  void _endFly() {
    final marks = _endMarks();
    if (marks.isEmpty) return;
    setState(
      () => fly = [
        for (final k in marks) FlyBadge(k.$1, '', k.$2, k.$3, k.$4, ++flyId),
      ],
    );
  }

  static const _win = Color(0xFF81B64C),
      _lose = Color(0xFFFA412D),
      _draw = Color(0xFF8B8987);

  String _endAsset(String kind, String color) =>
      'assets/badges/${kind}_${color == 'w' ? 'white' : 'black'}.png';

  /// (title, official asset, king square, colour) for each king at a terminal
  /// position. Variations are detected from the board itself, independent of
  /// the original game's recorded result.
  List<(String, String, String, Color)> _endMarks() {
    final atOriginalEnd = varBase == null && pos == main.length - 1;
    final fen = cur.fen;
    final position = ch.Chess.fromFEN(fen);
    final mated = cur.move?.mate == true || position.in_checkmate;
    final r = terminalResult(
      fen,
      recordedResult: atOriginalEnd ? widget.game.result : null,
    );
    if (r == null) return [];
    final wk = kingSquare(fen, 'w'), bk = kingSquare(fen, 'b');
    if (wk == null || bk == null) return [];
    final term =
        atOriginalEnd ? (widget.game.termination ?? '').toLowerCase() : '';
    if (r == '1/2-1/2') {
      final title = term.contains('stalemate') || position.in_stalemate
          ? 'Stalemate'
          : 'Draw';
      return [
        (title, _endAsset('draw', 'w'), wk, _draw),
        (title, _endAsset('draw', 'b'), bk, _draw),
      ];
    }
    final whiteWon = r == '1-0';
    final loserColor = whiteWon ? 'b' : 'w';
    final kind = mated
        ? 'checkmate'
        : term.contains('time')
            ? 'timeout'
            : 'resign';
    final loseTitle = mated
        ? 'Checkmate'
        : term.contains('time')
            ? 'Timeout'
            : term.contains('abandon')
                ? 'Abandoned'
                : 'Resigned';
    return [
      ('Winner', 'assets/badges/winner.png', whiteWon ? wk : bk, _win),
      (loseTitle, _endAsset(kind, loserColor), whiteWon ? bk : wk, _lose),
    ];
  }

  Map<String, BadgeInfo> _badges() {
    final out = <String, BadgeInfo>{};
    if (preview != null) {
      if (previewTitle == 'Best was' && previewIdx > 0) {
        final m = preview![previewIdx - 1];
        out[m.to] = BadgeInfo('★', kGreen, MoveClass.best);
      }
      return out;
    }
    final c = cur.cls, m = cur.move;
    if (c != null && m != null) out[m.to] = BadgeInfo(c.symbol, c.color, c);
    for (final k in _endMarks()) {
      out[k.$3] = BadgeInfo('', k.$4, null, k.$2, k.$4);
    }
    return out;
  }

  List<Arrow> _arrows() {
    if (preview != null) {
      if (previewIdx == 0) return [];
      final m = preview![previewIdx - 1];
      return tacticalLines(
        m,
      ).map((l) => Arrow(l.$1, l.$2, const Color(0xB3E06C3C))).toList();
    }
    final m = cur.move;
    if (m == null) return [];
    return tacticalLines(
      m,
    ).map((l) => Arrow(l.$1, l.$2, const Color(0xB3E06C3C))).toList();
  }

  Future<void> userMove(String from, String to, String? promotion) async {
    if (bestAnimating) return;
    if (preview != null) {
      final basePosition = pos - 1;
      final alternative = previewTitle == 'Best was';
      final playedPreview = preview!.take(previewIdx).toList();
      setState(() {
        if (alternative) {
          varBase = basePosition;
          variation.clear();
          variation.addAll(
            playedPreview.map(
              (m) => Node(m.fenAfter, m, variation: true)..cls = MoveClass.best,
            ),
          );
          pos = basePosition + playedPreview.length;
        }
        preview = null;
        explainText = null;
        fly = null;
      });
      if (!alternative) return;
    }
    final base = cur.fen;
    final m = applyMove(base, {
      'from': from,
      'to': to,
      if (promotion != null) 'promotion': promotion,
    });
    if (m == null) return;
    Sfx.forMove(m);
    // Following the real game? just step forward.
    if (varBase == null &&
        pos + 1 < main.length &&
        main[pos + 1].move!.uci == m.uci) {
      go(pos + 1);
      return;
    }
    final node = Node(m.fenAfter, m, variation: true);
    setState(() {
      if (varBase == null) {
        varBase = pos;
        variation.clear();
      } else {
        variation.removeRange(pos - varBase!, variation.length);
      }
      variation.add(node);
      pos = line.length - 1;
      moveKey++;
      explainText = null;
    });
    _endFly();
    final before = line[pos - 1];
    final ok = await _ensure(before);
    final afterOk = await _ensure(node);
    if (!mounted || !ok || !afterOk) return;
    setState(() => node.cls = classify(m, before.eval!, node.eval!, 99));
    if (cur == node) {
      _maybeFly();
      _endFly();
    }
  }

  Future<void> showBest() async {
    if (pos == 0 || bestAnimating) return;
    final node = cur, before = line[pos - 1];
    final ok = await _ensure(before);
    if (!mounted || cur != node || !ok) return;
    final e = before.eval;
    if (e == null || e.best.isEmpty) {
      setState(() => explainText = 'This position has no legal moves.');
      return;
    }
    final best = applyUci(before.fen, e.best);
    if (best == null) return;
    // Stage one uses the outgoing game move for its exact reverse transition.
    setState(() {
      bestAnimating = true;
      preview = [best];
      previewIdx = 0;
      previewTitle = 'Best was';
      explainText = null;
      fly = null;
      moveKey++;
    });
    Sfx.play('move-self');
    await Future<void>.delayed(const Duration(milliseconds: 440));
    if (!mounted) return;
    if (previewTitle != 'Best was' || cur != node || preview == null) {
      setState(() => bestAnimating = false);
      return;
    }
    setState(() {
      previewIdx = 1;
      bestAnimating = false;
      moveKey++;
    });
    Sfx.forMove(best);
    _updatePreviewEval();
  }

  Future<void> explain() async {
    if (pos == 0) return;
    final before = line[pos - 1], node = cur;
    final ok = await _ensure(before);
    final afterOk = await _ensure(node);
    if (!mounted || cur != node || !ok || !afterOk) return;
    final m = node.move!, eb = before.eval, ea = node.eval;
    if (eb == null || ea == null) return;
    node.cls ??= classify(m, eb, ea, 99);
    final cls = node.cls!;
    final b = StringBuffer(coachLine(cls, m.san))..write(' ');
    b.write(explainConsequence(m, cls, ea));
    final bestSan = sanLine(before.fen, [eb.best], max: 1);
    if (cls.isBad) {
      if (bestSan.isNotEmpty)
        b.write(' Instead, ${bestSan.first} was stronger.');
      setState(() => explainText = b.toString());
      _startPreview(
        node.fen,
        ea.line.take(6).toList(),
        'Why it fails',
        keepText: true,
      );
    } else {
      setState(() => explainText = b.toString());
      _startPreview(
        node.fen,
        ea.line.take(6).toList(),
        'Engine line',
        keepText: true,
      );
    }
  }

  void _startPreview(
    String fen,
    List<String> ucis,
    String title, {
    bool keepText = false,
  }) {
    final moves = <PlayedMove>[];
    var f = fen;
    for (final u in ucis) {
      final m = applyUci(f, u);
      if (m == null) break;
      moves.add(m);
      f = m.fenAfter;
    }
    if (moves.isEmpty) return;
    setState(() {
      preview = moves;
      previewIdx = 1;
      previewTitle = title;
      if (!keepText) explainText = null;
      moveKey++;
    });
    Sfx.forMove(moves.first);
    _updatePreviewEval();
  }

  void previewStep(int d) {
    if (preview == null) return;
    final n = (previewIdx + d).clamp(0, preview!.length);
    if (n == previewIdx) return;
    setState(() {
      previewIdx = n;
      moveKey++;
    });
    if (d > 0) Sfx.forMove(preview![n - 1]);
    _updatePreviewEval();
  }

  String get boardFen => preview != null
      ? (previewIdx == 0
          ? preview!.first.fenBefore
          : preview![previewIdx - 1].fenAfter)
      : cur.fen;
  PlayedMove? get boardMove => preview != null
      ? (previewIdx == 0 ? null : preview![previewIdx - 1])
      : cur.move;

  void _closePreview({bool replayMove = false}) {
    setState(() {
      preview = null;
      previewIdx = 0;
      explainText = null;
      fly = null;
      moveKey++;
    });
    if (replayMove && cur.move != null) Sfx.forMove(cur.move!);
    _maybeFly();
    _endFly();
  }

  void back() {
    if (bestAnimating) return;
    if (preview == null) return go(pos - 1);
    if (previewIdx > 0) {
      previewStep(-1);
    } else {
      setState(() {
        preview = null;
        explainText = null;
        fly = null;
      });
      go(pos - 1);
    }
  }

  void fwd() {
    if (bestAnimating) return;
    if (preview == null) return go(pos + 1);
    if (previewIdx == 0) {
      // Leaving the alternative at its starting position returns to the real
      // game move, so Back then Next never requires a separate close button.
      _closePreview(replayMove: true);
    } else if (previewIdx < preview!.length) {
      previewStep(1);
    } else {
      _closePreview(replayMove: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final wide =
        size.width > 900 || (size.width > size.height && size.width > 650);
    final evalNode = preview != null ? previewEval : cur.eval;
    final board = ChessBoard(
      fen: boardFen,
      lastMove: boardMove,
      highlightColor: preview == null ? cur.cls?.color : kGreen,
      moveKey: moveKey,
      arrows: _arrows(),
      badges: _badges(),
      fly: fly,
      flipped: flipped,
      onMove: userMove,
    );
    final boardRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EvalBar(eval: evalNode, flipped: flipped),
        const SizedBox(width: 6),
        Flexible(child: board),
      ],
    );
    final players = (String name, String? elo, bool white) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: white ? Colors.white : Colors.black,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 8),
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (elo != null)
                Text('  ($elo)', style: const TextStyle(color: Colors.white54)),
            ],
          ),
        );
    final top = flipped
        ? players(widget.game.white, widget.game.whiteElo, true)
        : players(widget.game.black, widget.game.blackElo, false);
    final bottom = flipped
        ? players(widget.game.black, widget.game.blackElo, false)
        : players(widget.game.white, widget.game.whiteElo, true);

    final boardColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        top,
        Flexible(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = min(c.maxWidth, c.maxHeight + 32);
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: size,
                  height: size - 32,
                  child: boardRow,
                ),
              );
            },
          ),
        ),
        bottom,
      ],
    );

    final side = _side(wide);

    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): back,
            const SingleActivator(LogicalKeyboardKey.arrowRight): fwd,
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => go(0),
            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                go(line.length - 1),
            const SingleActivator(LogicalKeyboardKey.keyF): () =>
                setState(() => flipped = !flipped),
          },
          child: Focus(
            autofocus: true,
            focusNode: focus,
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        '${widget.game.white} vs ${widget.game.black}  ·  ${widget.game.result}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Flip board',
                      onPressed: () => setState(() => flipped = !flipped),
                      icon: const Icon(Icons.swap_vert),
                    ),
                  ],
                ),
                Expanded(
                  child: wide
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Center(child: boardColumn),
                              ),
                              const SizedBox(width: 18),
                              SizedBox(width: 400, child: side),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          children: [
                            SizedBox(
                              height: size.width + 30,
                              child: boardColumn,
                            ),
                            const SizedBox(height: 8),
                            side,
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _side(bool wide) {
    final progress = [
      if (reviewing)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            children: [
              Text(
                'Analysing… $analysed / ${main.length}',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: main.isEmpty ? 0 : analysed / main.length,
                color: kGreen,
                backgroundColor: kPanel2,
              ),
            ],
          ),
        ),
      if (!reviewing && !done)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Some positions could not be analysed.',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
              TextButton.icon(
                onPressed: _analyse,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      _coach(),
      const SizedBox(height: 10),
      if (done && pos != 0)
        Row(
          children: [
            _accCard(widget.game.white, accuracy(true), true),
            const SizedBox(width: 8),
            _accCard(widget.game.black, accuracy(false), false),
          ],
        ),
      const SizedBox(height: 10),
    ];
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...progress,
          if (pos == 0 && preview == null) _summary(scrollable: false),
          _controls(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...progress,
        if (pos == 0 && preview == null)
          Expanded(child: _summary())
        else ...[
          SizedBox(
            height: 90,
            child: EvalGraph(nodes: main, pos: varBase ?? pos, onTap: go),
          ),
          const SizedBox(height: 10),
          Expanded(child: _moveTable()),
        ],
        _controls(),
      ],
    );
  }

  Widget _summary({bool scrollable = true}) {
    int count(MoveClass grade, bool white) => main
        .skip(1)
        .where(
          (n) =>
              n.cls == grade &&
              n.move != null &&
              whiteToMove(n.move!.fenBefore) == white,
        )
        .length;
    const order = [
      MoveClass.brilliant,
      MoveClass.great,
      MoveClass.book,
      MoveClass.best,
      MoveClass.excellent,
      MoveClass.good,
      MoveClass.inaccuracy,
      MoveClass.mistake,
      MoveClass.miss,
      MoveClass.blunder,
      MoveClass.forced,
    ];
    final rows = <Widget>[
      Row(
        children: [
          const Expanded(child: Text('Players')),
          Expanded(
            child: Text(
              widget.game.white,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              widget.game.black,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          const Expanded(child: Text('Accuracy')),
          Expanded(
            child: Text(
              done ? accuracy(true).toStringAsFixed(1) : '—',
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(
            child: Text(
              done ? accuracy(false).toStringAsFixed(1) : '—',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
      const Divider(height: 28),
      for (final grade in order)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  grade.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Expanded(
                child: Text(
                  '${count(grade, true)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: grade.color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              MoveBadge(grade, size: 22),
              Expanded(
                child: Text(
                  '${count(grade, false)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: grade.color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
    return Column(
      mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (scrollable) Expanded(child: ListView(children: rows)) else ...rows,
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: main.length > 1 ? () => go(1) : null,
            child: const Text(
              'Start Review',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _accCard(String name, double acc, bool white) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: kPanel,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: white ? Colors.white : Colors.black,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  acc.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: white ? Colors.black : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _coach() {
    String text;
    MoveClass? c;
    EngineResult? e;
    if (preview != null) {
      if (previewTitle == 'Best was' && previewIdx > 0) {
        c = MoveClass.best;
        e = previewEval;
      }
      final sans = preview!.map((m) => m.san).toList();
      text = explainText ??
          '$previewTitle ${numberedLine(preview!.first.fenBefore, sans)}';
      if (explainText == null)
        text = '$previewTitle ${sans.first}. ${describeIdea(preview!.first)}';
    } else if (cur.move == null) {
      text = done ? 'Game review ready.' : 'Reviewing your game…';
    } else {
      c = cur.cls;
      e = cur.eval;
      text = explainText ??
          (cur.failed || (pos > 0 && line[pos - 1].failed)
              ? 'Analysis unavailable for this position. Retry to see its evaluation.'
              : c == null
                  ? '${cur.move!.san} — analysing…'
                  : coachLine(c, cur.move!.san));
      if (cur.variation) text += ' (your variation)';
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(
        '$pos-$previewIdx-${preview != null}-${explainText != null}',
      ),
      tween: Tween(begin: 0.9, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      builder: (context, v, child) =>
          Transform.scale(scale: v, alignment: Alignment.topLeft, child: child),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFF81B64C), Color(0xFF3E6A1F)],
              ),
            ),
            child: const Icon(
              Icons.psychology_alt,
              size: 32,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (c != null) ...[
                        MoveBadge(c, size: 22),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          text,
                          style: const TextStyle(
                            color: Colors.black87,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (e != null)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: e.cp >= 0 ? Colors.white : Colors.black,
                            border: Border.all(color: Colors.black26),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            e.label,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: e.cp >= 0 ? Colors.black : Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (preview == null && shouldShowBest(cur.cls))
                        _pill('Best', Icons.star, kGreen, showBest),
                      if (preview == null && cur.move != null)
                        _pill(
                          'Explain',
                          Icons.lightbulb,
                          const Color(0xFF5C8BB0),
                          explain,
                        ),
                      if (preview != null) ...[
                        _pill('', Icons.chevron_left, Colors.black54, back),
                        _pill('', Icons.chevron_right, Colors.black54, fwd),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, IconData icon, Color col, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: col,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: Colors.white),
                  if (label.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

  Widget _moveTable() {
    final rows = <Widget>[];
    for (var i = 1; i < main.length; i += 2) {
      rows.add(
        Container(
          color: (i ~/ 2).isEven ? kPanel : kPanel2,
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  ' ${(i + 1) ~/ 2}.',
                  style: const TextStyle(color: Colors.white54),
                ),
              ),
              Expanded(child: _moveCell(i)),
              Expanded(
                child:
                    i + 1 < main.length ? _moveCell(i + 1) : const SizedBox(),
              ),
            ],
          ),
        ),
      );
      if (varBase != null &&
          (varBase == i || varBase == i + 1) &&
          variation.isNotEmpty) {
        rows.add(
          Container(
            color: const Color(0xFF1E1C1A),
            padding: const EdgeInsets.all(6),
            child: Wrap(
              spacing: 6,
              children: [
                for (var k = 0; k < variation.length; k++)
                  GestureDetector(
                    onTap: () => go(varBase! + 1 + k),
                    child: Text(
                      '${variation[k].cls?.symbol ?? ''} ${variation[k].move!.san}',
                      style: TextStyle(
                        color: pos == varBase! + 1 + k
                            ? Colors.white
                            : Colors.white60,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: kPanel,
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView(children: rows),
    );
  }

  Widget _moveCell(int i) {
    final n = main[i];
    final active = varBase == null && pos == i;
    return InkWell(
      onTap: () => go(i),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF4B4847) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            if (n.cls != null)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: MoveBadge(n.cls!, size: 18),
              ),
            Flexible(
              child: Text(
                n.move!.san,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls() => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            for (final b in [
              (Icons.first_page, () => go(0)),
              (Icons.chevron_left, back),
              (Icons.chevron_right, fwd),
              (Icons.last_page, () => go(line.length - 1)),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: kPanel2,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: b.$2,
                    child: Icon(b.$1, size: 28, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      );
}

class EvalBar extends StatelessWidget {
  final EngineResult? eval;
  final bool flipped;
  const EvalBar({super.key, required this.eval, required this.flipped});
  @override
  Widget build(BuildContext context) {
    final w = eval == null ? 50.0 : winPct(eval!.cp, true);
    return Container(
      width: 26,
      decoration: BoxDecoration(
        color: const Color(0xFF403D39),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          if (eval == null)
            return const Center(
              child: Text('—', style: TextStyle(color: Colors.white70)),
            );
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: flipped ? 0 : c.maxHeight * (1 - w / 100),
                bottom: flipped ? c.maxHeight * (1 - w / 100) : 0,
                child: Container(color: Colors.white),
              ),
              if (eval != null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: (w >= 50) == flipped ? 4 : null,
                  bottom: (w >= 50) != flipped ? 4 : null,
                  child: Text(
                    eval!.label.replaceAll('+', ''),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: w >= 50 ? Colors.black : Colors.white,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class EvalGraph extends StatelessWidget {
  final List<Node> nodes;
  final int pos;
  final void Function(int) onTap;
  const EvalGraph({
    super.key,
    required this.nodes,
    required this.pos,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => GestureDetector(
          onTapDown: (d) => onTap(
            ((d.localPosition.dx / c.maxWidth) * (nodes.length - 1))
                .round()
                .clamp(
                  0,
                  nodes.length - 1,
                ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CustomPaint(
              size: Size(c.maxWidth, c.maxHeight),
              painter: _GraphPainter(nodes, pos),
            ),
          ),
        ),
      );
}

class _GraphPainter extends CustomPainter {
  final List<Node> nodes;
  final int pos;
  _GraphPainter(this.nodes, this.pos);
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0xFF3A3836));
    if (nodes.length < 2) return;
    double x(int i) => i / (nodes.length - 1) * s.width;
    double y(Node n) => s.height * (1 - winPct(n.eval?.cp ?? 0, true) / 100);
    final path = Path()..moveTo(0, s.height);
    for (var i = 0; i < nodes.length; i++) {
      path.lineTo(x(i), y(nodes[i]));
    }
    path
      ..lineTo(s.width, s.height)
      ..close();
    c.drawPath(path, Paint()..color = const Color(0xFFF0F0F0));
    c.drawLine(
      Offset(0, s.height / 2),
      Offset(s.width, s.height / 2),
      Paint()..color = Colors.black26,
    );
    c.drawLine(
      Offset(x(pos), 0),
      Offset(x(pos), s.height),
      Paint()
        ..color = const Color(0xFF81B64C)
        ..strokeWidth = 2,
    );
    for (var i = 1; i < nodes.length; i++) {
      final cl = nodes[i].cls;
      if (cl == null) continue;
      if ([
        MoveClass.blunder,
        MoveClass.mistake,
        MoveClass.brilliant,
        MoveClass.great,
        MoveClass.miss,
      ].contains(cl)) {
        c.drawCircle(Offset(x(i), y(nodes[i])), 4, Paint()..color = cl.color);
      }
    }
    final p = nodes[min(pos, nodes.length - 1)];
    c.drawCircle(
      Offset(x(pos), y(p)),
      5,
      Paint()..color = const Color(0xFF81B64C),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
