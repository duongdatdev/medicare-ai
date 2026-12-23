import 'dart:typed_data';

import 'package:dacn_app/main.dart';
import 'package:dacn_app/services/api.dart';
import 'package:dacn_app/widgets/clinic_widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _statusBar = 24.0;
const _navBar = 48.0;
const _screen = Size(400, 800);

/// Simulates an edge-to-edge Android phone: status bar on top, system navigation bar at the bottom.
void _edgeToEdgePhone(WidgetTester tester) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _screen
    ..padding = const FakeViewPadding(top: _statusBar, bottom: _navBar)
    ..viewPadding = const FakeViewPadding(top: _statusBar, bottom: _navBar);
  addTearDown(tester.view.reset);
}

class _EmptyApi implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '[]',
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets(
    'ResponsiveCenter keeps content above the system navigation bar',
    (tester) async {
      _edgeToEdgePhone(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('Screen')),
            body: const ResponsiveCenter(
              child: SizedBox.expand(key: Key('content')),
            ),
          ),
        ),
      );

      final content = tester.getRect(find.byKey(const Key('content')));
      expect(content.bottom, _screen.height - _navBar);
    },
  );

  testWidgets('sign-in avoids the status bar and the navigation bar', (
    tester,
  ) async {
    _edgeToEdgePhone(tester);
    await tester.pumpWidget(const MaterialApp(home: SignInScreen()));

    final scroll = tester.getRect(
      find.descendant(
        of: find.byType(SignInScreen),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    expect(scroll.top, _statusBar);
    expect(scroll.bottom, _screen.height - _navBar);
  });

  testWidgets('main tabs pad the navigation bar once, without a gap', (
    tester,
  ) async {
    _edgeToEdgePhone(tester);
    SharedPreferences.setMockInitialValues({});
    Api.instance.client.httpClientAdapter = _EmptyApi();
    await tester.pumpWidget(const MaterialApp(home: RoleHome(role: 'patient')));
    await tester.pumpAndSettle();

    final bar = tester.getRect(find.byType(NavigationBar));
    final body = tester.getRect(find.byType(ResponsiveCenter).first);
    // The bar reaches the screen edge and absorbs the inset itself...
    expect(bar.bottom, _screen.height);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).height ?? 80,
      bar.height - _navBar,
    );
    // ...so the body ends right on top of it (above its 1px top border)
    // instead of reserving the inset again.
    expect(body.bottom, bar.top - 1);
  });
}
