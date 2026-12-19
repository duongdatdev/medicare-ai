import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/lesion_frame_analyzer.dart';

/// Result returned by camera capture or gallery 1:1 frame review.
class LesionImageResult {
  const LesionImageResult({
    required this.bytes,
    required this.filename,
    required this.analysis,
    this.sourceBytes,
  });

  final Uint8List bytes;
  final String filename;
  final LesionFrameAnalysis analysis;

  /// Original uncropped image when the result came from frame review, so the
  /// caller can offer re-framing; `null` for live camera captures.
  final Uint8List? sourceBytes;
}

/// Four concise dermatology-AI photo instructions shown in camera and report UIs.
class LesionGuideTipsCard extends StatelessWidget {
  const LesionGuideTipsCard({
    this.darkOverlay = false,
    this.compact = false,
    super.key,
  });

  final bool darkOverlay;
  final bool compact;

  static const _tips = <(IconData, String)>[
    (
      Icons.center_focus_strong_outlined,
      'Đưa vùng tổn thương vào chính giữa khung vuông (chiếm 50–80% khung).',
    ),
    (
      Icons.straighten_outlined,
      'Đặt camera cách vùng da 10–20 cm, giữ chắc tay 1–2 giây để lấy nét.',
    ),
    (
      Icons.wb_sunny_outlined,
      'Chụp ở nơi đủ sáng (ánh sáng tự nhiên/đèn trắng), tránh bóng đổ hoặc chói lóa.',
    ),
    (
      Icons.crop_free_outlined,
      'Chỉ chụp 1 vùng tổn thương chính, tránh bị tóc, trang sức hoặc quần áo che.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final bg = darkOverlay
        ? Colors.black.withValues(alpha: 0.68)
        : AppColors.primarySoft.withValues(alpha: 0.72);
    final border = darkOverlay
        ? Colors.white.withValues(alpha: 0.22)
        : AppColors.primary.withValues(alpha: 0.24);
    final titleColor = darkOverlay ? Colors.white : AppColors.primaryDark;
    final bodyColor = darkOverlay
        ? Colors.white.withValues(alpha: 0.92)
        : AppColors.textPrimary;
    final iconColor = darkOverlay ? AppColors.primaryLight : AppColors.primary;

    return Container(
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_outlined, size: 17, color: iconColor),
              const SizedBox(width: 6),
              Text(
                'Hướng dẫn chụp ảnh chuẩn',
                style: TextStyle(
                  color: titleColor,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 13 : 13.5,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 6 : 8),
          for (var i = 0; i < _tips.length; i++) ...[
            if (i > 0) SizedBox(height: compact ? 4 : 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_tips[i].$1, size: 15, color: iconColor),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _tips[i].$2,
                    style: TextStyle(
                      color: bodyColor,
                      fontSize: compact ? 11.8 : 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Live or post-capture frame-check summary with 3 metric pills (lighting, sharpness, framing).
class LesionCheckBadges extends StatelessWidget {
  const LesionCheckBadges({
    required this.analysis,
    this.darkSurface = false,
    this.showHint = true,
    super.key,
  });

  final LesionFrameAnalysis? analysis;
  final bool darkSurface;
  final bool showHint;

  @override
  Widget build(BuildContext context) {
    final current = analysis;
    if (current == null) {
      return _PillContainer(
        darkSurface: darkSurface,
        borderColor: Colors.white24,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: darkSurface ? Colors.white : AppColors.primary,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Đang kiểm tra khung hình…',
              style: TextStyle(
                color: darkSurface ? Colors.white : AppColors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final statusColor = current.isReady
        ? AppColors.successFg
        : AppColors.warningFg;
    final bgColor = darkSurface
        ? Colors.black.withValues(alpha: 0.68)
        : (current.isReady ? AppColors.successBg : AppColors.warningBg);
    final borderColor = darkSurface
        ? statusColor.withValues(alpha: 0.75)
        : statusColor.withValues(alpha: 0.35);
    final textColor = darkSurface ? Colors.white : AppColors.textPrimary;
    final subColor = darkSurface
        ? Colors.white.withValues(alpha: 0.86)
        : AppColors.textSecondary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                current.isReady
                    ? Icons.check_circle_rounded
                    : Icons.warning_amber_rounded,
                size: 18,
                color: statusColor,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  current.headline,
                  style: TextStyle(
                    color: darkSurface ? Colors.white : statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          if (showHint) ...[
            const SizedBox(height: 4),
            Text(
              current.primaryHint,
              style: TextStyle(color: subColor, fontSize: 12, height: 1.3),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _MetricChip(
                label: current.lightingLabel,
                ok: current.lightingOk,
                darkSurface: darkSurface,
                textColor: textColor,
              ),
              _MetricChip(
                label: current.sharpnessLabel,
                ok: current.sharpnessOk,
                darkSurface: darkSurface,
                textColor: textColor,
              ),
              _MetricChip(
                label: current.framingLabel,
                ok: current.framingOk,
                darkSurface: darkSurface,
                textColor: textColor,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PillContainer extends StatelessWidget {
  const _PillContainer({
    required this.darkSurface,
    required this.borderColor,
    required this.child,
  });

  final bool darkSurface;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: darkSurface
          ? Colors.black.withValues(alpha: 0.62)
          : AppColors.surfaceSubtle,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: borderColor),
    ),
    child: child,
  );
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.label,
    required this.ok,
    required this.darkSurface,
    required this.textColor,
  });

  final String label;
  final bool ok;
  final bool darkSurface;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final tone = ok ? AppColors.successFg : AppColors.warningFg;
    final bg = darkSurface
        ? tone.withValues(alpha: 0.22)
        : (ok ? Colors.white : Colors.white.withValues(alpha: 0.9));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tone.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.error_outline,
            size: 13,
            color: tone,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: darkSurface ? Colors.white : textColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Painter rendering a dimmed scrim outside a centered 1:1 rounded square frame
/// with dynamic corner brackets and a subtle center crosshair.
class SquareFrameOverlayPainter extends CustomPainter {
  const SquareFrameOverlayPainter({
    required this.frameColor,
    this.fraction = 0.72,
    this.scrimOpacity = 0.52,
    this.verticalBias = 0.0,
  });

  final Color frameColor;
  final double fraction;
  final double scrimOpacity;
  final double verticalBias;

  static Rect computeFrameRect(
    Size size, {
    double fraction = 0.72,
    double verticalBias = 0.0,
  }) {
    final side = (math.min(size.width, size.height) * fraction)
        .clamp(120.0, math.min(size.width, size.height))
        .toDouble();
    final left = (size.width - side) / 2;
    final centerY = (size.height / 2) + (size.height * verticalBias);
    final top = (centerY - side / 2)
        .clamp(0.0, math.max(0.0, size.height - side))
        .toDouble();
    return Rect.fromLTWH(left, top, side, side);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frameRect = computeFrameRect(
      size,
      fraction: fraction,
      verticalBias: verticalBias,
    );
    final rrect = RRect.fromRectAndRadius(frameRect, const Radius.circular(18));

    final outerPath = Path()..addRect(Offset.zero & size);
    final innerPath = Path()..addRRect(rrect);
    final scrimPath = Path.combine(
      PathOperation.difference,
      outerPath,
      innerPath,
    );

    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: scrimOpacity),
    );

    // Subtle full perimeter line.
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = frameColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Highlighted corner brackets.
    final bracketLen = math.min(28.0, frameRect.width * 0.14);
    final bracketPaint = Paint()
      ..color = frameColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final l = frameRect.left;
    final t = frameRect.top;
    final r = frameRect.right;
    final b = frameRect.bottom;

    // Top-left
    canvas.drawLine(Offset(l, t + bracketLen), Offset(l, t), bracketPaint);
    canvas.drawLine(Offset(l, t), Offset(l + bracketLen, t), bracketPaint);
    // Top-right
    canvas.drawLine(Offset(r - bracketLen, t), Offset(r, t), bracketPaint);
    canvas.drawLine(Offset(r, t), Offset(r, t + bracketLen), bracketPaint);
    // Bottom-left
    canvas.drawLine(Offset(l, b - bracketLen), Offset(l, b), bracketPaint);
    canvas.drawLine(Offset(l, b), Offset(l + bracketLen, b), bracketPaint);
    // Bottom-right
    canvas.drawLine(Offset(r - bracketLen, b), Offset(r, b), bracketPaint);
    canvas.drawLine(Offset(r, b - bracketLen), Offset(r, b), bracketPaint);

    // Subtle center crosshair.
    final center = frameRect.center;
    final crossPaint = Paint()
      ..color = frameColor.withValues(alpha: 0.72)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx - 10, center.dy),
      Offset(center.dx + 10, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 10),
      Offset(center.dx, center.dy + 10),
      crossPaint,
    );
  }

  @override
  bool shouldRepaint(covariant SquareFrameOverlayPainter oldDelegate) =>
      oldDelegate.frameColor != frameColor ||
      oldDelegate.fraction != fraction ||
      oldDelegate.scrimOpacity != scrimOpacity ||
      oldDelegate.verticalBias != verticalBias;
}
