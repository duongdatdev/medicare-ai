import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect, Size;

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/lesion_guidance.dart';
import 'package:dacn_app/utils/lesion_guide_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

LesionFrameAnalysis _makeAnalysis({
  LightingState lighting = LightingState.ok,
  SharpnessState sharpness = SharpnessState.ok,
  FramingState framing = FramingState.ok,
}) {
  return LesionFrameAnalysis(
    lighting: lighting,
    sharpness: sharpness,
    framing: framing,
    meanLuma: switch (lighting) {
      LightingState.tooDark => 30,
      LightingState.tooBright => 240,
      LightingState.ok => 145,
    },
    sharpnessScore: sharpness == SharpnessState.ok ? 120 : 12,
    lumaStdDev: framing == FramingState.noSubject ? 2 : 24,
    centroidOffset: framing == FramingState.offCenter ? 0.65 : 0.08,
  );
}

Uint8List _makeSyntheticGrid(int Function(int x, int y) pixelAt) {
  const size = LesionFrameAnalyzer.gridSize;
  final out = Uint8List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      out[y * size + x] = pixelAt(x, y).clamp(0, 255);
    }
  }
  return out;
}

void main() {
  group('live rear camera direction', () {
    LesionFrameAnalysis spot(int cx, int cy) {
      final grid = _makeSyntheticGrid((x, y) {
        final dx = x - cx, dy = y - cy;
        return dx * dx + dy * dy < 81 ? 65 : 165;
      });
      return LesionFrameAnalyzer.analyzeLumaGrid(grid, circularMask: true);
    }

    for (final (x, y, nudge) in [
      (15, 48, CameraNudge.left),
      (81, 48, CameraNudge.right),
      (48, 15, CameraNudge.up),
      (48, 81, CameraNudge.down),
    ]) {
      test('shows ${nudge.name} only after two consistent frames', () {
        final tracker = LesionGuidanceTracker();
        final frame = spot(x, y);
        expect(tracker.addAnalysis(frame), LesionCaptureGuidance.alignCenter);
        expect(tracker.nudge, isNull);
        tracker.addAnalysis(frame);
        expect(tracker.nudge, nudge);
        tracker.addAnalysis(spot(48, 48));
        expect(tracker.nudge, isNull);
      });
    }
    test('sensor rotation maps directions into the upright preview', () {
      final raw = _makeSyntheticGrid(
        (x, y) => (x - 48) * (x - 48) + (y - 15) * (y - 15) < 81 ? 66 : 158,
      );
      for (final (angle, expected) in [
        (0, CameraNudge.up),
        (90, CameraNudge.right),
        (180, CameraNudge.down),
        (270, CameraNudge.left),
      ]) {
        final upright = LesionFrameAnalyzer.sampleLumaPlane(
          yPlane: raw,
          width: 96,
          height: 96,
          bytesPerRow: 96,
          normalizedRect: const Rect.fromLTWH(0, 0, 1, 1),
          rotationDegrees: angle,
        );
        expect(
          LesionFrameAnalyzer.analyzeLumaGrid(
            upright,
            circularMask: true,
          ).nudge,
          expected,
        );
      }
    });

    test('reversal, diagonals and stream restarts clear stale nudges', () {
      final tracker = LesionGuidanceTracker();
      final left = spot(14, 48), right = spot(82, 48);
      tracker
        ..addAnalysis(left)
        ..addAnalysis(left)
        ..addAnalysis(right);
      expect(tracker.nudge, isNull);
      tracker.addAnalysis(right);
      expect(tracker.nudge, CameraNudge.right);
      tracker.markStreamUnavailable();
      expect(tracker.nudge, isNull);
      tracker.addAnalysis(right);
      expect(tracker.nudge, isNull);
      expect(spot(24, 24).nudge, isNull);
    });
  });

  group('mapAnalysisToRawGuidance priority order', () {
    test('lighting issues beat framing, sharpness, and moveCloser', () {
      expect(
        mapAnalysisToRawGuidance(
          _makeAnalysis(
            lighting: LightingState.tooDark,
            framing: FramingState.offCenter,
            sharpness: SharpnessState.blurry,
          ),
          subjectTooSmall: true,
        ),
        LesionCaptureGuidance.tooDark,
      );
      expect(
        mapAnalysisToRawGuidance(
          _makeAnalysis(
            lighting: LightingState.tooBright,
            framing: FramingState.noSubject,
            sharpness: SharpnessState.blurry,
          ),
          subjectTooSmall: true,
        ),
        LesionCaptureGuidance.tooBright,
      );
    });

    test('framing issues beat sharpness and moveCloser', () {
      expect(
        mapAnalysisToRawGuidance(
          _makeAnalysis(
            framing: FramingState.noSubject,
            sharpness: SharpnessState.blurry,
          ),
          subjectTooSmall: true,
        ),
        LesionCaptureGuidance.alignCenter,
      );
      expect(
        mapAnalysisToRawGuidance(
          _makeAnalysis(
            framing: FramingState.offCenter,
            sharpness: SharpnessState.blurry,
          ),
          subjectTooSmall: true,
        ),
        LesionCaptureGuidance.alignCenter,
      );
    });

    test('sharpness beats moveCloser', () {
      expect(
        mapAnalysisToRawGuidance(
          _makeAnalysis(sharpness: SharpnessState.blurry),
          subjectTooSmall: true,
        ),
        LesionCaptureGuidance.holdSteady,
      );
    });

    test('moveCloser only triggers when subjectTooSmall is explicitly true', () {
      expect(
        mapAnalysisToRawGuidance(_makeAnalysis(), subjectTooSmall: false),
        LesionCaptureGuidance.ready,
      );
      expect(
        mapAnalysisToRawGuidance(_makeAnalysis(), subjectTooSmall: true),
        LesionCaptureGuidance.moveCloser,
      );
    });
  });

  group('LesionGuidanceTracker stabilization and lifecycle', () {
    test('requires 3 consecutive ready frames before turning green', () {
      final tracker = LesionGuidanceTracker(requiredReadyFrames: 3);
      expect(tracker.state, LesionCaptureGuidance.initializing);

      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.holdSteady,
      );
      expect(tracker.consecutiveReady, 1);
      expect(tracker.isReady, isFalse);

      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.holdSteady,
      );
      expect(tracker.consecutiveReady, 2);
      expect(tracker.isReady, isFalse);

      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.ready,
      );
      expect(tracker.consecutiveReady, 3);
      expect(tracker.isReady, isTrue);
    });

    test('single bad frame resets ready streak back to zero', () {
      final tracker = LesionGuidanceTracker();
      tracker.addAnalysis(_makeAnalysis());
      tracker.addAnalysis(_makeAnalysis());
      expect(tracker.addAnalysis(_makeAnalysis()), LesionCaptureGuidance.ready);

      expect(
        tracker.addAnalysis(_makeAnalysis(lighting: LightingState.tooDark)),
        LesionCaptureGuidance.tooDark,
      );
      expect(tracker.consecutiveReady, 0);
      expect(tracker.isReady, isFalse);

      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.holdSteady,
      );
      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.holdSteady,
      );
      expect(tracker.addAnalysis(_makeAnalysis()), LesionCaptureGuidance.ready);
    });

    test('reset and streamUnavailable clear stale state and recover cleanly', () {
      final tracker = LesionGuidanceTracker();
      tracker.addAnalysis(_makeAnalysis());
      tracker.addAnalysis(_makeAnalysis());
      tracker.addAnalysis(_makeAnalysis());
      expect(tracker.isReady, isTrue);

      tracker.markStreamUnavailable();
      expect(tracker.state, LesionCaptureGuidance.streamUnavailable);
      expect(tracker.consecutiveReady, 0);

      // Recovery starts counting fresh frames from zero.
      expect(
        tracker.addAnalysis(_makeAnalysis()),
        LesionCaptureGuidance.holdSteady,
      );
      expect(tracker.reset(), LesionCaptureGuidance.initializing);
      expect(tracker.consecutiveReady, 0);
      expect(
        tracker.reset(streamAvailable: false),
        LesionCaptureGuidance.streamUnavailable,
      );
    });

    test('never emits moveCloser on real-like synthetic skin scenarios by default', () {
      final scenarios = <String, Uint8List>{
        'small_spot': _makeSyntheticGrid((x, y) {
          final dx = x - 48;
          final dy = y - 48;
          return (dx * dx + dy * dy <= 4 * 4) ? 75 : 165;
        }),
        'wide_diffuse': _makeSyntheticGrid((x, y) {
          final dx = x - 48;
          final dy = y - 48;
          final d = math.sqrt(dx * dx + dy * dy);
          return (110 + (d * 1.4)).round();
        }),
        'hair_in_corner': _makeSyntheticGrid((x, y) {
          if (x < 18 && y < 18 && (x + y) % 3 == 0) return 25;
          final dx = x - 48;
          final dy = y - 48;
          return (dx * dx + dy * dy <= 14 * 14) ? 90 : 168;
        }),
        'shadow_half': _makeSyntheticGrid((x, y) {
          return x < 48 ? 165 : 110;
        }),
        'multiple_spots': _makeSyntheticGrid((x, y) {
          final spots = [
            (32, 32),
            (64, 34),
            (48, 62),
          ];
          for (final (sx, sy) in spots) {
            final dx = x - sx;
            final dy = y - sy;
            if (dx * dx + dy * dy <= 5 * 5) return 80;
          }
          return 166;
        }),
        'featureless_skin': _makeSyntheticGrid((_, _) => 158),
      };

      for (final entry in scenarios.entries) {
        final tracker = LesionGuidanceTracker();
        final analysis = LesionFrameAnalyzer.analyzeLumaGrid(
          entry.value,
          circularMask: true,
        );
        final guidance = tracker.addAnalysis(analysis);
        expect(
          guidance,
          isNot(LesionCaptureGuidance.moveCloser),
          reason: 'Scenario ${entry.key} must not guess distance',
        );
      }
    });
  });

  group('LesionGuideGeometry', () {
    test('computes 70% outer diameter and 20% inner dashed ratio', () {
      final geo = LesionGuideGeometry.compute(
        viewportSize: const Size(390, 560),
        topReserved: 56,
        bottomReserved: 24,
      );
      expect(geo.outerDiameter, closeTo(390 * 0.70, 0.01));
      expect(geo.innerDiameter / geo.outerDiameter, closeTo(0.20, 0.001));
      expect(geo.center.dx, closeTo(195, 0.01));
      expect(geo.outerRect.width, closeTo(geo.outerDiameter, 0.01));
      expect(geo.outerRect.height, closeTo(geo.outerDiameter, 0.01));
    });

    test('caps outer diameter on compact 360x640 preview without clipping', () {
      final geo = LesionGuideGeometry.compute(
        viewportSize: const Size(360, 380),
        topReserved: 52,
        bottomReserved: 24,
      );
      expect(geo.outerRect.top, greaterThanOrEqualTo(52));
      expect(geo.outerRect.bottom, lessThanOrEqualTo(380 - 24));
    });

    test('maps BoxFit.cover normalized crop rect accurately for 16:9 and 4:3', () {
      for (final rawPreview in [const Size(1280, 720), const Size(1280, 960)]) {
        for (final viewport in [const Size(360, 420), const Size(390, 560)]) {
          final geo = LesionGuideGeometry.compute(
            viewportSize: viewport,
            topReserved: 52,
            bottomReserved: 24,
          );
          final rect = geo.normalizedOrientedCropRect(
            rawPreviewSize: rawPreview,
          );
          expect(rect.left, inInclusiveRange(0.0, 1.0));
          expect(rect.top, inInclusiveRange(0.0, 1.0));
          expect(rect.right, inInclusiveRange(0.0, 1.0));
          expect(rect.bottom, inInclusiveRange(0.0, 1.0));
          expect(rect.width, greaterThan(0.1));
          expect(rect.height, greaterThan(0.1));
          // Physical crop region in oriented sensor pixels should be 1:1 square.
          final orientedW = math.min(rawPreview.width, rawPreview.height);
          final orientedH = math.max(rawPreview.width, rawPreview.height);
          expect(
            rect.width * orientedW,
            closeTo(rect.height * orientedH, 1.0),
          );
        }
      }
    });

    test('resolves buffer rotation degrees for portrait and landscape buffers', () {
      expect(
        LesionGuideGeometry.resolveBufferRotationDegrees(
          rawWidth: 1280,
          rawHeight: 720,
          viewportSize: const Size(390, 560),
          sensorOrientation: 90,
        ),
        90,
      );
      expect(
        LesionGuideGeometry.resolveBufferRotationDegrees(
          rawWidth: 1280,
          rawHeight: 720,
          viewportSize: const Size(390, 560),
          sensorOrientation: 270,
        ),
        270,
      );
      expect(
        LesionGuideGeometry.resolveBufferRotationDegrees(
          rawWidth: 720,
          rawHeight: 1280,
          viewportSize: const Size(390, 560),
          sensorOrientation: 0,
        ),
        0,
      );
      expect(
        LesionGuideGeometry.resolveBufferRotationDegrees(
          rawWidth: 720,
          rawHeight: 1280,
          viewportSize: const Size(390, 560),
          sensorOrientation: 180,
        ),
        180,
      );
    });
  });
}
