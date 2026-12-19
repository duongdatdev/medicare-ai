import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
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
  LesionFrameAnalysis? _analysis;
  bool _decodeError = false;
  bool _saving = false;
  bool _initializedTransform = false;
  Size _viewportSize = Size.zero;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _decodeSource();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _txController.dispose();
    super.dispose();
  }

  Future<void> _decodeSource() async {
    final decoded = await compute(_decodeOriented, widget.imageBytes);
    if (!mounted) return;
    if (decoded == null) {
      setState(() => _decodeError = true);
      return;
    }
    _decoded = decoded;
    if (!_viewportSize.isEmpty) _ensureInitialTransform(_viewportSize);
    _evaluateNow();
  }

  void _ensureInitialTransform(Size viewportSize) {
    final decoded = _decoded;
    if (decoded == null ||
        _initializedTransform ||
        viewportSize.isEmpty ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return;
    }

    _initializedTransform = true;
    final frameRect = SquareFrameOverlayPainter.computeFrameRect(
      viewportSize,
      fraction: _frameFraction,
    );
    final layout = _ImageBoxLayout.compute(
      viewportSize: viewportSize,
      imageWidth: decoded.width.toDouble(),
      imageHeight: decoded.height.toDouble(),
    );
    final minRenderedSide = math.min(layout.renderedWidth, layout.renderedHeight);
    final fillScale = minRenderedSide > 0
        ? math.max(1.0, frameRect.width / minRenderedSide)
        : 1.0;

    final cx = viewportSize.width / 2;
    final cy = viewportSize.height / 2;
    final matrix = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..scaleByDouble(fillScale, fillScale, 1, 1)
      ..translateByDouble(-cx, -cy, 0, 1);

    _txController.value = matrix;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _evaluateNow();
    });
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

    if (u2 - u1 < 0.04 || v2 - v1 < 0.04) {
      return const Rect.fromLTWH(0, 0, 1, 1);
    }
    return Rect.fromLTRB(u1, v1, u2, v2);
  }

  void _scheduleEvaluate() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _evaluateNow);
  }

  /// Samples the 96x96 analysis grid straight from the decoded source, so
  /// pan/zoom never copies or resizes the full-size crop.
  void _evaluateNow() {
    final decoded = _decoded;
    if (decoded == null || !mounted) return;
    final result = LesionFrameAnalyzer.analyzeImage(
      decoded,
      normalizedRect: _currentNormalizedCrop(),
    );
    setState(() => _analysis = result);
  }

  Future<void> _confirm() async {
    final decoded = _decoded;
    if (_saving || decoded == null) return;
    setState(() => _saving = true);
    try {
      final normRect = _currentNormalizedCrop();
      final cropped = LesionFrameAnalyzer.cropImageSquare(
        decoded,
        normalizedRect: normRect,
      );
      final encoded = Uint8List.fromList(img.encodeJpg(cropped, quality: 90));
      final analysis = LesionFrameAnalyzer.analyzeImage(
        decoded,
        normalizedRect: normRect,
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        LesionImageResult(
          bytes: encoded,
          filename: lesionJpgFilename(widget.filename),
          analysis: analysis,
          sourceBytes: widget.imageBytes,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final analysis = _analysis;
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
                        _viewportSize = size;
                        _ensureInitialTransform(size);
                      }
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          InteractiveViewer(
                            transformationController: _txController,
                            minScale: 0.9,
                            maxScale: 5.0,
                            boundaryMargin: const EdgeInsets.all(220),
                            onInteractionUpdate: (_) => _scheduleEvaluate(),
                            onInteractionEnd: (_) => _evaluateNow(),
                            child: SizedBox(
                              width: size.width,
                              height: size.height,
                              child: Image.memory(
                                widget.imageBytes,
                                fit: BoxFit.contain,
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
              saving: _saving,
              onSecondary: _saving ? null : () => Navigator.pop(context),
              onConfirm: _saving ? null : _confirm,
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
