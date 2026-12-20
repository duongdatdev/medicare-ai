import 'dart:typed_data';

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/skin_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('offline network separates close-up texture from mixed colors', () {
    expect(
      SkinClassifier.accepts(
        cbStd: 3,
        crStd: 4,
        sumStd: 2,
        lumaStd: 22,
        innerEdge: 18,
        outerEdge: 12,
      ),
      isTrue,
    );
    expect(
      SkinClassifier.accepts(
        cbStd: 18,
        crStd: 17,
        sumStd: 14,
        lumaStd: 54,
        innerEdge: 58,
        outerEdge: 65,
      ),
      isFalse,
    );
  });

  test('extended palette changes gradually across the old variance cutoff', () {
    double coverage(int amplitude) {
      final u = Uint8List(48 * 48);
      for (var i = 0; i < u.length; i++) {
        u[i] = 100 + (i.isEven ? amplitude : -amplitude);
      }
      return LesionFrameAnalyzer.sampleYuv420Chroma(
        yPlane: Uint8List(96 * 96),
        uPlane: u,
        vPlane: Uint8List(48 * 48)..fillRange(0, u.length, 137),
        width: 96,
        height: 96,
        yBytesPerRow: 96,
        uBytesPerRow: 48,
        vBytesPerRow: 48,
        guideFraction: 1,
      ).ratio;
    }

    expect(coverage(8), inExclusiveRange(0, 1));
    expect(coverage(8) - coverage(9), closeTo((81 - 64) / 56, 1e-6));
  });

  test('edge detail alone does not move a centered subject', () {
    final grid = Uint8List(96 * 96);
    for (var i = 0; i < grid.length; i++) {
      final x = i % 96 - 47.5, y = i ~/ 96 - 47.5;
      final r2 = x * x + y * y;
      grid[i] = r2 < 400
          ? 90
          : r2 > 1250
          ? 150 + i % 17
          : 158;
    }
    final result = LesionFrameAnalyzer.analyzeLumaGrid(
      grid,
      circularMask: true,
    );
    expect(result.framing, FramingState.ok);
    expect(result.primaryHint, isNot(contains('tổn thương')));
  });

  test('high apparent coverage cannot override a negative model result', () {
    final grid = Uint8List.fromList(List.generate(96 * 96, (i) => 90 + i % 97));
    final plain = LesionFrameAnalyzer.analyzeLumaGrid(grid);
    expect(plain.framing, FramingState.ok);
    final mixed = LesionFrameAnalyzer.analyzeLumaGrid(
      grid,
      chroma: (ratio: .93, cbStd: 18, crStd: 17, sumStd: 14),
    );
    expect(mixed.framing, FramingState.noSubject);
    expect(mixed.isReady, isFalse);
  });
}
