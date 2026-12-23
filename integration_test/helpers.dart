// Shared setup for the integration tests. They drive the real app against a local BE
// (`http://localhost:3000` on the iOS Simulator) running on the `dacn_test` database.
// Admin credentials come from --dart-define so they never land in the repo:
//   flutter test integration_test -d <simulator> \
//     --dart-define=E2E_ADMIN_EMAIL=... --dart-define=E2E_ADMIN_PASSWORD=...
import 'dart:convert';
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

/// Same value as the BE's SEPAY_API_KEY (a local fake, see docs/testing/README.md).
const sepayKey = String.fromEnvironment('E2E_SEPAY_KEY');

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
  // Unmount any previous app so its Session is not reused.
  await tester.pumpWidget(const SizedBox());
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
Future<Map<String, dynamic>> createDoctor({String? name}) async {
  final email = 'doctor-${unique()}@example.test';
  final created = await backend.post<Map<String, dynamic>>(
    '/doctor/register-admin',
    options: auth(await adminToken()),
    data: {
      'email': email,
      'password': password,
      'name': name ?? 'IT Doctor ${unique()}',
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

/// A random bookable day (the booking screen allows up to 180 days ahead), so repeated
/// runs rarely hit the four-doctors-per-shift cap on the same date.
DateTime bookableDay() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + 2 + Random().nextInt(160));
}

String apiDate(DateTime day) => day.toIso8601String().substring(0, 10);

/// Registers the doctor's morning shift (07:00–11:00) on [day].
Future<void> openShift(Map<String, dynamic> doctor, DateTime day) async {
  final token = doctor['accessToken'] as String;
  final templates = await backend.get<List<dynamic>>(
    '/doctor/shift-templates',
    options: auth(token),
  );
  final morning = templates.data!.cast<Map<String, dynamic>>().firstWhere(
    (shift) => shift['type'] == 'morning',
  );
  final shift = await backend.post<dynamic>(
    '/doctor/register-shift',
    options: auth(token),
    data: {'shiftId': morning['id'], 'date': apiDate(day)},
  );
  expect(shift.statusCode, 201, reason: '${shift.data}');
}

// Smallest valid PNG (1x1 transparent pixel).
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

Future<void> createNews(String title) async {
  final response = await backend.post<dynamic>(
    '/news',
    options: auth(await adminToken()),
    data: FormData.fromMap({
      'title': title,
      'url': 'https://example.test/news',
      'image': MultipartFile.fromBytes(
        base64Decode(_png),
        filename: 'news.png',
        contentType: DioMediaType('image', 'png'),
      ),
    }),
  );
  expect(response.statusCode, 201, reason: '${response.data}');
}

/// Picks [day] in a Material date picker by switching it to text input (en-US format).
Future<void> pickDate(WidgetTester tester, DateTime day) async {
  await waitFor(tester, find.byTooltip('Switch to input'));
  await tester.tap(find.byTooltip('Switch to input'));
  await tester.pump(const Duration(milliseconds: 300));
  final mm = day.month.toString().padLeft(2, '0');
  final dd = day.day.toString().padLeft(2, '0');
  await tester.enterText(
    find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
    '$mm/$dd/${day.year}',
  );
  await tester.tap(find.text('OK'));
  await tester.pump(const Duration(milliseconds: 300));
}

/// Registers and signs in a patient through the API; returns the login body plus credentials.
Future<Map<String, dynamic>> createPatient({String name = 'IT Patient'}) async {
  final email = 'patient-${unique()}@example.test';
  final registered = await backend.post<dynamic>(
    '/auth/register',
    data: {
      'email': email,
      'password': password,
      'name': name,
      'gender': 'other',
      'age': 30,
      'birthDate': '1996-04-05',
      'phone': '0900000000',
      'address': 'Integration test only',
      'cccd': unique().substring(0, 12).padLeft(12, '2'),
    },
  );
  expect(registered.statusCode, 201, reason: '${registered.data}');
  final login = await backend.post<Map<String, dynamic>>(
    '/auth/login',
    data: {'email': email, 'password': password},
  );
  return {...login.data!, 'email': email};
}

Future<Map<String, dynamic>> createDisease(String name, int price) async {
  final response = await backend.post<Map<String, dynamic>>(
    '/diseases',
    options: auth(await adminToken()),
    data: {'name': name, 'price': price, 'bhytCovered': false},
  );
  expect(response.statusCode, 201, reason: '${response.data}');
  return response.data!;
}

/// Switches the doctor's appointment list to [segment], reloading it.
Future<void> showSegment(
  WidgetTester tester,
  String other,
  String segment,
) async {
  await tapText(tester, other);
  await tapText(tester, segment);
}

/// Patient books, doctor confirms and completes, patient picks cash: returns the appointment id.
Future<int> pendingCashBill(
  Map<String, dynamic> doctor,
  Map<String, dynamic> patient,
  int diseaseId,
) async {
  // Past every date the API e2e suites use (≤ ~55 years ahead), so the bill sorts first in the
  // admin's pending list (newest visit first, at most 100 rows).
  final now = DateTime.now();
  final day = DateTime(
    now.year + 60 + Random().nextInt(30),
    1 + Random().nextInt(12),
    1 + Random().nextInt(28),
  );
  await openShift(doctor, day);
  final doctorAuth = auth(doctor['accessToken'] as String);
  final patientAuth = auth(patient['accessToken'] as String);
  final slots = await backend.get<List<dynamic>>(
    '/doctor/availability',
    queryParameters: {'doctorId': doctor['doctorId'], 'date': apiDate(day)},
    options: patientAuth,
  );
  final booked = await backend.post<Map<String, dynamic>>(
    '/patient/create-appointment',
    options: patientAuth,
    data: {
      'doctorId': doctor['doctorId'],
      'apTime': slots.data!.first,
      'address': 'IT clinic',
    },
  );
  final id = booked.data!['id'] as int;
  for (final (path, data) in [
    ('/doctor/confirm-appointment/$id', <String, dynamic>{}),
    (
      '/doctor/complete/$id',
      {
        'diseaseIds': [diseaseId],
      },
    ),
  ]) {
    final response = await backend.post<dynamic>(
      path,
      options: doctorAuth,
      data: data,
    );
    expect(response.statusCode, 201, reason: '$path ${response.data}');
  }
  final pay = await backend.post<dynamic>(
    '/patient/appointment/$id/pay',
    options: patientAuth,
    data: {'method': 'cash'},
  );
  expect(pay.statusCode, 201, reason: '${pay.data}');
  return id;
}

/// The card (row) that contains [text].
Finder cardWith(String text) => find
    .ancestor(of: find.textContaining(text), matching: find.byType(Card))
    .first;

/// Scrolls the vertical list that contains [anchor] until [finder] is built and visible.
Future<void> scrollTo(
  WidgetTester tester,
  Finder finder, {
  required Finder anchor,
}) => tester.scrollUntilVisible(
  finder,
  300,
  scrollable: find
      .ancestor(
        of: anchor.first,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first,
);
