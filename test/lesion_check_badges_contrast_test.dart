import 'package:dacn_app/theme/app_theme.dart';
import 'package:dacn_app/utils/lesion_frame_analyzer.dart';
import 'package:dacn_app/widgets/lesion_check_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final theme in [AppTheme.light(), AppTheme.dark()]) {
    testWidgets(
      'capture metric pills have readable contrast in ${theme.brightness}',
      (tester) async {
        const analysis = LesionFrameAnalysis(
          lighting: LightingState.ok,
          sharpness: SharpnessState.ok,
          framing: FramingState.offCenter,
          meanLuma: 130,
          sharpnessScore: 100,
          lumaStdDev: 30,
          centroidOffset: 0.4,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(body: LesionCheckBadges(analysis: analysis)),
          ),
        );

        for (final label in [
          analysis.lightingLabel,
          analysis.sharpnessLabel,
          analysis.framingLabel,
        ]) {
          final textFinder = find.text(label);
          final text = tester.widget<Text>(textFinder);
          final pill = tester.widget<Container>(
            find
                .ancestor(of: textFinder, matching: find.byType(Container))
                .first,
          );
          final bg = (pill.decoration! as BoxDecoration).color!;
          final fg = text.style!.color!;
          final a = bg.computeLuminance();
          final b = fg.computeLuminance();
          final ratio = a > b
              ? (a + 0.05) / (b + 0.05)
              : (b + 0.05) / (a + 0.05);
          expect(ratio, greaterThanOrEqualTo(4.5), reason: label);
        }
      },
    );
  }
}
