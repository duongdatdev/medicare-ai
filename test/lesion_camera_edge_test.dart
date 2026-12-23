import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:dacn_app/screens/lesion_camera_screen.dart';
import 'package:dacn_app/screens/lesion_frame_review_screen.dart';
import 'package:dacn_app/theme/app_theme.dart';
import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/skin_segmenter.dart';
import 'package:dacn_app/widgets/lesion_camera_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

void main() {
  testWidgets('fallback actions stay reachable with large text and rotation', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in [
      const Size(320, 568),
      const Size(740, 360),
      const Size(900, 1180),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(1.5),
            ),
            child: LesionCameraScreen(
              camerasLoader: () async =>
                  throw CameraException('CameraAccessDenied', 'denied'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Chọn từ Thư viện',
        'Thử lại camera',
        'Mở camera hệ thống',
      ]) {
        final action = find.text(label);
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('picker failure allows retry without leaving the camera', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(
          previewOverride: const ColoredBox(color: Colors.black),
          imagePicker: (_) async {
            if (++attempts == 1) throw Exception('picker unavailable');
            return null;
          },
        ),
      ),
    );
    final gallery = find.byKey(const Key('lesion_camera_gallery_btn'));
    await tester.tap(gallery);
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể mở ảnh'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(gallery);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid gallery data shows a recoverable error', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LesionFrameReviewScreen(
          imageBytes: Uint8List.fromList([1, 2, 3]),
          filename: 'bad.jpg',
        ),
      ),
    );
    final message = find.text('Không đọc được tệp ảnh đã chọn.');
    for (var i = 0; i < 100 && message.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(message, findsOneWidget);
    expect(find.byType(LesionReviewBottomPanel), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('permission dialog does not restart a pending camera request', (
    tester,
  ) async {
    final pending = Completer<List<CameraDescription>>();
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(
          camerasLoader: () {
            requests++;
            return pending.future;
          },
        ),
      ),
    );
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    pending.completeError(CameraException('CameraAccessDenied', 'denied'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('Cần quyền truy cập camera'), findsOneWidget);
    expect(find.text('Thử lại camera'), findsOneWidget);
  });

  test('warm furniture around a patterned screen is not a ready subject', () {
    final scene = img.Image(width: 192, height: 192);
    for (final pixel in scene) {
      final x = pixel.x;
      final y = pixel.y;
      if (x >= 56 && y < 88) {
        final v = (x ~/ 10 + y ~/ 10).isEven ? 24 : 146;
        pixel.setRgb(v, v, v);
      } else {
        pixel.setRgb(142 + x % 4, 106, 76);
      }
    }
    for (final circular in [true, false]) {
      final result = LesionFrameAnalyzer.analyzeImage(
        scene,
        circularMask: circular,
      );
      expect(result.lightingOk, isTrue);
      expect(result.sharpnessOk, isTrue);
      expect(result.framing, FramingState.noSubject);
    }
  });

  testWidgets('denied permission offers alternatives and retries discovery', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(
          camerasLoader: () async {
            if (++attempts == 1) {
              throw CameraException('CameraAccessDenied', 'denied');
            }
            return [];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cần quyền truy cập camera'), findsOneWidget);
    expect(find.text('Mở camera hệ thống'), findsOneWidget);
    expect(find.text('Chọn từ Thư viện'), findsOneWidget);
    final retry = find.text('Thử lại camera');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.textContaining('không có camera'), findsOneWidget);
  });

  testWidgets('late discovery after leaving screen is ignored', (tester) async {
    final pending = Completer<List<CameraDescription>>();
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(camerasLoader: () => pending.future),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete([]);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('double tap opens one gallery and late cancellation is safe', (
    tester,
  ) async {
    final pending = Completer<XFile?>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(
          previewOverride: const ColoredBox(color: Colors.black),
          imagePicker: (source) {
            expect(source, ImageSource.gallery);
            calls++;
            return pending.future;
          },
        ),
      ),
    );
    final gallery = find.byKey(const Key('lesion_camera_gallery_btn'));
    await tester.tap(gallery);
    await tester.tap(gallery);
    await tester.pump();
    expect(calls, 1);
    await tester.pumpWidget(const SizedBox());
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('fallback camera supports cancel, review, then system back', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: LesionCameraScreen(
          initialError: 'offline',
          imagePicker: (source) async {
            expect(source, ImageSource.camera);
            if (++calls == 1) return null;
            return XFile.fromData(
              img.encodeJpg(img.Image(width: 120, height: 120)),
              name: 'a.jpg',
            );
          },
        ),
      ),
    );
    final open = find.text('Mở camera hệ thống');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    await tester.tap(open);
    await tester.pump();
    await _waitForReview(tester);
    expect(find.text('Chụp lại'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    expect(calls, 2);
  });

  for (final (w, h) in [(240, 180), (180, 240), (1200, 100), (100, 1200)]) {
    testWidgets('edge pan and viewport resize preserve ${w}x$h crop pixels', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final photo = img.Image(width: w, height: h);
      for (final p in photo) {
        final t = w > h ? p.x / w : p.y / h;
        p.setRgb(255 * t, 0, 255 * (1 - t));
      }
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final result = LesionFrameReviewScreen.open(
        tester.element(find.byType(Scaffold)),
        imageBytes: img.encodePng(photo),
        filename: 'IMG.1.png',
      );
      await _waitForReview(tester);
      final viewer = find.byType(InteractiveViewer);
      await tester.timedDrag(
        viewer,
        const Offset(-180, -180),
        const Duration(seconds: 2),
      );
      await _waitForReview(tester);
      final tx = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      // Compare image coordinates, excluding BoxFit.contain letterboxing.
      Offset sourceCenter() {
        final size = tester.getSize(viewer);
        final center = size.center(Offset.zero);
        final fitted = applyBoxFit(
          BoxFit.contain,
          Size(w.toDouble(), h.toDouble()),
          size,
        ).destination;
        final delta = tx.toScene(center) - center;
        return Offset(delta.dx / fitted.width, delta.dy / fitted.height);
      }

      final before = sourceCenter();
      await tester.binding.setSurfaceSize(const Size(390, 740));
      await _waitForReview(tester);
      expect((sourceCenter() - before).distance, lessThan(0.001));
      await tester.tap(
        find.textContaining(RegExp('dùng ảnh này', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      final saved = (await result)!;
      expect(saved.filename, 'IMG.1.jpg');
      expect(saved.sourceBytes, isNotNull);
      final out = img.decodeJpg(saved.bytes)!;
      expect(out.width, out.height);
      expect(out.width, greaterThan(60));
      expect(out.getPixel(out.width ~/ 2, out.height ~/ 2).r, greaterThan(130));
    });
  }

  for (final scale in [1.0, 1.5]) {
    testWidgets(
      'review and confirm in a short 640x360 landscape viewport at ${scale}x',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(640, 360));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        );
        final result = LesionFrameReviewScreen.open(
          tester.element(find.byType(Scaffold)),
          imageBytes: img.encodeJpg(img.Image(width: 160, height: 120)),
          filename: 'landscape.jpg',
        );
        await _waitForReview(tester);
        expect(tester.takeException(), isNull);
        final viewer = find.byType(InteractiveViewer);
        expect(tester.getSize(viewer).height, greaterThanOrEqualTo(100));
        expect(viewer.hitTestable(), findsOneWidget);
        final confirm = find.text('Vẫn dùng ảnh này');
        expect(confirm.hitTestable(), findsOneWidget);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect((await result)!.bytes, isNotEmpty);
      },
    );
  }

  testWidgets('square gallery image keeps its full frame and reviewed JPEG', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final image = img.Image(width: 300, height: 300);
    for (final p in image) {
      p.setRgb(155 + p.x % 40, 112 + p.y % 20, 95);
    }
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = LesionFrameReviewScreen.open(
      tester.element(find.byType(Scaffold)),
      imageBytes: img.encodeJpg(image),
      filename: 'square.jpg',
    );
    await _waitForReview(tester);
    final panel = tester.widget<LesionReviewBottomPanel>(
      find.byType(LesionReviewBottomPanel),
    );
    final reviewed = panel.analysis!;
    await tester.tap(
      find.textContaining(RegExp('dùng ảnh này', caseSensitive: false)),
    );
    await tester.pumpAndSettle();
    final saved = (await result)!;
    final decoded = img.decodeJpg(saved.bytes)!;
    expect(decoded.width, 300);
    expect(decoded.height, 300);
    // Replay with the same model used by the gallery worker.
    expect(reviewed.segmented, isTrue);
    final model = SkinSegmenter((await SkinSegmenter.load())!);
    addTearDown(model.close);
    final rechecked = LesionFrameAnalyzer.analyzeImage(decoded, segmenter: model);
    expect(rechecked.segmented, isTrue);
    expect(saved.analysis, same(reviewed));
    expect(reviewed.meanLuma, rechecked.meanLuma);
    expect(reviewed.sharpnessScore, rechecked.sharpnessScore);
    expect(reviewed.framing, rechecked.framing);
  });

  testWidgets('pinch zooms in and cannot shrink the image below the guide', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: LesionFrameReviewScreen(
          imageBytes: img.encodeJpg(img.Image(width: 320, height: 180)),
          filename: 'wide.jpg',
        ),
      ),
    );
    await _waitForReview(tester);
    final viewer = find.byType(InteractiveViewer);
    final widget = tester.widget<InteractiveViewer>(viewer);
    final tx = widget.transformationController!;
    final center = tester.getCenter(viewer);
    Future<void> pinch(double from, double to) async {
      final a = await tester.startGesture(center - Offset(from, 0));
      final b = await tester.startGesture(center + Offset(from, 0));
      for (var i = 1; i <= 8; i++) {
        final delta = Offset(from + (to - from) * i / 8, 0);
        await a.moveTo(center - delta);
        await b.moveTo(center + delta);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await a.up();
      await b.up();
      await _waitForReview(tester);
    }

    await pinch(40, 120);
    expect(tx.value.getMaxScaleOnAxis(), greaterThan(widget.minScale * 1.5));
    await pinch(130, 10);
    expect(tx.value.getMaxScaleOnAxis(), closeTo(widget.minScale, 0.001));
  });

  test('capture rejects invalid bytes', () {
    expect(
      () => LesionFrameAnalyzer.processCapture(Uint8List.fromList([0, 1, 2])),
      throwsFormatException,
    );
  });
  for (final orientation in [1, 3, 6, 8]) {
    test('capture respects EXIF $orientation and limits JPEG size', () {
      final image = img.Image(width: 320, height: 240);
      for (final p in image) {
        p.setRgb(p.x < 160 ? 255 : 0, 0, p.x >= 160 ? 255 : 0);
      }
      image.exif.imageIfd.orientation = orientation;
      final (bytes, _) = LesionFrameAnalyzer.processCapture(
        img.encodeJpg(image),
        previewRect: const Rect.fromLTWH(0, 0, 1, 1),
        previewAspect: orientation >= 6 ? 9 / 16 : 16 / 9,
        maxDimension: 96,
      );
      final crop = img.decodeJpg(bytes)!;
      expect((crop.width, crop.height), (96, 96));
      final red = switch (orientation) {
        1 => crop.getPixel(10, 48),
        3 => crop.getPixel(85, 48),
        6 => crop.getPixel(48, 10),
        _ => crop.getPixel(48, 85),
      };
      expect(red.r, greaterThan(220));
    });
  }
}

Future<void> _waitForReview(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 150; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    // Advance past the crop debounce, then yield real time to the JPEG isolate.
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byType(LesionReviewBottomPanel);
    if (panel.evaluate().isNotEmpty &&
        tester.widget<LesionReviewBottomPanel>(panel).analysis != null &&
        !tester.widget<LesionReviewBottomPanel>(panel).saving &&
        !tester.binding.hasScheduledFrame) {
      return;
    }
  }
  fail('The review did not finish preparing the current crop.');
}
