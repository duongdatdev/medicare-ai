import 'package:dacn_app/utils/lesion_guidance.dart';
import 'package:dacn_app/utils/lesion_guide_geometry.dart';
import 'package:dacn_app/widgets/lesion_camera_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapPanel({
  required LesionCaptureGuidance guidance,
  required double textScale,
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
              guidance: guidance,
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
  test('all 8 guidance states match the exact specification strings', () {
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
      LesionCaptureGuidance.ready: (
        'Đã khớp khung',
        'Giữ yên để chụp',
      ),
    };

    for (final entry in expected.entries) {
      expect(entry.key.title, entry.value.$1);
      expect(entry.key.subtitle, entry.value.$2);
    }
    expect(expected.length, LesionCaptureGuidance.values.length);
  });

  testWidgets('renders all states without overflow on 360x640 and 390x844 at 1.0x and 1.3x', (
    tester,
  ) async {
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
  });

  testWidgets('bottom panel touch targets are at least 48x48 and shutter position stays fixed', (
    tester,
  ) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(390, 844);

    await tester.pumpWidget(
      _wrapPanel(
        guidance: LesionCaptureGuidance.moveCloser,
        textScale: 1.0,
      ),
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
      _wrapPanel(
        guidance: LesionCaptureGuidance.ready,
        textScale: 1.0,
      ),
    );
    await tester.pump();

    final shutterRectReady = tester.getRect(
      find.byKey(const Key('lesion_camera_shutter_btn')),
    );
    expect(shutterRectReady.center, shutterRectCloser.center);
  });

  testWidgets('LesionCaptureHelpSheet renders visual examples and closes cleanly', (
    tester,
  ) async {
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
  });
}
