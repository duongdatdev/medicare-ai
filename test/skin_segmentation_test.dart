import 'dart:typed_data';

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/skin_locator.dart';
import 'package:dacn_app/utils/skin_segmenter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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
