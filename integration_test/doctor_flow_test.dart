import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a doctor opens a shift, confirms and completes a visit; the patient sees the bill',
    (tester) async {
      final doctor = await createDoctor();
      final patient = await createPatient();
      final disease = await createDisease('IT diagnosis ${unique()}', 150000);
      final day = bookableDay();

      // Doctor registers a morning shift through the UI.
      await startApp(tester);
      await signIn(tester, doctor['email'] as String, password);
      await tapText(tester, 'Ca trực');
      await waitFor(tester, find.text('Đăng ký ca'));
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<int>, 'Loại ca'),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.textContaining('morning ·').last);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.calendar_month_outlined));
      await pickDate(tester, day);
      await tapText(tester, 'Đăng ký ca');
      await waitFor(tester, find.text('Đã đăng ký ca trực'));

      // The patient books the first slot of that shift (not what this test is about).
      final slots = await backend.get<List<dynamic>>(
        '/doctor/availability',
        queryParameters: {'doctorId': doctor['doctorId'], 'date': apiDate(day)},
        options: auth(patient['accessToken'] as String),
      );
      expect(slots.data, isNotEmpty);
      final booked = await backend.post<Map<String, dynamic>>(
        '/patient/create-appointment',
        options: auth(patient['accessToken'] as String),
        data: {
          'doctorId': doctor['doctorId'],
          'apTime': slots.data!.first,
          'address': 'IT clinic',
        },
      );
      expect(booked.statusCode, 201, reason: '${booked.data}');

      // Confirm, then complete with one diagnosis.
      await tapText(tester, 'Lịch khám');
      await showSegment(tester, 'Đã xác nhận', 'Chờ');
      await waitFor(tester, find.text('Xác nhận'));
      await tapText(tester, 'Xác nhận');
      await showSegment(tester, 'Chờ', 'Đã xác nhận');
      await waitFor(tester, find.text('Chẩn đoán và hoàn tất khám'));
      await tapText(tester, 'Chẩn đoán và hoàn tất khám');
      await waitFor(tester, find.byType(CheckboxListTile));
      await tester.scrollUntilVisible(
        find.text(disease['name'] as String),
        200,
        scrollable: find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(
        find.widgetWithText(CheckboxListTile, disease['name'] as String),
      );
      await tester.pump();
      await tapText(tester, 'Hoàn tất');
      await showSegment(tester, 'Chờ', 'Đã khám');
      await waitFor(tester, find.textContaining('IT Patient'));

      final detail = await backend.get<Map<String, dynamic>>(
        '/patient/appointment/${booked.data!['id']}',
        options: auth(patient['accessToken'] as String),
      );
      expect(detail.data!['confirmCondition'], 2);
      final payable = detail.data!['payable'] as int;
      expect(payable, greaterThan(150000));

      // The patient opens the bill.
      await startApp(tester);
      await signIn(tester, patient['email'] as String, password);
      await tapText(tester, 'Lịch hẹn');
      await waitFor(tester, find.text('Xem hóa đơn / thanh toán'));
      await tapText(tester, 'Xem hóa đơn / thanh toán');
      await waitFor(tester, find.text('Thanh toán tiền mặt'));
      expect(find.text('Cần thanh toán'), findsWidgets);
      await tapText(tester, 'Thanh toán tiền mặt');
      await tester.pump(const Duration(seconds: 1));
      final paid = await backend.get<Map<String, dynamic>>(
        '/patient/appointment/${booked.data!['id']}',
        options: auth(patient['accessToken'] as String),
      );
      expect(paid.data!['paymentStatus'], 'pending');
      expect(paid.data!['paymentMethod'], 'cash');
    },
  );
}
