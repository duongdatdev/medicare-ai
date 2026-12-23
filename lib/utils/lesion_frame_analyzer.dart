import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:image/image.dart' as img;

import 'lesion_guide_geometry.dart';
import 'skin_classifier.dart';
import 'skin_locator.dart';
import 'skin_segmenter.dart';

enum LightingState { ok, tooDark, tooBright }

enum SharpnessState { ok, blurry }

enum FramingState { ok, noSubject, offCenter }

/// Movement of the rear camera in upright preview coordinates.
enum CameraNudge {
  left('Dịch máy sang trái'),
  right('Dịch máy sang phải'),
  up('Dịch máy lên trên'),
  down('Dịch máy xuống dưới');

  const CameraNudge(this.label);
  final String label;
}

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
    this.nudge,
    this.skinRegion,
    this.segmented = false,
  });

  final LightingState lighting;
  final SharpnessState sharpness;
  final FramingState framing;
  final double meanLuma;
  final double sharpnessScore;
  final double lumaStdDev;
  final double centroidOffset;
  final CameraNudge? nudge;
  final SkinRegion? skinRegion;
  final bool segmented;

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
      return 'Chưa nhận diện được vùng da. Đưa vùng cần chụp vào giữa vòng tròn.';
    }
    if (framing == FramingState.offCenter) {
      return 'Hãy căn vùng da cần chụp vào giữa khung.';
    }
    if (sharpness == SharpnessState.blurry) {
      return 'Ảnh chưa đủ nét — giữ yên tay, cách vùng da khoảng 10–20 cm.';
    }
    return 'Hãy kiểm tra vùng da cần khám có nằm giữa khung và không bị che.';
  }

  List<String> get warnings {
    final items = <String>[];
    if (lighting == LightingState.tooDark) {
      items.add('Thiếu sáng');
    } else if (lighting == LightingState.tooBright) {
      items.add('Quá chói');
    }
    if (framing == FramingState.noSubject) {
      items.add('Chưa nhận diện được vùng da');
    } else if (framing == FramingState.offCenter) {
      items.add('Kiểm tra vị trí vùng da trong khung');
    }
    if (sharpness == SharpnessState.blurry) {
      items.add('Ảnh hơi mờ / rung');
    }
    return items;
  }
}

typedef FrameChroma = ({
  SkinTileGrid? tiles,
  double ratio,
  double centralRatio,
  double cbStd,
  double crStd,
  double sumStd,
});

// A consistent color cast can move the entire sample outside the usual
// chroma bounds. Only allow the wider range when both channels have low
// dispersion, not when a mixture of saturated colors happens to look warm.
class _ChromaSamples {
  _ChromaSamples(this.size)
    : tiles = size == SkinTileGrid.size ? SkinTileGrid() : null;
  final SkinTileGrid? tiles;
  int count = 0, typical = 0, extended = 0;
  final int size;
  int _central = 0, _sum2 = 0;
  int _centralTypical = 0, _centralExtended = 0;
  int _cb = 0, _cr = 0, _cb2 = 0, _cr2 = 0;

  void addRgb(int index, int r, int g, int b) {
    final (cb, cr) = LesionFrameAnalyzer._chroma(r, g, b);
    add(index, cb, cr);
  }

  void add(int index, int cb, int cr) {
    tiles?.add(index, cb, cr);
    count++;
    // Keep full-guide coverage, but measure color variation in the central
    // 70% of the diameter so background at the rim does not dominate it.
    final half = (size - 1) / 2;
    final dx = index % size - half;
    final dy = index ~/ size - half;
    final central = dx * dx + dy * dy <= .49 * half * half;
    if (central) {
      _central++;
      _sum2 += (cb + cr) * (cb + cr);
      _cb += cb;
      _cr += cr;
      _cb2 += cb * cb;
      _cr2 += cr * cr;
    }
    if (LesionFrameAnalyzer._warmChroma(cb, cr)) {
      typical++;
      if (central) _centralTypical++;
    } else if (cb >= 84 &&
        cb <= 133 &&
        cr >= 129 &&
        cr <= 183 &&
        cr - cb >= 4) {
      extended++;
      if (central) _centralExtended++;
    }
  }

  FrameChroma get features {
    if (_central == 0) {
      return (
        tiles: null,
        ratio: 0,
        centralRatio: 0,
        cbStd: 0,
        crStd: 0,
        sumStd: 0,
      );
    }
    double variance(int sum, int squares) =>
        math.max(0.0, squares / _central - math.pow(sum / _central, 2));
    final cb = variance(_cb, _cb2);
    final cr = variance(_cr, _cr2);
    // Fade out the extended palette as dispersion rises. Subsampled YUV
    // and RGB should not switch palettes abruptly around variance 64.
    final consistency = ((81 - math.max(cb, cr)) / 56).clamp(0.0, 1.0);
    final warmth = ((_cr / _central - 128) / 2).clamp(0.0, 1.0);
    return (
      tiles: tiles,
      ratio: (typical + extended * consistency * warmth) / count,
      centralRatio:
          (_centralTypical + _centralExtended * consistency * warmth) /
          _central,
      cbStd: math.sqrt(cb),
      crStd: math.sqrt(cr),
      sumStd: math.sqrt(variance(_cb + _cr, _sum2)),
    );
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

  // Use the same BT.601 video-range chroma bounds for stills and streams.
  // Neutral shadows, strong yellow and saturated blues are not evidence of
  // skin. This is a framing hint, not a tissue classifier.
  static (int, int) _chroma(int r, int g, int b) {
    final cb = 128 + ((-148 * r - 291 * g + 439 * b) / 1000).round();
    final cr = 128 + ((439 * r - 368 * g - 71 * b) / 1000).round();
    return (cb, cr);
  }

  static bool isSkinLikeRgb(int r, int g, int b) {
    final (cb, cr) = _chroma(r, g, b);
    return _warmChroma(cb, cr);
  }

  static bool _warmChroma(int cb, int cr) =>
      cb >= 96 &&
      cb <= 133 &&
      cr >= 131 &&
      cr <= 183 &&
      (cr - 128) * 2 >= 128 - cb;

  static bool isSkinLikeYuv(int y, int cb, int cr) => _warmChroma(cb, cr);

  // Require regularly spaced alternating edges along both axes. Counting
  // reversals alone also rejects detailed, irregular skin textures.
  static bool _hasGridPattern(Uint8List luma, int size, bool circularMask) {
    final half = (size - 1) / 2;
    final minLines = (size * 0.12).ceil();
    bool repeatedAcrossLines(int stride, int lineStep) {
      var patternedLines = 0;
      for (var line = 0; line < size; line++) {
        final offset = line - half;
        final start = circularMask
            ? (half - math.sqrt(half * half - offset * offset)).ceil()
            : 0;
        var direction = 0;
        var lastEdge = -1;
        var period = 0;
        var intervals = 0;
        for (var p = start + 1; p < size - start; p++) {
          final index = line * lineStep + p * stride;
          final delta = luma[index] - luma[index - stride];
          if (delta.abs() < 60) continue;
          final gap = p - lastEdge;
          if (direction * delta >= 0 || gap < 2) {
            intervals = 0;
          } else if (intervals == 0 || (gap - period).abs() > 1) {
            period = gap;
            intervals = 1;
          } else if (++intervals >= 5) {
            patternedLines++;
            break;
          }
          lastEdge = p;
          direction = delta.sign;
        }
        if (patternedLines >= minLines) return true;
      }
      return false;
    }

    return repeatedAcrossLines(1, size) && repeatedAcrossLines(size, 1);
  }

  // A door seam may span most of the guide. Check a two-pixel difference
  // in 12 five-pixel segments, requiring consistent polarity in at least 10.
  // The sampled rectangle stays inside the circular 96×96 guide.
  static bool _hasLongEdge(Uint8List luma) {
    bool scan(int across, int along) {
      for (var x = 12; x < 80; x++) {
        var positive = 0, negative = 0;
        var i = x * across + 18 * along;
        for (var segment = 0; segment < 12; segment++) {
          var delta = 0;
          for (var j = 0; j < 5; j++, i += along) {
            delta += luma[i + 2 * across] - luma[i];
          }
          if (delta > 50) positive++;
          if (delta < -50) negative++;
        }
        if (positive >= 10 || negative >= 10) return true;
      }
      return false;
    }

    return scan(1, gridSize) || scan(gridSize, 1);
  }

  /// Analyzes a square [gridSize]x[gridSize] grayscale luma grid (`0..255`).
  ///
  /// When [circularMask] is `true`, pixels outside the inscribed circle are
  /// ignored so the 4 square corners do not skew brightness, contrast, or
  /// centering estimates. When [chroma] is provided, frames with
  /// too few skin-like pixels are reported as [FramingState.noSubject].
  static LesionFrameAnalysis analyzeLumaGrid(
    Uint8List luma, {
    SkinSegmenter? segmenter,
    int size = gridSize,
    bool circularMask = false,
    FrameChroma? chroma,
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
    var centralCount = 0, centralSum = 0, centralSquares = 0;
    var horizontalBalance = 0.0;
    var verticalBalance = 0.0;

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
        if (r2 <= .49) {
          centralCount++;
          centralSum += iv;
          centralSquares += iv * iv;
        }
        sum += v;
        sumSq += v * v;
        sampleCount++;
        horizontalBalance += nx.sign * v;
        verticalBalance += ny.sign * v;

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

    final centerEdgeMean = centerEdgeCount > 0
        ? centerEdgeSum / centerEdgeCount
        : 0.0;
    final outerEdgeMean = outerEdgeCount > 0
        ? outerEdgeSum / outerEdgeCount
        : 0.0;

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
    // A large brightness split across the frame suggests a background
    // boundary or deep shadow, even if both halves have warm colors.
    final halfDifference =
        2 *
        math.max(horizontalBalance.abs(), verticalBalance.abs()) /
        sampleCount;
    final unlikelySkin =
        chroma != null &&
        (chroma.ratio < minSkinPixelRatio ||
            !SkinClassifier.accepts(
              coverage: chroma.ratio,
              centralCoverage: chroma.centralRatio,
              frameContrast: stdDev,
              cbStd: chroma.cbStd,
              crStd: chroma.crStd,
              sumStd: chroma.sumStd,
              lumaStd: math.sqrt(
                math.max(
                  0.0,
                  centralSquares / centralCount -
                      math.pow(centralSum / centralCount, 2),
                ),
              ),
              innerEdge: centerEdgeMean,
              outerEdge: outerEdgeMean,
            ));
    // Edge clutter alone (hair, clothing) is weak evidence of misalignment.
    final edgeDominant =
        outerEdgeMean > centerEdgeMean * 1.65 && outerEdgeMean > 10;
    final tiles = size == SkinTileGrid.size ? chroma?.tiles : null;
    final mask = segmenter == null ? null : tiles?.segment(luma, segmenter);
    final region = mask == null
        ? tiles?.locate(luma)
        : SkinTileGrid.fromMask(mask, circular: circularMask);
    // Never override exposure, blur, grid or flat-frame checks. Local evidence
    // can compensate for background in an otherwise well-covered guide.
    final centeredSkin =
        region != null &&
        region.coverage >= (mask == null ? .45 : .4) &&
        region.coreCoverage >= .75 &&
        region.center.distance < .22 &&
        chroma!.ratio >= (mask == null ? minSkinPixelRatio : .38) &&
        chroma.centralRatio >= (mask == null ? .70 : .5);
    // Warm materials can pass the whole-frame classifier. When inference
    // succeeds, require one connected patch covering both guide and core.
    // A missing runtime still uses the original tile-based review path.
    final confidence = mask == null ? 0.0 : SkinTileGrid.centerConfidence(mask);
    final uniformSurface =
        mask != null &&
        (chroma!.sumStd < 2 ||
            (confidence < .55 && chroma.cbStd < 3 && chroma.crStd < 3)) &&
        _hasLongEdge(luma);
    final insufficientMask =
        mask != null &&
        (region == null ||
            region.coverage < .20 ||
            region.coreCoverage < .25 ||
            confidence < .40);
    // A contrasting background can skew global contrast and salience.
    // Trust a confident, well-centered patch only with independent color
    // support. Keep hard limits for extreme contrast and offset.
    final strongCenter =
        confidence >= .55 &&
        region != null &&
        region.coverage >= .35 &&
        region.coreCoverage >= .65 &&
        region.center.distance < .32 &&
        chroma!.centralRatio >= .65 &&
        chroma.ratio >= .38 &&
        centroidOffset < .36 &&
        stdDev < 80;
    final displacedSkin =
        region != null &&
        region.center.distance > maxCentroidOffset &&
        region.coreCoverage < .5;
    if (uniformSurface ||
        _hasGridPattern(luma, size, circularMask) ||
        (stdDev < minSubjectStdDev && centerEdgeMean < 3.0)) {
      framing = FramingState.noSubject;
    } else if (strongCenter) {
      framing = FramingState.ok;
    } else if ((unlikelySkin || insufficientMask) && displacedSkin) {
      framing = FramingState.offCenter;
    } else if (insufficientMask ||
        (unlikelySkin && !centeredSkin) ||
        (stdDev > 55 && (halfDifference > 60 || stdDev > 65))) {
      framing = FramingState.noSubject;
    } else if (centroidOffset > maxCentroidOffset ||
        (lowCoreSalience &&
            stdDev >= minSubjectStdDev &&
            (edgeDominant || centroidOffset > maxCentroidOffset / 2))) {
      framing = FramingState.offCenter;
    } else {
      framing = FramingState.ok;
    }

    CameraNudge? nudge;
    // Prefer the localized skin patch over background contrast. When skin
    // fills the guide, keep salience for a spot displaced within that skin.
    if (framing == FramingState.offCenter) {
      final offset = displacedSkin
          ? region.center
          : Offset(weightedX, weightedY) / weightSum;
      if (offset.distance > maxCentroidOffset / 2) {
        if (offset.dx.abs() > 1.25 * offset.dy.abs()) {
          nudge = offset.dx < 0 ? CameraNudge.left : CameraNudge.right;
        } else if (offset.dy.abs() > 1.25 * offset.dx.abs()) {
          nudge = offset.dy < 0 ? CameraNudge.up : CameraNudge.down;
        }
      }
    }
    return LesionFrameAnalysis(
      nudge: nudge,
      skinRegion: region,
      segmented: mask != null,
      lighting: lighting,
      sharpness: sharpness,
      framing: framing,
      meanLuma: mean,
      sharpnessScore: sharpnessScore,
      lumaStdDev: stdDev,
      centroidOffset: centroidOffset,
    );
  }

  /// Shared sampling loop for every raw-buffer sampler: visits a
  /// [targetSize]x[targetSize] grid and calls [visit] with the grid index and
  /// the raw buffer pixel `(sx, sy)` it maps to.
  ///
  /// With [normalizedRect] (upright display coordinates) each sample is mapped
  /// back to sensor coordinates via [rotationDegrees]; otherwise a centered
  /// square of `min(width, height) * guideFraction` pixels is used.
  static void _forEachSample({
    required int width,
    required int height,
    required int targetSize,
    required double guideFraction,
    required Rect? normalizedRect,
    required int rotationDegrees,
    required bool circularMask,
    required void Function(int gridIndex, int sx, int sy) visit,
  }) {
    final half = (targetSize - 1) / 2.0;
    final cropSide = (math.min(width, height) * guideFraction)
        .round()
        .clamp(1, math.min(width, height))
        .toInt();
    final startX = (width - cropSide) ~/ 2;
    final startY = (height - cropSide) ~/ 2;

    for (var gy = 0; gy < targetSize; gy++) {
      final ny = (gy - half) / half;
      for (var gx = 0; gx < targetSize; gx++) {
        final nx = (gx - half) / half;
        if (circularMask && nx * nx + ny * ny > 1.0) continue;

        final int sx;
        final int sy;
        if (normalizedRect != null) {
          final mapped = LesionGuideGeometry.mapDisplayToBufferNormalized(
            Offset(
              normalizedRect.left +
                  ((gx + 0.5) / targetSize) * normalizedRect.width,
              normalizedRect.top +
                  ((gy + 0.5) / targetSize) * normalizedRect.height,
            ),
            rotationDegrees,
          );
          sx = (mapped.dx * width).floor().clamp(0, width - 1).toInt();
          sy = (mapped.dy * height).floor().clamp(0, height - 1).toInt();
        } else {
          sx =
              startX +
              ((gx + 0.5) * cropSide / targetSize)
                  .floor()
                  .clamp(0, cropSide - 1)
                  .toInt();
          sy =
              startY +
              ((gy + 0.5) * cropSide / targetSize)
                  .floor()
                  .clamp(0, cropSide - 1)
                  .toInt();
        }
        visit(gy * targetSize + gx, sx, sy);
      }
    }
  }

  static int _bgraLuma(Uint8List bgra, int idx) =>
      ((299 * bgra[idx + 2] + 587 * bgra[idx + 1] + 114 * bgra[idx]) / 1000)
          .round()
          .clamp(0, 255)
          .toInt();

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
    _forEachSample(
      width: width,
      height: height,
      targetSize: targetSize,
      guideFraction: guideFraction,
      normalizedRect: normalizedRect,
      rotationDegrees: rotationDegrees,
      circularMask: false,
      visit: (i, sx, sy) {
        final idx = sy * bytesPerRow + sx * bytesPerPixel;
        if (idx >= 0 && idx < yPlane.length) {
          // Expand video-range Y to the same 0..255 scale as JPEG/BGRA.
          out[i] = ((yPlane[idx] - 16) * 255 / 219).round().clamp(0, 255);
        }
      },
    );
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
    _forEachSample(
      width: width,
      height: height,
      targetSize: targetSize,
      guideFraction: guideFraction,
      normalizedRect: normalizedRect,
      rotationDegrees: rotationDegrees,
      circularMask: false,
      visit: (i, sx, sy) {
        final idx = sy * bytesPerRow + sx * 4;
        if (idx >= 0 && idx + 2 < bgraBytes.length) {
          out[i] = _bgraLuma(bgraBytes, idx);
        }
      },
    );
    return out;
  }

  /// Computes color statistics inside the sampled ROI
  /// from raw YUV420 planes.
  static FrameChroma sampleYuv420Chroma({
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
      return _ChromaSamples(targetSize).features;
    }
    final samples = _ChromaSamples(targetSize);
    _forEachSample(
      width: width,
      height: height,
      targetSize: targetSize,
      guideFraction: guideFraction,
      normalizedRect: normalizedRect,
      rotationDegrees: rotationDegrees,
      circularMask: circularMask,
      visit: (i, sx, sy) {
        final yIdx = sy * yBytesPerRow + sx * yBytesPerPixel;
        final uIdx = (sy >> 1) * uBytesPerRow + (sx >> 1) * uBytesPerPixel;
        final vIdx = (sy >> 1) * vBytesPerRow + (sx >> 1) * vBytesPerPixel;
        if (yIdx < yPlane.length &&
            uIdx < uPlane.length &&
            vIdx < vPlane.length) {
          samples.add(i, uPlane[uIdx], vPlane[vIdx]);
        }
      },
    );
    return samples.features;
  }

  /// Computes color statistics inside the sampled ROI
  /// from raw BGRA8888 bytes.
  static FrameChroma sampleBgraChroma({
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
    if (width <= 0 || height <= 0 || bgraBytes.isEmpty) {
      return _ChromaSamples(targetSize).features;
    }
    final samples = _ChromaSamples(targetSize);
    _forEachSample(
      width: width,
      height: height,
      targetSize: targetSize,
      guideFraction: guideFraction,
      normalizedRect: normalizedRect,
      rotationDegrees: rotationDegrees,
      circularMask: circularMask,
      visit: (i, sx, sy) {
        final idx = sy * bytesPerRow + sx * 4;
        if (idx + 2 < bgraBytes.length) {
          samples.addRgb(
            i,
            bgraBytes[idx + 2],
            bgraBytes[idx + 1],
            bgraBytes[idx],
          );
        }
      },
    );
    return samples.features;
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

  /// Analyzes a decoded [img.Image] by sampling the same square that
  /// [cropImageSquare] would produce for [normalizedRect] / [guideFraction],
  /// without allocating the crop.
  ///
  /// Camera and gallery both evaluate the inscribed circle. The exported
  /// image remains square. Pass false only to inspect the entire square.
  static LesionFrameAnalysis analyzeImage(
    img.Image image, {
    SkinSegmenter? segmenter,
    Rect? normalizedRect,
    double guideFraction = 1.0,
    bool circularMask = true,
  }) {
    final (startX, startY, cropSide) = squareBounds(
      image.width,
      image.height,
      normalizedRect: normalizedRect,
      guideFraction: guideFraction,
    );
    final half = (gridSize - 1) / 2.0;
    final grid = Uint8List(gridSize * gridSize);
    final samples = _ChromaSamples(gridSize);
    for (var gy = 0; gy < gridSize; gy++) {
      final sy =
          startY +
          ((gy + 0.5) * cropSide / gridSize)
              .floor()
              .clamp(0, cropSide - 1)
              .toInt();
      final ny = (gy - half) / half;
      for (var gx = 0; gx < gridSize; gx++) {
        final sx =
            startX +
            ((gx + 0.5) * cropSide / gridSize)
                .floor()
                .clamp(0, cropSide - 1)
                .toInt();
        final pixel = image.getPixel(sx, sy);
        final r = pixel.r.round().clamp(0, 255).toInt();
        final g = pixel.g.round().clamp(0, 255).toInt();
        final b = pixel.b.round().clamp(0, 255).toInt();
        final nx = (gx - half) / half;
        if (!circularMask || nx * nx + ny * ny <= 1.0) {
          samples.addRgb(gy * gridSize + gx, r, g, b);
        }
        grid[gy * gridSize + gx] = ((299 * r + 587 * g + 114 * b) / 1000)
            .round()
            .clamp(0, 255)
            .toInt();
      }
    }
    return analyzeLumaGrid(
      grid,
      size: gridSize,
      circularMask: circularMask,
      chroma: samples.features,
      segmenter: segmenter,
    );
  }

  /// Square `(x, y, side)` in pixels of a [w]x[h] image for [normalizedRect]
  /// (centered inside it), or a centered square of `min(w, h) * guideFraction`.
  static (int, int, int) squareBounds(
    int w,
    int h, {
    Rect? normalizedRect,
    double guideFraction = 0.72,
  }) {
    if (normalizedRect == null) {
      final side = (math.min(w, h) * guideFraction)
          .round()
          .clamp(1, math.min(w, h))
          .toInt();
      return ((w - side) ~/ 2, (h - side) ~/ 2, side);
    }
    // Round the size once. Rounding both edges separately can lose a
    // pixel when an odd-width crop is centered on an even-width image.
    final left = normalizedRect.left.clamp(0.0, 1.0) * w;
    final top = normalizedRect.top.clamp(0.0, 1.0) * h;
    final right = normalizedRect.right.clamp(0.0, 1.0) * w;
    final bottom = normalizedRect.bottom.clamp(0.0, 1.0) * h;
    final side = math
        .min(right - left, bottom - top)
        .round()
        .clamp(1, math.min(w, h))
        .toInt();
    // Break half-pixel ties toward the origin, as for the center crop above.
    int origin(double lo, double hi, int extent) =>
        (((lo + hi - side) / 2) - 1e-7).round().clamp(0, extent - side).toInt();
    return (origin(left, right, w), origin(top, bottom, h), side);
  }

  /// Re-expresses [previewRect], normalized against an upright preview frame
  /// with aspect ratio [previewAspect] (width / height), as a rect normalized
  /// against a [stillWidth]x[stillHeight] still image.
  ///
  /// The preview is assumed to be the largest centered region of the still
  /// with its own aspect ratio (e.g. a 16:9 preview cut from a 4:3 still).
  // ponytail: assumes preview and still share the optical center and the
  // narrower FOV is a center crop; per-device calibration if that breaks.
  static Rect mapPreviewRectToStill(
    Rect previewRect, {
    required double previewAspect,
    required int stillWidth,
    required int stillHeight,
  }) {
    if (previewAspect <= 0 || stillWidth <= 0 || stillHeight <= 0) {
      return previewRect;
    }
    final stillAspect = stillWidth / stillHeight;
    // Fraction of the still covered by the preview on each axis.
    final fx = previewAspect < stillAspect ? previewAspect / stillAspect : 1.0;
    final fy = previewAspect > stillAspect ? stillAspect / previewAspect : 1.0;
    final ox = (1 - fx) / 2;
    final oy = (1 - fy) / 2;
    return Rect.fromLTRB(
      ox + previewRect.left * fx,
      oy + previewRect.top * fy,
      ox + previewRect.right * fx,
      oy + previewRect.bottom * fy,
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
    final (cropX, cropY, cropSize) = squareBounds(
      oriented.width,
      oriented.height,
      normalizedRect: normalizedRect,
      guideFraction: guideFraction,
    );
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

  // Both AI upload endpoints use Multer with a 2 MiB file limit.
  static const _uploadLimit = 2 * 1024 * 1024;

  /// The crop is a private copy with the source orientation already baked in.
  /// Replace the entire EXIF container, including GPS and the IFD1 thumbnail.
  static Uint8List _encodeUpload(img.Image crop, int jpegQuality) {
    crop.exif = img.ExifData();
    crop.iccProfile = null;
    var quality = jpegQuality.clamp(1, 100);
    while (true) {
      final bytes = img.encodeJpg(crop, quality: quality);
      if (bytes.length < _uploadLimit) return bytes;
      if (quality > 65) {
        quality = math.max(65, quality - 15);
      } else {
        // Keep detail at a usable quality when even a noisy frame is too big.
        final side = (crop.width * .8).floor();
        crop = img.copyResize(
          crop,
          width: side,
          height: side,
          interpolation: img.Interpolation.linear,
        );
      }
    }
  }

  /// Analyze the exact JPEG the user will submit, including resizing and
  /// compression, so reopening the same bytes yields the same verdict.
  static (Uint8List, LesionFrameAnalysis) prepareJpeg(
    img.Image oriented, {
    SkinSegmenter? segmenter,
    Rect? normalizedRect,
    bool circularMask = true,
    int maxDimension = 1280,
    int jpegQuality = 90,
  }) {
    final cropped = cropImageSquare(
      oriented,
      normalizedRect: normalizedRect,
      maxDimension: maxDimension,
    );
    final bytes = _encodeUpload(cropped, jpegQuality);
    return (
      bytes,
      analyzeImage(
        img.decodeJpg(bytes)!,
        circularMask: circularMask,
        segmenter: segmenter,
      ),
    );
  }

  /// Map the preview guide onto the upright still before exporting.
  ///
  /// Pure and isolate-safe; run it with `compute` to keep the UI responsive.
  static (Uint8List, LesionFrameAnalysis) processCapture(
    Uint8List imageBytes, {
    SkinSegmenter? segmenter,
    Rect? previewRect,
    double? previewAspect,
    bool circularMask = true,
    int maxDimension = 1280,
    int jpegQuality = 90,
  }) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw const FormatException('Không đọc được dữ liệu ảnh');
    }
    final oriented = img.bakeOrientation(decoded);
    final rect = (previewRect != null && previewAspect != null)
        ? mapPreviewRectToStill(
            previewRect,
            previewAspect: previewAspect,
            stillWidth: oriented.width,
            stillHeight: oriented.height,
          )
        : previewRect;
    return prepareJpeg(
      oriented,
      segmenter: segmenter,
      normalizedRect: rect,
      circularMask: circularMask,
      maxDimension: maxDimension,
      jpegQuality: jpegQuality,
    );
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
    return _encodeUpload(cropped, jpegQuality);
  }
}
