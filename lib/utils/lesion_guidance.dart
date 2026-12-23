import 'lesion_frame_analyzer.dart';

/// User-facing guidance states for the live skin lesion capture screen.
enum LesionCaptureGuidance {
  initializing,
  streamUnavailable,
  tooDark,
  tooBright,
  noSkin,
  alignCenter,
  holdSteady,
  moveCloser,
  ready,
}

/// Visual tone for the circular ring and bottom panel cues.
enum LesionGuidanceTone { neutral, warning, ready }

/// Display copy and symbol flags for a [LesionCaptureGuidance] state.
class LesionGuidanceDescriptor {
  const LesionGuidanceDescriptor({
    required this.tone,
    required this.title,
    required this.subtitle,
    this.showOutwardArrows = false,
    this.showReadyCheckmark = false,
  });

  final LesionGuidanceTone tone;
  final String title;
  final String subtitle;
  final bool showOutwardArrows;
  final bool showReadyCheckmark;
}

extension LesionCaptureGuidanceX on LesionCaptureGuidance {
  LesionGuidanceDescriptor get descriptor => switch (this) {
    LesionCaptureGuidance.initializing => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.neutral,
      title: 'Đang mở camera',
      subtitle: 'Chờ trong giây lát',
    ),
    LesionCaptureGuidance.streamUnavailable => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.neutral,
      title: 'Căn khung thủ công',
      subtitle: 'Đặt vùng cần chụp vào giữa',
    ),
    LesionCaptureGuidance.tooDark => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Tìm nơi sáng hơn',
      subtitle: 'Giữ vùng da không bị che bóng',
    ),
    LesionCaptureGuidance.tooBright => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Tránh ánh sáng trực tiếp',
      subtitle: 'Đổi góc để giảm lóa',
    ),
    LesionCaptureGuidance.noSkin => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Chưa nhận diện được vùng da',
      subtitle: 'Đưa vùng da vào giữa vòng tròn',
    ),
    LesionCaptureGuidance.alignCenter => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Căn vùng da vào giữa',
      subtitle: 'Đặt vùng cần chụp vào vòng nét đứt',
    ),
    LesionCaptureGuidance.holdSteady => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Giữ yên điện thoại',
      subtitle: 'Chạm vào vùng da để lấy nét',
    ),
    LesionCaptureGuidance.moveCloser => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.warning,
      title: 'Đưa máy lại gần',
      subtitle: 'Giữ vùng da ở giữa vòng tròn',
      showOutwardArrows: true,
    ),
    LesionCaptureGuidance.ready => const LesionGuidanceDescriptor(
      tone: LesionGuidanceTone.ready,
      title: 'Đã khớp khung',
      subtitle: 'Giữ yên để chụp',
      showReadyCheckmark: true,
    ),
  };

  LesionGuidanceTone get tone => descriptor.tone;
  String get title => descriptor.title;
  String get subtitle => descriptor.subtitle;
  bool get showOutwardArrows => descriptor.showOutwardArrows;
  bool get showReadyCheckmark => descriptor.showReadyCheckmark;
}

/// Maps a single [LesionFrameAnalysis] snapshot into a raw guidance state
/// strictly following top-to-bottom priority.
///
/// Distance feedback (`moveCloser`) is only emitted when [subjectTooSmall] is
/// explicitly provided from a reliable signal; it is never inferred from blur
/// or single-spot area.
LesionCaptureGuidance mapAnalysisToRawGuidance(
  LesionFrameAnalysis analysis, {
  bool subjectTooSmall = false,
}) {
  if (analysis.lighting == LightingState.tooDark) {
    return LesionCaptureGuidance.tooDark;
  }
  if (analysis.lighting == LightingState.tooBright) {
    return LesionCaptureGuidance.tooBright;
  }
  if (analysis.framing == FramingState.noSubject) {
    return LesionCaptureGuidance.noSkin;
  }
  if (analysis.framing == FramingState.offCenter) {
    return LesionCaptureGuidance.alignCenter;
  }
  if (analysis.sharpness == SharpnessState.blurry) {
    return LesionCaptureGuidance.holdSteady;
  }
  if (subjectTooSmall) {
    return LesionCaptureGuidance.moveCloser;
  }
  return LesionCaptureGuidance.ready;
}

/// Stateful stabilizer that requires [requiredReadyFrames] consecutive ready
/// analyses before transitioning the UI to [LesionCaptureGuidance.ready].
class LesionGuidanceTracker {
  LesionGuidanceTracker({this.requiredReadyFrames = 3})
    : assert(requiredReadyFrames >= 1);

  final int requiredReadyFrames;
  LesionCaptureGuidance _state = LesionCaptureGuidance.initializing;
  int _consecutiveReady = 0;
  CameraNudge? _previousNudge;
  CameraNudge? _nudge;
  CameraNudge? get nudge => _nudge;

  void _trackNudge(CameraNudge? next) {
    // Require two matching samples and withdraw stale directions immediately.
    _nudge = next == _previousNudge ? next : null;
    _previousNudge = next;
  }

  LesionCaptureGuidance get state => _state;
  int get consecutiveReady => _consecutiveReady;
  bool get isReady => _state == LesionCaptureGuidance.ready;

  LesionCaptureGuidance addAnalysis(
    LesionFrameAnalysis analysis, {
    bool subjectTooSmall = false,
  }) {
    final raw = mapAnalysisToRawGuidance(
      analysis,
      subjectTooSmall: subjectTooSmall,
    );
    _trackNudge(
      raw == LesionCaptureGuidance.alignCenter &&
              analysis.framing == FramingState.offCenter
          ? analysis.nudge
          : null,
    );
    if (raw == LesionCaptureGuidance.ready) {
      _consecutiveReady++;
      _state = _consecutiveReady >= requiredReadyFrames
          ? LesionCaptureGuidance.ready
          : LesionCaptureGuidance.holdSteady;
    } else {
      _consecutiveReady = 0;
      _state = raw;
    }
    return _state;
  }

  LesionCaptureGuidance markInitializing() {
    _trackNudge(null);
    _consecutiveReady = 0;
    _state = LesionCaptureGuidance.initializing;
    return _state;
  }

  LesionCaptureGuidance markStreamUnavailable() {
    _trackNudge(null);
    _consecutiveReady = 0;
    _state = LesionCaptureGuidance.streamUnavailable;
    return _state;
  }

  LesionCaptureGuidance reset({bool streamAvailable = true}) {
    return streamAvailable ? markInitializing() : markStreamUnavailable();
  }
}
