import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:chess/chess.dart' as ch;
import 'package:audioplayers/audioplayers.dart';

// ---------- Theme colours (chess.com "green" board) ----------
const kLight = Color(0xFFEEEED2);
const kDark = Color(0xFF769656);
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
  const diag = [[1, 1], [1, -1], [-1, 1], [-1, -1]];
  const orth = [[1, 0], [-1, 0], [0, 1], [0, -1]];
  switch (t) {
    case 'p':
      add(-1, white ? 1 : -1);
      add(1, white ? 1 : -1);
    case 'n':
      for (final d in [[1, 2], [2, 1], [-1, 2], [-2, 1], [1, -2], [2, -1], [-1, -2], [-2, -1]]) {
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
    if (e.value[0] == color && attacksFrom(b, e.key).contains(target)) return true;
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
  PlayedMove(this.fenBefore, this.fenAfter, this.from, this.to, this.san, this.piece,
      this.captured, this.promotion, this.check, this.mate);
  String get uci => '$from$to${promotion ?? ''}';
}

PlayedMove? applyMove(String fen, dynamic move) {
  final g = ch.Chess.fromFEN(fen);
  if (!g.move(move)) return null;
  final h = g.getHistory({'verbose': true});
  final m = h.last as Map;
  return PlayedMove(
    fen, g.fen, m['from'] as String, m['to'] as String, m['san'] as String,
    m['piece'].toString(), m['captured']?.toString(), m['promotion']?.toString(),
    g.in_check, g.in_checkmate,
  );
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
      .toList();
}

const startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Parses a PGN (chess.com or lichess) into moves.
List<PlayedMove> parsePgn(String pgn) {
  var fen = startFen;
  final fenTag = RegExp(r'\[FEN "([^"]+)"\]').firstMatch(pgn);
  if (fenTag != null) fen = fenTag.group(1)!;
  var body = pgn.split('\n').where((l) => !l.trim().startsWith('[')).join(' ');
  body = body.replaceAll(RegExp(r'\{[^}]*\}'), ' ').replaceAll(RegExp(r'\([^)]*\)'), ' ');
  body = body.replaceAll(RegExp(r'\$\d+'), ' ').replaceAll(RegExp(r'\d+\.(\.\.)?'), ' ');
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
    if (mate != null) return mate! > 0 ? 'M${mate!.abs()}' : '-M${mate!.abs()}';
    return cp >= 0 ? '+${cp.toStringAsFixed(2)}' : cp.toStringAsFixed(2);
  }
}

final _cache = <String, EngineResult>{};

Future<EngineResult> evaluate(String fen, {int depth = 14}) async {
  final cached = _cache[fen];
  if (cached != null) return cached;
  final g = ch.Chess.fromFEN(fen);
  if (g.in_checkmate) return EngineResult(whiteToMove(fen) ? -100 : 100, 0, '', []);
  if (g.in_draw || g.in_stalemate) return EngineResult(0, null, '', []);
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final r = await http
          .get(Uri.parse(
              'https://stockfish.online/api/s/v2.php?fen=${Uri.encodeComponent(fen)}&depth=$depth'))
          .timeout(const Duration(seconds: 20));
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      if (j['success'] != true) throw Exception('engine');
      final bm = (j['bestmove'] ?? '').toString().split(' ');
      final line = (j['continuation'] ?? '').toString().split(' ').where((s) => s.isNotEmpty).toList();
      final mate = j['mate'] == null ? null : int.tryParse('${j['mate']}');
      var cp = (j['evaluation'] is num) ? (j['evaluation'] as num).toDouble() : 0.0;
      if (mate != null) cp = mate > 0 ? 100 : -100;
      final res = EngineResult(cp, mate, bm.length > 1 ? bm[1] : (line.isEmpty ? '' : line.first), line);
      _cache[fen] = res;
      return res;
    } catch (_) {
      await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
    }
  }
  return EngineResult(0, null, '', []);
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
  excellent('Excellent', '✓', Color(0xFF96BC4B)),
  good('Good', '✓', Color(0xFF96AF8B)),
  book('Book', '≡', Color(0xFFA88865)),
  inaccuracy('Inaccuracy', '?!', Color(0xFFF7C631)),
  mistake('Mistake', '?', Color(0xFFFFA459)),
  miss('Miss', '✕', Color(0xFFFF7769)),
  blunder('Blunder', '??', Color(0xFFFA412D));

  final String label, symbol;
  final Color color;
  const MoveClass(this.label, this.symbol, this.color);
  bool get isBad => index >= MoveClass.inaccuracy.index;
}

double moveLoss(PlayedMove m, EngineResult before, EngineResult after) {
  final w = whiteToMove(m.fenBefore);
  return max(0, winPct(before.cp, w) - winPct(after.cp, w));
}

MoveClass classify(PlayedMove m, EngineResult before, EngineResult after, int ply,
    {double prevOpponentLoss = 0}) {
  final loss = moveLoss(m, before, after);
  final w = whiteToMove(m.fenBefore);
  final isBest = before.best.isNotEmpty && m.uci.startsWith(before.best.substring(0, 4));
  if (ply < 10 && loss < 3) return MoveClass.book;
  if (isBest) {
    final b = parseBoard(m.fenAfter);
    final moved = pieceValue[m.piece] ?? 0;
    final took = pieceValue[m.captured ?? ''] ?? 0;
    final sacrifice = moved >= 3 && moved > took + 1 && isAttackedBy(b, m.to, w ? 'b' : 'w');
    if (sacrifice && winPct(after.cp, w) >= 50) return MoveClass.brilliant;
    if (prevOpponentLoss >= 10) return MoveClass.great;
    return MoveClass.best;
  }
  if (prevOpponentLoss >= 10 && loss >= 8) return MoveClass.miss;
  if (loss < 2) return MoveClass.excellent;
  if (loss < 5) return MoveClass.good;
  if (loss < 10) return MoveClass.inaccuracy;
  if (loss < 20) return MoveClass.mistake;
  return MoveClass.blunder;
}

double accuracyFromLoss(double loss) => (103.1668 * exp(-0.04354 * loss) - 3.1669).clamp(0, 100).toDouble();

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
  final names = {'p': 'pawn', 'n': 'knight', 'b': 'bishop', 'r': 'rook', 'q': 'queen', 'k': 'king'};
  final parts = <String>[];
  if (m.mate) return 'It delivers checkmate.';
  if (m.captured != null) parts.add('captures the ${names[m.captured]}');
  if (m.check) parts.add('gives check');
  final targets = attacksFrom(b, m.to).where((s) => b[s] != null && b[s]![0] != me).map((s) => names[b[s]![1]]).toSet();
  if (targets.isNotEmpty) parts.add('attacks the ${targets.join(' and ')}');
  final center = attacksFrom(b, m.to).where((s) => ['d4', 'e4', 'd5', 'e5'].contains(s)).toList();
  if (center.isNotEmpty || ['d4', 'e4', 'd5', 'e5'].contains(m.to)) parts.add('fights for the centre');
  final defended = attacksFrom(b, m.to).where((s) => b[s] != null && b[s]![0] == me && b[s]![1] != 'k').toList();
  if (defended.isNotEmpty) parts.add('defends the ${names[b[defended.first]![1]]} on ${defended.first}');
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
    };

// ---------- Sounds (chess.com default sound pack) ----------
class Sfx {
  static final _players = List.generate(4, (_) => AudioPlayer());
  static var _i = 0;
  static Future<void> play(String name) async {
    try {
      final p = _players[_i++ % _players.length];
      await p.stop();
      await p.play(UrlSource('https://images.chesscomfiles.com/chess-themes/sounds/_MP3_/default/$name.mp3'));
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
