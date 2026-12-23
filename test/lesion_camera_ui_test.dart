import 'dart:typed_data';

import 'package:dacn_app/screens/lesion_camera_screen.dart';
import 'package:dacn_app/screens/lesion_frame_review_screen.dart';
import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/utils/lesion_guidance.dart';
import 'package:dacn_app/utils/lesion_guide_geometry.dart';
import 'package:dacn_app/widgets/lesion_camera_widgets.dart';
import 'package:dacn_app/widgets/lesion_check_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class _MemoryXFile extends XFile {
  _MemoryXFile({required this.bytes, required this.filename}) : super('');

  final Uint8List bytes;
  final String filename;

  @override
  String get name => filename;

  @override
  Future<Uint8List> readAsBytes() async => bytes;
}

Uint8List _encodeSampleLesionJpg() {
  final image = img.Image(width: 240, height: 180);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final dx = x - 120;
      final dy = y - 90;
      final inside = dx * dx + dy * dy <= 34 * 34;
      final v = inside ? 86 + (((x * 3 + y * 5) % 5) * 4) : 168;
      image.setPixelRgba(x, y, v, v - 8, v - 12, 255);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 92));
}

Widget _wrapPanel({
  required LesionCaptureGuidance guidance,
  required double textScale,
  CameraNudge? nudge,
  int? autoCaptureSeconds,
  VoidCallback? onCapture,
  VoidCallback? onOpenGallery,
  VoidCallback? onOpenHelp,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final geo = LesionGuideGeometry.compute(
                    viewportSize: constraints.biggest,
                    topReserved: 52,
                    bottomReserved: 24,
                  );
                  return CustomPaint(
                    size: constraints.biggest,
                    painter: CircularGuidePainter(
                      guidance: guidance,
                      geometry: geo,
                    ),
                  );
                },
              ),
            ),
            LesionCameraBottomPanel(
              nudge: nudge,
              guidance: guidance,
              autoCaptureSeconds: autoCaptureSeconds,
              capturing: false,
              captureEnabled: true,
              includeTopCorners: true,
              onCapture: onCapture ?? () {},
              onOpenGallery: onOpenGallery ?? () {},
              onOpenHelp: onOpenHelp ?? () {},
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('direction is shown only while aligning the live preview', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapPanel(
        guidance: LesionCaptureGuidance.alignCenter,
        nudge: CameraNudge.left,
        textScale: 1.3,
      ),
    );
    expect(find.text('Dịch máy sang trái'), findsOneWidget);
    await tester.pumpWidget(
      _wrapPanel(
        guidance: LesionCaptureGuidance.tooDark,
        nudge: CameraNudge.left,
        textScale: 1.3,
      ),
    );
    expect(find.text('Dịch máy sang trái'), findsNothing);
    expect(find.text('Tìm nơi sáng hơn'), findsOneWidget);
  });

  test('all guidance states match the exact specification strings', () {
    const expected = <LesionCaptureGuidance, (String, String)>{
      LesionCaptureGuidance.initializing: (
        'Đang mở camera',
        'Chờ trong giây lát',
      ),
      LesionCaptureGuidance.streamUnavailable: (
        'Căn khung thủ công',
        'Đặt vùng cần chụp vào giữa',
      ),
      LesionCaptureGuidance.tooDark: (
        'Tìm nơi sáng hơn',
        'Giữ vùng da không bị che bóng',
      ),
      LesionCaptureGuidance.tooBright: (
        'Tránh ánh sáng trực tiếp',
        'Đổi góc để giảm lóa',
      ),
      LesionCaptureGuidance.noSkin: (
        'Chưa nhận diện được vùng da',
        'Đưa vùng da vào giữa vòng tròn',
      ),
      LesionCaptureGuidance.alignCenter: (
        'Căn vùng da vào giữa',
        'Đặt vùng cần chụp vào vòng nét đứt',
      ),
      LesionCaptureGuidance.holdSteady: (
        'Giữ yên điện thoại',
        'Chạm vào vùng da để lấy nét',
      ),
      LesionCaptureGuidance.moveCloser: (
        'Đưa máy lại gần',
        'Giữ vùng da ở giữa vòng tròn',
      ),
      LesionCaptureGuidance.ready: ('Đã khớp khung', 'Giữ yên để chụp'),
    };

    for (final entry in expected.entries) {
      expect(entry.key.title, entry.value.$1);
      expect(entry.key.subtitle, entry.value.$2);
    }
    expect(expected.length, LesionCaptureGuidance.values.length);
  });

  testWidgets(
    'renders all states without overflow on 360x640 and 390x844 at 1.0x and 1.3x',
    (tester) async {
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      tester.view.devicePixelRatio = 1.0;

      for (final size in [const Size(360, 640), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 1.3]) {
          for (final guidance in LesionCaptureGuidance.values) {
            await tester.pumpWidget(
              _wrapPanel(guidance: guidance, textScale: scale),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow for $guidance at $size scale $scale',
            );
            expect(find.text(guidance.title), findsOneWidget);
            expect(find.text(guidance.subtitle), findsOneWidget);
            expect(find.text('Thư viện'), findsOneWidget);
            expect(find.text('Trợ giúp'), findsOneWidget);
          }
        }
      }
    },
  );

  testWidgets('missing skin warns without disabling manual capture', (
    tester,
  ) async {
    var captures = 0;
    await tester.pumpWidget(
      _wrapPanel(
        guidance: LesionCaptureGuidance.noSkin,
        textScale: 1.3,
        onCapture: () => captures++,
      ),
    );
    expect(find.text('Chưa nhận diện được vùng da'), findsOneWidget);
    expect(find.text('Đã khớp khung'), findsNothing);
    await tester.tap(find.byKey(const Key('lesion_camera_shutter_btn')));
    expect(captures, 1);
  });

  testWidgets(
    'bottom panel touch targets are at least 48x48 and shutter position stays fixed',
    (tester) async {
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);

      await tester.pumpWidget(
        _wrapPanel(guidance: LesionCaptureGuidance.moveCloser, textScale: 1.0),
      );
      await tester.pump();

      final galleryBox = tester.getSize(
        find.byKey(const Key('lesion_camera_gallery_btn')),
      );
      final shutterRectCloser = tester.getRect(
        find.byKey(const Key('lesion_camera_shutter_btn')),
      );
      final helpBox = tester.getSize(
        find.byKey(const Key('lesion_camera_help_btn')),
      );

      expect(galleryBox.width, greaterThanOrEqualTo(48));
      expect(galleryBox.height, greaterThanOrEqualTo(48));
      expect(shutterRectCloser.width, greaterThanOrEqualTo(48));
      expect(shutterRectCloser.height, greaterThanOrEqualTo(48));
      expect(helpBox.width, greaterThanOrEqualTo(48));
      expect(helpBox.height, greaterThanOrEqualTo(48));

      await tester.pumpWidget(
        _wrapPanel(guidance: LesionCaptureGuidance.ready, textScale: 1.0),
      );
      await tester.pump();

      final shutterRectReady = tester.getRect(
        find.byKey(const Key('lesion_camera_shutter_btn')),
      );
      expect(shutterRectReady.center, shutterRectCloser.center);
    },
  );

  testWidgets(
    'green guide shows the 5s countdown and keeps manual shutter available',
    (tester) async {
      var captures = 0;
      await tester.pumpWidget(
        _wrapPanel(
          guidance: LesionCaptureGuidance.ready,
          textScale: 1.3,
          autoCaptureSeconds: 5,
          onCapture: () => captures++,
        ),
      );
      expect(find.text('Giữ yên 5s để tự chụp'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _wrapPanel(
          guidance: LesionCaptureGuidance.ready,
          textScale: 1.3,
          autoCaptureSeconds: 3,
          onCapture: () => captures++,
        ),
      );
      expect(find.text('Giữ yên 3s để tự chụp'), findsOneWidget);
      await tester.tap(find.byKey(const Key('lesion_camera_shutter_btn')));
      expect(captures, 1);

      await tester.pumpWidget(
        _wrapPanel(
          guidance: LesionCaptureGuidance.holdSteady,
          textScale: 1.3,
          autoCaptureSeconds: 3,
        ),
      );
      expect(find.text('Giữ yên 3s để tự chụp'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'LesionCaptureHelpSheet renders visual examples and closes cleanly',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const LesionCaptureHelpSheet(),
                ),
                child: const Text('Open Help'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Help'));
      await tester.pumpAndSettle();

      expect(find.text('Hướng dẫn chụp vùng da'), findsOneWidget);
      expect(find.text('Đưa máy lại gần'), findsOneWidget);
      expect(find.text('Đã khớp khung'), findsOneWidget);
      expect(find.text('Đã hiểu'), findsOneWidget);

      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();

      expect(find.text('Hướng dẫn chụp vùng da'), findsNothing);
      expect(find.text('Open Help'), findsOneWidget);
    },
  );

  testWidgets(
    'LesionCameraScreen renders both reference states without overflow and keeps touch targets >= 48dp',
    (tester) async {
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      tester.view.devicePixelRatio = 1.0;

      for (final size in [const Size(360, 640), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 1.3]) {
          for (final guidance in [
            LesionCaptureGuidance.moveCloser,
            LesionCaptureGuidance.ready,
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: LesionCameraScreen(
                    previewOverride: const ColoredBox(color: Color(0xFFB9896B)),
                    simulatedGuidance: guidance,
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(find.text('Chụp vùng da'), findsOneWidget);
            expect(find.text(guidance.title), findsOneWidget);
            expect(find.text(guidance.subtitle), findsOneWidget);

            for (final key in [
              const Key('lesion_camera_close_btn'),
              const Key('lesion_camera_flash_btn'),
              const Key('lesion_camera_gallery_btn'),
              const Key('lesion_camera_shutter_btn'),
              const Key('lesion_camera_help_btn'),
            ]) {
              final s = tester.getSize(find.byKey(key));
              expect(s.width, greaterThanOrEqualTo(48), reason: '$key width');
              expect(s.height, greaterThanOrEqualTo(48), reason: '$key height');
            }
          }
        }
      }
    },
  );

  testWidgets('Help button opens help sheet and closing returns to camera', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LesionCameraScreen(
          previewOverride: ColoredBox(color: Color(0xFFB9896B)),
          simulatedGuidance: LesionCaptureGuidance.moveCloser,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('lesion_camera_help_btn')));
    await tester.pumpAndSettle();

    expect(find.text('Hướng dẫn chụp vùng da'), findsOneWidget);
    await tester.tap(find.text('Đã hiểu'));
    await tester.pumpAndSettle();

    expect(find.text('Hướng dẫn chụp vùng da'), findsNothing);
    expect(find.text('Chụp vùng da'), findsOneWidget);
    expect(find.text('Đưa máy lại gần'), findsOneWidget);
  });

  testWidgets(
    'Gallery cancel stays on camera; picked image flows through review and pops result',
    (tester) async {
      var shouldReturnImage = false;
      LesionImageResult? popped;
      final sampleBytes = _encodeSampleLesionJpg();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popped = await Navigator.push<LesionImageResult>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LesionCameraScreen(
                          previewOverride: const ColoredBox(
                            color: Color(0xFFB9896B),
                          ),
                          simulatedGuidance: LesionCaptureGuidance.moveCloser,
                          imagePicker: (source) async {
                            expect(source, ImageSource.gallery);
                            if (!shouldReturnImage) return null;
                            return _MemoryXFile(
                              bytes: sampleBytes,
                              filename: 'gallery_sample.jpg',
                            );
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Camera'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Camera'));
      await tester.pumpAndSettle();

      // Cancel flow stays on camera screen.
      await tester.tap(find.byKey(const Key('lesion_camera_gallery_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Chụp vùng da'), findsOneWidget);
      expect(popped, isNull);

      // Pick flow opens review screen and confirming returns cropped 1:1 result.
      shouldReturnImage = true;
      await tester.tap(find.byKey(const Key('lesion_camera_gallery_btn')));
      await settleDecode(tester);
      expect(find.byType(LesionFrameReviewScreen), findsOneWidget);

      // This smooth, warm-colored graphic passes the legacy color classifier.
      // The model finds no dominant patch. Confirmation must still be possible.
      expect(find.text('Dùng ảnh này'), findsNothing);
      await tester.tap(find.text('Vẫn dùng ảnh này'));
      await tester.pumpAndSettle();
      expect(popped, isNotNull);
      expect(popped!.analysis.segmented, isTrue);
      expect(popped!.analysis.framing, FramingState.noSubject);
      expect(popped!.filename, 'gallery_sample.jpg');
      final outImg = img.decodeImage(popped!.bytes)!;
      expect(outImg.width, outImg.height);
    },
  );

  testWidgets('white preview preserves contrast behind white camera title', (
    tester,
  ) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.only(top: 24)),
          child: LesionCameraScreen(
            previewOverride: ColoredBox(color: Colors.white),
            simulatedGuidance: LesionCaptureGuidance.ready,
          ),
        ),
      ),
    );
    final overlayFinder = find.descendant(
      of: find.byType(LesionCameraScreen),
      matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      overlayFinder.first,
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.light);
    final finder = find.byKey(const Key('lesion_camera_header_scrim'));
    final decorated = tester.widget<DecoratedBox>(finder);
    final gradient =
        (decorated.decoration as BoxDecoration).gradient! as LinearGradient;
    final scrim = tester.getRect(finder);
    final opaqueUntil = scrim.top + scrim.height * gradient.stops![1];
    expect(
      tester.getRect(find.text('Chụp vùng da')).bottom,
      lessThanOrEqualTo(opaqueUntil),
    );
    expect(
      tester.getRect(find.byKey(const Key('lesion_camera_close_btn'))).bottom,
      lessThanOrEqualTo(opaqueUntil),
    );
    final brightestHeader = Color.alphaBlend(gradient.colors[1], Colors.white);
    expect(
      1.05 / (brightestHeader.computeLuminance() + 0.05),
      greaterThanOrEqualTo(4.5),
    );
    expect(tester.takeException(), isNull);
  });

  test('review confirmation colors meet white text contrast', () {
    for (final fill in [
      LesionCameraPalette.confirmReadyFill,
      LesionCameraPalette.confirmWarningFill,
    ]) {
      expect(
        1.05 / (fill.computeLuminance() + 0.05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
  testWidgets(
    'LesionReviewBottomPanel renders cleanly on 360x640 and 390x844 at 1.0x and 1.3x',
    (tester) async {
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      tester.view.devicePixelRatio = 1.0;

      const analyses = <LesionFrameAnalysis?>[
        null,
        LesionFrameAnalysis(
          lighting: LightingState.ok,
          sharpness: SharpnessState.ok,
          framing: FramingState.ok,
          meanLuma: 145,
          sharpnessScore: 120,
          lumaStdDev: 24,
          centroidOffset: 0.08,
        ),
        LesionFrameAnalysis(
          lighting: LightingState.ok,
          sharpness: SharpnessState.ok,
          framing: FramingState.offCenter,
          meanLuma: 145,
          sharpnessScore: 120,
          lumaStdDev: 24,
          centroidOffset: 0.65,
        ),
      ];

      for (final size in [const Size(360, 640), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        for (final scale in [1.0, 1.3]) {
          for (final analysis in analyses) {
            await tester.pumpWidget(
              MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    backgroundColor: Colors.black,
                    body: Column(
                      children: [
                        const Expanded(child: SizedBox.expand()),
                        LesionReviewBottomPanel(
                          analysis: analysis,
                          secondaryLabel: 'Chọn ảnh khác',
                          onSecondary: () {},
                          onConfirm: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow for $analysis at $size scale $scale',
            );
          }
        }
      }
    },
  );
}

/// Lets the review screen's real-isolate image decode (`compute`) finish,
/// then settles the UI. Finders skip offstage routes, hence `skipOffstage`.
Future<void> settleDecode(WidgetTester tester) async {
  await tester.pump();
  final checking = find.text('Đang kiểm tra ảnh…', skipOffstage: false);
  for (var i = 0; i < 100 && checking.evaluate().isNotEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
