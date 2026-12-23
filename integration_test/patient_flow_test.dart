import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a patient registers, books, cancels and edits the profile', (
    tester,
  ) async {
    // Sorts first in the doctor list (newest run first), so the booking screen preselects it.
    final rank = 9999999999999 - DateTime.now().millisecondsSinceEpoch;
    final doctor = await createDoctor(name: 'AAAA $rank IT Doctor');
    final day = bookableDay();
    await openShift(doctor, day);
    final newsTitle = 'IT news ${unique()}';
    await createNews(newsTitle);

    await startApp(tester);

    // Register through the form; age is typed as text, like on a phone (FIX-07).
    await tapText(tester, 'Tạo tài khoản bệnh nhân');
    await waitFor(tester, find.text('Đăng ký bệnh nhân'));
    final email = 'patient-${unique()}@example.test';
    final cccd = unique().substring(0, 12).padLeft(12, '1');
    await enterField(tester, 'Họ tên', 'IT Patient');
    await enterField(tester, 'CCCD (12 số)', cccd);
    await enterField(tester, 'Tuổi', '30');
    await enterField(tester, 'Ngày sinh (YYYY-MM-DD)', '1996-04-05');
    await enterField(tester, 'Số điện thoại', '0900000000');
    await enterField(tester, 'Địa chỉ', 'Integration test only');
    await enterField(tester, 'Email', email);
    await enterField(tester, 'Mật khẩu', password);
    await tapText(tester, 'Tạo tài khoản');
    await waitFor(tester, find.text('Đăng ký thành công! Vui lòng đăng nhập.'));

    await signIn(tester, email, password);
    await waitFor(tester, find.text(newsTitle));

    // Book the doctor's first free slot.
    await tapText(tester, 'Đặt lịch khám');
    await waitFor(tester, find.text('Xác nhận đặt lịch'));
    await waitFor(tester, find.textContaining('AAAA $rank'));
    await tester.tap(find.textContaining('Ngày khám:'));
    await pickDate(tester, day);
    await waitFor(tester, find.byType(ChoiceChip));
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, 'Địa chỉ khám'),
      'IT clinic',
    );
    await tapText(tester, 'Xác nhận đặt lịch');

    // The app switches to the appointments tab with the new pending booking.
    await waitFor(tester, find.text('Hủy lịch'));
    await tapText(tester, 'Hủy lịch');
    await waitFor(tester, find.text('Lý do hủy lịch'));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Integration test',
    );
    await tapText(tester, 'Xác nhận');
    for (
      var i = 0;
      i < 20 && find.text('Hủy lịch').evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Hủy lịch'), findsNothing);

    final login = await backend.post<Map<String, dynamic>>(
      '/auth/login',
      data: {'email': email, 'password': password},
    );
    final token = login.data!['accessToken'] as String;
    final list = await backend.get<List<dynamic>>(
      '/patient/list-appointment',
      options: auth(token),
    );
    final booked = list.data!.single as Map<String, dynamic>;
    expect(booked['cancelReason'], 'Integration test');

    // Edit the profile.
    await tapText(tester, 'Hồ sơ');
    await waitFor(tester, find.text('Lưu hồ sơ'));
    await enterField(tester, 'Họ và tên', 'IT Patient Renamed');
    await tapText(tester, 'Lưu hồ sơ');
    await waitFor(tester, find.text('Đã lưu hồ sơ'));
    final me = await backend.get<Map<String, dynamic>>(
      '/patient/me',
      options: auth(token),
    );
    expect(me.data!['name'], 'IT Patient Renamed');
    expect(me.data!['age'], 30);
  });
}
