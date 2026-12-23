// Adding a doctor and posting news need the native photo picker, which integration_test
// cannot drive; they are covered by the API e2e suite and the manual cases instead.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'an admin edits a doctor, prices, news, payments and notifications',
    (tester) async {
      expect(sepayKey, isNotEmpty, reason: 'pass --dart-define=E2E_SEPAY_KEY');
      final rank = 9999999999999 - DateTime.now().millisecondsSinceEpoch;
      final doctor = await createDoctor(name: 'AAAA $rank Admin IT Doctor');
      final payer = 'IT Payer $rank';
      final patient = await createPatient(name: payer);
      final disease = await createDisease('IT fee $rank', 120000);
      final appointmentId = await pendingCashBill(
        doctor,
        patient,
        disease['id'] as int,
      );
      final newsTitle = 'IT news to delete $rank';
      await createNews(newsTitle);
      final admin = auth(await adminToken());

      await startApp(tester);
      await signIn(tester, adminEmail, adminPassword);

      // Edit the doctor (first in the list).
      await waitFor(tester, find.text('Đội ngũ bác sĩ'));
      await scrollTo(
        tester,
        find.textContaining('AAAA $rank'),
        anchor: find.text('Đội ngũ bác sĩ'),
      );
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.textContaining('AAAA $rank'),
            matching: find.byType(ListTile),
          ),
          matching: find.byTooltip('Sửa bác sĩ'),
        ),
      );
      await waitFor(tester, find.text('Sửa thông tin bác sĩ'));
      await waitFor(tester, find.widgetWithText(TextFormField, 'Địa chỉ'));
      await enterField(tester, 'Địa chỉ', 'Edited by integration test');
      await tapText(tester, 'Lưu');
      await waitFor(tester, find.text('Đội ngũ bác sĩ'));
      final edited = await backend.get<Map<String, dynamic>>(
        '/doctor/detail/${doctor['doctorId']}',
        options: admin,
      );
      expect(edited.data!['address'], 'Edited by integration test');

      // Add a priced service.
      await tapText(tester, 'Bảng giá và dịch vụ khám');
      await waitFor(tester, find.text('Thêm dịch vụ'));
      await tapText(tester, 'Thêm dịch vụ');
      await waitFor(tester, find.text('Thêm dịch vụ khám'));
      final service = 'IT service $rank';
      await tester.enterText(
        find.widgetWithText(TextField, 'Tên bệnh / dịch vụ'),
        service,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Giá (₫)'),
        '75000',
      );
      await tapText(tester, 'Lưu');
      await tester.pump(const Duration(seconds: 1));
      final diseases = await backend.get<Map<String, dynamic>>(
        '/diseases',
        options: admin,
      );
      final added = (diseases.data!['items'] as List)
          .cast<Map<String, dynamic>>()
          .where((item) => item['name'] == service);
      expect(added.single['price'], 75000);
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));

      // Delete a news post.
      await tapText(tester, 'Quản lý tin tức');
      await waitFor(tester, find.byTooltip('Xóa tin'));
      await scrollTo(
        tester,
        find.text(newsTitle),
        anchor: find.byTooltip('Xóa tin'),
      );
      await tester.tap(
        find.descendant(
          of: cardWith(newsTitle),
          matching: find.byTooltip('Xóa tin'),
        ),
      );
      await waitFor(tester, find.text('Xóa tin tức?'));
      await tapText(tester, 'Xóa');
      for (
        var i = 0;
        i < 20 && find.text(newsTitle).evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text(newsTitle), findsNothing);
      await tester.pageBack();
      await tester.pump(const Duration(milliseconds: 500));

      // Approve the cash payment.
      await tapText(tester, 'Thanh toán');
      await waitFor(tester, find.text('Duyệt'));
      await scrollTo(
        tester,
        find.textContaining('$payer · lịch #$appointmentId'),
        anchor: find.text('Duyệt'),
      );
      final row = cardWith('$payer · lịch #$appointmentId');
      await tester.ensureVisible(row);
      await tester.tap(find.descendant(of: row, matching: find.text('Duyệt')));
      await waitFor(
        tester,
        find.text('Đã xác nhận thanh toán lịch #$appointmentId'),
      );
      final paid = await backend.get<Map<String, dynamic>>(
        '/patient/appointment/$appointmentId',
        options: auth(patient['accessToken'] as String),
      );
      expect(paid.data!['paymentStatus'], 'paid');

      // A transfer nobody can match leaves an unread notification; mark everything read.
      final webhook = await backend.post<dynamic>(
        '/payments/sepay-webhook',
        options: Options(headers: {'Authorization': 'Apikey $sepayKey'}),
        data: {
          'id': rank % 1000000000,
          'content': 'unmatched $rank',
          'transferAmount': 1234,
          'transferType': 'in',
        },
      );
      expect(webhook.statusCode, 200, reason: '${webhook.data}');
      await tapText(tester, 'Thông báo');
      await waitFor(tester, find.text('Đánh dấu đã đọc'));
      await waitFor(tester, find.textContaining('Chưa đọc: '));
      await tapText(tester, 'Đánh dấu đã đọc');
      await waitFor(tester, find.text('Chưa đọc: 0'));
    },
  );
}
