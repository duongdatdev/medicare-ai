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

  testWidgets('login selector changes the app theme', (tester) async {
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
    await tester.tap(find.byType(DropdownButton<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tối').last);
    await tester.pumpAndSettle();
    expect(themeController.mode, ThemeMode.dark);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });
}
