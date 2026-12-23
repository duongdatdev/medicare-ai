import 'dart:typed_data';

import 'package:dacn_app/models/appointment.dart';
import 'package:dacn_app/screens/ai_report_screen.dart';
import 'package:dacn_app/screens/lesion_camera_screen.dart';
import 'package:dacn_app/screens/lesion_frame_review_screen.dart';
import 'package:dacn_app/widgets/lesion_check_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _encodeTestLesionJpg({required bool ready}) {
  final image = img.Image(width: 240, height: 180);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      if (!ready) {
        image.setPixelRgba(x, y, 22, 22, 22, 255);
      } else {
        final dx = x - 120;
        final dy = y - 90;
        final inside = dx * dx + dy * dy <= 34 * 34;
        final v = inside ? 86 + (((x * 3 + y * 5) % 5) * 4) : 168;
        // Give the positive fixture a textured surface and warm chroma.
        final value = v + (x * 11 + y * 37 + x * y) % 15;
        image.setPixelRgba(x, y, value, value - 32, value - 50, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 92));
}

void main() {
  testWidgets('AiReportScreen shows capture guide and toggles visibility', (
    tester,
  ) async {
    const appointment = Appointment(
      id: 21,
      time: null,
      status: 1,
      address: 'Clinic',
      name: 'Dr. Tran',
    );
    await tester.pumpWidget(
      const MaterialApp(home: AiReportScreen(appointment: appointment)),
    );

    expect(find.text('Hướng dẫn chụp ảnh chuẩn'), findsOneWidget);
    expect(find.text('Chưa chọn ảnh'), findsOneWidget);
    expect(find.text('Ẩn hướng dẫn'), findsOneWidget);

    await tester.tap(find.text('Ẩn hướng dẫn'));
    await tester.pumpAndSettle();

    expect(find.text('Hướng dẫn chụp ảnh chuẩn'), findsNothing);
    expect(find.text('Hướng dẫn'), findsOneWidget);
  });

  testWidgets(
    'LesionFrameReviewScreen validates ready lesion and returns 1:1 result',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      LesionImageResult? popped;
      final jpg = _encodeTestLesionJpg(ready: true);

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
                        builder: (_) => LesionFrameReviewScreen(
                          imageBytes: jpg,
                          filename: 'sample.png',
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Review'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Review'));
      await settleDecode(tester);

      expect(find.text('Ảnh đủ sáng và rõ nét'), findsOneWidget);
      expect(find.text('Đủ sáng'), findsOneWidget);
      expect(find.text('Ảnh nét'), findsOneWidget);
      expect(find.text('Khớp khung'), findsOneWidget);
      expect(find.text('Dùng ảnh này'), findsOneWidget);

      // The 240x180 image just fills the frame vertically. A downward
      // drag must not shrink the saved crop or expose empty space.
      await tester.timedDrag(
        find.byType(InteractiveViewer),
        const Offset(0, 180),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dùng ảnh này'));
      await tester.pumpAndSettle();

      expect(popped, isNotNull);
      expect(popped!.filename, 'sample.jpg');
      expect(popped!.analysis.isReady, isTrue);
      final outImg = img.decodeImage(popped!.bytes)!;
      expect(outImg.width, 180);
      expect(outImg.height, 180);
    },
  );

  testWidgets(
    'LesionFrameReviewScreen warns on dark frame but still allows confirming',
    (tester) async {
      LesionImageResult? popped;
      final darkJpg = _encodeTestLesionJpg(ready: false);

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
                        builder: (_) => LesionFrameReviewScreen(
                          imageBytes: darkJpg,
                          filename: 'dark.jpg',
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Dark Review'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dark Review'));
      await settleDecode(tester);

      expect(find.text('Kiểm tra lại ảnh'), findsOneWidget);
      expect(find.text('Hơi tối'), findsOneWidget);
      expect(find.text('Vẫn dùng ảnh này'), findsOneWidget);

      await tester.tap(find.text('Vẫn dùng ảnh này'));
      await tester.pumpAndSettle();

      expect(popped, isNotNull);
      expect(popped!.analysis.isReady, isFalse);
    },
  );

  testWidgets(
    'LesionCameraScreen renders guide and system camera fallback when no camera exists',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LesionCameraScreen(camerasLoader: () async => const []),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chụp vùng da'), findsOneWidget);
      expect(
        find.text('Thiết bị hiện không có camera khả dụng để quét trực tiếp.'),
        findsOneWidget,
      );
      expect(find.text('Mở camera hệ thống'), findsOneWidget);
      expect(find.text('Chọn từ Thư viện'), findsOneWidget);
      expect(find.text('Hướng dẫn chụp ảnh chuẩn'), findsOneWidget);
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
