/// Counts only consecutive, fresh camera analyses while the guide is green.
/// Capture is requested by the first valid frame at or after the hold duration,
/// never by a timer running after frames stop arriving.
class LesionAutoCaptureTracker {
  static const holdDuration = Duration(seconds: 5);
  static const maximumFrameGap = Duration(seconds: 1);

  Duration? _startedAt;
  Duration? _lastReadyAt;
  bool _triggered = false;
  int? _secondsRemaining;

  int? get secondsRemaining => _secondsRemaining;

  /// Returns true exactly once for a continuous five-second ready interval.
  bool observe({required bool ready, required Duration now}) {
    if (!ready) {
      reset();
      return false;
    }
    final last = _lastReadyAt;
    if (last == null || now < last || now - last > maximumFrameGap) {
      reset();
      _startedAt = now;
    }
    _lastReadyAt = now;
    if (_triggered) return false;

    final elapsed = now - _startedAt!;
    if (elapsed >= holdDuration) {
      _secondsRemaining = null;
      _triggered = true;
      return true;
    }
    _secondsRemaining = ((holdDuration - elapsed).inMilliseconds / 1000).ceil();
    return false;
  }

  void reset() {
    _startedAt = null;
    _lastReadyAt = null;
    _triggered = false;
    _secondsRemaining = null;
  }
}
