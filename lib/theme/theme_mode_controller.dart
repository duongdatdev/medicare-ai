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
    const modes = [ThemeMode.light, ThemeMode.dark, ThemeMode.system];
    const icons = [
      Icons.light_mode_outlined,
      Icons.dark_mode_outlined,
      Icons.brightness_auto_outlined,
    ];
    final selected = modes.indexOf(mode);
    final width = compact ? 120.0 : 220.0;
    final height = compact ? 36.0 : 40.0;
    final motion = MediaQuery.maybeOf(context)?.disableAnimations == true;
    return Semantics(
      label: 'Giao diện',
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: compact ? 48 : height,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final segment = constraints.maxWidth / 3;
                  final trackHeight = height;
                  final track = Center(
                    child: SizedBox(
                      height: trackHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: Stack(
                          children: [
                            AnimatedPositioned(
                              duration: motion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              left: selected * segment + 3,
                              top: 3,
                              bottom: 3,
                              width: segment - 6,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: .22),
                                      blurRadius: 7,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                for (var i = 0; i < modes.length; i++)
                                  Expanded(
                                    child: Tooltip(
                                      excludeFromSemantics: true,
                                      message: themeModeLabel(modes[i]),
                                      child: Semantics(
                                        button: true,
                                        selected: i == selected,
                                        label: themeModeLabel(modes[i]),
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                            onTap: () =>
                                                controller?.setMode(modes[i]),
                                            child: Center(
                                              child: AnimatedScale(
                                                duration: motion
                                                    ? Duration.zero
                                                    : const Duration(
                                                        milliseconds: 180,
                                                      ),
                                                scale: i == selected ? 1.12 : 1,
                                                child: AnimatedSwitcher(
                                                  duration: motion
                                                      ? Duration.zero
                                                      : const Duration(
                                                          milliseconds: 180,
                                                        ),
                                                  child: Icon(
                                                    icons[i],
                                                    key: ValueKey(i),
                                                    size: 19,
                                                    color: i == selected
                                                        ? Theme.of(context)
                                                              .colorScheme
                                                              .onPrimary
                                                        : Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  return track;
                },
              ),
            ),
            if (!compact) ...[
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Text(
                  themeModeLabel(mode),
                  key: ValueKey(mode),
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.primary),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
