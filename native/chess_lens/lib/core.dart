import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:chess/chess.dart' as ch;
import 'package:audioplayers/audioplayers.dart';
import 'local_engine.dart';
import 'uci.dart';

// ---------- Reference board palette ----------
const kLight = Color(0xFFE5D8B3);
const kDark = Color(0xFF9B795B);
const kBg = Color(0xFF161512);
const kPanel = Color(0xFF262421);
const kPanel2 = Color(0xFF312E2B);
const kGreen = Color(0xFF81B64C);

String pieceUrl(String code) =>
    'https://images.chesscomfiles.com/chess-themes/pieces/neo/150/$code.png';

// ---------- FEN helpers ----------
Map<String, String> parseBoard(String fen) {
  final out = <String, String>{};
  final rows = fen.split(' ')[0].split('/');
  for (var r = 0; r < 8; r++) {
    var f = 0;
    for (final c in rows[r].split('')) {
      final n = int.tryParse(c);
      if (n != null) {
        f += n;
      } else {
        final color = c == c.toUpperCase() ? 'w' : 'b';
        out['${'abcdefgh'[f]}${8 - r}'] = '$color${c.toLowerCase()}';
        f++;
      }
    }
  }
  return out;
}

bool whiteToMove(String fen) => fen.split(' ')[1] == 'w';
int fileOf(String sq) => sq.codeUnitAt(0) - 97;
int rankOf(String sq) => int.parse(sq[1]) - 1;
String sqName(int f, int r) => '${'abcdefgh'[f]}${r + 1}';
const pieceValue = {'p': 1, 'n': 3, 'b': 3, 'r': 5, 'q': 9, 'k': 0};

/// Squares attacked by the piece standing on [sq].
List<String> attacksFrom(Map<String, String> b, String sq) {
  final code = b[sq];
  if (code == null) return [];
  final f = fileOf(sq), r = rankOf(sq), t = code[1], white = code[0] == 'w';
  final res = <String>[];
  void add(int df, int dr) {
    final nf = f + df, nr = r + dr;
    if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) res.add(sqName(nf, nr));
  }

  void slide(List<List<int>> dirs) {
    for (final d in dirs) {
      var nf = f + d[0], nr = r + d[1];
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final s = sqName(nf, nr);
        res.add(s);
        if (b.containsKey(s)) break;
        nf += d[0];
        nr += d[1];
      }
    }
  }

  const diag = [
    [1, 1],
    [1, -1],
    [-1, 1],
    [-1, -1],
  ];
  const orth = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
  ];
  switch (t) {
    case 'p':
      add(-1, white ? 1 : -1);
      add(1, white ? 1 : -1);
    case 'n':
      for (final d in [
        [1, 2],
        [2, 1],
        [-1, 2],
        [-2, 1],
        [1, -2],
        [2, -1],
        [-1, -2],
        [-2, -1],
      ]) {
        add(d[0], d[1]);
      }
    case 'b':
      slide(diag);
    case 'r':
      slide(orth);
    case 'q':
      slide([...diag, ...orth]);
    case 'k':
      for (final d in [...diag, ...orth]) {
        add(d[0], d[1]);
      }
  }
  return res;
}

bool isAttackedBy(Map<String, String> b, String target, String color) {
  for (final e in b.entries) {
    if (e.value[0] == color && attacksFrom(b, e.key).contains(target))
      return true;
  }
  return false;
}

String? kingSquare(String fen, String color) {
  for (final e in parseBoard(fen).entries) {
    if (e.value == '${color}k') return e.key;
  }
  return null;
}

// ---------- Applying moves ----------
class PlayedMove {
  final String fenBefore, fenAfter, from, to, san, piece;
  final String? captured, promotion;
  final bool check, mate;
  PlayedMove(
    this.fenBefore,
    this.fenAfter,
    this.from,
    this.to,
    this.san,
    this.piece,
    this.captured,
    this.promotion,
    this.check,
    this.mate,
  );
  String get uci => '$from$to${promotion ?? ''}';
}

PlayedMove? applyMove(String fen, dynamic move) {
  final g = ch.Chess.fromFEN(fen);
  if (!g.move(move)) return null;
  final h = g.getHistory({'verbose': true});
  final m = h.last as Map;
  final from = m['from'] as String, to = m['to'] as String;
  final piece = parseBoard(fen)[from]?[1];
  if (piece == null) return null;
  final promoted = parseBoard(g.fen)[to]?[1];
  return PlayedMove(
    fen,
    g.fen,
    m['from'] as String,
    m['to'] as String,
    m['san'] as String,
    piece,
    m['captured']?.toString(),
    piece == 'p' && promoted != 'p' ? promoted : null,
    g.in_check,
    g.in_checkmate,
  );
}

String? terminalResult(String fen, {String? recordedResult}) {
  final g = ch.Chess.fromFEN(fen);
  if (g.in_checkmate) return whiteToMove(fen) ? '0-1' : '1-0';
  if (g.in_stalemate || g.in_draw) return '1/2-1/2';
  return recordedResult == '1-0' ||
          recordedResult == '0-1' ||
          recordedResult == '1/2-1/2'
      ? recordedResult
      : null;
}

PlayedMove? applyUci(String fen, String uci) {
  if (uci.length < 4) return null;
  return applyMove(fen, {
    'from': uci.substring(0, 2),
    'to': uci.substring(2, 4),
    if (uci.length > 4) 'promotion': uci[4],
  });
}

List<String> legalTargets(String fen, String from) {
  final g = ch.Chess.fromFEN(fen);
  return g
      .moves({'square': from, 'verbose': true})
      .map((m) => (m as Map)['to'] as String)
      .toSet()
      .toList();
}

bool isPromotionMove(String fen, String from, String to) {
  final piece = parseBoard(fen)[from];
  return piece?[1] == 'p' && (to[1] == '8' || to[1] == '1');
}

const startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Parses a PGN (chess.com or lichess) into moves.
List<PlayedMove> parsePgn(String pgn) {
  var fen = startFen;
  final fenTag = RegExp(r'\[FEN "([^"]+)"\]').firstMatch(pgn);
  if (fenTag != null) fen = fenTag.group(1)!;
  var body = pgn.split('\n').where((l) => !l.trim().startsWith('[')).join(' ');
  body = body
      .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'\([^)]*\)'), ' ');
  body = body
      .replaceAll(RegExp(r'\$\d+'), ' ')
      .replaceAll(RegExp(r'\d+\.(\.\.)?'), ' ');
  final out = <PlayedMove>[];
  for (var tok in body.split(RegExp(r'\s+'))) {
    tok = tok.trim().replaceAll(RegExp(r'[!?]'), '');
    if (tok.isEmpty || ['1-0', '0-1', '1/2-1/2', '*'].contains(tok)) continue;
    final m = applyMove(fen, tok);
    if (m == null) break;
    out.add(m);
    fen = m.fenAfter;
  }
  return out;
}

// ---------- Engine (Stockfish, cloud) ----------
class EngineResult {
  final double cp; // pawns, white's point of view
  final int? mate;
  final String best;
  final List<String> line;
  EngineResult(this.cp, this.mate, this.best, this.line);
  String get label {
    if (mate == 0) return cp > 0 ? 'M0' : '-M0';
    if (mate != null) return mate! > 0 ? 'M${mate!.abs()}' : '-M${mate!.abs()}';
    return cp >= 0 ? '+${cp.toStringAsFixed(2)}' : cp.toStringAsFixed(2);
  }
}

final _cache = <String, EngineResult>{};

class EngineUnavailable implements Exception {
  const EngineUnavailable();
  @override
  String toString() => 'Analysis service unavailable. Please retry.';
}

EngineResult parseEngineResponse(Map<String, dynamic> j) {
  if (j['success'] != true) throw const EngineUnavailable();
  final raw = (j['bestmove'] ?? '').toString().split(' ');
  final line = (j['continuation'] ?? '')
      .toString()
      .split(' ')
      .where((s) => RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(s))
      .toList();
  final best = raw.firstWhere(
    (s) => RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(s),
    orElse: () => line.isEmpty ? '' : line.first,
  );
  final mate = int.tryParse('${j['mate']}');
  final value = double.tryParse('${j['evaluation']}');
  if ((value == null && mate == null) || best.isEmpty)
    throw const EngineUnavailable();
  final cp = mate != null ? (mate > 0 ? 100.0 : -100.0) : value ?? 0;
  return EngineResult(cp, mate, best, line);
}

/// Stockfish Online: the primary analysis source.
Future<EngineResult> _evaluateStockfish(String fen, int depth) async {
  // Browsers block stockfish.online (no CORS headers): web and desktop builds
  // use the same-origin proxy, Android asks the engine directly.
  final base =
      kIsWeb ? '/api/public/engine' : 'https://stockfish.online/api/s/v2.php';
  final r = await http
      .get(Uri.parse('$base?fen=${Uri.encodeComponent(fen)}&depth=$depth'))
      .timeout(const Duration(seconds: 15));
  if (r.statusCode != 200) throw const EngineUnavailable();
  return parseEngineResponse(jsonDecode(r.body) as Map<String, dynamic>);
}

/// Lichess cloud evaluation: backup source used when Stockfish Online is
/// unreachable or blocks the request. Its scores are already centipawns from
/// white's point of view.
Future<EngineResult> _evaluateCloud(String fen) async {
  final r = await http.get(
    Uri.parse(
      'https://lichess.org/api/cloud-eval?fen=${Uri.encodeComponent(fen)}&multiPv=3',
    ),
    headers: const {'Accept': 'application/json'},
  ).timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw const EngineUnavailable();
  return parseCloudEval(jsonDecode(r.body) as Map<String, dynamic>);
}

EngineResult parseCloudEval(Map<String, dynamic> j) {
  final pvs = j['pvs'];
  if (pvs is! List || pvs.isEmpty) throw const EngineUnavailable();
  final first = pvs.first;
  if (first is! Map) throw const EngineUnavailable();
  final line = (first['moves'] ?? '')
      .toString()
      .split(' ')
      .where((s) => RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(s))
      .toList();
  final mate = int.tryParse('${first['mate']}');
  final cp = double.tryParse('${first['cp']}');
  if (line.isEmpty || (mate == null && cp == null))
    throw const EngineUnavailable();
  return EngineResult(
    mate != null ? (mate > 0 ? 100.0 : -100.0) : cp! / 100.0,
    mate,
    line.first,
    line,
  );
}

EngineResult engineFromUci(UciResult r) {
  if (r.best.isEmpty || (r.cp == null && r.mate == null))
    throw const EngineUnavailable();
  final mate = r.mate;
  return EngineResult(
    mate != null ? (mate > 0 ? 100.0 : -100.0) : r.cp!,
    mate,
    r.best,
    r.line,
  );
}

Future<EngineResult> evaluate(String fen, {int depth = 12}) async {
  final cached = _cache[fen];
  if (cached != null) return cached;
  final g = ch.Chess.fromFEN(fen);
  if (g.in_checkmate)
    return EngineResult(whiteToMove(fen) ? -100 : 100, 0, '', []);
  if (g.in_draw || g.in_stalemate) return EngineResult(0, null, '', []);
  // On-device Stockfish first: fast and needs no network.
  try {
    final pool = await localEngineReady();
    if (pool != null) {
      final res = engineFromUci(await pool.search(fen, 14));
      _cache[fen] = res;
      return res;
    }
  } catch (_) {}
  // Two sources, two tries each: one blocked request must not leave a review
  // without an evaluation.
  for (var attempt = 0; attempt < 2; attempt++) {
    // The lichess cloud answers known positions instantly; anything it lacks
    // goes to Stockfish.
    for (final source in <Future<EngineResult> Function()>[
      if (attempt == 0) () => _evaluateCloud(fen),
      () => _evaluateStockfish(fen, depth),
    ]) {
      try {
        final res = await source();
        _cache[fen] = res;
        return res;
      } catch (_) {
        if (attempt > 0)
          await Future.delayed(const Duration(milliseconds: 700));
      }
    }
  }
  throw const EngineUnavailable();
}

// ---------- Lichess game import ----------

/// Lichess only answers game exports for clients that identify themselves.
const kLichessAgent =
    'ChessLens/1.0 (chess game review app; +https://id-preview--f027b269-9720-4a1e-b238-303d73961aff.lovable.app)';

class LichessGamesRequest {
  const LichessGamesRequest(this.url, this.headers);
  final Uri url;
  final Map<String, String> headers;
}

/// Builds the lichess export request, rejecting names that could not be a
/// lichess account before any network call happens.
LichessGamesRequest lichessGamesRequest(String user) {
  final u = user.trim();
  if (!RegExp(r'^[A-Za-z0-9_\-.]{1,30}$').hasMatch(u)) {
    throw 'Invalid Lichess username';
  }
  return LichessGamesRequest(
    Uri.parse(
      'https://lichess.org/api/games/user/${Uri.encodeComponent(u)}'
      '?max=20&pgnInJson=true&opening=true',
    ),
    const {'Accept': 'application/x-ndjson', 'User-Agent': kLichessAgent},
  );
}

/// Newest games of [user] as ndjson. The web build cannot set a User-Agent
/// from the browser, so it goes through the same-origin proxy; native builds
/// ask lichess directly.
Future<String> lichessGamesNdjson(String user) async {
  final req = lichessGamesRequest(user);
  if (kIsWeb) {
    try {
      final r = await http.get(
        Uri.parse(
          '/api/public/lichess-games?user=${Uri.encodeComponent(user.trim())}',
        ),
        headers: const {'Accept': 'application/x-ndjson'},
      ).timeout(const Duration(seconds: 25));
      if (r.statusCode == 200 && r.body.trim().isNotEmpty) return r.body;
    } catch (_) {
      // fall through to the direct request below
    }
  }
  final r = await http
      .get(req.url, headers: req.headers)
      .timeout(const Duration(seconds: 25));
  if (r.statusCode != 200) throw 'Player not found on Lichess';
  return r.body;
}

/// Win chance (0..100) for the side given.
double winPct(double cp, bool forWhite) {
  final c = cp.clamp(-20, 20).toDouble();
  final w = 50 + 50 * (2 / (1 + exp(-0.368208 * c)) - 1);
  return forWhite ? w : 100 - w;
}

// ---------- Move classification ----------
enum MoveClass {
  brilliant('Brilliant', '!!', Color(0xFF26C2A3)),
  great('Great', '!', Color(0xFF749BBF)),
  best('Best', '★', Color(0xFF81B64C)),
  excellent('Excellent', '👍', Color(0xFF96BC4B)),
  good('Good', '✓', Color(0xFF96AF8B)),
  book('Book', 'book', Color(0xFFA88865)),
  inaccuracy('Inaccuracy', '?!', Color(0xFFF7C631)),
  mistake('Mistake', '?', Color(0xFFFFA459)),
  miss('Miss', '✕', Color(0xFFFF7769)),
  blunder('Blunder', '??', Color(0xFFFA412D)),
  forced('Only move', '→', Color(0xFF96AF8B));

  final String label, symbol;
  final Color color;
  const MoveClass(this.label, this.symbol, this.color);
  bool get isBad => const [
        MoveClass.inaccuracy,
        MoveClass.mistake,
        MoveClass.miss,
        MoveClass.blunder,
      ].contains(this);
}

/// Only Great and Brilliant trigger the pill-to-circle move animation.
bool shouldCelebrateMove(MoveClass? c) =>
    c == MoveClass.great || c == MoveClass.brilliant;

/// Best is useful only after a move that was not already strong or theoretical.
bool shouldShowBest(MoveClass? c) =>
    c != null &&
    c != MoveClass.best &&
    c != MoveClass.brilliant &&
    c != MoveClass.great &&
    c != MoveClass.forced &&
    c != MoveClass.book;

String moveBadgeAsset(MoveClass grade) => 'assets/badges/${grade.name}.png';

double moveLoss(PlayedMove m, EngineResult before, EngineResult after) {
  final w = whiteToMove(m.fenBefore);
  return max(0, winPct(before.cp, w) - winPct(after.cp, w));
}

MoveClass classify(
  PlayedMove m,
  EngineResult before,
  EngineResult after,
  int ply, {
  double prevOpponentLoss = 0,
}) {
  final loss = moveLoss(m, before, after);
  final w = whiteToMove(m.fenBefore);
  final isBest = before.best.length >= 4 && m.uci == before.best;
  if (ch.Chess.fromFEN(m.fenBefore).moves().length == 1) {
    return MoveClass.forced;
  }
  // Book is assigned only by a verified opening sequence, never by move number.
  if (isBest) {
    final b = parseBoard(m.fenAfter);
    final moved = pieceValue[m.piece] ?? 0;
    final took = pieceValue[m.captured ?? ''] ?? 0;
    final sacrifice = moved >= 3 &&
        moved > took + 1 &&
        isAttackedBy(b, m.to, w ? 'b' : 'w') &&
        !isAttackedBy(b, m.to, w ? 'w' : 'b');
    if (sacrifice && winPct(after.cp, w) >= 50) return MoveClass.brilliant;
    if (prevOpponentLoss >= 10) return MoveClass.great;
    return MoveClass.best;
  }
  if (prevOpponentLoss >= 10 && loss >= 8) return MoveClass.miss;
  // A raw pawn swing in an already won/lost position is not necessarily a
  // blunder. Grade the change in practical winning chances consistently.
  if (loss < 1) return MoveClass.excellent;
  if (loss < 3) return MoveClass.good;
  if (loss < 8) return MoveClass.inaccuracy;
  if (loss < 18) return MoveClass.mistake;
  return MoveClass.blunder;
}

class MoveBadge extends StatelessWidget {
  final MoveClass grade;
  final double size;
  const MoveBadge(this.grade, {super.key, this.size = 24});
  @override
  Widget build(BuildContext context) => shouldCelebrateMove(grade)
      ? SizedBox(
          width: size,
          height: size,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: grade.color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Image.asset(
                'assets/badges/${grade.name}_glyph.png',
                width: size,
                height: size,
                filterQuality: FilterQuality.high,
              ),
            ],
          ),
        )
      : Image.asset(
          moveBadgeAsset(grade),
          width: size,
          height: size,
          filterQuality: FilterQuality.high,
        );
}

PlayedMove reverseMove(PlayedMove m) => PlayedMove(
      m.fenAfter,
      m.fenBefore,
      m.to,
      m.from,
      m.san,
      m.piece,
      null,
      null,
      false,
      false,
    );

PlayedMove? boardTransition(
  String beforeFen,
  String afterFen,
  PlayedMove? previous,
  PlayedMove? next,
) {
  if (previous != null &&
      previous.fenAfter == beforeFen &&
      previous.fenBefore == afterFen) {
    return reverseMove(previous);
  }
  if (next != null && next.fenBefore == beforeFen && next.fenAfter == afterFen)
    return next;
  return null;
}

// Short, established opening lines; unrecognised early moves are not labelled book.
const openingLines = [
  'e2e4 e7e5 f1c4 g8f6 d2d3 b8c6 g1f3',
  'e2e4 e7e5 f1c4 b8c6 d2d3 g8f6',
  'e2e4 e7e5 g1f3 g8f6 f3e5 d7d6 e5f3 f6e4',
  'e2e4 e7e5 g1f3 b8c6 d2d4 e5d4 f3d4',
  'e2e4 e7e5 g1f3 d7d6 d2d4',
  'e2e4 c7c5 b1c3 b8c6 g2g3',
  'e2e4 c7c5 g1f3 b8c6 d2d4 c5d4 f3d4',
  'e2e4 d7d5 e4d5 d8d5 b1c3',
  'e2e4 g8f6 e4e5 f6d5 d2d4',
  'e2e4 d7d6 d2d4 g8f6 b1c3 g7g6',
  'd2d4 d7d5 g1f3 g8f6 c1f4',
  'd2d4 d7d5 c2c4 c7c6 g1f3 g8f6',
  'd2d4 g8f6 c2c4 e7e6 b1c3 f8b4',
  'c2c4 e7e5 b1c3 g8f6 g1f3',
  'g1f3 d7d5 d2d4 g8f6',
  'e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6',
  'e2e4 e7e5 g1f3 b8c6 f1c4 g8f6',
  'e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6',
  'e2e4 e7e6 d2d4 d7d5 b1c3 g8f6',
  'e2e4 c7c6 d2d4 d7d5 b1c3 d5e4 c3e4',
  'd2d4 d7d5 c2c4 e7e6 b1c3 g8f6',
  'd2d4 g8f6 c2c4 g7g6 b1c3 f8g7',
];
bool isBookSequence(List<PlayedMove> moves) {
  if (moves.isEmpty || moves.first.fenBefore != startFen) return false;
  final sequence = moves.map((m) => m.uci).join(' ');
  return openingLines.any(
    (line) => line == sequence || line.startsWith('$sequence '),
  );
}

/// Only concrete forks and absolute pins, not routine attacks or centre control.
List<(String, String)> tacticalLines(PlayedMove m) {
  final board = parseBoard(m.fenAfter);
  final color = whiteToMove(m.fenBefore) ? 'w' : 'b';
  final targets = attacksFrom(board, m.to).where((s) {
    final p = board[s];
    return p != null &&
        p[0] != color &&
        (p[1] == 'k' || (pieceValue[p[1]] ?? 0) >= 3);
  }).toList();
  if (targets.length >= 2) return targets.map((s) => (m.to, s)).toList();
  if (!['b', 'r', 'q'].contains(m.piece)) return [];
  final directions = <(int, int)>[
    if (m.piece != 'r') ...[(1, 1), (1, -1), (-1, 1), (-1, -1)],
    if (m.piece != 'b') ...[(1, 0), (-1, 0), (0, 1), (0, -1)],
  ];
  for (final d in directions) {
    var f = fileOf(m.to) + d.$1, r = rankOf(m.to) + d.$2;
    String? pinned;
    while (f >= 0 && f < 8 && r >= 0 && r < 8) {
      final sq = sqName(f, r), p = board[sq];
      if (p != null) {
        if (p[0] == color) break;
        if (pinned == null) {
          if (p[1] == 'k') break;
          pinned = sq;
        } else {
          if (p[1] == 'k') return [(m.to, pinned), (pinned, sq)];
          break;
        }
      }
      f += d.$1;
      r += d.$2;
    }
  }
  return [];
}

double accuracyFromLoss(double loss) =>
    (103.1668 * exp(-0.04354 * loss) - 3.1669).clamp(0, 100).toDouble();

// ---------- Explanations ----------
List<String> sanLine(String fen, List<String> ucis, {int max = 6}) {
  final out = <String>[];
  var f = fen;
  for (final u in ucis.take(max)) {
    final m = applyUci(f, u);
    if (m == null) break;
    out.add(m.san);
    f = m.fenAfter;
  }
  return out;
}

String numberedLine(String fen, List<String> sans) {
  var moveNo = int.parse(fen.split(' ')[5]);
  var white = whiteToMove(fen);
  final b = StringBuffer();
  for (var i = 0; i < sans.length; i++) {
    if (white) b.write('$moveNo. ');
    if (!white && i == 0) b.write('$moveNo... ');
    b.write('${sans[i]} ');
    if (!white) moveNo++;
    white = !white;
  }
  return b.toString().trim();
}

String describeIdea(PlayedMove m) {
  final b = parseBoard(m.fenAfter);
  final me = m.fenBefore.split(' ')[1];
  final names = {
    'p': 'pawn',
    'n': 'knight',
    'b': 'bishop',
    'r': 'rook',
    'q': 'queen',
    'k': 'king',
  };
  final parts = <String>[];
  if (m.mate) return 'It delivers checkmate.';
  if (m.captured != null) parts.add('captures the ${names[m.captured]}');
  if (m.check) parts.add('gives check');
  final targets = attacksFrom(b, m.to)
      .where((s) => b[s] != null && b[s]![0] != me)
      .map((s) => names[b[s]![1]])
      .toSet();
  if (targets.isNotEmpty) parts.add('attacks the ${targets.join(' and ')}');
  final center = attacksFrom(
    b,
    m.to,
  ).where((s) => ['d4', 'e4', 'd5', 'e5'].contains(s)).toList();
  if (center.isNotEmpty || ['d4', 'e4', 'd5', 'e5'].contains(m.to))
    parts.add('fights for the centre');
  final defended = attacksFrom(
    b,
    m.to,
  ).where((s) => b[s] != null && b[s]![0] == me && b[s]![1] != 'k').toList();
  if (defended.isNotEmpty)
    parts.add(
      'defends the ${names[b[defended.first]![1]]} on ${defended.first}',
    );
  if (parts.isEmpty) return 'It improves the ${names[m.piece]}.';
  return 'It ${parts.join(', ')}.';
}

String coachLine(MoveClass c, String san) => switch (c) {
      MoveClass.brilliant => '$san is brilliant! A real sacrifice that works.',
      MoveClass.great => '$san is a great move — the only way to punish that.',
      MoveClass.best => '$san is the best move.',
      MoveClass.excellent => '$san is excellent.',
      MoveClass.good => '$san is a good move.',
      MoveClass.book => '$san is a book move.',
      MoveClass.inaccuracy => '$san is an inaccuracy.',
      MoveClass.mistake => '$san is a mistake.',
      MoveClass.miss => '$san misses a chance to punish your opponent.',
      MoveClass.blunder => '$san is a blunder.',
      MoveClass.forced => '$san is the only legal move.',
    };

/// Replay the actual best response to the played position. For a bad move,
/// never describe the mover's routine attacking idea as a justification.
class ContinuationEvidence {
  final List<PlayedMove> moves;
  final int materialLost;
  final bool opponentMates;
  const ContinuationEvidence(this.moves, this.materialLost, this.opponentMates);
}

ContinuationEvidence continuationEvidence(
    PlayedMove played, List<String> line) {
  final mover = whiteToMove(played.fenBefore) ? 'w' : 'b';
  var fen = played.fenAfter;
  final moves = <PlayedMove>[];
  var materialLoss = 0;
  for (final uci in line.take(8)) {
    final move = applyUci(fen, uci);
    if (move == null) break;
    moves.add(move);
    final ourTurn = (whiteToMove(fen) ? 'w' : 'b') == mover;
    materialLoss += (pieceValue[move.captured] ?? 0) * (ourTurn ? -1 : 1);
    if (move.promotion != null) {
      materialLoss +=
          ((pieceValue[move.promotion] ?? 1) - 1) * (ourTurn ? -1 : 1);
    }
    fen = move.fenAfter;
  }
  return ContinuationEvidence(
      moves,
      materialLoss,
      moves.any(
          (m) => m.mate && (whiteToMove(m.fenBefore) ? 'w' : 'b') != mover));
}

String explainConsequence(
  PlayedMove played,
  MoveClass grade,
  EngineResult after,
) {
  final evidence = continuationEvidence(played, after.line);
  final moves = evidence.moves;
  final materialLoss = evidence.materialLost;
  final sans = moves.map((m) => m.san).toList();
  final sequence = numberedLine(played.fenAfter, sans);
  if (!grade.isBad) {
    return '${describeIdea(played)}${sequence.isEmpty ? '' : ' Follow-up: $sequence.'}';
  }
  if (moves.isEmpty)
    return 'The refutation is unavailable; retry analysis to see the moves.';
  final reply = moves.first;
  String reason;
  if (evidence.opponentMates) {
    reason = 'It allows your opponent to force checkmate.';
  } else if (materialLoss > 0) {
    reason =
        'After ${reply.san}, your opponent wins material (${materialLoss == 1 ? 'a pawn' : '$materialLoss points net'} in this line).';
  } else if (reply.check) {
    reason =
        '${reply.san} gives your opponent a forcing check, taking away your planned follow-up.';
  } else {
    final threats = tacticalLines(reply);
    reason = threats.isNotEmpty
        ? '${reply.san} creates a ${threats.every((t) => t.$1 == reply.to) ? 'fork' : 'pin'} against your pieces.'
        : 'It allows ${reply.san}; the stronger reply is shown below, rather than assuming your opponent cooperates.';
  }
  return '$reason Line: $sequence.';
}

// ---------- Sounds (chess.com default sound pack) ----------
class Sfx {
  static final _players = List.generate(4, (_) => AudioPlayer());
  static var _i = 0;
  static Future<void> play(String name) async {
    try {
      final p = _players[_i++ % _players.length];
      await p.stop();
      await p.play(
        UrlSource(
          'https://images.chesscomfiles.com/chess-themes/sounds/_MP3_/default/$name.mp3',
        ),
      );
    } catch (_) {}
  }

  static void forMove(PlayedMove m, {bool opponent = false}) {
    if (m.mate) {
      play('game-end');
    } else if (m.check) {
      play('move-check');
    } else if (m.captured != null) {
      play('capture');
    } else if (m.san.startsWith('O-O')) {
      play('castle');
    } else if (m.promotion != null) {
      play('promote');
    } else {
      play(opponent ? 'move-opponent' : 'move-self');
    }
  }
}
