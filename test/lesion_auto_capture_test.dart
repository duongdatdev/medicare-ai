import 'package:dacn_app/utils/lesion_auto_capture.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('requires five seconds of continuous green frames and fires once', () {
    final tracker = LesionAutoCaptureTracker();
    for (var sample = 0; sample < 10; sample++) {
      expect(
        tracker.observe(ready: true, now: Duration(milliseconds: sample * 500)),
        isFalse,
      );
    }
    expect(tracker.secondsRemaining, 1);
    expect(
      tracker.observe(ready: true, now: const Duration(seconds: 5)),
      isTrue,
    );
    expect(tracker.secondsRemaining, isNull);
    expect(
      tracker.observe(ready: true, now: const Duration(milliseconds: 5500)),
      isFalse,
    );
  });

  test('losing green resets countdown immediately', () {
    final tracker = LesionAutoCaptureTracker();
    for (var sample = 0; sample < 6; sample++) {
      tracker.observe(ready: true, now: Duration(milliseconds: sample * 500));
    }
    expect(tracker.secondsRemaining, 3);
    expect(
      tracker.observe(ready: false, now: const Duration(seconds: 3)),
      isFalse,
    );
    expect(tracker.secondsRemaining, isNull);
    expect(
      tracker.observe(ready: true, now: const Duration(milliseconds: 3500)),
      isFalse,
    );
    expect(tracker.secondsRemaining, 5);
  });

  test('stalled or interrupted stream cannot trigger from stale green', () {
    final tracker = LesionAutoCaptureTracker();
    tracker.observe(ready: true, now: Duration.zero);
    expect(
      tracker.observe(ready: true, now: const Duration(seconds: 6)),
      isFalse,
    );
    expect(tracker.secondsRemaining, 5);
    tracker.reset();
    expect(tracker.secondsRemaining, isNull);
    expect(
      tracker.observe(ready: true, now: const Duration(seconds: 7)),
      isFalse,
    );
    expect(tracker.secondsRemaining, 5);
  });
}
