import 'dart:typed_data';

import 'package:dacn_app/screens/book_appointment_screen.dart';
import 'package:dacn_app/services/api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One doctor with a long (but realistic) title and name; no free slots.
class _OneDoctorApi implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    options.path == '/doctor/list'
        ? '[{"id":1,"name":"BS. CKII Nguyễn Thị Thanh Hương Phạm Ngọc Diễm"}]'
        : '[]',
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('a long doctor name fits the doctor picker on a small phone', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    Api.instance.client.httpClientAdapter = _OneDoctorApi();

    await tester.pumpWidget(const MaterialApp(home: BookAppointmentScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Nguyễn Thị Thanh Hương'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
