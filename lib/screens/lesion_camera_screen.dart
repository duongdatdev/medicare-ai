import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
import '../utils/lesion_auto_capture.dart';
import '../utils/skin_segmenter.dart';
import '../utils/lesion_guidance.dart';
import '../utils/lesion_guide_geometry.dart';
import '../widgets/lesion_camera_widgets.dart';
import '../widgets/lesion_check_widgets.dart';
import 'lesion_frame_review_screen.dart';

/// In-app camera screen with circular framing guide, real-time quality checks
/// (lighting, centering, sharpness), gallery review, help sheet, and
/// post-capture confirmation.
class LesionCameraScreen extends StatefulWidget {
  const LesionCameraScreen({
    this.camerasLoader,
    this.initialError,
    this.imagePicker,
    this.previewOverride,
    this.simulatedGuidance,
    super.key,
  });

  /// Optional override for testing camera discovery without hardware.
  final Future<List<CameraDescription>> Function()? camerasLoader;

  /// Optional initial error message (primarily for widget testing fallback UI).
  final String? initialError;

  /// Optional override for picking images from gallery or system camera.
  final Future<XFile?> Function(ImageSource source)? imagePicker;

  /// Optional simulated camera viewport background for UI review and tests.
  final Widget? previewOverride;

  /// Optional simulated guidance state for UI review and widget tests.
  final LesionCaptureGuidance? simulatedGuidance;

  @override
  State<LesionCameraScreen> createState() => _LesionCameraScreenState();
}

class _LesionCameraScreenState extends State<LesionCameraScreen>
    with WidgetsBindingObserver {
  static const _streamInterval = Duration(milliseconds: 350);
  static const _streamWatchdogTimeout = Duration(milliseconds: 2500);
  static const _topBarContentHeight = 56.0;
  static const _bottomCapHeight = 24.0;

  final LesionGuidanceTracker _guidanceTracker = LesionGuidanceTracker();
  final LesionAutoCaptureTracker _autoCapture = LesionAutoCaptureTracker();
  final Stopwatch _captureClock = Stopwatch()..start();
  bool _helpOpen = false;
  final ImagePicker _defaultPicker = ImagePicker();

  CameraController? _controller;
  bool _initializing = true;
  bool _initInProgress = false;
  bool _disposedForLifecycle = false;
  bool _openingExternalPicker = false;
  int _initGeneration = 0;
  String? _errorMessage;
  bool _permissionDenied = false;

  bool _flashOn = false;
  bool _capturing = false;
  bool _streaming = false;
  bool _analyzingFrame = false;
  DateTime _lastAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _streamWatchdog;

  Uint8List? _capturedBytes;
  LesionFrameAnalysis? _capturedAnalysis;
  Size _previewViewportSize = Size.zero;
  double _topSafeInset = 0.0;
  Offset? _focusTapPosition;
  Timer? _focusIndicatorTimer;

  SkinSegmenter? _segmenter;

  Future<void> _loadSegmenter() async {
    final bytes = await SkinSegmenter.load();
    if (mounted) _segmenter ??= SkinSegmenter.open(bytes);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialError != null) {
      _initializing = false;
      _errorMessage = widget.initialError;
      _guidanceTracker.markStreamUnavailable();
    } else if (widget.previewOverride != null) {
      _initializing = false;
      _errorMessage = null;
      if (widget.simulatedGuidance == null) {
        _guidanceTracker.markStreamUnavailable();
      }
    } else {
      _initCamera();
    }
  }

  @override
  void dispose() {
    _segmenter?.close();
    WidgetsBinding.instance.removeObserver(this);
    _focusIndicatorTimer?.cancel();
    _autoCapture.reset();
    _captureClock.stop();
    _cancelStreamWatchdog();
    _initGeneration++;
    _disposeController();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.previewOverride != null || widget.initialError != null) return;

    // The permission dialog makes Android inactive. Keep the pending
    // initialization alive so a denial can reach the fallback UI.
    // A real background transition still goes through paused.
    if (state == AppLifecycleState.inactive &&
        _initInProgress &&
        _controller == null) {
      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Release the camera even while a picker/review route is on top;
      // _resumePreviewAfterPicker re-initializes it once that route returns.
      if (_controller != null || _initInProgress) {
        _initGeneration++;
        _initInProgress = false;
        _disposedForLifecycle = true;
        _resetLiveGuidance();
        _disposeController();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (!_openingExternalPicker &&
          _capturedBytes == null &&
          _disposedForLifecycle &&
          !_initInProgress &&
          _controller == null) {
        _disposedForLifecycle = false;
        _initCamera();
      }
    }
  }

  void _armStreamWatchdog() {
    _streamWatchdog?.cancel();
    _streamWatchdog = Timer(_streamWatchdogTimeout, () {
      if (!mounted ||
          !_streaming ||
          _capturedBytes != null ||
          widget.simulatedGuidance != null) {
        return;
      }
      setState(() {
        _guidanceTracker.markStreamUnavailable();
        _autoCapture.reset();
      });
    });
  }

  void _cancelStreamWatchdog() {
    _streamWatchdog?.cancel();
    _streamWatchdog = null;
  }

  void _resetLiveGuidance({bool streamAvailable = true}) {
    _cancelStreamWatchdog();
    _lastAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
    _autoCapture.reset();
    _guidanceTracker.reset(streamAvailable: streamAvailable);
  }

  Future<void> _disposeController() async {
    _autoCapture.reset();
    _cancelStreamWatchdog();
    final controller = _controller;
    _controller = null;
    if (controller == null) {
      _streaming = false;
      return;
    }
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
    if (_initInProgress) return;
    _initInProgress = true;
    final generation = ++_initGeneration;
    _disposedForLifecycle = false;

    if (mounted) {
      setState(() {
        _initializing = true;
        _permissionDenied = false;
        _errorMessage = null;
        _resetLiveGuidance();
      });
    }
    await _disposeController();
    if (!mounted || generation != _initGeneration) {
      if (generation == _initGeneration) _initInProgress = false;
      return;
    }

    try {
      final loader = widget.camerasLoader ?? availableCameras;
      final cameras = await loader();
      if (!mounted || generation != _initGeneration) return;
      if (cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _guidanceTracker.markStreamUnavailable();
          _errorMessage =
              'Thiết bị hiện không có camera khả dụng để quét trực tiếp.';
        });
        return;
      }

      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final formatGroup =
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420;

      const presets = <ResolutionPreset>[
        ResolutionPreset.high,
        ResolutionPreset.medium,
        ResolutionPreset.low,
      ];

      CameraController? initializedController;
      CameraException? lastCameraError;
      for (final preset in presets) {
        final candidate = CameraController(
          selected,
          preset,
          enableAudio: false,
          imageFormatGroup: formatGroup,
        );
        try {
          await candidate.initialize();
          if (!mounted || generation != _initGeneration) {
            await candidate.dispose();
            return;
          }
          initializedController = candidate;
          break;
        } on CameraException catch (e) {
          lastCameraError = e;
          await candidate.dispose();
          final denied =
              e.code.toLowerCase().contains('access') ||
              e.code.toLowerCase().contains('permission');
          if (denied) rethrow;
          debugPrint(
            'Camera init failed for preset $preset (${e.code}): ${e.description}',
          );
        }
      }

      if (initializedController == null) {
        throw lastCameraError ??
            CameraException(
              'initFailed',
              'No supported camera preset initialized',
            );
      }

      _controller = initializedController;
      _flashOn = false;
      setState(() => _initializing = false);
      if (_segmenter == null) unawaited(_loadSegmenter());
      await _startStream();
    } on CameraException catch (e) {
      if (!mounted || generation != _initGeneration) return;
      final denied =
          e.code.toLowerCase().contains('access') ||
          e.code.toLowerCase().contains('permission');
      debugPrint(
        'LesionCameraScreen CameraException: ${e.code} ${e.description}',
      );
      setState(() {
        _initializing = false;
        _guidanceTracker.markStreamUnavailable();
        _permissionDenied = denied;
        _errorMessage = denied
            ? 'Chọn ảnh có sẵn hoặc vào Cài đặt để bật quyền camera cho Clinic, rồi thử lại.'
            : 'Không thể khởi động camera trực tiếp trên thiết bị này. Bạn có thể dùng Camera hệ thống hoặc chọn ảnh từ Thư viện.';
      });
    } catch (e) {
      if (!mounted || generation != _initGeneration) return;
      debugPrint('LesionCameraScreen init error: $e');
      setState(() {
        _initializing = false;
        _guidanceTracker.markStreamUnavailable();
        _errorMessage = 'Không thể khởi động camera trực tiếp trên thiết bị này. Bạn có thể dùng Camera hệ thống hoặc chọn ảnh từ Thư viện.';
      });
    } finally {
      if (generation == _initGeneration) {
        _initInProgress = false;
      }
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
      _armStreamWatchdog();
    } catch (_) {
      _streaming = false;
      _cancelStreamWatchdog();
      if (mounted && widget.simulatedGuidance == null) {
        setState(() => _guidanceTracker.markStreamUnavailable());
      }
    }
  }

  Future<void> _stopStream() async {
    _autoCapture.reset();
    _cancelStreamWatchdog();
    final controller = _controller;
    if (controller == null || !_streaming) return;
    _streaming = false;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
  }

  LesionGuideGeometry _currentGuideGeometry([Size? sizeOverride]) {
    final viewportSize = sizeOverride ?? _previewViewportSize;
    return LesionGuideGeometry.compute(
      viewportSize: viewportSize,
      topReserved: _topSafeInset + _topBarContentHeight,
      bottomReserved: _bottomCapHeight,
    );
  }

  Rect _normalizedGuideCropRect() {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _previewViewportSize.isEmpty) {
      return Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: LesionGuideGeometry.defaultOuterWidthFraction,
        height: LesionGuideGeometry.defaultOuterWidthFraction,
      );
    }

    final previewSize = controller.value.previewSize;
    if (previewSize == null || previewSize.isEmpty) {
      return Rect.fromCenter(
        center: const Offset(0.5, 0.5),
        width: LesionGuideGeometry.defaultOuterWidthFraction,
        height: LesionGuideGeometry.defaultOuterWidthFraction,
      );
    }

    return _currentGuideGeometry().normalizedOrientedCropRect(
      rawPreviewSize: previewSize,
    );
  }

  /// Width / height of the upright preview frame the guide rect is
  /// normalized against, or `null` when unknown.
  double? _orientedPreviewAspect() {
    final previewSize = _controller?.value.previewSize;
    if (previewSize == null || previewSize.isEmpty) return null;
    final short = math.min(previewSize.width, previewSize.height);
    final long = math.max(previewSize.width, previewSize.height);
    final portrait =
        _previewViewportSize.isEmpty ||
        _previewViewportSize.height >= _previewViewportSize.width;
    return portrait ? short / long : long / short;
  }

  void _onCameraImage(CameraImage image) {
    final controller = _controller;
    if (!mounted ||
        controller == null ||
        !_streaming ||
        _capturing ||
        _openingExternalPicker ||
        _capturedBytes != null ||
        _analyzingFrame ||
        widget.simulatedGuidance != null) {
      return;
    }

    _armStreamWatchdog();

    final now = DateTime.now();
    if (now.difference(_lastAnalyzedAt) < _streamInterval) return;

    _analyzingFrame = true;
    _lastAnalyzedAt = now;

    try {
      final previewSize = controller.value.previewSize;
      final normRect =
          (previewSize != null &&
              !previewSize.isEmpty &&
              !_previewViewportSize.isEmpty)
          ? _currentGuideGeometry().normalizedOrientedCropRect(
              rawPreviewSize: previewSize,
            )
          : null;
      final rotationDegrees = !_previewViewportSize.isEmpty
          ? LesionGuideGeometry.resolveBufferRotationDegrees(
              rawWidth: image.width,
              rawHeight: image.height,
              viewportSize: _previewViewportSize,
              sensorOrientation: controller.description.sensorOrientation,
            )
          : 0;

      Uint8List? grid;
      FrameChroma? chroma;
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
          guideFraction: LesionGuideGeometry.defaultOuterWidthFraction,
          normalizedRect: normRect,
          rotationDegrees: rotationDegrees,
        );
        if (image.planes.length >= 3) {
          final uPlane = image.planes[1];
          final vPlane = image.planes[2];
          chroma = LesionFrameAnalyzer.sampleYuv420Chroma(
            yPlane: plane.bytes,
            uPlane: uPlane.bytes,
            vPlane: vPlane.bytes,
            width: image.width,
            height: image.height,
            yBytesPerRow: plane.bytesPerRow,
            uBytesPerRow: uPlane.bytesPerRow,
            vBytesPerRow: vPlane.bytesPerRow,
            yBytesPerPixel: plane.bytesPerPixel ?? 1,
            uBytesPerPixel: uPlane.bytesPerPixel ?? 1,
            vBytesPerPixel: vPlane.bytesPerPixel ?? 1,
            normalizedRect: normRect,
            rotationDegrees: rotationDegrees,
            guideFraction: LesionGuideGeometry.defaultOuterWidthFraction,
          );
        }
      } else if (image.format.group == ImageFormatGroup.bgra8888 &&
          image.planes.isNotEmpty) {
        final plane = image.planes.first;
        grid = LesionFrameAnalyzer.sampleBgraPlane(
          bgraBytes: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
          guideFraction: LesionGuideGeometry.defaultOuterWidthFraction,
          normalizedRect: normRect,
          rotationDegrees: rotationDegrees,
        );
        chroma = LesionFrameAnalyzer.sampleBgraChroma(
          bgraBytes: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
          normalizedRect: normRect,
          rotationDegrees: rotationDegrees,
          guideFraction: LesionGuideGeometry.defaultOuterWidthFraction,
        );
      }

      if (mounted && (grid == null || chroma == null)) {
        if (_guidanceTracker.state != LesionCaptureGuidance.streamUnavailable ||
            _autoCapture.secondsRemaining != null) {
          setState(() {
            _guidanceTracker.markStreamUnavailable();
            _autoCapture.reset();
          });
        }
        return;
      }
      if (grid != null && mounted) {
        final analysis = LesionFrameAnalyzer.analyzeLumaGrid(
          grid,
          circularMask: true,
          chroma: chroma,
          segmenter: _segmenter,
        );
        // Never infer moveCloser from blur or single-spot area on real frames.
        final prevState = _guidanceTracker.state;
        final previousNudge = _guidanceTracker.nudge;
        final nextState = !analysis.segmented && analysis.isReady
            ? _guidanceTracker.markStreamUnavailable()
            : _guidanceTracker.addAnalysis(analysis);
        final previousCountdown = _autoCapture.secondsRemaining;
        final captureNow = _autoCapture.observe(
          ready:
              analysis.segmented &&
              analysis.isReady &&
              nextState == LesionCaptureGuidance.ready &&
              !_helpOpen &&
              (ModalRoute.of(context)?.isCurrent ?? false),
          now: _captureClock.elapsed,
        );
        if (nextState != prevState ||
            previousNudge != _guidanceTracker.nudge ||
            previousCountdown != _autoCapture.secondsRemaining) {
          setState(() {});
        }
        if (captureNow) unawaited(_capture());
      }
    } finally {
      _analyzingFrame = false;
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() => _autoCapture.reset());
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
    final previewSize = controller.value.previewSize;
    if (previewSize == null || previewSize.isEmpty) return;
    final local = details.localPosition;
    final point = _currentGuideGeometry().normalizedPreviewPoint(
      local,
      rawPreviewSize: previewSize,
    );

    setState(() {
      _autoCapture.reset();
      _focusTapPosition = local;
    });
    _focusIndicatorTimer?.cancel();
    _focusIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusTapPosition = null);
    });

    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } catch (_) {}
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _capturing ||
        _openingExternalPicker ||
        _helpOpen ||
        _capturedBytes != null) {
      return;
    }

    setState(() {
      _autoCapture.reset();
      _capturing = true;
    });
    try {
      await _stopStream();
      if (!mounted ||
          !identical(controller, _controller) ||
          _disposedForLifecycle ||
          !(ModalRoute.of(context)?.isCurrent ?? false)) {
        return;
      }
      final xfile = await controller.takePicture();
      final rawBytes = await xfile.readAsBytes();
      final (cropped, analysis) = await compute(_processCaptureJob, (
        rawBytes,
        _normalizedGuideCropRect(),
        _orientedPreviewAspect(),
        await SkinSegmenter.load(),
      ));
      if (!mounted) return;
      setState(() {
        _capturedBytes = cropped;
        _capturedAnalysis = analysis;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Chụp ảnh thất bại: $error')));
        _resetLiveGuidance();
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
      _resetLiveGuidance();
    });
    if (_controller != null && _controller!.value.isInitialized) {
      await _startStream();
    } else if (widget.previewOverride == null && widget.initialError == null) {
      await _initCamera();
    }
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

  Future<XFile?> _defaultPickImage(ImageSource source) {
    return _defaultPicker.pickImage(
      source: source,
      maxWidth: source == ImageSource.gallery ? 2048 : 1600,
    );
  }

  Future<void> _openGallery() => _pickImage(ImageSource.gallery);

  Future<void> _pickImage(ImageSource source) async {
    if (_openingExternalPicker || _capturing) return;
    _openingExternalPicker = true;
    final camera = source == ImageSource.camera;
    try {
      await _stopStream();
      if (!mounted) return;
      setState(() => _resetLiveGuidance());
      final picker = widget.imagePicker ?? _defaultPickImage;
      final picked = await picker(source);
      if (!mounted) return;
      if (picked != null) {
        final reviewed = await LesionFrameReviewScreen.reviewPicked(
          context,
          picked,
          title: camera ? 'Kiểm tra khung hình ảnh chụp' : null,
          retakeLabel: camera ? 'Chụp lại' : null,
        );
        if (!mounted) return;
        if (reviewed != null) {
          Navigator.pop(context, reviewed);
          return;
        }
      }
    } on Exception catch (error) {
      if (!mounted) return;
      debugPrint('Camera picker failed: ${error.runtimeType}');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            camera
                ? 'Không thể mở camera hệ thống. Hãy chọn ảnh từ thư viện.'
                : 'Không thể mở ảnh. Hãy thử lại hoặc chọn ảnh khác.',
          ),
        ),
      );
    } finally {
      _openingExternalPicker = false;
    }
    if (mounted) await _resumePreviewAfterPicker();
  }

  Future<void> _resumePreviewAfterPicker() async {
    if (widget.previewOverride != null) {
      if (mounted && widget.simulatedGuidance == null) {
        setState(() => _guidanceTracker.markStreamUnavailable());
      }
      return;
    }
    if (widget.initialError != null || _errorMessage != null) return;

    if (_controller != null && _controller!.value.isInitialized) {
      await _startStream();
    } else {
      await _initCamera();
    }
  }

  Future<void> _openHelp() async {
    if (_helpOpen || _capturing) return;
    setState(() {
      _helpOpen = true;
      _autoCapture.reset();
    });
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const LesionCaptureHelpSheet(),
    );
    if (mounted) {
      setState(() {
        _helpOpen = false;
        _autoCapture.reset();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null && _capturedBytes == null) {
      return _buildLiveScanner(context);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: _capturedBytes != null
          ? _buildCapturedReview(context)
          : _buildLiveScanner(context),
    );
  }

  Widget _buildLiveScanner(BuildContext context) {
    _topSafeInset = MediaQuery.paddingOf(context).top;
    final activeGuidance = widget.simulatedGuidance ?? _guidanceTracker.state;

    if (_errorMessage != null) return _buildFallbackView(context);

    final cameraReady =
        _controller != null &&
        _controller!.value.isInitialized &&
        !_initializing;
    final previewReady = cameraReady || widget.previewOverride != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewportSize = constraints.biggest;
                _previewViewportSize = viewportSize;
                final geometry = _currentGuideGeometry(viewportSize);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Camera preview or simulated viewport
                    _buildCameraViewport(viewportSize),

                    // 2. Keep the entire header legible on even a white frame.
                    // Fade only below the status and navigation controls.
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: _topSafeInset + _topBarContentHeight + 24,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          key: const Key('lesion_camera_header_scrim'),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: const [
                                Color(0xCC000000),
                                Color(0xB3000000),
                                Colors.transparent,
                              ],
                              stops: [
                                0,
                                (_topSafeInset + _topBarContentHeight) /
                                    (_topSafeInset + _topBarContentHeight + 24),
                                1,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 3. Tap-to-focus surface
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: _onTapToFocus,
                        child: const SizedBox.expand(),
                      ),
                    ),

                    // 4. Circular guide overlay (no square frame or floating cards)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: CircularGuidePainter(
                          guidance: activeGuidance,
                          geometry: geometry,
                        ),
                      ),
                    ),

                    // 5. Focus tap ring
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
                              border: Border.all(
                                color: Colors.amberAccent,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 6. Top bar inside SafeArea overlaid on preview
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: SizedBox(
                          height: _topBarContentHeight,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              children: [
                                IconButton(
                                  key: const Key('lesion_camera_close_btn'),
                                  tooltip: 'Đóng',
                                  constraints: const BoxConstraints(
                                    minWidth: 48,
                                    minHeight: 48,
                                  ),
                                  onPressed: () => Navigator.pop(context),
                                  icon: const Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                ),
                                const Expanded(
                                  child: Text(
                                    'Chụp vùng da',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                _buildFlashButton(cameraReady: cameraReady),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // 7. Curved cap matching bottom panel (1px overlap prevents seam)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: -1,
                      height: _bottomCapHeight + 1,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: LesionCameraPalette.panelBackground,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(28),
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

          // Fixed-slot bottom dark-teal control panel
          LesionCameraBottomPanel(
            guidance: activeGuidance,
            autoCaptureSeconds: _autoCapture.secondsRemaining,
            nudge:
                _controller?.description.lensDirection ==
                    CameraLensDirection.back
                ? _guidanceTracker.nudge
                : null,
            capturing: _capturing,
            captureEnabled: previewReady,
            onCapture: _capture,
            onOpenGallery: _openGallery,
            onOpenHelp: _openHelp,
          ),
        ],
      ),
    );
  }

  Widget _buildFlashButton({required bool cameraReady}) {
    final isSimulated = widget.previewOverride != null && !cameraReady;
    return IconButton(
      key: const Key('lesion_camera_flash_btn'),
      tooltip: _flashOn ? 'Tắt đèn flash' : 'Bật đèn flash',
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: cameraReady ? _toggleFlash : null,
      icon: Icon(
        _flashOn ? Icons.flash_on : Icons.flash_off,
        color: _flashOn
            ? LesionCameraPalette.warningRing
            : (cameraReady || isSimulated
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.45)),
        size: 24,
      ),
    );
  }

  Widget _buildCameraViewport(Size viewportSize) {
    if (widget.previewOverride != null) {
      return widget.previewOverride!;
    }
    final controller = _controller;
    if (_initializing ||
        controller == null ||
        !controller.value.isInitialized) {
      return const ColoredBox(color: Colors.black);
    }

    final previewSize = controller.value.previewSize;
    final portraitViewport = viewportSize.height >= viewportSize.width;
    final orientedW = previewSize != null && !previewSize.isEmpty
        ? (portraitViewport
              ? math.min(previewSize.width, previewSize.height)
              : math.max(previewSize.width, previewSize.height))
        : 720.0;
    final orientedH = previewSize != null && !previewSize.isEmpty
        ? (portraitViewport
              ? math.max(previewSize.width, previewSize.height)
              : math.min(previewSize.width, previewSize.height))
        : 1280.0;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: orientedW,
          height: orientedH,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildFallbackView(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        key: const Key('lesion_camera_close_btn'),
        tooltip: 'Đóng',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close_rounded),
      ),
      title: const Text('Chụp vùng da'),
    ),
    body: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 24, 18, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CircleAvatar(
                          radius: 32,
                          backgroundColor: AppColors.of(context).primarySoft,
                          foregroundColor: AppColors.of(context).primary,
                          child: Icon(
                            _permissionDenied
                                ? Icons.lock_outline_rounded
                                : Icons.no_photography_outlined,
                            size: 32,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _permissionDenied
                              ? 'Cần quyền truy cập camera'
                              : 'Camera chưa sẵn sàng',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.of(context).textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: AppColors.of(context).textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _openGallery,
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Chọn từ Thư viện'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _initCamera,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Thử lại camera'),
                        ),
                        const SizedBox(height: 4),
                        TextButton.icon(
                          onPressed: () => _pickImage(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Mở camera hệ thống'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const LesionGuideTipsCard(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildCapturedReview(BuildContext context) {
    final bytes = _capturedBytes!;
    final analysis = _capturedAnalysis!;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _retake();
      },
      child: _buildCapturedReviewBody(bytes, analysis),
    );
  }

  Widget _buildCapturedReviewBody(
    Uint8List bytes,
    LesionFrameAnalysis analysis,
  ) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LesionReviewLayout(
        header: SafeArea(
          bottom: false,
          child: SizedBox(
            height: _topBarContentHeight,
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
                    onPressed: _retake,
                  ),
                  const Expanded(
                    child: Text(
                      'Xem lại ảnh chụp',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
          ),
        ),
        preview: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: analysis.isReady
                        ? LesionCameraPalette.readyRing
                        : LesionCameraPalette.warningRing,
                    width: 2.8,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(17.2),
                  child: Image.memory(bytes, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
        panel: LesionReviewBottomPanel(
          analysis: analysis,
          secondaryLabel: 'Chụp lại',
          secondaryIcon: Icons.refresh,
          onSecondary: _retake,
          onConfirm: _confirmCaptured,
        ),
      ),
    );
  }
}

(Uint8List, LesionFrameAnalysis) _processCaptureJob(
  (Uint8List, Rect, double?, Uint8List?) job,
) => SkinSegmenter.scoped(
  job.$4,
  (model) => LesionFrameAnalyzer.processCapture(
    job.$1,
    previewRect: job.$2,
    previewAspect: job.$3,
    segmenter: model,
  ),
);
