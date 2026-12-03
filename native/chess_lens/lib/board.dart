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
  final MoveClass? grade;
  final String? asset;
  final Color? squareColor;
  const BadgeInfo(
    this.text,
    this.color, [
    this.grade,
    this.asset,
    this.squareColor,
  ]);
}

/// Big pop-up label that flies into a square badge (great / brilliant / game end).
/// The exact same asset is used for the centre symbol and the final badge.
class FlyBadge {
  final String title, subtitle, asset, square;
  final Color color;
  final int id;
  const FlyBadge(
    this.title,
    this.subtitle,
    this.asset,
    this.square,
    this.color,
    this.id,
  );
}

class ChessBoard extends StatefulWidget {
  final String fen;
  final PlayedMove? lastMove;
  final int moveKey; // change it to replay the move animation
  final List<Arrow> arrows;
  final Map<String, BadgeInfo> badges;
  final List<FlyBadge>? fly;
  final bool flipped;
  final Color? highlightColor;
  final String? hintSquare;
  final void Function(String from, String to, String? promotion)? onMove;
  const ChessBoard({
    super.key,
    required this.fen,
    this.lastMove,
    this.moveKey = 0,
    this.arrows = const [],
    this.badges = const {},
    this.fly,
    this.flipped = false,
    this.highlightColor,
    this.hintSquare,
    this.onMove,
  });
  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> with TickerProviderStateMixin {
  late final move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final check = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();
  late final fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final illegal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  String? selected;
  List<String> targets = [];
  final marks = <String>{};
  final userArrows = <Arrow>[];
  String? rightStart;
  String? dragFrom;
  Offset? dragPos;
  Offset? dragStart;
  double dragAngle = 0;
  String? hovered;
  bool skipNextAnimation = false;
  bool deselectOnRelease = false;
  String? illegalSquare;
  PlayedMove? transition;

  @override
  void initState() {
    super.initState();
    move.value = 1;
    fly.value = 1;
    illegal.value = 1;
  }

  @override
  void didUpdateWidget(ChessBoard old) {
    super.didUpdateWidget(old);
    if (old.moveKey != widget.moveKey || old.fen != widget.fen) {
      selected = null;
      targets = [];
      marks.clear();
      userArrows.clear();
      transition = boardTransition(
        old.fen,
        widget.fen,
        old.lastMove,
        widget.lastMove,
      );
      if (!skipNextAnimation && transition != null) {
        move.forward(from: 0);
      } else {
        move.value = 1;
      }
      skipNextAnimation = false;
    }
    final id = widget.fly?.firstOrNull?.id;
    if (id != null && id != old.fly?.firstOrNull?.id) fly.forward(from: 0);
  }

  @override
  void dispose() {
    move.dispose();
    check.dispose();
    fly.dispose();
    illegal.dispose();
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
      _commitMove(from, sq);
      return;
    }
    final p = board[sq];
    if (selected != null && selected != sq && p?[0] != turn) {
      _flashIllegal(selected!);
    }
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

  Future<void> _commitMove(String from, String to) async {
    String? promotion;
    if (isPromotionMove(widget.fen, from, to)) {
      final color = parseBoard(widget.fen)[from]?[0] ?? 'w';
      promotion = await _choosePromotion(color);
      if (promotion == null) return;
    }
    widget.onMove?.call(from, to, promotion);
  }

  Future<String?> _choosePromotion(String color) => showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: kPanel,
      title: const Text(
        'Choose your promotion',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final piece in ['q', 'r', 'b', 'n'])
            Padding(
              padding: const EdgeInsets.all(4),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => Navigator.pop(ctx, piece),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: kPanel2,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Image.network(pieceUrl('$color$piece')),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  void _flashIllegal(String square) {
    Sfx.play('illegal');
    setState(() => illegalSquare = square);
    illegal.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, c) {
          final size = c.maxWidth;
          final s = size / 8;
          final board = parseBoard(widget.fen);
          final lm = transition;
          final highlighted =
              widget.lastMove != null && widget.lastMove!.fenAfter == widget.fen
              ? widget.lastMove
              : null;
          final toMove = widget.fen.split(' ')[1];
          final inCheck = _inCheck();
          final checkSq = inCheck ? kingSquare(widget.fen, toMove) : null;

          return MouseRegion(
            cursor: dragFrom != null
                ? SystemMouseCursors.grabbing
                : widget.onMove != null && board[hovered]?[0] == toMove
                ? SystemMouseCursors.grab
                : SystemMouseCursors.basic,
            onHover: (e) {
              final sq = sqAt(e.localPosition, s);
              if (hovered != sq) setState(() => hovered = sq);
            },
            onExit: (_) => setState(() => hovered = null),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                final sq = sqAt(e.localPosition, s);
                if (sq == null) return;
                if (e.buttons & kSecondaryMouseButton != 0) {
                  rightStart = sq;
                } else {
                  final p = board[sq];
                  if (widget.onMove != null && p != null && p[0] == toMove) {
                    deselectOnRelease = selected == sq;
                    dragFrom = sq;
                    dragStart = e.localPosition;
                    if (!deselectOnRelease) {
                      setState(() {
                        selected = sq;
                        targets = legalTargets(widget.fen, sq);
                      });
                    }
                  } else {
                    tap(sq);
                  }
                }
              },
              onPointerMove: (e) {
                if (dragFrom != null &&
                    selected == dragFrom &&
                    (e.localPosition - (dragStart ?? e.localPosition))
                            .distance >
                        3) {
                  setState(() {
                    final dx =
                        e.localPosition.dx -
                        (dragPos ?? dragStart ?? e.localPosition).dx;
                    dragAngle = (dragAngle * 0.35 + dx * 0.035).clamp(
                      -0.38,
                      0.38,
                    );
                    dragPos = e.localPosition;
                  });
                }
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
                      userArrows.contains(ar)
                          ? userArrows.remove(ar)
                          : userArrows.add(ar);
                    }
                  });
                  return;
                }
                if (dragFrom != null &&
                    dragPos != null &&
                    sq != null &&
                    sq != dragFrom &&
                    targets.contains(sq)) {
                  skipNextAnimation = true;
                  tap(sq);
                } else if (dragFrom != null &&
                    dragPos != null &&
                    sq != null &&
                    sq != dragFrom) {
                  _flashIllegal(dragFrom!);
                } else if (dragFrom != null &&
                    dragPos == null &&
                    deselectOnRelease) {
                  setState(() {
                    selected = null;
                    targets = [];
                  });
                }
                setState(() {
                  dragFrom = null;
                  dragPos = null;
                  dragStart = null;
                  dragAngle = 0;
                  deselectOnRelease = false;
                });
              },
              onPointerCancel: (_) => setState(() {
                dragFrom = null;
                dragPos = null;
                dragStart = null;
                dragAngle = 0;
                deselectOnRelease = false;
              }),
              child: AnimatedBuilder(
                animation: Listenable.merge([move, check, fly, illegal]),
                builder: (context, _) {
                  final t = move.value;
                  final travel = Curves.easeOutCubic.transform(
                    (t / 0.45).clamp(0, 1),
                  );
                  final children = <Widget>[
                    CustomPaint(
                      size: Size(size, size),
                      painter: _SquaresPainter(
                        this,
                        s,
                        highlighted,
                        checkSq,
                        check.value,
                      ),
                    ),
                  ];
                  // captured piece: grows + fades
                  if (lm?.captured != null && t > 0.35 && t < 0.9) {
                    final k = ((t - 0.35) / 0.55).clamp(0.0, 1.0);
                    final o = sqOrigin(lm!.to, s);
                    final col = lm.fenBefore.split(' ')[1] == 'w' ? 'b' : 'w';
                    children.add(
                      Positioned(
                        left: o.dx,
                        top: o.dy,
                        width: s,
                        height: s,
                        child: Opacity(
                          opacity: 1 - k,
                          child: Transform.scale(
                            scale: 1 + k * 0.7,
                            child: _piece('$col${lm.captured}'),
                          ),
                        ),
                      ),
                    );
                  }
                  for (final e in board.entries) {
                    if (dragPos != null && e.key == dragFrom) continue;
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
                    // Castling also moves the rook, including when stepping backward.
                    if (lm != null &&
                        lm.san.startsWith('O-O') &&
                        e.value[1] == 'r') {
                      final rank = lm.from[1];
                      final kingSide =
                          lm.san == 'O-O' || lm.san.startsWith('O-O+');
                      final rookHome = '${kingSide ? 'h' : 'a'}$rank';
                      final rookCastle = '${kingSide ? 'f' : 'd'}$rank';
                      final backwards = fileOf(lm.from) != 4;
                      final dest = backwards ? rookHome : rookCastle;
                      final start = backwards ? rookCastle : rookHome;
                      if (e.key == dest)
                        o = Offset.lerp(sqOrigin(start, s), o, travel)!;
                    }
                    children.add(
                      Positioned(
                        left: o.dx,
                        top: o.dy,
                        width: s,
                        height: s,
                        child: IgnorePointer(
                          child: Transform.rotate(
                            angle: angle,
                            child: _piece(e.value),
                          ),
                        ),
                      ),
                    );
                  }
                  // legal targets
                  for (final tq in targets) {
                    final o = sqOrigin(tq, s);
                    final capture = board[tq] != null;
                    children.add(
                      Positioned(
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
                                      border: Border.all(
                                        color: Colors.black.withOpacity(0.16),
                                        width: s * 0.09,
                                      ),
                                    ),
                                  )
                                : Container(
                                    width: s * 0.33,
                                    height: s * 0.33,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withOpacity(0.16),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    );
                  }
                  final flying = widget.fly != null && fly.isAnimating;
                  final flySquares = {
                    for (final f in widget.fly ?? <FlyBadge>[]) f.square,
                  };
                  // End-state colour sits above the king, not just under it.
                  widget.badges.forEach((sq, b) {
                    if (b.squareColor == null ||
                        (flying && flySquares.contains(sq)))
                      return;
                    final o = sqOrigin(sq, s);
                    children.add(
                      Positioned(
                        left: o.dx,
                        top: o.dy,
                        width: s,
                        height: s,
                        child: IgnorePointer(
                          child: Container(
                            color: b.squareColor!.withValues(alpha: 0.62),
                          ),
                        ),
                      ),
                    );
                  });
                  children.add(
                    IgnorePointer(
                      child: CustomPaint(
                        size: Size(size, size),
                        painter: _ArrowPainter(this, s, [
                          ...widget.arrows,
                          ...userArrows,
                        ]),
                      ),
                    ),
                  );
                  // badges
                  widget.badges.forEach((sq, b) {
                    if (flying && flySquares.contains(sq)) return;
                    if (lm != null && sq == lm.to && t < 0.5) return;
                    final o = sqOrigin(sq, s);
                    children.add(
                      Positioned(
                        left: o.dx + s * 0.64,
                        top: o.dy - s * 0.16,
                        child: _Badge(b, s * 0.48),
                      ),
                    );
                  });
                  if (flying)
                    for (final f in widget.fly!)
                      children.add(_flyOverlay(f, s));
                  final dragged = board[dragFrom];
                  final pointer = dragPos;
                  if (dragged != null && pointer != null) {
                    children.add(
                      Positioned(
                        left: pointer.dx - s / 2,
                        top: pointer.dy - s / 2,
                        width: s,
                        height: s,
                        child: IgnorePointer(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(end: dragAngle),
                            duration: const Duration(milliseconds: 90),
                            builder: (_, angle, child) =>
                                Transform.rotate(angle: angle, child: child),
                            child: _piece(dragged),
                          ),
                        ),
                      ),
                    );
                  }
                  return Stack(clipBehavior: Clip.none, children: children);
                },
              ),
            ),
          );
        },
      ),
    );
  }

  bool _inCheck() {
    final b = parseBoard(widget.fen);
    final c = widget.fen.split(' ')[1];
    final k = kingSquare(widget.fen, c);
    return k != null && isAttackedBy(b, k, c == 'w' ? 'b' : 'w');
  }

  /// The official symbol starts on a tinted square and travels into the exact
  /// same corner badge. The pill is measured from its bold title, then morphs
  /// into that badge without swapping to a different graphic.
  Widget _flyOverlay(FlyBadge f, double s) {
    final t = fly.value;
    final k = Curves.easeInOutCubic.transform(
      ((t - 0.48) / 0.52).clamp(0.0, 1.0),
    );
    final o = sqOrigin(f.square, s);
    final d = s * 0.48;
    final target = o + Offset(s * 0.88, s * 0.08);
    final glyph = f.title == 'Great' || f.title == 'Brilliant';
    final image = glyph
        ? 'assets/badges/${f.title.toLowerCase()}_glyph.png'
        : f.asset;
    final fontSize = (s * 0.24).clamp(16.0, 22.0);
    final textStyle = TextStyle(
      color: f.color,
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
    );
    final measure = TextPainter(
      text: TextSpan(text: f.title, style: textStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final pillW = measure.width + s * 0.42;
    final pillH = max(d, fontSize + s * 0.22);
    final width = pillW + (d - pillW) * k;
    final height = pillH + (d - pillH) * k;
    final pop = Curves.elasticOut.transform((t / 0.34).clamp(0.0, 1.0));
    final symbolSize = s * 0.92 + (d - s * 0.92) * k;
    final symbolCenter = Offset.lerp(o + Offset(s / 2, s / 2), target, k)!;
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: o.dx,
              top: o.dy,
              width: s,
              height: s,
              child: Container(
                color: f.color.withValues(alpha: 0.74 - 0.12 * k),
              ),
            ),
            Positioned(
              left: target.dx - width / 2,
              top: target.dy - height / 2,
              width: width,
              height: height,
              child: Opacity(
                opacity: ((t - 0.12) / 0.12).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.72 + 0.28 * pop,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Color.lerp(Colors.white, f.color, k),
                      borderRadius: BorderRadius.circular(height / 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Opacity(
                      opacity: (1 - k / 0.45).clamp(0.0, 1.0),
                      child: Text(
                        f.title,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: textStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: symbolCenter.dx - symbolSize / 2,
              top: symbolCenter.dy - symbolSize / 2,
              width: symbolSize,
              height: symbolSize,
              child: Opacity(
                opacity: (0.35 + 0.65 * pop).clamp(0.0, 1.0),
                child: Image.asset(
                  image,
                  width: symbolSize,
                  height: symbolSize,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
            // The official badge settles over the travelled glyph so the resting
            // icon is exactly the supplied artwork.
            Positioned(
              left: target.dx - d / 2,
              top: target.dy - d / 2,
              width: d,
              height: d,
              child: Opacity(
                opacity: ((k - 0.78) / 0.22).clamp(0.0, 1.0),
                child: Image.asset(f.asset,
                    width: d, height: d, filterQuality: FilterQuality.high),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _piece(String code) => Image.network(
    pieceUrl(code),
    webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
  );
}

class _Badge extends StatelessWidget {
  final BadgeInfo b;
  final double d;
  const _Badge(this.b, this.d);
  @override
  Widget build(BuildContext context) => b.grade != null
      ? MoveBadge(b.grade!, size: d)
      : b.asset != null
      ? Image.asset(
          b.asset!,
          width: d,
          height: d,
          filterQuality: FilterQuality.high,
        )
      : Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            color: b.color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.5),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            child: Text(
              b.text,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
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
        if (lm != null && (sq == lm!.from || sq == lm!.to) ||
            sq == st.selected) {
          final col = sq == st.selected
              ? const Color(0x80FFFF33)
              : (st.widget.highlightColor ?? const Color(0xFFFFFF33))
                    .withOpacity(0.46);
          c.drawRect(rect, Paint()..color = col);
        }
        if (st.marks.contains(sq))
          c.drawRect(rect, Paint()..color = const Color(0xCCEB6150));
        if (sq == st.widget.hintSquare)
          c.drawRect(rect, Paint()..color = const Color(0xAA81B64C));
        if (sq == st.illegalSquare && st.illegal.value < 1) {
          c.drawRect(
            rect,
            Paint()
              ..color = const Color(
                0xFFFF3028,
              ).withValues(alpha: 0.88 * (1 - st.illegal.value)),
          );
        }
        if (sq == checkSq) {
          final pulse = (sin(checkT * pi * 2) + 1) / 2;
          c.drawRect(
            rect,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  Color.fromRGBO(255, 30, 30, 0.35 + 0.55 * pulse),
                  Color.fromRGBO(255, 30, 30, 0.0),
                ],
              ).createShader(rect),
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
      text: TextSpan(
        text: t,
        style: TextStyle(
          color: col,
          fontSize: s * 0.2,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, o);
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
      final df = (fileOf(a.to) - fileOf(a.from)).abs(),
          dr = (rankOf(a.to) - rankOf(a.from)).abs();
      final pts = <Offset>[from];
      if ((df == 1 && dr == 2) || (df == 2 && dr == 1)) {
        // knight: L-shaped arrow, long leg first
        final corner = (to - from).dx.abs() > (to - from).dy.abs()
            ? Offset(to.dx, from.dy)
            : Offset(from.dx, to.dy);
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
      final start = pts.length == 2
          ? from + dir * s * 0.3
          : from + ((pts[1] - from) / (pts[1] - from).distance) * s * 0.3;
      final path = Path()..moveTo(start.dx, start.dy);
      for (var i = 1; i < pts.length - 1; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      path.lineTo(shaftEnd.dx, shaftEnd.dy);
      c.drawPath(path, paint);
      final normal = Offset(-dir.dy, dir.dx);
      final head = Path()
        ..moveTo(to.dx - dir.dx * s * 0.05, to.dy - dir.dy * s * 0.05)
        ..lineTo(
          shaftEnd.dx + normal.dx * s * 0.22,
          shaftEnd.dy + normal.dy * s * 0.22,
        )
        ..lineTo(
          shaftEnd.dx - normal.dx * s * 0.22,
          shaftEnd.dy - normal.dy * s * 0.22,
        )
        ..close();
      c.drawPath(head, Paint()..color = a.color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
