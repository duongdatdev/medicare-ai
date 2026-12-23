import 'dart:typed_data';

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/lesion_guidance.dart';
import 'package:dacn_app/utils/skin_locator.dart';
import 'package:dacn_app/utils/skin_segmenter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _MaskModel implements SkinSegmenter {
  final mask = Uint8List(24 * 24);

  @override
  Uint8List predict(Uint8List luma, Uint16List uv) => mask;

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('INT8 skin components', () {
    late Uint8List mask;
    setUp(() => mask = Uint8List(24 * 24));

    test('full circular guide stays centered across all 448 samples', () {
      mask.fillRange(0, mask.length, 64);
      final region = SkinTileGrid.fromMask(mask, circular: true)!;
      expect(region.coverage, 1);
      expect(region.coreCoverage, 1);
      expect(region.center.distance, 0);
    });

    test('confidence averages raw central scores and ignores the rim', () {
      mask.fillRange(0, mask.length, 255);
      for (var row = 6; row < 18; row++) {
        mask.fillRange(row * 24 + 6, row * 24 + 18, 128);
      }
      expect(SkinTileGrid.centerConfidence(mask), .5);
      expect(SkinTileGrid.centerConfidence(Uint8List(0)), 0);
    });

    test('rejects weak probabilities, noise and malformed output', () {
      mask.fillRange(0, mask.length, 63);
      mask.fillRange(0, 23, 255);
      expect(SkinTileGrid.fromMask(mask, circular: false), isNull);
      expect(SkinTileGrid.fromMask(Uint8List(575), circular: false), isNull);
    });

    test('localizes one patch and abstains on two matching patches', () {
      for (var row = 8; row < 16; row++) {
        mask.fillRange(row * 24 + 1, row * 24 + 7, 200);
      }
      final region = SkinTileGrid.fromMask(mask, circular: true)!;
      expect(region.center.dx, closeTo(-2 / 3, .001));
      expect(region.center.dy, 0);
      expect(region.coreCoverage, 0);
      for (var row = 8; row < 16; row++) {
        mask.fillRange(row * 24 + 17, row * 24 + 23, 200);
      }
      expect(SkinTileGrid.fromMask(mask, circular: true), isNull);
    });
  });

  group('warm scene accepted by the whole-frame classifier', () {
    late _MaskModel model;
    late img.Image scene;
    LesionFrameAnalysis analyze() =>
        LesionFrameAnalyzer.analyzeImage(scene, segmenter: model);

    setUp(() {
      model = _MaskModel();
      scene = img.Image(width: 96, height: 96);
      for (final pixel in scene) {
        final dx = pixel.x - 48, dy = pixel.y - 48;
        final v = dx * dx + dy * dy < 324 ? 90 : 168;
        pixel.setRgb(v, v - 8, v - 12);
      }
      expect(LesionFrameAnalyzer.analyzeImage(scene).isReady, isTrue);
    });

    test('empty segmentation immediately withdraws a stable green ring', () {
      final tracker = LesionGuidanceTracker();
      model.mask.fillRange(0, model.mask.length, 255);
      for (var i = 0; i < 3; i++) {
        tracker.addAnalysis(analyze());
      }
      expect(tracker.isReady, isTrue);
      model.mask.fillRange(0, model.mask.length, 0);
      expect(tracker.addAnalysis(analyze()), LesionCaptureGuidance.noSkin);
      expect(tracker.consecutiveReady, 0);
      expect(tracker.nudge, isNull);
      expect(tracker.state.showReadyCheckmark, isFalse);
    });

    test('a connected mask with uncertain probabilities is insufficient', () {
      model.mask.fillRange(0, model.mask.length, 80);
      final frame = analyze();
      expect(frame.skinRegion!.coverage, 1);
      expect(frame.framing, FramingState.noSubject);
    });

    test('rejects long seams of either polarity on uniform surfaces', () {
      model.mask.fillRange(0, model.mask.length, 255);
      for (final horizontal in [true, false]) {
        for (final reversed in [true, false]) {
          for (final p in scene) {
            final coordinate = horizontal ? p.y : p.x;
            final value = (coordinate < 54) == reversed ? 135 : 183;
            p.setRgb(value, value - 25, value - 40);
          }
          final frame = analyze();
          expect(frame.lightingOk, isTrue);
          expect(frame.sharpnessOk, isTrue);
          expect(frame.framing, FramingState.noSubject);
        }
      }
    });

    test('a confident central patch can outweigh a contrasting background', () {
      for (final p in scene) {
        final dx = p.x - 48, dy = p.y - 48;
        final v = dx * dx + dy * dy < 32 * 32 ? 72 : 210;
        p.setRgb(v, v - 20, v - 30);
      }
      for (final value in [128, 200]) {
        for (var y = 4; y < 20; y++) {
          model.mask.fillRange(y * 24 + 4, y * 24 + 20, value);
        }
        final frame = analyze();
        expect(frame.lumaStdDev, greaterThan(65));
        expect(frame.isReady, value == 200);
      }
    });

    test('even strong segmentation cannot turn a flat frame green', () {
      model.mask.fillRange(0, model.mask.length, 255);
      for (final p in scene) {
        p.setRgb(168, 150, 140);
      }
      final frame = analyze();
      expect(frame.framing, FramingState.noSubject);
      expect(frame.sharpness, SharpnessState.blurry);
    });

    test('a tiny center patch does not qualify the whole frame', () {
      for (var row = 9; row < 15; row++) {
        model.mask.fillRange(row * 24 + 9, row * 24 + 15, 255);
      }
      final result = analyze();
      expect(result.skinRegion, isNotNull);
      expect(result.framing, FramingState.noSubject);
    });

    test('a ring of skin around an empty center is not ready', () {
      model.mask.fillRange(0, model.mask.length, 255);
      for (var row = 8; row < 16; row++) {
        model.mask.fillRange(row * 24 + 8, row * 24 + 16, 0);
      }
      expect(analyze().framing, FramingState.noSubject);
    });
  });

  test('missing model keeps the original frame analyzer available', () {
    final image = img.Image(width: 96, height: 96);
    final analysis = SkinSegmenter.scoped(
      null,
      (model) => LesionFrameAnalyzer.analyzeImage(image, segmenter: model),
    );
    expect(analysis.segmented, isFalse);
    expect(analysis.isReady, isFalse);
  });

  test(
    'bundled model runs on JPEG and cannot override exposure checks',
    () async {
      final bytes = await SkinSegmenter.load();
      expect(bytes, isNotNull);
      final model = SkinSegmenter(bytes!);
      addTearDown(model.close);
      final image = img.Image(width: 96, height: 96);
      final (_, analysis) = LesionFrameAnalyzer.prepareJpeg(
        image,
        segmenter: model,
      );
      expect(analysis.segmented, isTrue);
      expect(analysis.lighting, LightingState.tooDark);
      expect(analysis.isReady, isFalse);
      model.close();
      expect(
        LesionFrameAnalyzer.analyzeImage(image, segmenter: model).segmented,
        isFalse,
      );
    },
  );
}
