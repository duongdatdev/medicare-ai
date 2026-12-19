import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
import '../widgets/lesion_check_widgets.dart';
import 'lesion_frame_review_screen.dart';

/// In-app camera screen with 1:1 framing guide, capture tips, real-time
/// lighting/sharpness/alignment checks, and post-capture review.
class LesionCameraScreen extends StatefulWidget {
  const LesionCameraScreen({
    this.camerasLoader,
    this.initialError,
    super.key,
  });

  /// Optional override for testing camera discovery without hardware.
  final Future<List<CameraDescription>> Function()? camerasLoader;

  /// Optional initial error message (primarily for widget testing fallback UI).
  final String? initialError;

  @override
  State<LesionCameraScreen> createState() => _LesionCameraScreenState();
}

class _LesionCameraScreenState extends State<LesionCameraScreen>
    with WidgetsBindingObserver {
  static const _guideFraction = 0.72;
  static const _streamInterval = Duration(milliseconds: 350);

  CameraController? _controller;
  bool _initializing = true;
  String? _errorMessage;

  bool _flashOn = false;
  bool _showFullGuide = false;
  bool _capturing = false;
  bool _streaming = false;
  bool _analyzingFrame = false;
  DateTime _lastAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);

  LesionFrameAnalysis? _liveAnalysis;
  Uint8List? _capturedBytes;
  LesionFrameAnalysis? _capturedAnalysis;
  Size _previewViewportSize = Size.zero;
  Offset? _focusTapPosition;
  Timer? _focusIndicatorTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialError != null) {
      _initializing = false;
      _errorMessage = widget.initialError;
    } else {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusIndicatorTimer?.cancel();
    _disposeController();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _disposeController();
    } else if (state == AppLifecycleState.resumed && _capturedBytes == null) {
      _initCamera();
    }
  }

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    try {
      if (_streaming && controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
    _streaming = false;
    try {
      await controller.dispose();
    } catch (_) {}
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _errorMessage = null;
    });
    await _disposeController();

    try {
      final loader = widget.camerasLoader ?? availableCameras;
      final cameras = await loader();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _errorMessage =
              'Thiết bị hiện không có camera khả dụng để quét trực tiếp.';
        });
        return;
      }

      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final formatGroup = (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420;

      final controller = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: formatGroup,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      _controller = controller;
      _flashOn = false;
      setState(() => _initializing = false);
      await _startStream();
    } on CameraException catch (e) {
      if (!mounted) return;
      final denied = e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      setState(() {
        _initializing = false;
        _errorMessage = denied
            ? 'Ứng dụng chưa được cấp quyền Camera. Vui lòng cấp quyền trong Cài đặt hoặc dùng ảnh từ Thư viện.'
            : 'Không thể khởi động camera (${e.description ?? e.code}).';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _errorMessage =
            'Không thể mở camera trực tiếp trên thiết bị này.';
      });
    }
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _streaming ||
        _capturedBytes != null) {
      return;
    }
    try {
      _streaming = true;
      await controller.startImageStream(_onCameraImage);
    } catch (_) {
      _streaming = false;
    }
  }

  Future<void> _stopStream() async {
    final controller = _controller;
    if (controller == null || !_streaming) return;
    _streaming = false;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
  }

  void _onCameraImage(CameraImage image) {
    if (!mounted || _capturedBytes != null || _analyzingFrame) return;
    final now = DateTime.now();
    if (now.difference(_lastAnalyzedAt) < _streamInterval) return;

    _analyzingFrame = true;
    _lastAnalyzedAt = now;

    try {
      Uint8List? grid;
      if ((image.format.group == ImageFormatGroup.yuv420 ||
              image.format.group == ImageFormatGroup.nv21) &&
          image.planes.isNotEmpty) {
        final plane = image.planes.first;
        grid = LesionFrameAnalyzer.sampleLumaPlane(
          yPlane: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
          bytesPerPixel: plane.bytesPerPixel ?? 1,
          guideFraction: _guideFraction,
        );
      } else if (image.format.group == ImageFormatGroup.bgra8888 &&
          image.planes.isNotEmpty) {
        final plane = image.planes.first;
        grid = LesionFrameAnalyzer.sampleBgraPlane(
          bgraBytes: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
          guideFraction: _guideFraction,
        );
      }

      if (grid != null && mounted) {
        final analysis = LesionFrameAnalyzer.analyzeLumaGrid(grid);
        setState(() => _liveAnalysis = analysis);
      }
    } finally {
      _analyzingFrame = false;
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = !_flashOn;
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Thiết bị không hỗ trợ bật đèn flash')),
        );
      }
    }
  }

  Future<void> _onTapToFocus(TapDownDetails details) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _previewViewportSize.isEmpty) {
      return;
    }
    final local = details.localPosition;
    final nx = (local.dx / _previewViewportSize.width).clamp(0.0, 1.0);
    final ny = (local.dy / _previewViewportSize.height).clamp(0.0, 1.0);

    setState(() => _focusTapPosition = local);
    _focusIndicatorTimer?.cancel();
    _focusIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusTapPosition = null);
    });

    try {
      await controller.setFocusPoint(Offset(nx, ny));
      await controller.setExposurePoint(Offset(nx, ny));
    } catch (_) {}
  }

  Rect _normalizedGuideCropRect() {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _previewViewportSize.isEmpty) {
      return Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: _guideFraction,
        height: _guideFraction,
      );
    }

    final previewSize = controller.value.previewSize;
    if (previewSize == null || previewSize.isEmpty) {
      return Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: _guideFraction,
        height: _guideFraction,
      );
    }

    final vw = _previewViewportSize.width;
    final vh = _previewViewportSize.height;
    final portraitViewport = vh >= vw;
    final orientedW = portraitViewport
        ? math.min(previewSize.width, previewSize.height)
        : math.max(previewSize.width, previewSize.height);
    final orientedH = portraitViewport
        ? math.max(previewSize.width, previewSize.height)
        : math.min(previewSize.width, previewSize.height);

    final coverScale = math.max(vw / orientedW, vh / orientedH);
    final renderedW = orientedW * coverScale;
    final renderedH = orientedH * coverScale;
    final guideSide = math.min(vw, vh) * _guideFraction;

    final fracW = (guideSide / renderedW).clamp(0.15, 1.0);
    final fracH = (guideSide / renderedH).clamp(0.15, 1.0);

    return Rect.fromCenter(
      center: const Offset(0.5, 0.5),
      width: fracW,
      height: fracH,
    );
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _capturing) {
      return;
    }

    setState(() => _capturing = true);
    try {
      await _stopStream();
      final xfile = await controller.takePicture();
      final rawBytes = await xfile.readAsBytes();
      final cropped = LesionFrameAnalyzer.cropSquareFrame(
        rawBytes,
        normalizedRect: _normalizedGuideCropRect(),
      );
      final analysis = LesionFrameAnalyzer.analyzeCroppedBytes(cropped);
      if (!mounted) return;
      setState(() {
        _capturedBytes = cropped;
        _capturedAnalysis = analysis;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Chụp ảnh thất bại: $error')),
        );
        await _startStream();
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _retake() async {
    setState(() {
      _capturedBytes = null;
      _capturedAnalysis = null;
      _liveAnalysis = null;
    });
    await _startStream();
  }

  void _confirmCaptured() {
    final bytes = _capturedBytes;
    final analysis = _capturedAnalysis;
    if (bytes == null || analysis == null) return;
    Navigator.pop(
      context,
      LesionImageResult(
        bytes: bytes,
        filename: 'lesion_${DateTime.now().millisecondsSinceEpoch}.jpg',
        analysis: analysis,
      ),
    );
  }

  Future<void> _openFallbackSystemCamera() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
    );
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    final reviewed = await Navigator.push<LesionImageResult>(
      context,
      MaterialPageRoute(
        builder: (_) => LesionFrameReviewScreen(
          imageBytes: bytes,
          filename: picked.name,
          title: 'Kiểm tra khung hình ảnh chụp',
          retakeLabel: 'Chụp lại',
        ),
      ),
    );
    if (reviewed != null && mounted) {
      Navigator.pop(context, reviewed);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_capturedBytes != null) {
      return _buildCapturedReview(context);
    }
    return _buildLiveScanner(context);
  }

  Widget _buildLiveScanner(BuildContext context) {
    final analysis = _liveAnalysis;
    final frameColor = analysis == null
        ? Colors.white
        : (analysis.isReady ? AppColors.successFg : AppColors.warningFg);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                  const Expanded(
                    child: Text(
                      'Chụp ảnh vùng tổn thương',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_controller != null && _controller!.value.isInitialized)
                    IconButton(
                      tooltip: _flashOn ? 'Tắt đèn flash' : 'Bật đèn flash',
                      onPressed: _toggleFlash,
                      icon: Icon(
                        _flashOn ? Icons.flash_on : Icons.flash_off,
                        color: _flashOn ? AppColors.warningFg : Colors.white,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _showFullGuide = !_showFullGuide),
                    icon: Icon(
                      _showFullGuide ? Icons.expand_less : Icons.help_outline,
                      color: Colors.white,
                      size: 19,
                    ),
                    label: Text(
                      _showFullGuide ? 'Thu gọn' : 'Hướng dẫn',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),

            // Viewfinder + Overlay
            Expanded(
              child: _initializing
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Colors.white),
                          SizedBox(height: 12),
                          Text(
                            'Đang khởi động camera…',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    )
                  : _errorMessage != null
                      ? _buildFallbackView(context)
                      : _buildCameraViewport(frameColor),
            ),

            // Bottom live check + shutter
            if (!_initializing && _errorMessage == null)
              Container(
                color: const Color(0xFF0F172A),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LesionCheckBadges(analysis: analysis, darkSurface: true),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _ShutterButton(
                          ready: analysis?.isReady ?? false,
                          busy: _capturing,
                          onPressed: _capturing ? null : _capture,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      (analysis?.isReady ?? false)
                          ? 'Khung hình đã khớp — nhấn để chụp'
                          : 'Nhấn nút tròn để chụp (khuyến nghị căn đạt chuẩn xanh)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraViewport(Color frameColor) {
    final controller = _controller!;
    return LayoutBuilder(
      builder: (context, constraints) {
        _previewViewportSize = constraints.biggest;
        return GestureDetector(
          onTapDown: _onTapToFocus,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.previewSize?.height ?? 720,
                    height: controller.value.previewSize?.width ?? 1280,
                    child: CameraPreview(controller),
                  ),
                ),
              ),
              IgnorePointer(
                child: CustomPaint(
                  painter: SquareFrameOverlayPainter(
                    frameColor: frameColor,
                    fraction: _guideFraction,
                  ),
                ),
              ),
              // Always-visible compact guide strip or expanded 4-step card
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _showFullGuide
                      ? const LesionGuideTipsCard(
                          key: ValueKey('full'),
                          darkOverlay: true,
                          compact: true,
                        )
                      : Container(
                          key: const ValueKey('strip'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.center_focus_strong,
                                size: 16,
                                color: AppColors.primaryLight,
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Đưa vùng da vào giữa ô vuông · Cách 10–20 cm · Đủ sáng & giữ yên',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              if (_focusTapPosition != null)
                Positioned(
                  left: _focusTapPosition!.dx - 24,
                  top: _focusTapPosition!.dy - 24,
                  child: IgnorePointer(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.amberAccent, width: 2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFallbackView(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.no_photography_outlined,
                color: AppColors.warningFg,
                size: 40,
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _openFallbackSystemCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Mở camera hệ thống'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white30),
                ),
                onPressed: _initCamera,
                icon: const Icon(Icons.refresh),
                label: const Text('Thử khởi động lại camera'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const LesionGuideTipsCard(darkOverlay: true),
      ],
    ),
  );

  Widget _buildCapturedReview(BuildContext context) {
    final bytes = _capturedBytes!;
    final analysis = _capturedAnalysis!;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        shape: const Border(),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: _retake,
        ),
        title: const Text(
          'Kiểm tra ảnh đã chụp',
          style: TextStyle(color: Colors.white, fontSize: 17),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: analysis.isReady
                            ? AppColors.successFg
                            : AppColors.warningFg,
                        width: 3,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(15),
                      child: Image.memory(bytes, fit: BoxFit.cover),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF0F172A),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LesionCheckBadges(analysis: analysis, darkSurface: true),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white30),
                          ),
                          onPressed: _retake,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Chụp lại'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: analysis.isReady
                                ? AppColors.primary
                                : AppColors.warningFg,
                          ),
                          onPressed: _confirmCaptured,
                          icon: Icon(
                            analysis.isReady
                                ? Icons.check
                                : Icons.warning_amber_rounded,
                          ),
                          label: Text(
                            analysis.isReady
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

class _ShutterButton extends StatelessWidget {
  const _ShutterButton({
    required this.ready,
    required this.busy,
    required this.onPressed,
  });

  final bool ready;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ringColor = ready ? AppColors.successFg : Colors.white;
    return GestureDetector(
      onTap: onPressed,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 72,
        height: 72,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ringColor, width: 4),
          boxShadow: ready
              ? [
                  BoxShadow(
                    color: AppColors.successFg.withValues(alpha: 0.45),
                    blurRadius: 12,
                  ),
                ]
              : null,
        ),
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ready ? AppColors.successFg : Colors.white,
          ),
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.black87,
                  ),
                )
              : Icon(
                  Icons.camera_alt,
                  color: ready ? Colors.white : Colors.black87,
                  size: 28,
                ),
        ),
      ),
    );
  }
}
