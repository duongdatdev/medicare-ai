import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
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
  bool _showGuide = false;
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

  void _decodeSource() {
    final decoded = img.decodeImage(widget.imageBytes);
    if (decoded == null) {
      setState(() => _decodeError = true);
      return;
    }
    _decoded = img.bakeOrientation(decoded);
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

  img.Image? _cropFromDecoded(
    Rect normalizedRect, {
    int maxDimension = 1280,
  }) {
    final decoded = _decoded;
    if (decoded == null) return null;
    return LesionFrameAnalyzer.cropImageSquare(
      decoded,
      normalizedRect: normalizedRect,
      maxDimension: maxDimension,
    );
  }

  void _scheduleEvaluate() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _evaluateNow);
  }

  void _evaluateNow() {
    final crop = _cropFromDecoded(_currentNormalizedCrop());
    if (crop == null || !mounted) return;
    final result = LesionFrameAnalyzer.analyzeImage(crop);
    setState(() => _analysis = result);
  }

  Future<void> _confirm() async {
    if (_saving || _decoded == null) return;
    setState(() => _saving = true);
    try {
      final normRect = _currentNormalizedCrop();
      final cropped = _cropFromDecoded(normRect)!;
      final encoded = Uint8List.fromList(img.encodeJpg(cropped, quality: 90));
      final analysis = LesionFrameAnalyzer.analyzeImage(cropped);
      if (!mounted) return;
      Navigator.pop(
        context,
        LesionImageResult(
          bytes: encoded,
          filename: widget.filename.endsWith('.jpg')
              ? widget.filename
              : '${widget.filename.split('.').first}.jpg',
          analysis: analysis,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final analysis = _analysis;
    final frameColor = analysis == null
        ? Colors.white
        : (analysis.isReady ? AppColors.successFg : AppColors.warningFg);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        shape: const Border(),
        title: Text(
          widget.title,
          style: const TextStyle(color: Colors.white, fontSize: 17),
        ),
        actions: [
          IconButton(
            tooltip: 'Hướng dẫn chụp chuẩn',
            onPressed: () => setState(() => _showGuide = !_showGuide),
            icon: Icon(
              _showGuide ? Icons.help : Icons.help_outline,
              color: Colors.white,
            ),
          ),
        ],
      ),
      body: _decodeError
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
          : Column(
              children: [
                if (_showGuide)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 4, 14, 8),
                    child: LesionGuideTipsCard(darkOverlay: true, compact: true),
                  ),
                Expanded(
                  child: LayoutBuilder(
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
                            top: 12,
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
                                    'Kéo hoặc chụm ngón tay để đưa vùng tổn thương vào khung',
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
                SafeArea(
                  top: false,
                  child: Container(
                    color: const Color(0xFF0F172A),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LesionCheckBadges(
                          analysis: analysis,
                          darkSurface: true,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white30),
                                ),
                                onPressed: _saving
                                    ? null
                                    : () => Navigator.pop(context),
                                child: Text(widget.retakeLabel),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      (analysis?.isReady ?? true)
                                          ? AppColors.primary
                                          : AppColors.warningFg,
                                ),
                                onPressed: _saving ? null : _confirm,
                                icon: _saving
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        (analysis?.isReady ?? true)
                                            ? Icons.check
                                            : Icons.warning_amber_rounded,
                                      ),
                                label: Text(
                                  (analysis?.isReady ?? true)
                                      ? 'Dùng ảnh này'
                                      : 'Vẫn dùng ảnh này',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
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
