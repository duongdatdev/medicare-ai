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
  const ThemeModeSelector({super.key, this.compact = false, this.onSelected});
  final bool compact;
  final VoidCallback? onSelected;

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
    final touchHeight = compact ? 48.0 : height;
    final motion = MediaQuery.maybeOf(context)?.disableAnimations == true;
    return Semantics(
      label: 'Giao diện',
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: touchHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final segment = constraints.maxWidth / 3;
                  final trackTop = (touchHeight - height) / 2;
                  return Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: trackTop,
                        height: height,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: motion
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        left: selected * segment + 3,
                        top: trackTop + 3,
                        height: height - 6,
                        width: segment - 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Theme.of(context).colorScheme.primary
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
                              child: _ThemeModeSegment(
                                mode: modes[i],
                                icon: icons[i],
                                selected: i == selected,
                                reducedMotion: motion,
                                onTap: () {
                                  controller?.setMode(modes[i]);
                                  onSelected?.call();
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
            if (!compact) ...[
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: motion
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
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

class _ThemeModeSegment extends StatelessWidget {
  const _ThemeModeSegment({
    required this.mode,
    required this.icon,
    required this.selected,
    required this.reducedMotion,
    required this.onTap,
  });
  final ThemeMode mode;
  final IconData icon;
  final bool selected;
  final bool reducedMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    excludeFromSemantics: true,
    message: themeModeLabel(mode),
    child: Semantics(
      button: true,
      selected: selected,
      label: themeModeLabel(mode),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.focused)) {
              return Theme.of(context).colorScheme.primary
                  .withValues(alpha: .12);
            }
            return Colors.transparent;
          }),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Center(
            child: AnimatedScale(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              scale: selected ? 1.12 : 1,
              child: AnimatedContainer(
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: Icon(
                  icon,
                  size: 19,
                  color: selected
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
