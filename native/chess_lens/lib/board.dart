import 'dart:math';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'core.dart';

class Arrow {
  final String from, to;
  final Color color;
  const Arrow(this.from, this.to, this.color);
  @override
  bool operator ==(Object o) => o is Arrow && o.from == from && o.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

class BadgeInfo {
  final String text;
  final Color color;
  const BadgeInfo(this.text, this.color);
}

/// Big pop-up label that flies into a square badge (great / brilliant / game end).
class FlyBadge {
  final String title, subtitle, symbol, square;
  final Color color;
  final int id;
  const FlyBadge(this.title, this.subtitle, this.symbol, this.square, this.color, this.id);
}

class ChessBoard extends StatefulWidget {
  final String fen;
  final PlayedMove? lastMove;
  final int moveKey; // change it to replay the move animation
  final List<Arrow> arrows;
  final Map<String, BadgeInfo> badges;
  final FlyBadge? fly;
  final bool flipped;
  final void Function(String from, String to)? onMove;
  const ChessBoard({
    super.key,
    required this.fen,
    this.lastMove,
    this.moveKey = 0,
    this.arrows = const [],
    this.badges = const {},
    this.fly,
    this.flipped = false,
    this.onMove,
  });
  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> with TickerProviderStateMixin {
  late final move = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final check = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
  late final fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  String? selected;
  List<String> targets = [];
  final marks = <String>{};
  final userArrows = <Arrow>[];
  String? rightStart;
  String? dragFrom;
  Offset? dragPos;

  @override
  void initState() {
    super.initState();
    move.value = 1;
    fly.value = 1;
  }

  @override
  void didUpdateWidget(ChessBoard old) {
    super.didUpdateWidget(old);
    if (old.moveKey != widget.moveKey || old.fen != widget.fen) {
      selected = null;
      targets = [];
      marks.clear();
      userArrows.clear();
      if (widget.lastMove != null && widget.lastMove!.fenAfter == widget.fen) move.forward(from: 0);
    }
    if (widget.fly != null && widget.fly!.id != old.fly?.id) fly.forward(from: 0);
  }

  @override
  void dispose() {
    move.dispose();
    check.dispose();
    fly.dispose();
    super.dispose();
  }

  Offset sqOrigin(String sq, double s) {
    final f = fileOf(sq), r = rankOf(sq);
    final x = widget.flipped ? 7 - f : f;
    final y = widget.flipped ? r : 7 - r;
    return Offset(x * s, y * s);
  }

  String? sqAt(Offset p, double s) {
    var x = (p.dx / s).floor(), y = (p.dy / s).floor();
    if (x < 0 || x > 7 || y < 0 || y > 7) return null;
    final f = widget.flipped ? 7 - x : x;
    final r = widget.flipped ? y : 7 - y;
    return sqName(f, r);
  }

  void tap(String sq) {
    final board = parseBoard(widget.fen);
    final turn = widget.fen.split(' ')[1];
    if (marks.isNotEmpty || userArrows.isNotEmpty) {
      setState(() {
        marks.clear();
        userArrows.clear();
      });
    }
    if (widget.onMove == null) return;
    if (selected != null && targets.contains(sq)) {
      final from = selected!;
      setState(() {
        selected = null;
        targets = [];
      });
      widget.onMove!(from, sq);
      return;
    }
    final p = board[sq];
    setState(() {
      if (p != null && p[0] == turn && selected != sq) {
        selected = sq;
        targets = legalTargets(widget.fen, sq);
      } else {
        selected = null;
        targets = [];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, c) {
        final size = c.maxWidth;
        final s = size / 8;
        final board = parseBoard(widget.fen);
        final lm = widget.lastMove != null && widget.lastMove!.fenAfter == widget.fen ? widget.lastMove : null;
        final toMove = widget.fen.split(' ')[1];
        final inCheck = lm?.check == true || _inCheck();
        final checkSq = inCheck ? kingSquare(widget.fen, toMove) : null;

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            final sq = sqAt(e.localPosition, s);
            if (sq == null) return;
            if (e.buttons & kSecondaryMouseButton != 0) {
              rightStart = sq;
            } else {
              final p = board[sq];
              if (widget.onMove != null && p != null && p[0] == toMove) {
                dragFrom = sq;
              }
              tap(sq);
            }
          },
          onPointerMove: (e) {
            if (dragFrom != null && selected == dragFrom) setState(() => dragPos = e.localPosition);
          },
          onPointerUp: (e) {
            final sq = sqAt(e.localPosition, s);
            if (rightStart != null) {
              final a = rightStart!;
              rightStart = null;
              if (sq == null) return;
              setState(() {
                if (sq == a) {
                  marks.contains(sq) ? marks.remove(sq) : marks.add(sq);
                } else {
                  final ar = Arrow(a, sq, const Color(0xCCFFAA00));
                  userArrows.contains(ar) ? userArrows.remove(ar) : userArrows.add(ar);
                }
              });
              return;
            }
            if (dragFrom != null && dragPos != null && sq != null && sq != dragFrom && targets.contains(sq)) {
              tap(sq);
            }
            setState(() {
              dragFrom = null;
              dragPos = null;
            });
          },
          child: AnimatedBuilder(
            animation: Listenable.merge([move, check, fly]),
            builder: (context, _) {
              final t = move.value;
              final travel = Curves.easeOutCubic.transform((t / 0.45).clamp(0, 1));
              final children = <Widget>[
                CustomPaint(
                  size: Size(size, size),
                  painter: _SquaresPainter(this, s, lm, checkSq, check.value),
                ),
              ];
              // trail
              if (lm != null && t < 0.75) {
                children.add(CustomPaint(
                  size: Size(size, size),
                  painter: _TrailPainter(sqOrigin(lm.from, s), sqOrigin(lm.to, s), s, travel,
                      1 - (t / 0.75), lm.fenBefore.split(' ')[1] == 'w'),
                ));
              }
              // captured piece: grows + fades
              if (lm?.captured != null && t > 0.35 && t < 0.9) {
                final k = ((t - 0.35) / 0.55).clamp(0.0, 1.0);
                final o = sqOrigin(lm!.to, s);
                final col = lm.fenBefore.split(' ')[1] == 'w' ? 'b' : 'w';
                children.add(Positioned(
                  left: o.dx,
                  top: o.dy,
                  width: s,
                  height: s,
                  child: Opacity(
                    opacity: 1 - k,
                    child: Transform.scale(scale: 1 + k * 0.7, child: _piece('$col${lm.captured}')),
                  ),
                ));
              }
              for (final e in board.entries) {
                var o = sqOrigin(e.key, s);
                var angle = 0.0;
                if (lm != null && e.key == lm.to) {
                  o = Offset.lerp(sqOrigin(lm.from, s), o, travel)!;
                  if (t > 0.45) {
                    final w = (t - 0.45) / 0.55;
                    angle = sin(w * pi * 2) * 0.16 * (1 - w);
                  }
                }
                if (e.key == checkSq) {
                  final v = check.value;
                  if (v < 0.4) angle = sin(v * 70) * 0.14 * (1 - v / 0.4);
                }
                if (dragPos != null && e.key == dragFrom) {
                  o = dragPos! - Offset(s / 2, s / 2);
                }
                children.add(Positioned(
                  left: o.dx,
                  top: o.dy,
                  width: s,
                  height: s,
                  child: Transform.rotate(angle: angle, child: _piece(e.value)),
                ));
              }
              // legal targets
              for (final tq in targets) {
                final o = sqOrigin(tq, s);
                final capture = board[tq] != null;
                children.add(Positioned(
                  left: o.dx,
                  top: o.dy,
                  width: s,
                  height: s,
                  child: IgnorePointer(
                    child: Center(
                      child: capture
                          ? Container(
                              width: s * 0.94,
                              height: s * 0.94,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.black.withOpacity(0.16), width: s * 0.09),
                              ),
                            )
                          : Container(
                              width: s * 0.33,
                              height: s * 0.33,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withOpacity(0.16)),
                            ),
                    ),
                  ),
                ));
              }
              children.add(IgnorePointer(
                child: CustomPaint(
                  size: Size(size, size),
                  painter: _ArrowPainter(this, s, [...widget.arrows, ...userArrows]),
                ),
              ));
              // badges
              final flying = widget.fly != null && fly.isAnimating;
              widget.badges.forEach((sq, b) {
                if (flying && sq == widget.fly!.square) return;
                if (lm != null && sq == lm.to && t < 0.5) return;
                final o = sqOrigin(sq, s);
                children.add(Positioned(
                  left: o.dx + s * 0.62,
                  top: o.dy - s * 0.14,
                  child: _Badge(b, s * 0.48),
                ));
              });
              if (flying) children.add(_flyOverlay(size, s));
              return Stack(clipBehavior: Clip.none, children: children);
            },
          ),
        );
      }),
    );
  }

  bool _inCheck() {
    final b = parseBoard(widget.fen);
    final c = widget.fen.split(' ')[1];
    final k = kingSquare(widget.fen, c);
    return k != null && isAttackedBy(b, k, c == 'w' ? 'b' : 'w');
  }

  Widget _flyOverlay(double size, double s) {
    final f = widget.fly!;
    final t = fly.value;
    final target = sqOrigin(f.square, s) + Offset(s * 0.86, s * 0.1);
    final center = Offset(size / 2, size / 2);
    double scale;
    Offset pos;
    if (t < 0.25) {
      scale = Curves.elasticOut.transform(t / 0.25);
      pos = center;
    } else if (t < 0.6) {
      scale = 1;
      pos = center;
    } else {
      final k = Curves.easeInCubic.transform((t - 0.6) / 0.4);
      scale = 1 - k * 0.8;
      pos = Offset.lerp(center, target, k)!;
    }
    final showText = t < 0.7;
    return Positioned(
      left: pos.dx - 110,
      top: pos.dy - 70,
      width: 220,
      height: 140,
      child: IgnorePointer(
        child: Transform.scale(
          scale: scale,
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: showText ? 22 : 0, vertical: showText ? 14 : 0),
              width: showText ? null : 60,
              height: showText ? null : 60,
              decoration: BoxDecoration(
                color: f.color,
                borderRadius: BorderRadius.circular(showText ? 18 : 30),
                boxShadow: [BoxShadow(color: f.color.withOpacity(0.6), blurRadius: 30)],
              ),
              child: showText
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(f.symbol, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
                      Text(f.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                      if (f.subtitle.isNotEmpty)
                        Text(f.subtitle, style: const TextStyle(fontSize: 13, color: Colors.white70)),
                    ])
                  : Center(
                      child: Text(f.symbol,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white))),
            ),
          ),
        ),
      ),
    );
  }

  Widget _piece(String code) => Image.network(pieceUrl(code), webHtmlElementStrategy: WebHtmlElementStrategy.fallback, filterQuality: FilterQuality.medium, gaplessPlayback: true);
}

class _Badge extends StatelessWidget {
  final BadgeInfo b;
  final double d;
  const _Badge(this.b, this.d);
  @override
  Widget build(BuildContext context) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          color: b.color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2))],
        ),
        alignment: Alignment.center,
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Text(b.text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          ),
        ),
      );
}

class _SquaresPainter extends CustomPainter {
  final _ChessBoardState st;
  final double s;
  final PlayedMove? lm;
  final String? checkSq;
  final double checkT;
  _SquaresPainter(this.st, this.s, this.lm, this.checkSq, this.checkT);
  @override
  void paint(Canvas c, Size size) {
    for (var f = 0; f < 8; f++) {
      for (var r = 0; r < 8; r++) {
        final sq = sqName(f, r);
        final o = st.sqOrigin(sq, s);
        final rect = o & Size(s, s);
        final light = (f + r) % 2 == 1;
        c.drawRect(rect, Paint()..color = light ? kLight : kDark);
        if (lm != null && (sq == lm!.from || sq == lm!.to) || sq == st.selected) {
          c.drawRect(rect, Paint()..color = const Color(0x80FFFF33));
        }
        if (st.marks.contains(sq)) c.drawRect(rect, Paint()..color = const Color(0xCCEB6150));
        if (sq == checkSq) {
          final pulse = (sin(checkT * pi * 2) + 1) / 2;
          c.drawRect(
            rect,
            Paint()
              ..shader = RadialGradient(colors: [
                Color.fromRGBO(255, 30, 30, 0.35 + 0.55 * pulse),
                Color.fromRGBO(255, 30, 30, 0.0),
              ]).createShader(rect),
          );
        }
        // coordinates
        final y = st.widget.flipped ? r : 7 - r;
        final x = st.widget.flipped ? 7 - f : f;
        final tc = light ? kDark : kLight;
        if (x == 0) _text(c, '${r + 1}', o + Offset(s * 0.05, s * 0.03), tc);
        if (y == 7) _text(c, 'abcdefgh'[f], o + Offset(s * 0.82, s * 0.72), tc);
      }
    }
  }

  void _text(Canvas c, String t, Offset o, Color col) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: col, fontSize: s * 0.2, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _TrailPainter extends CustomPainter {
  final Offset a, b;
  final double s, progress, fade;
  final bool white;
  _TrailPainter(this.a, this.b, this.s, this.progress, this.fade, this.white);
  @override
  void paint(Canvas c, Size size) {
    final start = a + Offset(s / 2, s / 2);
    final end = Offset.lerp(start, b + Offset(s / 2, s / 2), progress)!;
    final tail = Offset.lerp(start, end, (progress * 0.6).clamp(0, 1))!;
    final col = white ? Colors.white : Colors.black;
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.3
      ..shader = LinearGradient(colors: [col.withOpacity(0), col.withOpacity(0.45 * fade)])
          .createShader(Rect.fromPoints(tail, end));
    if ((end - tail).distance > 1) c.drawLine(tail, end, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class _ArrowPainter extends CustomPainter {
  final _ChessBoardState st;
  final double s;
  final List<Arrow> arrows;
  _ArrowPainter(this.st, this.s, this.arrows);
  @override
  void paint(Canvas c, Size size) {
    for (final a in arrows) {
      final from = st.sqOrigin(a.from, s) + Offset(s / 2, s / 2);
      final to = st.sqOrigin(a.to, s) + Offset(s / 2, s / 2);
      final df = (fileOf(a.to) - fileOf(a.from)).abs(), dr = (rankOf(a.to) - rankOf(a.from)).abs();
      final pts = <Offset>[from];
      if ((df == 1 && dr == 2) || (df == 2 && dr == 1)) {
        // knight: L-shaped arrow, long leg first
        final corner = (to - from).dx.abs() > (to - from).dy.abs() ? Offset(to.dx, from.dy) : Offset(from.dx, to.dy);
        pts.add(corner);
      }
      pts.add(to);
      final paint = Paint()
        ..color = a.color
        ..strokeWidth = s * 0.18
        ..strokeCap = StrokeCap.butt
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.miter;
      final last = pts[pts.length - 2];
      final dir = (to - last) / (to - last).distance;
      final headLen = s * 0.42;
      final shaftEnd = to - dir * headLen;
      final start = pts.length == 2 ? from + dir * s * 0.3 : from + ((pts[1] - from) / (pts[1] - from).distance) * s * 0.3;
      final path = Path()..moveTo(start.dx, start.dy);
      for (var i = 1; i < pts.length - 1; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      path.lineTo(shaftEnd.dx, shaftEnd.dy);
      c.drawPath(path, paint);
      final normal = Offset(-dir.dy, dir.dx);
      final head = Path()
        ..moveTo(to.dx - dir.dx * s * 0.05, to.dy - dir.dy * s * 0.05)
        ..lineTo(shaftEnd.dx + normal.dx * s * 0.22, shaftEnd.dy + normal.dy * s * 0.22)
        ..lineTo(shaftEnd.dx - normal.dx * s * 0.22, shaftEnd.dy - normal.dy * s * 0.22)
        ..close();
      c.drawPath(head, Paint()..color = a.color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
