import 'dart:ui';

import 'package:dacn_app/screens/lesion_frame_review_screen.dart';
import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test(
    'lesionJpgFilename keeps dotted stems and falls back on empty names',
    () {
      expect(lesionJpgFilename('IMG.2024.01.05.png'), 'IMG.2024.01.05.jpg');
      expect(lesionJpgFilename('photo.jpg'), 'photo.jpg');
      expect(lesionJpgFilename('/a/b/scan'), 'scan.jpg');
      expect(lesionJpgFilename(''), matches(RegExp(r'^lesion_\d+\.jpg$')));
      expect(lesionJpgFilename('.jpg'), matches(RegExp(r'^lesion_\d+\.jpg$')));
    },
  );

  test('mapPreviewRectToStill maps a 9:16 preview rect into a 3:4 still', () {
    // Portrait 9:16 preview is a horizontal center crop of a 3:4 still.
    final r = LesionFrameAnalyzer.mapPreviewRectToStill(
      const Rect.fromLTRB(0, 0, 1, 1),
      previewAspect: 9 / 16,
      stillWidth: 3000,
      stillHeight: 4000,
    );
    expect(r.top, 0);
    expect(r.bottom, 1);
    expect(r.left, closeTo((1 - 0.75) / 2, 1e-9));
    expect(r.right, closeTo(1 - (1 - 0.75) / 2, 1e-9));
    // Same aspect -> unchanged.
    final same = LesionFrameAnalyzer.mapPreviewRectToStill(
      const Rect.fromLTRB(0.2, 0.3, 0.6, 0.7),
      previewAspect: 0.75,
      stillWidth: 300,
      stillHeight: 400,
    );
    expect(same, const Rect.fromLTRB(0.2, 0.3, 0.6, 0.7));
  });

  test('captured analysis counts skin inside the circle, like the stream', () {
    // Skin disc of radius 0.8 (of the half-side) on a non-skin background:
    // ~64% skin inside the inscribed circle but only ~50% over the square.
    final image = img.Image(width: 200, height: 200);
    for (var y = 0; y < 200; y++) {
      for (var x = 0; x < 200; x++) {
        final dx = x - 99.5, dy = y - 99.5;
        final r2 = dx * dx + dy * dy;
        if (r2 <= 20 * 20) {
          image.setPixelRgb(x, y, 120, 60, 50);
        } else if (r2 <= 80 * 80) {
          image.setPixelRgb(x, y, 215 - (x % 7), 165, 140);
        } else {
          image.setPixelRgb(x, y, 30, 90, 110);
        }
      }
    }
    expect(
      LesionFrameAnalyzer.analyzeImage(image).framing,
      FramingState.noSubject,
    );
    expect(
      LesionFrameAnalyzer.analyzeImage(image, circularMask: true).framing,
      isNot(FramingState.noSubject),
    );
  });
}
