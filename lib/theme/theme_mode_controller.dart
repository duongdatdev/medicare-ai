import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

const _preferenceKey = 'clinic_theme_mode';

class ClinicThemeController extends ChangeNotifier {
  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> restore() async {
    final value = (await SharedPreferences.getInstance()).getString(
      _preferenceKey,
    );
    _mode = switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    notifyListeners();
  }

  Future<void> setMode(ThemeMode value) async {
    _mode = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      _preferenceKey,
      switch (value) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        _ => 'system',
      },
    );
  }
}

String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'Sáng',
  ThemeMode.dark => 'Tối',
  _ => 'Theo hệ thống',
};

/// Vietnamese accessible appearance picker. Compact form fits app bars.
class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ClinicThemeController?>();
    final mode = controller?.mode ?? ThemeMode.system;
    if (compact) {
      return PopupMenuButton<ThemeMode>(
        tooltip: 'Giao diện: ${themeModeLabel(mode)}',
        initialValue: mode,
        onSelected: controller?.setMode ?? (_) {},
        icon: Icon(
          mode == ThemeMode.dark
              ? Icons.dark_mode_outlined
              : mode == ThemeMode.light
              ? Icons.light_mode_outlined
              : Icons.brightness_auto_outlined,
        ),
        itemBuilder: (_) => [
          for (final item in ThemeMode.values)
            PopupMenuItem(value: item, child: Text(themeModeLabel(item))),
        ],
      );
    }
    return Semantics(
      label: 'Giao diện',
      child: DropdownButton<ThemeMode>(
        value: mode,
        underline: const SizedBox.shrink(),
        onChanged: (value) {
          if (value != null) controller?.setMode(value);
        },
        items: [
          for (final item in ThemeMode.values)
            DropdownMenuItem(value: item, child: Text(themeModeLabel(item))),
        ],
      ),
    );
  }
}
