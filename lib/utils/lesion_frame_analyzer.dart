import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:image/image.dart' as img;

import 'lesion_guide_geometry.dart';

enum LightingState { ok, tooDark, tooBright }

enum SharpnessState { ok, blurry }

enum FramingState { ok, noSubject, offCenter }

/// Quality and frame-alignment assessment for a 1:1 skin lesion capture.
class LesionFrameAnalysis {
  const LesionFrameAnalysis({
    required this.lighting,
    required this.sharpness,
    required this.framing,
    required this.meanLuma,
    required this.sharpnessScore,
    required this.lumaStdDev,
    required this.centroidOffset,
  });

  final LightingState lighting;
  final SharpnessState sharpness;
  final FramingState framing;
  final double meanLuma;
  final double sharpnessScore;
  final double lumaStdDev;
  final double centroidOffset;

  bool get lightingOk => lighting == LightingState.ok;
  bool get sharpnessOk => sharpness == SharpnessState.ok;
  bool get framingOk => framing == FramingState.ok;
  bool get isReady => lightingOk && sharpnessOk && framingOk;

  String get lightingLabel => switch (lighting) {
    LightingState.ok => 'Đủ sáng',
    LightingState.tooDark => 'Hơi tối',
    LightingState.tooBright => 'Hơi chói',
  };

  String get sharpnessLabel => switch (sharpness) {
    SharpnessState.ok => 'Ảnh nét',
    SharpnessState.blurry => 'Hơi mờ',
  };

  String get framingLabel => switch (framing) {
    FramingState.ok => 'Khớp khung',
    FramingState.noSubject => 'Chưa vào khung',
    FramingState.offCenter => 'Lệch khung',
  };

  String get headline => isReady
      ? 'Đã khớp khung hình · Sẵn sàng chụp'
      : 'Chưa khớp khung hình · Hãy điều chỉnh';

  String get primaryHint {
    if (lighting == LightingState.tooDark) {
      return 'Ánh sáng hơi yếu — di chuyển ra nơi sáng hơn hoặc bật đèn flash.';
    }
    if (lighting == LightingState.tooBright) {
      return 'Ánh sáng quá gắt — tránh đèn chiếu trực tiếp gây lóa vùng da.';
    }
    if (framing == FramingState.noSubject) {
      return 'Chưa thấy rõ vùng da trong khung — đưa vùng cần khám vào giữa ô vuông.';
    }
    if (framing == FramingState.offCenter) {
      return 'Vùng tổn thương đang lệch mép — dịch nhẹ để nằm chính giữa khung vuông.';
    }
    if (sharpness == SharpnessState.blurry) {
      return 'Ảnh chưa đủ nét — giữ yên tay, cách vùng da khoảng 10–20 cm.';
    }
    return 'Vùng tổn thương nằm gọn trong khung, đủ sáng và rõ nét.';
  }

  List<String> get warnings {
    final items = <String>[];
    if (lighting == LightingState.tooDark) {
      items.add('Thiếu sáng');
    } else if (lighting == LightingState.tooBright) {
      items.add('Quá chói');
    }
    if (framing == FramingState.noSubject) {
      items.add('Chưa thấy vùng cần chụp trong khung');
    } else if (framing == FramingState.offCenter) {
      items.add('Vùng tổn thương lệch khỏi tâm khung');
    }
    if (sharpness == SharpnessState.blurry) {
      items.add('Ảnh hơi mờ / rung');
    }
    return items;
  }
}

/// Deterministic, dependency-light image framing and quality analyzer.
abstract final class LesionFrameAnalyzer {
  static const int gridSize = 96;
  static const double minMeanLuma = 55.0;
  static const double maxMeanLuma = 218.0;
  static const double minSharpnessVariance = 45.0;
  static const double minSubjectStdDev = 7.5;
  static const double maxCentroidOffset = 0.42;
  static const double minSkinPixelRatio = 0.55;

  /// Permissive skin/lesion tone check in RGB covering Fitzpatrick I–VI,
  /// erythema, brown/dark lesions, and warm tones while rejecting green walls,
  /// purple/blue blocks, and neutral B&W checkerboards.
  static bool isSkinLikeRgb(int r, int g, int b) {
    final luma = (299 * r + 587 * g + 114 * b) ~/ 1000;
    if (luma < 55) {
      return r >= b && g <= r + 10;
    }
    return (r - b) >= 8 && r >= g - 4 && (g - r) <= 10;
  }

  /// Permissive skin/lesion tone check in YCbCr (`0..255` planes).
  static bool isSkinLikeYuv(int y, int cb, int cr) {
    if (y < 55) {
      return cr >= 127 && cb <= 134;
    }
    return cr >= 131 && cr <= 188 && cb >= 72 && cb <= 130;
  }

  /// Analyzes a square [gridSize]x[gridSize] grayscale luma grid (`0..255`).
  ///
  /// When [circularMask] is `true`, pixels outside the inscribed circle are
  /// ignored so the 4 square corners do not skew brightness, contrast, or
  /// centering estimates. When [skinRatio] is provided (`0..1`), frames with
  /// too few skin-like pixels are reported as [FramingState.noSubject].
  static LesionFrameAnalysis analyzeLumaGrid(
    Uint8List luma, {
    int size = gridSize,
    bool circularMask = false,
    double? skinRatio,
  }) {
    final total = size * size;
    if (luma.length < total || size < 16) {
      return const LesionFrameAnalysis(
        lighting: LightingState.tooDark,
        sharpness: SharpnessState.blurry,
        framing: FramingState.noSubject,
        meanLuma: 0,
        sharpnessScore: 0,
        lumaStdDev: 0,
        centroidOffset: 1,
      );
    }

    final half = (size - 1) / 2.0;
    final margin = math.max(2, (size * 0.15).round());
    final lapStart = math.max(1, (size * 0.10).round());
    final lapEnd = math.min(size - 1, size - lapStart);
    final innerMin = (size * 0.22).round();
    final innerMax = (size * 0.78).round();
    final coreMin = (size * 0.30).round();
    final coreMax = (size * 0.70).round();

    const outerAnnulusMinR2 = 0.72 * 0.72;
    const lapMaskR2 = 0.85 * 0.85;
    const centerMaskR2 = 0.56 * 0.56;
    const coreMaskR2 = 0.42 * 0.42;

    var sum = 0.0;
    var sumSq = 0.0;
    var sampleCount = 0;

    final outerHist = Int32List(256);
    var outerCount = 0;

    for (var y = 0; y < size; y++) {
      final ny = (y - half) / half;
      final ny2 = ny * ny;
      for (var x = 0; x < size; x++) {
        final nx = (x - half) / half;
        final r2 = nx * nx + ny2;
        if (circularMask && r2 > 1.0) continue;

        final iv = luma[y * size + x].clamp(0, 255);
        final v = iv.toDouble();
        sum += v;
        sumSq += v * v;
        sampleCount++;

        final inOuter = circularMask
            ? r2 >= outerAnnulusMinR2
            : (x < margin ||
                x >= size - margin ||
                y < margin ||
                y >= size - margin);
        if (inOuter) {
          outerHist[iv]++;
          outerCount++;
        }
      }
    }

    final mean = sampleCount > 0 ? sum / sampleCount : 0.0;
    final variance = sampleCount > 0
        ? math.max(0.0, (sumSq / sampleCount) - (mean * mean))
        : 0.0;
    final stdDev = math.sqrt(variance);

    // Histogram-based median prevents an off-center lesion overlapping the
    // border from dragging the background baseline down.
    var outerMedian = mean;
    if (outerCount > 0) {
      final target = outerCount ~/ 2;
      var cumulative = 0;
      for (var bin = 0; bin < 256; bin++) {
        cumulative += outerHist[bin];
        if (cumulative > target) {
          outerMedian = bin.toDouble();
          break;
        }
      }
    }

    // Laplacian variance + salience centroid inside the ROI.
    var lapSum = 0.0;
    var lapSqSum = 0.0;
    var lapCount = 0;

    var centerEdgeSum = 0.0;
    var centerEdgeCount = 0;
    var outerEdgeSum = 0.0;
    var outerEdgeCount = 0;

    var weightSum = 0.0;
    var weightedX = 0.0;
    var weightedY = 0.0;
    var coreSalienceSum = 0.0;

    for (var y = 1; y < size - 1; y++) {
      final ny = (y - half) / half;
      final ny2 = ny * ny;
      for (var x = 1; x < size - 1; x++) {
        final nx = (x - half) / half;
        final r2 = nx * nx + ny2;
        if (circularMask && r2 > 1.0) continue;

        final idx = y * size + x;
        final c = luma[idx].toDouble();
        final lap =
            (4.0 * c) -
            luma[idx - 1] -
            luma[idx + 1] -
            luma[idx - size] -
            luma[idx + size];
        final absLap = lap.abs();

        final inLapRoi = circularMask
            ? r2 <= lapMaskR2
            : (x >= lapStart && x < lapEnd && y >= lapStart && y < lapEnd);
        if (inLapRoi) {
          lapSum += lap;
          lapSqSum += lap * lap;
          lapCount++;
        }

        final inInner = circularMask
            ? r2 <= centerMaskR2
            : (x >= innerMin && x < innerMax && y >= innerMin && y < innerMax);
        final inOuter = circularMask
            ? r2 >= outerAnnulusMinR2
            : (x < margin ||
                x >= size - margin ||
                y < margin ||
                y >= size - margin);
        if (inInner) {
          centerEdgeSum += absLap;
          centerEdgeCount++;
        } else if (inOuter) {
          outerEdgeSum += absLap;
          outerEdgeCount++;
        }

        final salience = (c - outerMedian).abs() + (absLap * 0.35);
        if (salience > 12.0) {
          weightSum += salience;
          weightedX += nx * salience;
          weightedY += ny * salience;
          final inCore = circularMask
              ? r2 <= coreMaskR2
              : (x >= coreMin && x < coreMax && y >= coreMin && y < coreMax);
          if (inCore) {
            coreSalienceSum += salience;
          }
        }
      }
    }

    final lapMean = lapCount > 0 ? lapSum / lapCount : 0.0;
    final sharpnessScore = lapCount > 0
        ? math.max(0.0, (lapSqSum / lapCount) - (lapMean * lapMean))
        : 0.0;

    final centroidOffset = weightSum > 0
        ? math.sqrt(
            math.pow(weightedX / weightSum, 2) +
                math.pow(weightedY / weightSum, 2),
          )
        : 0.0;

    final centerEdgeMean =
        centerEdgeCount > 0 ? centerEdgeSum / centerEdgeCount : 0.0;
    final outerEdgeMean =
        outerEdgeCount > 0 ? outerEdgeSum / outerEdgeCount : 0.0;

    final LightingState lighting;
    if (mean < minMeanLuma) {
      lighting = LightingState.tooDark;
    } else if (mean > maxMeanLuma) {
      lighting = LightingState.tooBright;
    } else {
      lighting = LightingState.ok;
    }

    final sharpness = sharpnessScore >= minSharpnessVariance
        ? SharpnessState.ok
        : SharpnessState.blurry;

    final lowCoreSalience =
        weightSum > 0 && (coreSalienceSum / weightSum) < 0.12;

    final FramingState framing;
    if ((skinRatio != null && skinRatio < minSkinPixelRatio) ||
        (stdDev < minSubjectStdDev && centerEdgeMean < 3.0)) {
      framing = FramingState.noSubject;
    } else if (centroidOffset > maxCentroidOffset ||
        (outerEdgeMean > centerEdgeMean * 1.65 && outerEdgeMean > 10.0) ||
        (stdDev >= minSubjectStdDev && lowCoreSalience)) {
      framing = FramingState.offCenter;
    } else {
      framing = FramingState.ok;
    }

    return LesionFrameAnalysis(
      lighting: lighting,
      sharpness: sharpness,
      framing: framing,
      meanLuma: mean,
      sharpnessScore: sharpnessScore,
      lumaStdDev: stdDev,
      centroidOffset: centroidOffset,
    );
  }

  /// Extracts a square [gridSize]x[gridSize] grid from raw YUV420/NV21
  /// Y-plane bytes without allocating an intermediate full-frame image.
  ///
  /// When [normalizedRect] is provided, it is interpreted in upright display
  /// coordinates and mapped back to raw sensor coordinates via
  /// [rotationDegrees].
  static Uint8List sampleLumaPlane({
    required Uint8List yPlane,
    required int width,
    required int height,
    required int bytesPerRow,
    int bytesPerPixel = 1,
    double guideFraction = 0.72,
    Rect? normalizedRect,
    int rotationDegrees = 0,
    int targetSize = gridSize,
  }) {
    final out = Uint8List(targetSize * targetSize);
    if (width <= 0 || height <= 0 || yPlane.isEmpty) return out;

    if (normalizedRect != null) {
      for (var gy = 0; gy < targetSize; gy++) {
        final v = normalizedRect.top +
            ((gy + 0.5) / targetSize) * normalizedRect.height;
        for (var gx = 0; gx < targetSize; gx++) {
          final u = normalizedRect.left +
              ((gx + 0.5) / targetSize) * normalizedRect.width;
          final mapped = LesionGuideGeometry.mapDisplayToBufferNormalized(
            Offset(u, v),
            rotationDegrees,
          );
          final sx = (mapped.dx * width).floor().clamp(0, width - 1).toInt();
          final sy = (mapped.dy * height).floor().clamp(0, height - 1).toInt();
          final idx = sy * bytesPerRow + sx * bytesPerPixel;
          if (idx >= 0 && idx < yPlane.length) {
            out[gy * targetSize + gx] = yPlane[idx];
          }
        }
      }
      return out;
    }

    final cropSide = (math.min(width, height) * guideFraction)
        .round()
        .clamp(16, math.min(width, height))
        .toInt();
    final startX = (width - cropSide) ~/ 2;
    final startY = (height - cropSide) ~/ 2;

    for (var gy = 0; gy < targetSize; gy++) {
      final sy = startY +
          ((gy + 0.5) * cropSide / targetSize)
              .floor()
              .clamp(0, cropSide - 1)
              .toInt();
      final rowOffset = sy * bytesPerRow;
      for (var gx = 0; gx < targetSize; gx++) {
        final sx = startX +
            ((gx + 0.5) * cropSide / targetSize)
                .floor()
                .clamp(0, cropSide - 1)
                .toInt();
        final idx = rowOffset + sx * bytesPerPixel;
        if (idx >= 0 && idx < yPlane.length) {
          out[gy * targetSize + gx] = yPlane[idx];
        }
      }
    }
    return out;
  }

  /// Extracts a square [gridSize]x[gridSize] grayscale grid from BGRA8888 bytes.
  ///
  /// When [normalizedRect] is provided, it is interpreted in upright display
  /// coordinates and mapped back to raw sensor coordinates via
  /// [rotationDegrees].
  static Uint8List sampleBgraPlane({
    required Uint8List bgraBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    double guideFraction = 0.72,
    Rect? normalizedRect,
    int rotationDegrees = 0,
    int targetSize = gridSize,
  }) {
    final out = Uint8List(targetSize * targetSize);
    if (width <= 0 || height <= 0 || bgraBytes.isEmpty) return out;

    if (normalizedRect != null) {
      for (var gy = 0; gy < targetSize; gy++) {
        final v = normalizedRect.top +
            ((gy + 0.5) / targetSize) * normalizedRect.height;
        for (var gx = 0; gx < targetSize; gx++) {
          final u = normalizedRect.left +
              ((gx + 0.5) / targetSize) * normalizedRect.width;
          final mapped = LesionGuideGeometry.mapDisplayToBufferNormalized(
            Offset(u, v),
            rotationDegrees,
          );
          final sx = (mapped.dx * width).floor().clamp(0, width - 1).toInt();
          final sy = (mapped.dy * height).floor().clamp(0, height - 1).toInt();
          final idx = sy * bytesPerRow + sx * 4;
          if (idx >= 0 && idx + 2 < bgraBytes.length) {
            final b = bgraBytes[idx];
            final g = bgraBytes[idx + 1];
            final r = bgraBytes[idx + 2];
            out[gy * targetSize + gx] = ((299 * r + 587 * g + 114 * b) ~/ 1000)
                .clamp(0, 255)
                .toInt();
          }
        }
      }
      return out;
    }

    final cropSide = (math.min(width, height) * guideFraction)
        .round()
        .clamp(16, math.min(width, height))
        .toInt();
    final startX = (width - cropSide) ~/ 2;
    final startY = (height - cropSide) ~/ 2;

    for (var gy = 0; gy < targetSize; gy++) {
      final sy = startY +
          ((gy + 0.5) * cropSide / targetSize)
              .floor()
              .clamp(0, cropSide - 1)
              .toInt();
      final rowOffset = sy * bytesPerRow;
      for (var gx = 0; gx < targetSize; gx++) {
        final sx = startX +
            ((gx + 0.5) * cropSide / targetSize)
                .floor()
                .clamp(0, cropSide - 1)
                .toInt();
        final idx = rowOffset + sx * 4;
        if (idx >= 0 && idx + 2 < bgraBytes.length) {
          final b = bgraBytes[idx];
          final g = bgraBytes[idx + 1];
          final r = bgraBytes[idx + 2];
          out[gy * targetSize + gx] = ((299 * r + 587 * g + 114 * b) ~/ 1000)
              .clamp(0, 255)
              .toInt();
        }
      }
    }
    return out;
  }

  /// Computes the ratio (`0..1`) of skin-like pixels inside the sampled ROI
  /// from raw YUV420 planes.
  static double sampleYuv420SkinRatio({
    required Uint8List yPlane,
    required Uint8List uPlane,
    required Uint8List vPlane,
    required int width,
    required int height,
    required int yBytesPerRow,
    required int uBytesPerRow,
    required int vBytesPerRow,
    int yBytesPerPixel = 1,
    int uBytesPerPixel = 1,
    int vBytesPerPixel = 1,
    Rect? normalizedRect,
    int rotationDegrees = 0,
    double guideFraction = 0.70,
    bool circularMask = true,
    int targetSize = gridSize,
  }) {
    if (width <= 0 ||
        height <= 0 ||
        yPlane.isEmpty ||
        uPlane.isEmpty ||
        vPlane.isEmpty) {
      return 0.0;
    }

    final rect = normalizedRect ??
        Rect.fromCenter(
          center: const Offset(0.5, 0.5),
          width: guideFraction,
          height: guideFraction,
        );
    final half = (targetSize - 1) / 2.0;
    var skinCount = 0;
    var totalCount = 0;

    for (var gy = 0; gy < targetSize; gy++) {
      final ny = (gy - half) / half;
      final ny2 = ny * ny;
      final v = rect.top + ((gy + 0.5) / targetSize) * rect.height;
      for (var gx = 0; gx < targetSize; gx++) {
        final nx = (gx - half) / half;
        if (circularMask && (nx * nx + ny2) > 1.0) continue;

        final u = rect.left + ((gx + 0.5) / targetSize) * rect.width;
        final mapped = LesionGuideGeometry.mapDisplayToBufferNormalized(
          Offset(u, v),
          rotationDegrees,
        );
        final sx = (mapped.dx * width).floor().clamp(0, width - 1).toInt();
        final sy = (mapped.dy * height).floor().clamp(0, height - 1).toInt();
        final yIdx = sy * yBytesPerRow + sx * yBytesPerPixel;
        final uvX = sx >> 1;
        final uvY = sy >> 1;
        final uIdx = uvY * uBytesPerRow + uvX * uBytesPerPixel;
        final vIdx = uvY * vBytesPerRow + uvX * vBytesPerPixel;
        if (yIdx >= 0 &&
            yIdx < yPlane.length &&
            uIdx >= 0 &&
            uIdx < uPlane.length &&
            vIdx >= 0 &&
            vIdx < vPlane.length) {
          totalCount++;
          if (isSkinLikeYuv(yPlane[yIdx], uPlane[uIdx], vPlane[vIdx])) {
            skinCount++;
          }
        }
      }
    }

    return totalCount > 0 ? skinCount / totalCount : 0.0;
  }

  /// Computes the ratio (`0..1`) of skin-like pixels inside the sampled ROI
  /// from raw BGRA8888 bytes.
  static double sampleBgraSkinRatio({
    required Uint8List bgraBytes,
    required int width,
    required int height,
    required int bytesPerRow,
    Rect? normalizedRect,
    int rotationDegrees = 0,
    double guideFraction = 0.70,
    bool circularMask = true,
    int targetSize = gridSize,
  }) {
    if (width <= 0 || height <= 0 || bgraBytes.isEmpty) return 0.0;

    final rect = normalizedRect ??
        Rect.fromCenter(
          center: const Offset(0.5, 0.5),
          width: guideFraction,
          height: guideFraction,
        );
    final half = (targetSize - 1) / 2.0;
    var skinCount = 0;
    var totalCount = 0;

    for (var gy = 0; gy < targetSize; gy++) {
      final ny = (gy - half) / half;
      final ny2 = ny * ny;
      final v = rect.top + ((gy + 0.5) / targetSize) * rect.height;
      for (var gx = 0; gx < targetSize; gx++) {
        final nx = (gx - half) / half;
        if (circularMask && (nx * nx + ny2) > 1.0) continue;

        final u = rect.left + ((gx + 0.5) / targetSize) * rect.width;
        final mapped = LesionGuideGeometry.mapDisplayToBufferNormalized(
          Offset(u, v),
          rotationDegrees,
        );
        final sx = (mapped.dx * width).floor().clamp(0, width - 1).toInt();
        final sy = (mapped.dy * height).floor().clamp(0, height - 1).toInt();
        final idx = sy * bytesPerRow + sx * 4;
        if (idx >= 0 && idx + 2 < bgraBytes.length) {
          totalCount++;
          final b = bgraBytes[idx];
          final g = bgraBytes[idx + 1];
          final r = bgraBytes[idx + 2];
          if (isSkinLikeRgb(r, g, b)) {
            skinCount++;
          }
        }
      }
    }

    return totalCount > 0 ? skinCount / totalCount : 0.0;
  }

  /// Analyzes already-cropped 1:1 encoded image bytes (JPEG/PNG).
  static LesionFrameAnalysis analyzeCroppedBytes(Uint8List imageBytes) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      return const LesionFrameAnalysis(
        lighting: LightingState.tooDark,
        sharpness: SharpnessState.blurry,
        framing: FramingState.noSubject,
        meanLuma: 0,
        sharpnessScore: 0,
        lumaStdDev: 0,
        centroidOffset: 1,
      );
    }
    final oriented = img.bakeOrientation(decoded);
    return analyzeImage(oriented);
  }

  /// Analyzes a decoded [img.Image] directly by sampling its centered square.
  static LesionFrameAnalysis analyzeImage(
    img.Image image, {
    double guideFraction = 1.0,
  }) {
    final w = image.width;
    final h = image.height;
    final cropSide = (math.min(w, h) * guideFraction)
        .round()
        .clamp(16, math.min(w, h))
        .toInt();
    final startX = (w - cropSide) ~/ 2;
    final startY = (h - cropSide) ~/ 2;

    final grid = Uint8List(gridSize * gridSize);
    var skinCount = 0;
    for (var gy = 0; gy < gridSize; gy++) {
      final sy = startY +
          ((gy + 0.5) * cropSide / gridSize)
              .floor()
              .clamp(0, cropSide - 1)
              .toInt();
      for (var gx = 0; gx < gridSize; gx++) {
        final sx = startX +
            ((gx + 0.5) * cropSide / gridSize)
                .floor()
                .clamp(0, cropSide - 1)
                .toInt();
        final pixel = image.getPixel(sx, sy);
        final r = pixel.r.round().clamp(0, 255).toInt();
        final g = pixel.g.round().clamp(0, 255).toInt();
        final b = pixel.b.round().clamp(0, 255).toInt();
        if (isSkinLikeRgb(r, g, b)) {
          skinCount++;
        }
        final luma = ((299 * r + 587 * g + 114 * b) / 1000)
            .round()
            .clamp(0, 255)
            .toInt();
        grid[gy * gridSize + gx] = luma;
      }
    }
    return analyzeLumaGrid(
      grid,
      size: gridSize,
      skinRatio: skinCount / (gridSize * gridSize),
    );
  }

  /// Crops a decoded [oriented] image to a 1:1 square using [normalizedRect]
  /// (`0..1`), or centered square with [guideFraction] when omitted.
  static img.Image cropImageSquare(
    img.Image oriented, {
    Rect? normalizedRect,
    double guideFraction = 0.72,
    int maxDimension = 1280,
  }) {
    final w = oriented.width;
    final h = oriented.height;

    late final int cropX;
    late final int cropY;
    late final int cropSize;

    if (normalizedRect != null) {
      final left = (normalizedRect.left * w).round().clamp(0, w - 1).toInt();
      final top = (normalizedRect.top * h).round().clamp(0, h - 1).toInt();
      final right = (normalizedRect.right * w)
          .round()
          .clamp(left + 1, w)
          .toInt();
      final bottom = (normalizedRect.bottom * h)
          .round()
          .clamp(top + 1, h)
          .toInt();
      final rawW = right - left;
      final rawH = bottom - top;
      cropSize = math.min(rawW, rawH).clamp(16, math.min(w, h)).toInt();
      cropX = (left + (rawW - cropSize) ~/ 2).clamp(0, w - cropSize).toInt();
      cropY = (top + (rawH - cropSize) ~/ 2).clamp(0, h - cropSize).toInt();
    } else {
      cropSize = (math.min(w, h) * guideFraction)
          .round()
          .clamp(16, math.min(w, h))
          .toInt();
      cropX = (w - cropSize) ~/ 2;
      cropY = (h - cropSize) ~/ 2;
    }

    var cropped = img.copyCrop(
      oriented,
      x: cropX,
      y: cropY,
      width: cropSize,
      height: cropSize,
    );

    if (cropped.width > maxDimension) {
      cropped = img.copyResize(
        cropped,
        width: maxDimension,
        height: maxDimension,
        interpolation: img.Interpolation.linear,
      );
    }

    return cropped;
  }

  /// Crops [imageBytes] to a 1:1 square using [normalizedRect] (values in `0..1`),
  /// or centered square with [guideFraction] if [normalizedRect] is omitted.
  static Uint8List cropSquareFrame(
    Uint8List imageBytes, {
    Rect? normalizedRect,
    double guideFraction = 0.72,
    int maxDimension = 1280,
    int jpegQuality = 90,
  }) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw const FormatException('Không đọc được dữ liệu ảnh');
    }
    final cropped = cropImageSquare(
      img.bakeOrientation(decoded),
      normalizedRect: normalizedRect,
      guideFraction: guideFraction,
      maxDimension: maxDimension,
    );
    return Uint8List.fromList(img.encodeJpg(cropped, quality: jpegQuality));
  }
}
