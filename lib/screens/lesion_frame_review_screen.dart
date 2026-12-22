import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
import '../utils/skin_segmenter.dart';
import '../widgets/lesion_camera_widgets.dart';
import '../widgets/lesion_check_widgets.dart';

/// Lets the user align an image (e.g. from gallery or fallback camera) inside
/// the 1:1 guide frame, previews lighting/sharpness/framing checks, and returns
/// the cropped square JPEG bytes with its [LesionFrameAnalysis].
class LesionFrameReviewScreen extends StatefulWidget {
  const LesionFrameReviewScreen({
    required this.imageBytes,
    required this.filename,
    this.title = 'Căn khung & kiểm tra ảnh',
    this.retakeLabel = 'Chọn ảnh khác',
    this.initialNormalizedCrop,
    super.key,
  });

  final Uint8List imageBytes;
  final String filename;
  final String title;
  final String retakeLabel;
  final Rect? initialNormalizedCrop;

  /// Pushes the review screen for raw [imageBytes] and returns the reviewed
  /// result (with [LesionImageResult.sourceBytes] set), or `null` if dismissed.
  static Future<LesionImageResult?> open(
    BuildContext context, {
    required Uint8List imageBytes,
    required String filename,
    String? title,
    String? retakeLabel,
  }) {
    return Navigator.push<LesionImageResult>(
      context,
      MaterialPageRoute(
        builder: (_) => LesionFrameReviewScreen(
          imageBytes: imageBytes,
          filename: filename,
          title: title ?? 'Căn khung & kiểm tra ảnh',
          retakeLabel: retakeLabel ?? 'Chọn ảnh khác',
        ),
      ),
    );
  }

  /// Reads a picked [file] and opens [open] for it.
  static Future<LesionImageResult?> reviewPicked(
    BuildContext context,
    XFile file, {
    String? title,
    String? retakeLabel,
  }) async {
    final bytes = await file.readAsBytes();
    if (!context.mounted) return null;
    return open(
      context,
      imageBytes: bytes,
      filename: file.name,
      title: title,
      retakeLabel: retakeLabel,
    );
  }

  @override
  State<LesionFrameReviewScreen> createState() =>
      _LesionFrameReviewScreenState();
}

class _LesionFrameReviewScreenState extends State<LesionFrameReviewScreen> {
  static const _frameFraction = 0.78;

  final _txController = TransformationController();
  img.Image? _decoded;
  LesionImageResult? _prepared;
  (int, int, int)? _preparedBounds;
  bool _processing = false;
  bool _decodeError = false;
  double _minScale = 1;
  Size _viewportSize = Size.zero;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _txController.addListener(_constrainToFrame);
    _decodeSource();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _txController.dispose();
    super.dispose();
  }

  Future<void> _decodeSource() async {
    img.Image? decoded;
    try {
      decoded = await compute(_decodeOriented, widget.imageBytes);
    } catch (error) {
      debugPrint('Image decode failed: ${error.runtimeType}');
    }
    if (!mounted) return;
    if (decoded == null) {
      setState(() => _decodeError = true);
      return;
    }
    _decoded = decoded;
    if (!_viewportSize.isEmpty) _fitImage(_viewportSize);
    _evaluateNow();
  }

  void _fitImage(Size viewportSize, {Rect? previousCrop}) {
    final decoded = _decoded;
    if (decoded == null ||
        viewportSize.isEmpty ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return;
    }

    final frameRect = SquareFrameOverlayPainter.computeFrameRect(
      viewportSize,
      fraction: _frameFraction,
    );
    final layout = _ImageBoxLayout.compute(
      viewportSize: viewportSize,
      imageWidth: decoded.width.toDouble(),
      imageHeight: decoded.height.toDouble(),
    );
    final minRenderedSide = math.min(
      layout.renderedWidth,
      layout.renderedHeight,
    );
    _minScale = frameRect.width / minRenderedSide;
    // Start with the largest centered square. A square camera JPEG must
    // not be zoomed in again simply because the guide has screen margins.
    final fillScale = previousCrop == null
        ? _minScale
        : math.max(
            _minScale,
            frameRect.width / (previousCrop.width * layout.renderedWidth),
          );
    final center = previousCrop?.center ?? const Offset(0.5, 0.5);

    final cx = viewportSize.width / 2;
    final cy = viewportSize.height / 2;
    final matrix = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..scaleByDouble(fillScale, fillScale, 1, 1)
      ..translateByDouble(
        -layout.offsetX - center.dx * layout.renderedWidth,
        -layout.offsetY - center.dy * layout.renderedHeight,
        0,
        1,
      );

    _txController.value = matrix;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluateNow();
    });
  }

  // InteractiveViewer bounds its whole child, including the letterbox.
  // Keep the actual image over the guide, even during inertial panning.
  void _constrainToFrame() {
    final decoded = _decoded;
    if (decoded == null || _viewportSize.isEmpty) return;
    final frame = SquareFrameOverlayPainter.computeFrameRect(
      _viewportSize,
      fraction: _frameFraction,
    );
    final layout = _ImageBoxLayout.compute(
      viewportSize: _viewportSize,
      imageWidth: decoded.width.toDouble(),
      imageHeight: decoded.height.toDouble(),
    );
    final matrix = _txController.value;
    final scale = matrix.entry(0, 0);
    double limit(
      double translation,
      double offset,
      double length,
      double start,
    ) {
      final upper = start - offset * scale;
      final travel = math.max(0.0, length * scale - frame.width);
      return translation.clamp(upper - travel, upper).toDouble();
    }

    final x = limit(
      matrix.entry(0, 3),
      layout.offsetX,
      layout.renderedWidth,
      frame.left,
    );
    final y = limit(
      matrix.entry(1, 3),
      layout.offsetY,
      layout.renderedHeight,
      frame.top,
    );
    if (x != matrix.entry(0, 3) || y != matrix.entry(1, 3)) {
      _txController.value = matrix.clone()
        ..setEntry(0, 3, x)
        ..setEntry(1, 3, y);
    }
    _scheduleEvaluate();
  }

  Rect _currentNormalizedCrop() {
    final decoded = _decoded;
    if (decoded == null || _viewportSize.isEmpty) {
      return widget.initialNormalizedCrop ?? const Rect.fromLTWH(0, 0, 1, 1);
    }

    final frameRect = SquareFrameOverlayPainter.computeFrameRect(
      _viewportSize,
      fraction: _frameFraction,
    );
    final layout = _ImageBoxLayout.compute(
      viewportSize: _viewportSize,
      imageWidth: decoded.width.toDouble(),
      imageHeight: decoded.height.toDouble(),
    );

    final inverse = Matrix4.inverted(_txController.value);
    final topLeft = MatrixUtils.transformPoint(inverse, frameRect.topLeft);
    final bottomRight = MatrixUtils.transformPoint(
      inverse,
      frameRect.bottomRight,
    );

    final u1 = ((topLeft.dx - layout.offsetX) / layout.renderedWidth).clamp(
      0.0,
      1.0,
    );
    final v1 = ((topLeft.dy - layout.offsetY) / layout.renderedHeight).clamp(
      0.0,
      1.0,
    );
    final u2 = ((bottomRight.dx - layout.offsetX) / layout.renderedWidth).clamp(
      0.0,
      1.0,
    );
    final v2 = ((bottomRight.dy - layout.offsetY) / layout.renderedHeight)
        .clamp(0.0, 1.0);

    return Rect.fromLTRB(u1, v1, u2, v2);
  }

  void _scheduleEvaluate() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _evaluateNow);
  }

  (int, int, int) _bounds(img.Image image, Rect rect) =>
      LesionFrameAnalyzer.squareBounds(
        image.width,
        image.height,
        normalizedRect: rect,
      );

  // Only one encode at a time. Retain the exact reviewed bytes, and discard
  // a late result if the user has since moved to a different pixel crop.
  Future<void> _evaluateNow() async {
    final decoded = _decoded;
    if (decoded == null || !mounted || _processing || _viewportSize.isEmpty) {
      return;
    }
    _debounce?.cancel();
    final rect = _currentNormalizedCrop();
    final bounds = _bounds(decoded, rect);
    if (bounds == _preparedBounds) return;
    setState(() => _processing = true);
    try {
      final (bytes, analysis) = await compute(
        _prepareCrop,
        (decoded, rect, await SkinSegmenter.load()),
      );
      if (!mounted) return;
      if (_bounds(decoded, _currentNormalizedCrop()) != bounds) {
        _scheduleEvaluate();
        return;
      }
      _preparedBounds = bounds;
      _prepared = LesionImageResult(
        bytes: bytes,
        filename: lesionJpgFilename(widget.filename),
        analysis: analysis,
        sourceBytes: widget.imageBytes,
      );
    } catch (error) {
      debugPrint('Crop failed: ${error.runtimeType}');
      if (mounted) _decodeError = true;
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  void _confirm() {
    final decoded = _decoded;
    if (_processing || decoded == null || _prepared == null) return;
    if (_bounds(decoded, _currentNormalizedCrop()) != _preparedBounds) {
      _evaluateNow();
      return;
    }
    Navigator.pop(context, _prepared);
  }

  void _openHelp() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const LesionCaptureHelpSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _prepared?.analysis;
    final frameColor = analysis == null
        ? Colors.white
        : (analysis.isReady
              ? LesionCameraPalette.readyRing
              : LesionCameraPalette.warningRing);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Quay lại',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Hướng dẫn chụp chuẩn',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: _openHelp,
                      icon: const Icon(
                        Icons.help_outline,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: _decodeError
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white70,
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Không đọc được tệp ảnh đã chọn.',
                            style: TextStyle(color: Colors.white, fontSize: 15),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Quay lại'),
                          ),
                        ],
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      if (size != _viewportSize) {
                        // Hint text may wrap after a pan. Preserve the selected
                        // image region when the review panel changes height.
                        final previous = _decoded != null && !_viewportSize.isEmpty
                            ? _currentNormalizedCrop()
                            : null;
                        _viewportSize = size;
                        _fitImage(size, previousCrop: previous);
                      }
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          InteractiveViewer(
                            transformationController: _txController,
                            minScale: _minScale,
                            maxScale: _minScale * 6,
                            boundaryMargin: const EdgeInsets.all(
                              double.infinity,
                            ),
                            onInteractionEnd: (_) => _evaluateNow(),
                            child: SizedBox(
                              width: size.width,
                              height: size.height,
                              child: Image.memory(
                                widget.imageBytes,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) {
                                  // The platform codec and the analysis
                                  // decoder can support different formats.
                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                    if (mounted && !_decodeError) {
                                      setState(() => _decodeError = true);
                                    }
                                  });
                                  return const SizedBox.shrink();
                                },
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: CustomPaint(
                              painter: SquareFrameOverlayPainter(
                                frameColor: frameColor,
                                fraction: _frameFraction,
                                scrimOpacity: 0.58,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 10,
                            left: 16,
                            right: 16,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.62),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'Kéo hoặc chụm ngón tay để căn vùng da',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (!_decodeError)
            LesionReviewBottomPanel(
              analysis: analysis,
              secondaryLabel: widget.retakeLabel,
              saving: _processing && analysis != null,
              onSecondary: () => Navigator.pop(context),
              onConfirm: analysis == null ? null : _confirm,
            ),
        ],
      ),
    );
  }
}

class _ImageBoxLayout {
  const _ImageBoxLayout({
    required this.renderedWidth,
    required this.renderedHeight,
    required this.offsetX,
    required this.offsetY,
  });

  final double renderedWidth;
  final double renderedHeight;
  final double offsetX;
  final double offsetY;

  static _ImageBoxLayout compute({
    required Size viewportSize,
    required double imageWidth,
    required double imageHeight,
  }) {
    final scale = math.min(
      viewportSize.width / imageWidth,
      viewportSize.height / imageHeight,
    );
    final rw = imageWidth * scale;
    final rh = imageHeight * scale;
    return _ImageBoxLayout(
      renderedWidth: rw,
      renderedHeight: rh,
      offsetX: (viewportSize.width - rw) / 2,
      offsetY: (viewportSize.height - rh) / 2,
    );
  }
}

(Uint8List, LesionFrameAnalysis) _prepareCrop(
  (img.Image, Rect, Uint8List?) job,
) => SkinSegmenter.scoped(
  job.$3,
  (model) => LesionFrameAnalyzer.prepareJpeg(
    job.$1,
    normalizedRect: job.$2,
    segmenter: model,
  ),
);

img.Image? _decodeOriented(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  return decoded == null ? null : img.bakeOrientation(decoded);
}

/// `IMG.2024.01.05.png` -> `IMG.2024.01.05.jpg`; empty or extension-only names
/// fall back to a generated `lesion_<ms>.jpg`.
String lesionJpgFilename(String name) {
  final base = name.trim().split(RegExp(r'[\\/]')).last;
  final dot = base.lastIndexOf('.');
  final stem = dot >= 0 ? base.substring(0, dot) : base;
  return stem.isEmpty
      ? 'lesion_${DateTime.now().millisecondsSinceEpoch}.jpg'
      : '$stem.jpg';
}
