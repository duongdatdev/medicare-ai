import 'package:dacn_app/widgets/clinic_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('ResponsiveCenter keeps content above the system navigation bar', (
    tester,
  ) async {
    const navBar = 48.0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(top: 24, bottom: navBar),
            viewPadding: EdgeInsets.only(top: 24, bottom: navBar),
          ),
          child: Scaffold(
            appBar: AppBar(title: const Text('Screen')),
            body: const ResponsiveCenter(
              child: SizedBox.expand(key: Key('content')),
            ),
          ),
        ),
      ),
    );

    final content = tester.getRect(find.byKey(const Key('content')));
    final screen = tester.getRect(find.byType(Scaffold));
    expect(content.bottom, screen.bottom - navBar);
  });
}
