import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _makeGrid({
  int size = LesionFrameAnalyzer.gridSize,
  required int Function(int x, int y) pixelAt,
}) {
  final grid = Uint8List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      grid[y * size + x] = pixelAt(x, y).clamp(0, 255);
    }
  }
  return grid;
}

void main() {
  test('detects underexposed frames as tooDark', () {
    final grid = _makeGrid(pixelAt: (x, y) => 25 + ((x + y) % 5));
    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.tooDark);
    expect(result.isReady, isFalse);
    expect(result.warnings, contains('Thiếu sáng'));
  });

  test('detects overexposed frames as tooBright', () {
    final grid = _makeGrid(pixelAt: (x, y) => 235 + ((x * y) % 4));
    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.tooBright);
    expect(result.isReady, isFalse);
    expect(result.warnings, contains('Quá chói'));
  });

  test('detects uniform blank frame as noSubject and blurry', () {
    final grid = _makeGrid(pixelAt: (_, _) => 140);
    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.ok);
    expect(result.framing, FramingState.noSubject);
    expect(result.sharpness, SharpnessState.blurry);
    expect(result.isReady, isFalse);
  });

  test('detects centered crisp lesion as ready', () {
    final grid = _makeGrid(
      pixelAt: (x, y) {
        final dx = x - 48;
        final dy = y - 48;
        final dist2 = dx * dx + dy * dy;
        final bg = 162 + (((x + y) % 2) * 2);
        if (dist2 <= 16 * 16) {
          // Sharp lesion with internal texture
          return 88 + (((x * 3 + y * 5) % 5) * 3);
        }
        return bg;
      },
    );

    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.ok);
    expect(result.sharpness, SharpnessState.ok);
    expect(result.framing, FramingState.ok);
    expect(result.isReady, isTrue);
  });

  test('detects heavily blurred centered lesion as blurry', () {
    final grid = _makeGrid(
      pixelAt: (x, y) {
        final dx = x - 48;
        final dy = y - 48;
        final dist = math.sqrt(dx * dx + dy * dy);
        // Smooth radial ramp without crisp edges
        final t = (dist / 36.0).clamp(0.0, 1.0);
        return (100 + 60 * t).round();
      },
    );

    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.ok);
    expect(result.sharpness, SharpnessState.blurry);
    expect(result.isReady, isFalse);
  });

  test('detects lesion pushed near corner as offCenter', () {
    final grid = _makeGrid(
      pixelAt: (x, y) {
        final dx = x - 10;
        final dy = y - 10;
        if (dx * dx + dy * dy <= 9 * 9) {
          return 70 + (((x + y) % 3) * 6);
        }
        return 165;
      },
    );

    final result = LesionFrameAnalyzer.analyzeLumaGrid(grid);

    expect(result.lighting, LightingState.ok);
    expect(result.framing, FramingState.offCenter);
    expect(result.isReady, isFalse);
  });

  test('cropSquareFrame outputs 1:1 square image and preserves ready analysis', () {
    final source = img.Image(width: 320, height: 200);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        final dx = x - 160;
        final dy = y - 100;
        final inside = dx * dx + dy * dy <= 28 * 28;
        final val = inside ? 92 + ((x + y) % 4) * 5 : 168;
        source.setPixelRgba(x, y, val, val - 10, val - 15, 255);
      }
    }
    final rawJpg = Uint8List.fromList(img.encodeJpg(source, quality: 92));

    final croppedJpg = LesionFrameAnalyzer.cropSquareFrame(
      rawJpg,
      guideFraction: 0.72,
    );
    final decoded = img.decodeImage(croppedJpg)!;

    expect(decoded.width, decoded.height);
    expect(decoded.width, greaterThanOrEqualTo(100));

    final analysis = LesionFrameAnalyzer.analyzeCroppedBytes(croppedJpg);
    expect(analysis.lighting, LightingState.ok);
    expect(analysis.framing, FramingState.ok);
  });

  test('sampleLumaPlane and sampleBgraPlane extract centered ROI grid', () {
    const w = 160;
    const h = 120;
    final yPlane = Uint8List(w * h)..fillRange(0, w * h, 170);
    // Paint dark centered patch inside ROI
    for (var y = 45; y < 75; y++) {
      for (var x = 65; x < 95; x++) {
        yPlane[y * w + x] = 80;
      }
    }
    final yGrid = LesionFrameAnalyzer.sampleLumaPlane(
      yPlane: yPlane,
      width: w,
      height: h,
      bytesPerRow: w,
    );
    expect(yGrid.length, LesionFrameAnalyzer.gridSize * LesionFrameAnalyzer.gridSize);
    expect(LesionFrameAnalyzer.analyzeLumaGrid(yGrid).framing, FramingState.ok);

    final bgra = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final inside = x >= 65 && x < 95 && y >= 45 && y < 75;
        final v = inside ? 80 : 170;
        final i = (y * w + x) * 4;
        bgra[i] = v;
        bgra[i + 1] = v;
        bgra[i + 2] = v;
        bgra[i + 3] = 255;
      }
    }
    final bgraGrid = LesionFrameAnalyzer.sampleBgraPlane(
      bgraBytes: bgra,
      width: w,
      height: h,
      bytesPerRow: w * 4,
    );
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(bgraGrid).framing,
      FramingState.ok,
    );
  });

  test('circularMask excludes dark high-contrast corners outside circle', () {
    final grid = _makeGrid(
      pixelAt: (x, y) {
        // Put high-contrast dark patches strictly outside the inscribed circle
        // (top-left corner where r > 1.0).
        if (x < 12 && y < 12) {
          return ((x + y) % 2 == 0) ? 10 : 250;
        }
        final dx = x - 48;
        final dy = y - 48;
        if (dx * dx + dy * dy <= 14 * 14) {
          return 88 + (((x * 3 + y * 5) % 5) * 4);
        }
        return 165;
      },
    );

    final circular = LesionFrameAnalyzer.analyzeLumaGrid(
      grid,
      circularMask: true,
    );
    expect(circular.lighting, LightingState.ok);
    expect(circular.sharpness, SharpnessState.ok);
    expect(circular.framing, FramingState.ok);
    expect(circular.isReady, isTrue);
  });

  test('circularMask still detects off-center, blurry, dark, bright, and blank frames', () {
    // Off-center inside circle (near left edge along horizontal midline)
    final offCenter = _makeGrid(
      pixelAt: (x, y) {
        final dx = x - 14;
        final dy = y - 48;
        if (dx * dx + dy * dy <= 9 * 9) {
          return 72 + (((x + y) % 3) * 6);
        }
        return 165;
      },
    );
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(
        offCenter,
        circularMask: true,
      ).framing,
      FramingState.offCenter,
    );

    // Blurry radial ramp
    final blurry = _makeGrid(
      pixelAt: (x, y) {
        final dx = x - 48;
        final dy = y - 48;
        final t = (math.sqrt(dx * dx + dy * dy) / 36.0).clamp(0.0, 1.0);
        return (100 + 60 * t).round();
      },
    );
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(
        blurry,
        circularMask: true,
      ).sharpness,
      SharpnessState.blurry,
    );

    // Too dark / too bright / blank
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(
        _makeGrid(pixelAt: (_, _) => 20),
        circularMask: true,
      ).lighting,
      LightingState.tooDark,
    );
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(
        _makeGrid(pixelAt: (_, _) => 240),
        circularMask: true,
      ).lighting,
      LightingState.tooBright,
    );
    expect(
      LesionFrameAnalyzer.analyzeLumaGrid(
        _makeGrid(pixelAt: (_, _) => 150),
        circularMask: true,
      ).framing,
      FramingState.noSubject,
    );
  });

  test('sampleLumaPlane and sampleBgraPlane honor normalizedRect and rotation', () {
    const rawW = 100;
    const rawH = 60;
    // Place a single bright marker at display (u=0.25, v=0.25) for rotation 0, 90, 270.
    for (final deg in [0, 90, 270]) {
      final yPlane = Uint8List(rawW * rawH)..fillRange(0, rawW * rawH, 40);
      final bgra = Uint8List(rawW * rawH * 4);
      for (var i = 0; i < bgra.length; i += 4) {
        bgra[i] = 40;
        bgra[i + 1] = 40;
        bgra[i + 2] = 40;
        bgra[i + 3] = 255;
      }

      // Compute raw pixel corresponding to display (u=0.2, v=0.3)
      final (double su, double sv) = switch (deg) {
        90 => (0.3, 0.8),
        270 => (0.7, 0.2),
        _ => (0.2, 0.3),
      };
      final rx = (su * rawW).floor().clamp(0, rawW - 1);
      final ry = (sv * rawH).floor().clamp(0, rawH - 1);
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          final px = (rx + dx).clamp(0, rawW - 1);
          final py = (ry + dy).clamp(0, rawH - 1);
          yPlane[py * rawW + px] = 220;
          final bi = (py * rawW + px) * 4;
          bgra[bi] = 220;
          bgra[bi + 1] = 220;
          bgra[bi + 2] = 220;
        }
      }

      final roi = Rect.fromCenter(
        center: const Offset(0.2, 0.3),
        width: 0.2,
        height: 0.2,
      );
      final yGrid = LesionFrameAnalyzer.sampleLumaPlane(
        yPlane: yPlane,
        width: rawW,
        height: rawH,
        bytesPerRow: rawW,
        normalizedRect: roi,
        rotationDegrees: deg,
        targetSize: 16,
      );
      final bGrid = LesionFrameAnalyzer.sampleBgraPlane(
        bgraBytes: bgra,
        width: rawW,
        height: rawH,
        bytesPerRow: rawW * 4,
        normalizedRect: roi,
        rotationDegrees: deg,
        targetSize: 16,
      );

      // Center of sampled ROI should hit the bright marker.
      final centerIdx = 8 * 16 + 8;
      expect(yGrid[centerIdx], 220, reason: 'yPlane rotation $deg');
      expect(bGrid[centerIdx], 220, reason: 'bgra rotation $deg');
    }
  });
}
