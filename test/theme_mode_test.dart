import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:dacn_app/services/session.dart';
import 'package:dacn_app/theme/app_colors.dart';
import 'package:dacn_app/theme/app_theme.dart';
import 'package:dacn_app/theme/theme_mode_controller.dart';
import 'package:dacn_app/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'dark theme exposes matching semantic tokens and accessible foregrounds',
    () {
      final theme = AppTheme.dark();
      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, AppColorTokens.dark.scaffoldBg);
      expect(theme.colorScheme.onSurface, AppColorTokens.dark.textPrimary);
      expect(theme.colorScheme.onPrimary, isNot(AppColorTokens.dark.primary));
      expect(
        theme.extension<AppColorTokens>()?.dangerBg,
        AppColorTokens.dark.dangerBg,
      );
    },
  );

  testWidgets(
    'color tokens fall back to current brightness in plain MaterialApp',
    (tester) async {
      late AppColorTokens tokens;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) {
              tokens = AppColors.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(tokens, AppColorTokens.dark);
    },
  );

  test('theme preference restores and persists all modes', () async {
    SharedPreferences.setMockInitialValues({'clinic_theme_mode': 'dark'});
    final controller = ClinicThemeController();
    await controller.restore();
    expect(controller.mode, ThemeMode.dark);
    await controller.setMode(ThemeMode.light);
    expect(
      SharedPreferences.getInstance().then(
        (p) => p.getString('clinic_theme_mode'),
      ),
      completion('light'),
    );
    await controller.setMode(ThemeMode.system);
    expect(controller.mode, ThemeMode.system);
  });

  testWidgets('login selector changes the app theme and animates selection', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final themeController = ClinicThemeController();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Session()..restore()),
          ChangeNotifierProvider.value(value: themeController),
        ],
        child: const DacnApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );
    final indicator = find.byType(AnimatedPositioned).first;
    final start = tester.getTopLeft(indicator);
    await tester.tap(find.bySemanticsLabel('Tối').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middle = tester.getTopLeft(indicator);
    expect(middle.dx, lessThan(start.dx));
    expect(middle.dx, greaterThan(start.dx - 60));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(themeController.mode, ThemeMode.dark);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });

  testWidgets(
    'compact selector has a 120 by 36 track and selects each mode directly',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = ClinicThemeController();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const MaterialApp(
            home: Scaffold(
              body: Center(child: ThemeModeSelector(compact: true)),
            ),
          ),
        ),
      );
      final track = find.byType(AnimatedPositioned).first;
      expect(
        tester.getSize(track).height,
        30,
      ); // 36px outer track with 3px inset.
      await tester.tap(find.bySemanticsLabel('Sáng'));
      await tester.pumpAndSettle();
      expect(controller.mode, ThemeMode.light);
      await tester.tap(find.bySemanticsLabel('Tối'));
      await tester.pumpAndSettle();
      expect(controller.mode, ThemeMode.dark);
      await tester.tap(find.bySemanticsLabel('Theo hệ thống'));
      await tester.pumpAndSettle();
      expect(controller.mode, ThemeMode.system);
    },
  );

  testWidgets(
    'sign in screen fits at 320dp with selector and fields accessible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => Session()..restore()),
            ChangeNotifierProvider(create: (_) => ClinicThemeController()),
          ],
          child: const DacnApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(ThemeModeSelector), findsOneWidget);
      expect(find.byType(TextFormField), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
