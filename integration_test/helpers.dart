// Shared setup for the integration tests. They drive the real app against a local BE
// (`http://localhost:3000` on the iOS Simulator) running on the `dacn_test` database.
// Admin credentials come from --dart-define so they never land in the repo:
//   flutter test integration_test -d <simulator> \
//     --dart-define=E2E_ADMIN_EMAIL=... --dart-define=E2E_ADMIN_PASSWORD=...
import 'dart:math';

import 'package:dacn_app/main.dart';
import 'package:dacn_app/services/session.dart';
import 'package:dacn_app/theme/theme_mode_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const adminEmail = String.fromEnvironment('E2E_ADMIN_EMAIL');
const adminPassword = String.fromEnvironment('E2E_ADMIN_PASSWORD');
const password = 'e2e-test-password';

/// Talks to the BE directly to arrange data the test is not about.
final backend = Dio(
  BaseOptions(baseUrl: 'http://localhost:3000', validateStatus: (_) => true),
);

int _counter = 0;
String unique() => '${DateTime.now().millisecondsSinceEpoch}${_counter++}';

/// Starts the app signed out.
Future<void> startApp(WidgetTester tester) async {
  expect(adminEmail, isNotEmpty, reason: 'pass --dart-define=E2E_ADMIN_EMAIL');
  await (await SharedPreferences.getInstance()).clear();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Session()..restore()),
        ChangeNotifierProvider(
          create: (_) => ClinicThemeController()..restore(),
        ),
      ],
      child: const DacnApp(),
    ),
  );
  await waitFor(tester, find.text('Đăng nhập'));
}

/// Pumps until [finder] matches, instead of pumpAndSettle (spinners never settle).
Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Timed out waiting for $finder');
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> enterField(WidgetTester tester, String label, String value) async {
  final field = find.widgetWithText(TextFormField, label).first;
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pump();
}

Future<void> signIn(WidgetTester tester, String email, String secret) async {
  await enterField(tester, 'Email', email);
  await enterField(tester, 'Mật khẩu', secret);
  await tapText(tester, 'Đăng nhập');
  await waitFor(tester, find.byType(NavigationBar));
}

Future<String> adminToken() async {
  final response = await backend.post<Map<String, dynamic>>(
    '/auth/login',
    data: {'email': adminEmail, 'password': adminPassword},
  );
  return response.data!['accessToken'] as String;
}

Options auth(String token) =>
    Options(headers: {'Authorization': 'Bearer $token'});

/// Creates a doctor through the admin API and returns its login body plus email.
Future<Map<String, dynamic>> createDoctor() async {
  final email = 'doctor-${unique()}@example.test';
  final created = await backend.post<Map<String, dynamic>>(
    '/doctor/register-admin',
    options: auth(await adminToken()),
    data: {
      'email': email,
      'password': password,
      'name': 'IT Doctor ${unique()}',
      'age': 40,
      'dateOfBirth': '1986-01-01',
      'gender': 'male',
      'phone': '0900000001',
      'address': 'Integration test only',
    },
  );
  expect(created.statusCode, 201, reason: '${created.data}');
  final login = await backend.post<Map<String, dynamic>>(
    '/auth/login',
    data: {'email': email, 'password': password},
  );
  return {...login.data!, 'email': email};
}

/// A distinct future date (YYYY-MM-DD) per call, random across runs like the BE fixtures.
int _day = 30 + Random().nextInt(20000);
String futureDate() => DateTime.now()
    .add(Duration(days: _day++))
    .toIso8601String()
    .substring(0, 10);
