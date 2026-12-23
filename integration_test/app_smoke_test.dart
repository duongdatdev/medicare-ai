import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'helpers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('admin signs in and lands on the admin tabs', (tester) async {
    await startApp(tester);
    await signIn(tester, adminEmail, adminPassword);
    for (final tab in ['Quản trị', 'Thanh toán', 'Thông báo']) {
      expect(find.text(tab), findsWidgets);
    }
  });

  testWidgets('a wrong password shows an error and stays signed out', (
    tester,
  ) async {
    await startApp(tester);
    await enterField(tester, 'Email', adminEmail);
    await enterField(tester, 'Mật khẩu', 'definitely-wrong');
    await tapText(tester, 'Đăng nhập');
    await waitFor(tester, find.textContaining('không đúng'));
    expect(find.text('Quản trị'), findsNothing);
  });
}
