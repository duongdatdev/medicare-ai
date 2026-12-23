import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// Shared geometry for the circular lesion capture overlay, preview sampling
/// ROI, and 1:1 square capture crop.
class LesionGuideGeometry {
  const LesionGuideGeometry({
    required this.viewportSize,
    required this.center,
    required this.outerDiameter,
    required this.innerDiameter,
    required this.outerRect,
  });

  static const double defaultOuterWidthFraction = 0.70;
  static const double defaultInnerToOuterRatio = 0.20;

  final Size viewportSize;
  final Offset center;
  final double outerDiameter;
  final double innerDiameter;
  final Rect outerRect;

  double get outerRadius => outerDiameter / 2.0;
  double get innerRadius => innerDiameter / 2.0;
  bool get isEmpty => viewportSize.isEmpty || outerDiameter <= 0;

  factory LesionGuideGeometry.compute({
    required Size viewportSize,
    double topReserved = 0.0,
    double bottomReserved = 0.0,
    double outerWidthFraction = defaultOuterWidthFraction,
    double innerToOuterRatio = defaultInnerToOuterRatio,
  }) {
    if (viewportSize.isEmpty ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return const LesionGuideGeometry(
        viewportSize: Size.zero,
        center: Offset.zero,
        outerDiameter: 0,
        innerDiameter: 0,
        outerRect: Rect.zero,
      );
    }

    final usableTop = topReserved.clamp(0.0, viewportSize.height * 0.4);
    final minBottom = math.min(viewportSize.height, usableTop + 80.0);
    final usableBottom = (viewportSize.height - bottomReserved).clamp(
      minBottom,
      viewportSize.height,
    );
    final usableHeight = math.max(1.0, usableBottom - usableTop);

    final maxByHeight = math.max(80.0, usableHeight - 56.0);
    final maxByWidth = math.max(80.0, viewportSize.width - 32.0);
    final maxDiameter = math.min(maxByWidth, maxByHeight);
    final minDiameter = math.min(80.0, maxDiameter);

    final outerDiameter = (viewportSize.width * outerWidthFraction)
        .clamp(minDiameter, maxDiameter)
        .toDouble();
    final center = Offset(
      viewportSize.width / 2.0,
      usableTop + usableHeight / 2.0,
    );
    final outerRect = Rect.fromCenter(
      center: center,
      width: outerDiameter,
      height: outerDiameter,
    );
    final innerDiameter = outerDiameter * innerToOuterRatio;

    return LesionGuideGeometry(
      viewportSize: viewportSize,
      center: center,
      outerDiameter: outerDiameter,
      innerDiameter: innerDiameter,
      outerRect: outerRect,
    );
  }

  /// Maps [outerRect] from the visible `BoxFit.cover` viewport into normalized
  /// `[0..1]` coordinates of the upright display-oriented preview frame.
  Rect normalizedOrientedCropRect({required Size rawPreviewSize}) {
    if (viewportSize.isEmpty ||
        rawPreviewSize.isEmpty ||
        outerDiameter <= 0 ||
        rawPreviewSize.width <= 0 ||
        rawPreviewSize.height <= 0) {
      return Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: defaultOuterWidthFraction,
        height: defaultOuterWidthFraction,
      );
    }

    return Rect.fromPoints(
      normalizedPreviewPoint(outerRect.topLeft, rawPreviewSize: rawPreviewSize),
      normalizedPreviewPoint(
        outerRect.bottomRight,
        rawPreviewSize: rawPreviewSize,
      ),
    );
  }

  /// Invert the centered BoxFit.cover used by the upright camera preview.
  /// The camera plugin expects focus and exposure points in this space.
  Offset normalizedPreviewPoint(Offset local, {required Size rawPreviewSize}) {
    if (viewportSize.isEmpty || rawPreviewSize.isEmpty) {
      return const Offset(.5, .5);
    }
    final vw = viewportSize.width;
    final vh = viewportSize.height;
    final portraitViewport = vh >= vw;
    final orientedW = portraitViewport
        ? math.min(rawPreviewSize.width, rawPreviewSize.height)
        : math.max(rawPreviewSize.width, rawPreviewSize.height);
    final orientedH = portraitViewport
        ? math.max(rawPreviewSize.width, rawPreviewSize.height)
        : math.min(rawPreviewSize.width, rawPreviewSize.height);

    final coverScale = math.max(vw / orientedW, vh / orientedH);
    final renderedW = orientedW * coverScale;
    final renderedH = orientedH * coverScale;
    final offsetX = (vw - renderedW) / 2.0;
    final offsetY = (vh - renderedH) / 2.0;

    return Offset(
      ((local.dx - offsetX) / renderedW).clamp(0.0, 1.0),
      ((local.dy - offsetY) / renderedH).clamp(0.0, 1.0),
    );
  }

  /// Determines the clockwise rotation (0, 90, 180, 270) required to align
  /// a raw camera image buffer with the upright viewport.
  static int resolveBufferRotationDegrees({
    required int rawWidth,
    required int rawHeight,
    required Size viewportSize,
    required int sensorOrientation,
  }) {
    final normalized = ((sensorOrientation % 360) + 360) % 360;
    final rawPortrait = rawHeight >= rawWidth;
    final viewPortrait = viewportSize.height >= viewportSize.width;

    if (rawPortrait == viewPortrait) {
      return normalized == 180 ? 180 : 0;
    }
    if (normalized == 90 || normalized == 270) {
      return normalized;
    }
    return 90;
  }

  /// Maps normalized upright display coordinates `(u, v)` back to normalized
  /// raw sensor buffer coordinates `(su, sv)` given [rotationDegrees].
  static Offset mapDisplayToBufferNormalized(
    Offset displayUv,
    int rotationDegrees,
  ) {
    final deg = ((rotationDegrees % 360) + 360) % 360;
    final u = displayUv.dx;
    final v = displayUv.dy;
    return switch (deg) {
      90 => Offset(v, 1.0 - u),
      180 => Offset(1.0 - u, 1.0 - v),
      270 => Offset(1.0 - v, u),
      _ => Offset(u, v),
    };
  }
}
