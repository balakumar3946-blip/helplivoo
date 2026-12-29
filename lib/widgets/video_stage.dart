import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/annotation.dart';
import '../services/call_service.dart';

/// Where a [content]-sized picture sits inside [box] with "contain" fit.
Rect fitContain(Size box, Size content) {
  if (content.width <= 0 || content.height <= 0) return Offset.zero & box;
  final scale = math.min(box.width / content.width, box.height / content.height);
  final w = content.width * scale, h = content.height * scale;
  return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
}

/// The customer's camera view (live or frozen) with drawings on top.
/// Drawings are positioned over the exact video area so a point on the
/// technician's screen matches the same point on the customer's screen.
class VideoStage extends StatelessWidget {
  const VideoStage({
    super.key,
    required this.call,
    required this.canDraw,
    this.tool = Tool.pointer,
    this.color = 0xFFFF1744,
  });

  final CallService call;
  final bool canDraw;
  final Tool tool;
  final int color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final box = Size(c.maxWidth, c.maxHeight);
      final showFrozen = call.frozen && call.frozenImage != null;
      final content =
          showFrozen && call.frozenSize != null ? call.frozenSize! : call.videoSize;
      final rect = fitContain(box, content);
      return Stack(children: [
        Positioned.fill(
          child: ColoredBox(
            color: Colors.black,
            child: showFrozen
                ? Image.memory(call.frozenImage!,
                    fit: BoxFit.contain, gaplessPlayback: true)
                : RTCVideoView(
                    call.videoRenderer,
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                  ),
          ),
        ),
        Positioned.fromRect(
          rect: rect,
          child: AnnotationLayer(
            call: call,
            canDraw: canDraw,
            tool: tool,
            color: color,
          ),
        ),
      ]);
    });
  }
}

class AnnotationLayer extends StatefulWidget {
  const AnnotationLayer({
    super.key,
    required this.call,
    required this.canDraw,
    required this.tool,
    required this.color,
  });

  final CallService call;
  final bool canDraw;
  final Tool tool;
  final int color;

  @override
  State<AnnotationLayer> createState() => _AnnotationLayerState();
}

class _AnnotationLayerState extends State<AnnotationLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  Shape? _drawing;
  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _pointerKeepAlive;

  @override
  void dispose() {
    _pulse.dispose();
    _pointerKeepAlive?.cancel();
    super.dispose();
  }

  Offset _norm(Offset local, Size size) => Offset(
        (local.dx / size.width).clamp(0.0, 1.0),
        (local.dy / size.height).clamp(0.0, 1.0),
      );

  void _start(Offset p) {
    final call = widget.call;
    switch (widget.tool) {
      case Tool.pointer:
        call.movePointer(p, force: true);
        // Keep the pointer visible on the customer's phone while the finger
        // rests in one place.
        _pointerKeepAlive?.cancel();
        _pointerKeepAlive = Timer.periodic(
          const Duration(milliseconds: 600),
          (_) => call.movePointer(call.pointer, force: true),
        );
        break;
      case Tool.arrow:
      case Tool.turnCw:
      case Tool.turnCcw:
      case Tool.circle:
      case Tool.pen:
        final kind = ShapeKind.values.byName(widget.tool.name);
        _drawing = Shape(
          id: call.newId(),
          kind: kind,
          points: [p, p],
          color: widget.color,
          // Block arrows are numbered 1, 2, 3... for step-by-step help.
          label: kind == ShapeKind.arrow
              ? '${call.shapes.where((s) => s.kind == ShapeKind.arrow).length + 1}'
              : null,
        );
        call.putShape(_drawing!);
        break;
    }
  }

  bool get _isTurn => widget.tool == Tool.turnCw || widget.tool == Tool.turnCcw;

  /// A tap with a turn tool drops a medium-sized turn arrow there.
  void _placeTurn(Offset p, Size size) {
    final r = 0.07 * size.shortestSide / size.width;
    widget.call.putShape(Shape(
      id: widget.call.newId(),
      kind: ShapeKind.values.byName(widget.tool.name),
      points: [p, Offset((p.dx + r).clamp(0.0, 1.0), p.dy)],
      color: widget.color,
    ));
  }

  void _update(Offset p) {
    final call = widget.call;
    if (widget.tool == Tool.pointer) {
      call.movePointer(p);
      return;
    }
    final d = _drawing;
    if (d == null) return;
    List<Offset> pts;
    if (d.kind == ShapeKind.pen) {
      if ((d.points.last - p).distance < 0.004) return;
      pts = [...d.points, p];
    } else {
      pts = [d.points.first, p];
    }
    _drawing = d.copyWith(points: pts);
    // Send live updates ~20x per second so the customer sees it being drawn.
    final now = DateTime.now();
    if (now.difference(_lastSend).inMilliseconds > 50) {
      _lastSend = now;
      call.putShape(_drawing!);
    } else {
      setState(() {}); // local preview between sends
    }
  }

  void _end() {
    _pointerKeepAlive?.cancel();
    final d = _drawing;
    if (d != null) {
      _drawing = null;
      final call = widget.call;
      final tooShort = d.kind == ShapeKind.arrow &&
          (d.points.last - d.points.first).distance < 0.03;
      if (tooShort && call.shapes.isNotEmpty && call.shapes.last.id == d.id) {
        call.undo(); // a tap, not an arrow: don't use up a step number
      } else {
        call.putShape(d); // final version
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      final painter = AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => CustomPaint(
          size: size,
          painter: _AnnotationPainter(
            shapes: [
              for (final s in widget.call.shapes)
                if (_drawing != null && s.id == _drawing!.id) _drawing! else s
            ],
            pointer: widget.call.pointer,
            pulse: _pulse.value,
          ),
        ),
      );
      if (!widget.canDraw) return IgnorePointer(child: painter);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (d) => _start(_norm(d.localPosition, size)),
        onPanUpdate: (d) => _update(_norm(d.localPosition, size)),
        onPanEnd: (_) => _end(),
        onTapDown: widget.tool == Tool.pointer
            ? (d) => _start(_norm(d.localPosition, size))
            : null,
        onTapUp: widget.tool == Tool.pointer
            ? (_) => _end()
            : _isTurn
                ? (d) => _placeTurn(_norm(d.localPosition, size), size)
                : null,
        child: painter,
      );
    });
  }
}

class _AnnotationPainter extends CustomPainter {
  _AnnotationPainter({
    required this.shapes,
    required this.pointer,
    required this.pulse,
  });

  final List<Shape> shapes;
  final Offset? pointer;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide;
    final stroke = math.max(4.0, unit * 0.012);
    Offset px(Offset n) => Offset(n.dx * size.width, n.dy * size.height);

    for (final s in shapes) {
      if (s.points.isEmpty) continue;
      final path = Path();
      switch (s.kind) {
        case ShapeKind.arrow:
          _blockArrow(canvas, px(s.points.first), px(s.points.last), s, unit);
          continue;
        case ShapeKind.turnCw:
        case ShapeKind.turnCcw:
          _turnArrow(canvas, px(s.points.first), px(s.points.last), s, unit);
          continue;
        case ShapeKind.circle:
          path.addOval(Rect.fromPoints(px(s.points.first), px(s.points.last)));
          break;
        case ShapeKind.pen:
          final p0 = px(s.points.first);
          path.moveTo(p0.dx, p0.dy);
          for (final p in s.points.skip(1)) {
            final q = px(p);
            path.lineTo(q.dx, q.dy);
          }
          break;
      }
      // Dark outline keeps marks visible on any background.
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke + 4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(s.color)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final p = pointer;
    if (p != null) {
      final c = px(p);
      final r = math.max(12.0, unit * 0.03);
      canvas.drawCircle(
        c,
        r * (1 + pulse * 1.6),
        Paint()
          ..color = const Color(0xFFFF1744).withValues(alpha: (1 - pulse) * 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFF1744));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  /// Thick block arrow from tail [a] to tip [b], any direction, with its
  /// step number on the shaft (like TeamViewer Pilot's arrows).
  void _blockArrow(Canvas canvas, Offset a, Offset b, Shape s, double unit) {
    final d = b - a;
    final len = d.distance;
    if (len < unit * 0.04) return; // still starting the drag
    final u = d / len;
    final v = Offset(-u.dy, u.dx);
    final w = (len * 0.22).clamp(unit * 0.045, unit * 0.11);
    final head = math.min(len * 0.5, w * 2.0);
    final hw = w * 2.3;
    final neck = a + u * (len - head);
    final path = Path()
      ..moveTo((a + v * (w / 2)).dx, (a + v * (w / 2)).dy)
      ..lineTo((neck + v * (w / 2)).dx, (neck + v * (w / 2)).dy)
      ..lineTo((neck + v * (hw / 2)).dx, (neck + v * (hw / 2)).dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo((neck - v * (hw / 2)).dx, (neck - v * (hw / 2)).dy)
      ..lineTo((neck - v * (w / 2)).dx, (neck - v * (w / 2)).dy)
      ..lineTo((a - v * (w / 2)).dx, (a - v * (w / 2)).dy)
      ..close();
    canvas.drawShadow(path, Colors.black, 6, false);
    canvas.drawPath(path, Paint()..color = Color(s.color));
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    final label = s.label;
    if (label != null && len - head > w * 0.9) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: _textOn(Color(s.color)),
            fontSize: w * 0.72,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final c = a + u * ((len - head) / 2);
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  /// Curved "turn this way" arrow: centre [c], radius to [edge].
  void _turnArrow(Canvas canvas, Offset c, Offset edge, Shape s, double unit) {
    final r = math.max((edge - c).distance, unit * 0.05);
    final cw = s.kind == ShapeKind.turnCw;
    final stroke = math.max(6.0, r * 0.24);
    const start = -math.pi * 0.85; // open gap so the direction is clear
    const span = math.pi * 1.3;
    final from = cw ? start : start + span;
    final sweep = cw ? span : -span;
    final rect = Rect.fromCircle(center: c, radius: r);
    final arc = Path()..addArc(rect, from, sweep);
    final color = Color(s.color);
    canvas.drawPath(
      arc,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      arc,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
    // Arrow head at the end of the arc, pointing along the turn.
    final endAngle = from + sweep;
    final tip0 = c + Offset(math.cos(endAngle), math.sin(endAngle)) * r;
    final tangent = Offset(-math.sin(endAngle), math.cos(endAngle)) * (cw ? 1 : -1);
    final normal = Offset(-tangent.dy, tangent.dx);
    final hl = stroke * 2.0, hw = stroke * 1.6;
    final head = Path()
      ..moveTo((tip0 + tangent * hl).dx, (tip0 + tangent * hl).dy)
      ..lineTo((tip0 + normal * hw).dx, (tip0 + normal * hw).dy)
      ..lineTo((tip0 - normal * hw).dx, (tip0 - normal * hw).dy)
      ..close();
    canvas.drawPath(
      head,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(head, Paint()..color = color);
  }

  Color _textOn(Color bg) =>
      bg.computeLuminance() > 0.5 ? Colors.black : Colors.white;

  @override
  bool shouldRepaint(covariant _AnnotationPainter old) => true;
}
