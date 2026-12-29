import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:helplivoo/config.dart';
import 'package:helplivoo/l10n.dart';
import 'package:helplivoo/models/annotation.dart';
import 'package:helplivoo/widgets/video_stage.dart';

void main() {
  test('drawings survive the trip between phones', () {
    final s = Shape(
      id: 'a1',
      kind: ShapeKind.arrow,
      points: const [Offset(0.1, 0.2), Offset(0.75, 0.5)],
      color: annotationColors.first,
    );
    final back = Shape.fromJson(s.toJson());
    expect(back.id, 'a1');
    expect(back.kind, ShapeKind.arrow);
    expect(back.points.last, const Offset(0.75, 0.5));
  });

  test('video area is centred with contain fit', () {
    // Portrait 720x1280 video on a 400x800 screen.
    final r = fitContain(const Size(400, 800), const Size(720, 1280));
    expect(r.width, closeTo(400, 0.01));
    expect(r.height, closeTo(711.11, 0.01));
    expect(r.top, closeTo(44.44, 0.01));
  });

  test('invite links carry the session code', () {
    expect(AppConfig.joinLink('482913'), endsWith('/j/482913'));
  });

  test('translations fill in names', () {
    expect(tr('es', 'joinTitle', {'n': 'Bala'}), 'Bala está listo para ayudarle');
    expect(tr('xx', 'joinBtn'), 'Allow camera and join'); // falls back to English
  });
}
