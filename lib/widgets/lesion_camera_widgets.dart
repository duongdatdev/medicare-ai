import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';
import '../utils/lesion_guidance.dart';
import '../utils/lesion_guide_geometry.dart';

/// Shared visual palette for the live skin lesion camera screen, derived from
/// [AppColors] with high-contrast accents legible over light and dark skin.
abstract final class LesionCameraPalette {
  static const Color panelBackground = AppColors.primaryDark;
  static const Color shutterFill = AppColors.primaryLight;
  static const Color confirmReadyFill = Color(0xFF0E7C86);
  static const Color confirmWarningFill = Color(0xFF9A4D00);
  static final Color shutterRing = Color.lerp(
    AppColors.primaryLight,
    Colors.white,
    0.25,
  )!;
  static final Color illustrationStroke = Color.lerp(
    AppColors.primaryLight,
    Colors.white,
    0.35,
  )!;
  static const Color neutralRing = Colors.white;
  static const Color warningRing = Color(0xFFF59E0B);
  static const Color readyRing = Color(0xFF22C55E);

  static Color ringColorFor(LesionCaptureGuidance guidance) =>
      switch (guidance.tone) {
        LesionGuidanceTone.neutral => neutralRing,
        LesionGuidanceTone.warning => warningRing,
        LesionGuidanceTone.ready => readyRing,
      };
}

/// Renders the circular framing overlay: solid outer circle, concentric dashed
/// white center marker, empty interior, and state-specific arrows or badge.
class CircularGuidePainter extends CustomPainter {
  const CircularGuidePainter({required this.guidance, required this.geometry});

  final LesionCaptureGuidance guidance;
  final LesionGuideGeometry geometry;

  @override
  void paint(Canvas canvas, Size size) {
    if (geometry.isEmpty) return;

    final center = geometry.center;
    final outerRadius = geometry.outerRadius;
    final innerRadius = geometry.innerRadius;
    final ringColor = LesionCameraPalette.ringColorFor(guidance);

    // Soft dark halo under outer circle for contrast on light skin.
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0,
    );
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // A dark halo keeps the white dashed guide visible over bright previews.
    _drawDashedCircle(
      canvas,
      center: center,
      radius: innerRadius,
      color: Colors.black.withValues(alpha: 0.65),
      dashCount: 16,
      strokeWidth: 3.7,
    );
    // Concentric dashed white inner circle (always white).
    _drawDashedCircle(
      canvas,
      center: center,
      radius: innerRadius,
      color: Colors.white,
      dashCount: 16,
      strokeWidth: 1.7,
    );

    // State-specific cues.
    if (guidance.showOutwardArrows) {
      _drawOutwardArrows(
        canvas,
        center: center,
        outerRadius: outerRadius,
        color: ringColor,
      );
    } else if (guidance.showReadyCheckmark) {
      _drawBottomBadge(
        canvas,
        badgeCenter: Offset(center.dx, center.dy + outerRadius),
        radius: 15,
        fillColor: LesionCameraPalette.readyRing,
        glyph: _BadgeGlyph.check,
      );
    } else {
      final glyph = switch (guidance) {
        LesionCaptureGuidance.tooDark ||
        LesionCaptureGuidance.tooBright => _BadgeGlyph.light,
        LesionCaptureGuidance.holdSteady => _BadgeGlyph.focus,
        LesionCaptureGuidance.noSkin ||
        LesionCaptureGuidance.alignCenter => _BadgeGlyph.center,
        LesionCaptureGuidance.initializing ||
        LesionCaptureGuidance.streamUnavailable ||
        LesionCaptureGuidance.moveCloser ||
        LesionCaptureGuidance.ready => null,
      };
      if (glyph != null) {
        _drawBottomBadge(
          canvas,
          badgeCenter: Offset(center.dx, center.dy + outerRadius),
          radius: 13,
          fillColor: LesionCameraPalette.warningRing,
          glyph: glyph,
        );
      }
    }
  }

  void _drawDashedCircle(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required int dashCount,
    required double strokeWidth,
  }) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final step = (2 * math.pi) / dashCount;
    final sweep = step * 0.56;

    final casingPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 1.1
      ..strokeCap = StrokeCap.round;

    final dashPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < dashCount; i++) {
      final start = i * step;
      canvas.drawArc(rect, start, sweep, false, casingPaint);
      canvas.drawArc(rect, start, sweep, false, dashPaint);
    }
  }

  void _drawOutwardArrows(
    Canvas canvas, {
    required Offset center,
    required double outerRadius,
    required Color color,
  }) {
    const angles = <double>[
      math.pi / 4,
      3 * math.pi / 4,
      5 * math.pi / 4,
      7 * math.pi / 4,
    ];
    final startDist = outerRadius + 10;
    final endDist = outerRadius + 32;
    const headLen = 11.0;
    const headSpread = 0.62;

    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final arrowPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final angle in angles) {
      final dir = Offset(math.cos(angle), math.sin(angle));
      final start = center + dir * startDist;
      final tip = center + dir * endDist;
      final wing1 =
          tip -
          Offset(
            math.cos(angle - headSpread) * headLen,
            math.sin(angle - headSpread) * headLen,
          );
      final wing2 =
          tip -
          Offset(
            math.cos(angle + headSpread) * headLen,
            math.sin(angle + headSpread) * headLen,
          );

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..lineTo(tip.dx, tip.dy)
        ..moveTo(wing1.dx, wing1.dy)
        ..lineTo(tip.dx, tip.dy)
        ..lineTo(wing2.dx, wing2.dy);

      canvas.drawPath(path, shadowPaint);
      canvas.drawPath(path, arrowPaint);
    }
  }

  void _drawBottomBadge(
    Canvas canvas, {
    required Offset badgeCenter,
    required double radius,
    required Color fillColor,
    required _BadgeGlyph glyph,
  }) {
    // Drop shadow for crisp separation on bright skin.
    canvas.drawCircle(
      badgeCenter + const Offset(0, 1.5),
      radius + 1.2,
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawCircle(badgeCenter, radius, Paint()..color = fillColor);
    canvas.drawCircle(
      badgeCenter,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    final glyphPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (glyph) {
      case _BadgeGlyph.check:
        final path = Path()
          ..moveTo(badgeCenter.dx - 5.8, badgeCenter.dy + 0.4)
          ..lineTo(badgeCenter.dx - 1.5, badgeCenter.dy + 4.7)
          ..lineTo(badgeCenter.dx + 6.2, badgeCenter.dy - 4.2);
        canvas.drawPath(path, glyphPaint);
      case _BadgeGlyph.light:
        canvas.drawCircle(
          badgeCenter,
          3.4,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        final rayPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final a = i * (math.pi / 4);
          final p1 = badgeCenter + Offset(math.cos(a) * 5.2, math.sin(a) * 5.2);
          final p2 = badgeCenter + Offset(math.cos(a) * 7.2, math.sin(a) * 7.2);
          canvas.drawLine(p1, p2, rayPaint);
        }
      case _BadgeGlyph.focus:
        final b = 5.4;
        final l = 2.9;
        final p = Path()
          // Top-left
          ..moveTo(badgeCenter.dx - b, badgeCenter.dy - b + l)
          ..lineTo(badgeCenter.dx - b, badgeCenter.dy - b)
          ..lineTo(badgeCenter.dx - b + l, badgeCenter.dy - b)
          // Top-right
          ..moveTo(badgeCenter.dx + b - l, badgeCenter.dy - b)
          ..lineTo(badgeCenter.dx + b, badgeCenter.dy - b)
          ..lineTo(badgeCenter.dx + b, badgeCenter.dy - b + l)
          // Bottom-left
          ..moveTo(badgeCenter.dx - b, badgeCenter.dy + b - l)
          ..lineTo(badgeCenter.dx - b, badgeCenter.dy + b)
          ..lineTo(badgeCenter.dx - b + l, badgeCenter.dy + b)
          // Bottom-right
          ..moveTo(badgeCenter.dx + b - l, badgeCenter.dy + b)
          ..lineTo(badgeCenter.dx + b, badgeCenter.dy + b)
          ..lineTo(badgeCenter.dx + b, badgeCenter.dy + b - l);
        canvas.drawPath(
          p,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawCircle(badgeCenter, 1.5, Paint()..color = Colors.white);
      case _BadgeGlyph.center:
        canvas.drawCircle(
          badgeCenter,
          4.4,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        canvas.drawCircle(badgeCenter, 1.5, Paint()..color = Colors.white);
        final tickPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          badgeCenter + const Offset(0, -7.0),
          badgeCenter + const Offset(0, -4.4),
          tickPaint,
        );
        canvas.drawLine(
          badgeCenter + const Offset(0, 4.4),
          badgeCenter + const Offset(0, 7.0),
          tickPaint,
        );
        canvas.drawLine(
          badgeCenter + const Offset(-7.0, 0),
          badgeCenter + const Offset(-4.4, 0),
          tickPaint,
        );
        canvas.drawLine(
          badgeCenter + const Offset(4.4, 0),
          badgeCenter + const Offset(7.0, 0),
          tickPaint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant CircularGuidePainter oldDelegate) =>
      oldDelegate.guidance != guidance ||
      oldDelegate.geometry.center != geometry.center ||
      oldDelegate.geometry.outerDiameter != geometry.outerDiameter ||
      oldDelegate.geometry.innerDiameter != geometry.innerDiameter ||
      oldDelegate.geometry.viewportSize != geometry.viewportSize;
}

enum _BadgeGlyph { check, light, focus, center }

/// Compact vector illustration showing a phone above a curved skin surface
/// with a central cue matching [guidance].
class LesionGuidanceIllustration extends StatelessWidget {
  const LesionGuidanceIllustration({
    required this.guidance,
    this.width = 76,
    this.height = 54,
    super.key,
  });

  final LesionCaptureGuidance guidance;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _GuidanceIllustrationPainter(guidance: guidance),
      ),
    );
  }
}

class _GuidanceIllustrationPainter extends CustomPainter {
  const _GuidanceIllustrationPainter({required this.guidance});

  final LesionCaptureGuidance guidance;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeColor = LesionCameraPalette.illustrationStroke;

    final devicePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Perspective phone body (top face + front thickness edge).
    final topFace = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.14, h * 0.04, w * 0.86, h * 0.25),
      const Radius.circular(4),
    );
    canvas.drawRRect(topFace, devicePaint);

    final bottomEdge = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.14, h * 0.18, w * 0.86, h * 0.34),
      const Radius.circular(4),
    );
    canvas.drawRRect(bottomEdge, devicePaint);

    // Side button/slot hint on right front edge.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.67, h * 0.23, w * 0.80, h * 0.29),
        const Radius.circular(2),
      ),
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );

    // Curved skin surface arc at bottom.
    final arcPath = Path()
      ..moveTo(w * 0.04, h * 0.94)
      ..quadraticBezierTo(w * 0.50, h * 0.71, w * 0.96, h * 0.94);
    canvas.drawPath(
      arcPath,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // Center cue symbol between phone and skin surface.
    final cueCenter = Offset(w * 0.50, h * 0.59);
    final cyanPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final whitePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (guidance) {
      case LesionCaptureGuidance.moveCloser:
        final p = Path()
          ..moveTo(cueCenter.dx, cueCenter.dy - 8)
          ..lineTo(cueCenter.dx, cueCenter.dy + 6)
          ..moveTo(cueCenter.dx - 5.2, cueCenter.dy + 1.0)
          ..lineTo(cueCenter.dx, cueCenter.dy + 6.5)
          ..lineTo(cueCenter.dx + 5.2, cueCenter.dy + 1.0);
        canvas.drawPath(p, cyanPaint);
      case LesionCaptureGuidance.ready:
        final p = Path()
          ..moveTo(cueCenter.dx - 6.8, cueCenter.dy + 0.5)
          ..lineTo(cueCenter.dx - 1.6, cueCenter.dy + 5.8)
          ..lineTo(cueCenter.dx + 7.2, cueCenter.dy - 5.0);
        canvas.drawPath(p, whitePaint);
      case LesionCaptureGuidance.tooDark:
      case LesionCaptureGuidance.tooBright:
        canvas.drawCircle(
          cueCenter,
          3.8,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7,
        );
        final rayPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final a = i * (math.pi / 4);
          final p1 = cueCenter + Offset(math.cos(a) * 5.8, math.sin(a) * 5.8);
          final p2 = cueCenter + Offset(math.cos(a) * 8.4, math.sin(a) * 8.4);
          canvas.drawLine(p1, p2, rayPaint);
        }
        if (guidance == LesionCaptureGuidance.tooBright) {
          canvas.drawLine(
            cueCenter + const Offset(-7.5, 7.5),
            cueCenter + const Offset(7.5, -7.5),
            rayPaint,
          );
        }
      case LesionCaptureGuidance.noSkin:
      case LesionCaptureGuidance.alignCenter:
        canvas.drawCircle(
          cueCenter,
          5.2,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(cueCenter, 1.8, Paint()..color = Colors.white);
        final tPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          cueCenter + const Offset(0, -8.5),
          cueCenter + const Offset(0, -5.2),
          tPaint,
        );
        canvas.drawLine(
          cueCenter + const Offset(0, 5.2),
          cueCenter + const Offset(0, 8.5),
          tPaint,
        );
        canvas.drawLine(
          cueCenter + const Offset(-8.5, 0),
          cueCenter + const Offset(-5.2, 0),
          tPaint,
        );
        canvas.drawLine(
          cueCenter + const Offset(5.2, 0),
          cueCenter + const Offset(8.5, 0),
          tPaint,
        );
      case LesionCaptureGuidance.holdSteady:
        const b = 6.6;
        const l = 3.5;
        final p = Path()
          ..moveTo(cueCenter.dx - b, cueCenter.dy - b + l)
          ..lineTo(cueCenter.dx - b, cueCenter.dy - b)
          ..lineTo(cueCenter.dx - b + l, cueCenter.dy - b)
          ..moveTo(cueCenter.dx + b - l, cueCenter.dy - b)
          ..lineTo(cueCenter.dx + b, cueCenter.dy - b)
          ..lineTo(cueCenter.dx + b, cueCenter.dy - b + l)
          ..moveTo(cueCenter.dx - b, cueCenter.dy + b - l)
          ..lineTo(cueCenter.dx - b, cueCenter.dy + b)
          ..lineTo(cueCenter.dx - b + l, cueCenter.dy + b)
          ..moveTo(cueCenter.dx + b - l, cueCenter.dy + b)
          ..lineTo(cueCenter.dx + b, cueCenter.dy + b)
          ..lineTo(cueCenter.dx + b, cueCenter.dy + b - l);
        canvas.drawPath(
          p,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawCircle(cueCenter, 1.8, Paint()..color = Colors.white);
      case LesionCaptureGuidance.initializing:
        final dotPaint = Paint()..color = Colors.white.withValues(alpha: 0.85);
        for (final dx in [-7.0, 0.0, 7.0]) {
          canvas.drawCircle(cueCenter + Offset(dx, 0), 2.0, dotPaint);
        }
      case LesionCaptureGuidance.streamUnavailable:
        final rect = Rect.fromCircle(center: cueCenter, radius: 6.2);
        const dashes = 8;
        final step = (2 * math.pi) / dashes;
        final p = Paint()
          ..color = Colors.white.withValues(alpha: 0.90)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < dashes; i++) {
          canvas.drawArc(rect, i * step, step * 0.55, false, p);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _GuidanceIllustrationPainter oldDelegate) =>
      oldDelegate.guidance != guidance;
}

/// Bottom dark-teal guidance & capture control panel matching the approved
/// reference layout. Expands naturally vertically when text scaling increases.
class LesionCameraBottomPanel extends StatelessWidget {
  const LesionCameraBottomPanel({
    required this.guidance,
    required this.capturing,
    required this.captureEnabled,
    required this.onCapture,
    required this.onOpenGallery,
    required this.onOpenHelp,
    this.includeTopCorners = false,
    this.nudge,
    this.autoCaptureSeconds,
    super.key,
  });

  final LesionCaptureGuidance guidance;
  final CameraNudge? nudge;
  final bool capturing;
  final bool captureEnabled;
  final int? autoCaptureSeconds;
  final VoidCallback? onCapture;
  final VoidCallback? onOpenGallery;
  final VoidCallback? onOpenHelp;

  /// When rendered standalone (outside the camera Stack curved cap), draws
  /// rounded top corners directly on the container.
  final bool includeTopCorners;

  @override
  Widget build(BuildContext context) {
    final descriptor = guidance.descriptor;
    return Container(
      decoration: BoxDecoration(
        color: LesionCameraPalette.panelBackground,
        borderRadius: includeTopCorners
            ? const BorderRadius.vertical(top: Radius.circular(28))
            : null,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, includeTopCorners ? 26 : 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top guidance row
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    LesionGuidanceIllustration(guidance: guidance),
                    Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            guidance == LesionCaptureGuidance.alignCenter
                                ? nudge?.label ?? descriptor.title
                                : descriptor.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18.5,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            guidance == LesionCaptureGuidance.ready &&
                                    autoCaptureSeconds != null
                                ? 'Giữ yên ${autoCaptureSeconds}s để tự chụp'
                                : descriptor.subtitle,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 13,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // Bottom action row: Thư viện | Shutter | Trợ giúp
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: _PanelActionButton(
                        key: const Key('lesion_camera_gallery_btn'),
                        icon: Icons.photo_outlined,
                        label: 'Thư viện',
                        onPressed: capturing ? null : onOpenGallery,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 78,
                    child: Center(
                      child: _TealShutterButton(
                        key: const Key('lesion_camera_shutter_btn'),
                        busy: capturing,
                        enabled: captureEnabled && !capturing,
                        onPressed: (captureEnabled && !capturing)
                            ? onCapture
                            : null,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: _PanelActionButton(
                        key: const Key('lesion_camera_help_btn'),
                        icon: Icons.help_outline,
                        label: 'Trợ giúp',
                        onPressed: capturing ? null : onOpenHelp,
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
  }
}

class _PanelActionButton extends StatelessWidget {
  const _PanelActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fgColor = enabled
        ? Colors.white
        : Colors.white.withValues(alpha: 0.45);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: fgColor, size: 24),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fgColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TealShutterButton extends StatelessWidget {
  const _TealShutterButton({
    required this.busy,
    required this.enabled,
    required this.onPressed,
    super.key,
  });

  final bool busy;
  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final opacity = enabled || busy ? 1.0 : 0.48;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Chụp ảnh',
      child: Opacity(
        opacity: opacity,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: Container(
              width: 74,
              height: 74,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: LesionCameraPalette.shutterRing,
                  width: 3.5,
                ),
              ),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: LesionCameraPalette.shutterFill,
                ),
                child: busy
                    ? const Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Modal help sheet explaining how to align and capture a clear skin photo.
class LesionCaptureHelpSheet extends StatelessWidget {
  const LesionCaptureHelpSheet({super.key});

  static const _tips = <(IconData, String)>[
    (
      Icons.center_focus_strong_outlined,
      'Đặt vùng cần chụp vào giữa vòng nét đứt, giữ gọn trong vòng tròn lớn.',
    ),
    (
      Icons.straighten_outlined,
      'Đưa máy lại gần khoảng 10–20 cm, chạm vào vùng da để lấy nét và giữ yên tay.',
    ),
    (
      Icons.wb_sunny_outlined,
      'Chụp nơi đủ sáng tự nhiên hoặc đèn trắng, tránh bóng đổ và ánh sáng chói lóa.',
    ),
    (
      Icons.visibility_outlined,
      'Tránh tóc, trang sức hoặc quần áo che khuất vùng da cần chụp.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Hướng dẫn chụp vùng da',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            const Row(
              children: [
                Expanded(
                  child: _HelpExampleCard(
                    guidance: LesionCaptureGuidance.moveCloser,
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: _HelpExampleCard(
                    guidance: LesionCaptureGuidance.ready,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _tips.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_tips[i].$1, size: 19, color: colors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _tips[i].$2,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                minimumSize: const Size(double.infinity, 48),
              ),
              onPressed: () => Navigator.pop(context),
              child: const Text('Đã hiểu'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HelpExampleCard extends StatelessWidget {
  const _HelpExampleCard({required this.guidance});

  final LesionCaptureGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final descriptor = guidance.descriptor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: LesionCameraPalette.panelBackground,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LesionGuidanceIllustration(guidance: guidance, width: 68, height: 48),
          const SizedBox(height: 8),
          Text(
            descriptor.title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            descriptor.subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 11.5,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reserve space for the photo even when the review hints wrap.
class LesionReviewLayout extends StatelessWidget {
  const LesionReviewLayout({
    required this.header,
    required this.preview,
    this.panel,
    super.key,
  });

  final Widget header;
  final Widget preview;
  final LesionReviewBottomPanel? panel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        header,
        Expanded(child: preview),
        if (panel != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
            child: panel,
          ),
      ],
    ),
  );
}

/// Unified dark-teal bottom panel for post-capture (`Xem lại ảnh chụp`) and
/// post-gallery-pick (`LesionFrameReviewScreen`) confirmation screens.
class LesionReviewBottomPanel extends StatelessWidget {
  const LesionReviewBottomPanel({
    required this.analysis,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.onConfirm,
    this.secondaryIcon,
    this.saving = false,
    super.key,
  });

  final LesionFrameAnalysis? analysis;
  final String secondaryLabel;
  final IconData? secondaryIcon;
  final bool saving;
  final VoidCallback? onSecondary;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final current = analysis;
    final ready = current?.isReady ?? false;
    final statusColor = current == null
        ? Colors.white
        : (ready
              ? LesionCameraPalette.readyRing
              : LesionCameraPalette.warningRing);
    final headline = current == null
        ? 'Đang kiểm tra ảnh…'
        : (ready ? 'Ảnh đủ sáng và rõ nét' : 'Kiểm tra lại ảnh');

    return Container(
      decoration: const BoxDecoration(
        color: LesionCameraPalette.panelBackground,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: current == null
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    ready
                                        ? Icons.check_circle_rounded
                                        : Icons.warning_amber_rounded,
                                    color: statusColor,
                                    size: 22,
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  headline,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                                if (current != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    current.primaryHint,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.85,
                                      ),
                                      fontSize: 13,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (current != null) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _ReviewMetricPill(
                              label: current.lightingLabel,
                              ok: current.lightingOk,
                            ),
                            _ReviewMetricPill(
                              label: current.sharpnessLabel,
                              ok: current.sharpnessOk,
                            ),
                            _ReviewMetricPill(
                              label: current.framingLabel,
                              ok: current.framingOk,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.38),
                        ),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: saving ? null : onSecondary,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (secondaryIcon != null) ...[
                            Icon(secondaryIcon, size: 17),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              secondaryLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: (current == null || ready)
                            ? LesionCameraPalette.confirmReadyFill
                            : LesionCameraPalette.confirmWarningFill,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: saving ? null : onConfirm,
                      icon: saving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              (current == null || ready)
                                  ? Icons.check
                                  : Icons.warning_amber_rounded,
                              size: 19,
                            ),
                      label: Text(
                        (current == null || ready)
                            ? 'Dùng ảnh này'
                            : 'Vẫn dùng ảnh này',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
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
  }
}

class _ReviewMetricPill extends StatelessWidget {
  const _ReviewMetricPill({required this.label, required this.ok});

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final tone = ok
        ? LesionCameraPalette.readyRing
        : LesionCameraPalette.warningRing;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tone.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.error_outline,
            size: 14,
            color: tone,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
