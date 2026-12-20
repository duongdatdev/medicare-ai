import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui';

import 'package:dacn_app/screens/lesion_frame_review_screen.dart';
import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('center crop preserves the short side at half-pixel boundaries', () {
    for (final w in [508, 509, 1264]) {
      final h = w - 1;
      final guide = Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: h / w,
        height: 1,
      );
      expect(LesionFrameAnalyzer.squareBounds(w, h, normalizedRect: guide), (
        0,
        0,
        h,
      ));
      expect(
        LesionFrameAnalyzer.squareBounds(
          h,
          w,
          normalizedRect: Rect.fromCenter(
            center: const Offset(0.5, 0.5),
            width: 1,
            height: h / w,
          ),
        ),
        (0, 0, h),
      );
    }
  });

  test('irregular detail does not count as a repeating screen grid', () {
    final texture = img.Image(width: 96, height: 96);
    final random = Random(42);
    for (final p in texture) {
      final distance = (p.x - 48) * (p.x - 48) + (p.y - 48) * (p.y - 48);
      final v =
          (distance < 400 ? 114 : 180) - (random.nextInt(5) == 0 ? 70 : 0);
      p.setRgb(v + 25, v, v - 14);
    }
    expect(LesionFrameAnalyzer.analyzeImage(texture).isReady, isTrue);
  });

  test('consistent warm and pale color casts preserve a centered spot', () {
    for (final (r, g, b) in [(193, 135, 73), (208, 201, 181)]) {
      final image = img.Image(width: 96, height: 96);
      for (final p in image) {
        final dx = p.x - 48;
        final dy = p.y - 48;
        final shade = dx * dx + dy * dy < 400 ? 60 : 0;
        p.setRgb(r - shade, g - shade, b - shade);
      }
      expect(LesionFrameAnalyzer.analyzeImage(image).isReady, isTrue);
    }
  });

  test('saturated yellow-orange and a split background fail framing', () {
    for (final split in [false, true]) {
      final image = img.Image(width: 96, height: 96);
      for (final p in image) {
        final spot = (p.x - 48) * (p.x - 48) + (p.y - 48) * (p.y - 48) < 225;
        if (split) {
          final y = p.y < 48 ? 190 : 55;
          p.setRgb(y + 24, y, y - 10);
        } else {
          p.setRgb(spot ? 200 : 240, spot ? 90 : 158, 12);
        }
      }
      final result = LesionFrameAnalyzer.analyzeImage(image);
      expect(result.lightingOk, isTrue);
      expect(result.sharpnessOk, isTrue);
      expect(result.framing, FramingState.noSubject);
    }
  });

  test('padded YUV420 and BGRA agree for a warm centered patch', () {
    const n = 96, stride = n + 8, bgraStride = 4 * n + 8;
    final y = Uint8List(stride * n),
        cb = Uint8List(stride * n ~/ 2),
        cr = Uint8List(stride * n ~/ 2);
    final rgb = Uint8List(bgraStride * n);
    for (var j = 0; j < n; j++) {
      for (var i = 0; i < n; i++) {
        final spot = i >= 32 && i < 64 && j >= 32 && j < 64;
        final (r, g, b) = spot ? (108, 76, 58) : (222, 186, 162);
        rgb.setAll(j * bgraStride + i * 4, [b, g, r, 255]);
        y[j * stride + i] = (16 + .257 * r + .504 * g + .098 * b).round();
        final uv = (j ~/ 2) * stride + (i ~/ 2) * 2;
        cb[uv] = (128 - .148 * r - .291 * g + .439 * b).round();
        cr[uv] = (128 + .439 * r - .368 * g - .071 * b).round();
      }
    }
    final yGrid = LesionFrameAnalyzer.sampleLumaPlane(
      yPlane: y,
      width: n,
      height: n,
      bytesPerRow: stride,
      guideFraction: 1,
    );
    final rgbGrid = LesionFrameAnalyzer.sampleBgraPlane(
      bgraBytes: rgb,
      width: n,
      height: n,
      bytesPerRow: bgraStride,
      guideFraction: 1,
    );
    final yChroma = LesionFrameAnalyzer.sampleYuv420Chroma(
      yPlane: y,
      uPlane: cb,
      vPlane: cr,
      width: n,
      height: n,
      yBytesPerRow: stride,
      uBytesPerRow: stride,
      vBytesPerRow: stride,
      uBytesPerPixel: 2,
      vBytesPerPixel: 2,
      guideFraction: 1,
    );
    final rgbChroma = LesionFrameAnalyzer.sampleBgraChroma(
      bgraBytes: rgb,
      width: n,
      height: n,
      bytesPerRow: bgraStride,
      guideFraction: 1,
    );
    expect(yChroma.ratio, rgbChroma.ratio);
    for (var i = 0; i < yGrid.length; i++) {
      expect((yGrid[i] - rgbGrid[i]).abs(), lessThanOrEqualTo(1));
    }
    for (final grid in [yGrid, rgbGrid]) {
      expect(
        LesionFrameAnalyzer.analyzeLumaGrid(
          grid,
          chroma: yChroma,
          circularMask: true,
        ).isReady,
        isTrue,
      );
    }
  });

  test('capture reports the actual exported JPEG even after resize and compression', () {
    final image = img.Image(width: 300, height: 300);
    for (final p in image) {
      final v = (p.x * 17 + p.y * 23) % 35;
      p.setRgb(198 + v, 150 + v, 127 + v);
    }
    final (bytes, a) = LesionFrameAnalyzer.processCapture(
      img.encodePng(image),
      maxDimension: 112,
      jpegQuality: 30,
    );
    final saved = LesionFrameAnalyzer.analyzeCroppedBytes(bytes);
    expect(a.meanLuma, saved.meanLuma);
    expect(a.sharpnessScore, saved.sharpnessScore);
    expect(a.framing, saved.framing);
  });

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
      LesionFrameAnalyzer.analyzeImage(image, circularMask: false).framing,
      FramingState.noSubject,
    );
    expect(
      LesionFrameAnalyzer.analyzeImage(image).framing,
      isNot(FramingState.noSubject),
    );
  });
}
