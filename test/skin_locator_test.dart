import 'dart:typed_data';
import 'dart:ui';

import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/lesion_guidance.dart';
import 'package:dacn_app/utils/skin_locator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const size = SkinTileGrid.size;
  const left = Rect.fromLTWH(8, 32, 24, 32);
  const right = Rect.fromLTWH(64, 32, 24, 32);
  final luma = Uint8List.fromList(
    List.generate(size * size, (i) => 140 + (i % 13)),
  );
  SkinTileGrid scene(List<Rect> patches) {
    final grid = SkinTileGrid();
    for (var i = 0; i < luma.length; i++) {
      final point = Offset((i % size).toDouble(), (i ~/ size).toDouble());
      final skin = patches.any((p) => p.contains(point));
      grid.add(i, skin ? 116 : 128, skin ? 144 : 128);
    }
    return grid;
  }

  test(
    'tile coordinates locate a patch independently of brightness contrast',
    () {
      final grid = scene([left]);
      final region = grid.locate(luma)!;
      expect(region.center.dx, closeTo(-28 / 48, 1e-6));
      expect(region.center.dy, closeTo(0, 1e-6));
      expect(region.coreCoverage, 0);
      expect(region.coverage, closeTo(12 / 144, 1e-6));
      expect(grid.locate(luma)!.center, region.center);
    },
  );

  test('competing regions and isolated tiles have no reliable center', () {
    expect(scene([left, right]).locate(luma), isNull);
    expect(scene([const Rect.fromLTWH(40, 40, 8, 8)]).locate(luma), isNull);
    expect(scene([]).locate(luma), isNull);
    expect(scene([left]).locate(Uint8List(10)), isNull);
  });

  test('missing samples cannot create a region or wrap across rows', () {
    final grid = SkinTileGrid();
    expect(grid.locate(luma), isNull);
    expect(
      scene([
        const Rect.fromLTWH(0, 32, 8, 24),
        const Rect.fromLTWH(88, 32, 8, 24),
      ]).locate(luma),
      isNull,
    );
  });

  test('dominant component beats a disconnected speck', () {
    expect(
      scene([right, const Rect.fromLTWH(8, 8, 8, 8)]).locate(luma)!.center.dx,
      greaterThan(.5),
    );
  });

  for (final (angle, direction) in [
    (0, CameraNudge.left),
    (90, CameraNudge.up),
    (180, CameraNudge.right),
    (270, CameraNudge.down),
  ]) {
    test('YUV and BGRA guide the same movement at $angle degrees', () {
      final bgra = Uint8List(size * size * 4);
      final u = Uint8List(size * size ~/ 4), v = Uint8List(size * size ~/ 4);
      for (var i = 0; i < size * size; i++) {
        final x = i % size, y = i ~/ size;
        final patch = left.contains(Offset(x.toDouble(), y.toDouble()));
        final j = (y ~/ 2) * (size ~/ 2) + x ~/ 2;
        u[j] = patch ? 116 : 128;
        v[j] = patch ? 144 : 128;
        final base = 120 + i % 13;
        bgra.setAll(
          i * 4,
          patch ? [base - 20, base, base + 34, 255] : [base, base, base, 255],
        );
      }
      const full = Rect.fromLTWH(0, 0, 1, 1);
      final yuv = LesionFrameAnalyzer.sampleYuv420Chroma(
        yPlane: luma,
        uPlane: u,
        vPlane: v,
        width: size,
        height: size,
        yBytesPerRow: size,
        uBytesPerRow: size ~/ 2,
        vBytesPerRow: size ~/ 2,
        normalizedRect: full,
        rotationDegrees: angle,
      );
      final rgb = LesionFrameAnalyzer.sampleBgraChroma(
        bgraBytes: bgra,
        width: size,
        height: size,
        bytesPerRow: size * 4,
        normalizedRect: full,
        rotationDegrees: angle,
      );
      for (final (grid, colors) in [
        (
          LesionFrameAnalyzer.sampleLumaPlane(
            yPlane: luma,
            width: size,
            height: size,
            bytesPerRow: size,
            normalizedRect: full,
            rotationDegrees: angle,
          ),
          yuv,
        ),
        (
          LesionFrameAnalyzer.sampleBgraPlane(
            bgraBytes: bgra,
            width: size,
            height: size,
            bytesPerRow: size * 4,
            normalizedRect: full,
            rotationDegrees: angle,
          ),
          rgb,
        ),
      ]) {
        final a = LesionFrameAnalyzer.analyzeLumaGrid(
          grid,
          chroma: colors,
          circularMask: true,
        );
        expect(a.skinRegion, isNotNull);
        expect(a.framing, FramingState.offCenter);
        final tracker = LesionGuidanceTracker()..addAnalysis(a);
        expect(tracker.nudge, isNull);
        tracker.addAnalysis(a);
        expect(tracker.nudge, direction);
        tracker.addAnalysis(
          LesionFrameAnalyzer.analyzeLumaGrid(
            Uint8List(size * size),
            chroma: colors,
            circularMask: true,
          ),
        );
        expect(tracker.nudge, isNull);
        expect(tracker.state, LesionCaptureGuidance.tooDark);
      }
    });
  }
}
