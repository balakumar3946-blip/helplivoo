import 'dart:ui';

/// Drawing tools available to the technician.
enum Tool { pointer, arrow, turnCw, turnCcw, circle, pen }

/// arrow = thick block arrow with a step number; turnCw / turnCcw = curved
/// "turn this way" arrow (clockwise / anticlockwise) for knobs and screws.
enum ShapeKind { arrow, circle, pen, turnCw, turnCcw }

/// A drawn mark. All points are normalised (0..1) relative to the video
/// frame, so they land on the same spot on both phones regardless of
/// screen size.
class Shape {
  final String id;
  final ShapeKind kind;
  final List<Offset> points;
  final int color;
  final String? label; // step number shown on block arrows

  Shape({
    required this.id,
    required this.kind,
    required this.points,
    required this.color,
    this.label,
  });

  Shape copyWith({List<Offset>? points}) => Shape(
      id: id,
      kind: kind,
      points: points ?? this.points,
      color: color,
      label: label);

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind.name,
        'c': color,
        if (label != null) 'n': label,
        // Rounded to keep data-channel messages small.
        'p': [
          for (final p in points) ...[
            double.parse(p.dx.toStringAsFixed(4)),
            double.parse(p.dy.toStringAsFixed(4)),
          ]
        ],
      };

  factory Shape.fromJson(Map<String, dynamic> j) {
    final flat = (j['p'] as List).map((e) => (e as num).toDouble()).toList();
    return Shape(
      id: j['id'] as String,
      kind: ShapeKind.values.byName(j['k'] as String),
      color: j['c'] as int,
      label: j['n'] as String?,
      points: [
        for (var i = 0; i + 1 < flat.length; i += 2) Offset(flat[i], flat[i + 1])
      ],
    );
  }
}

/// Colours offered in the toolbar.
const annotationColors = <int>[
  0xFF1E88E5, // blue (default, HelpLivoo marks)
  0xFFFF1744, // red
  0xFFFFEA00, // yellow
  0xFF00E676, // green
  0xFFFFFFFF, // white
];
