import 'package:flutter/material.dart';

/// Semantic color tokens for the Medical Teal & Soft Slate theme.
abstract final class AppColors {
  // Legacy light values retained for compile time and const use.
  static const primary = Color(0xFF0E7C86);
  static const primaryDark = Color(0xFF095860);
  static const primaryLight = Color(0xFF149CA8);
  static const primarySoft = Color(0xFFE6F4F5);
  static const secondary = Color(0xFF0284C7);
  static const secondarySoft = Color(0xFFE0F2FE);
  static const scaffoldBg = Color(0xFFF3F7F9);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSubtle = Color(0xFFF8FAFC);
  static const border = Color(0xFFE2E8F0);
  static const borderStrong = Color(0xFFCBD5E1);
  static const textPrimary = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF475569);
  static const textMuted = Color(0xFF94A3B8);
  static const successBg = Color(0xFFECFDF5);
  static const successFg = Color(0xFF059669);
  static const warningBg = Color(0xFFFFFBEB);
  static const warningFg = Color(0xFFD97706);
  static const infoBg = Color(0xFFEFF6FF);
  static const infoFg = Color(0xFF2563EB);
  static const dangerBg = Color(0xFFFEF2F2);
  static const dangerFg = Color(0xFFDC2626);
  static const neutralBg = Color(0xFFF1F5F9);
  static const neutralFg = Color(0xFF475569);

  static AppColorTokens of(BuildContext context) =>
      Theme.of(context).extension<AppColorTokens>() ??
      (Theme.of(context).brightness == Brightness.dark
          ? AppColorTokens.dark
          : AppColorTokens.light);
}

@immutable
class AppColorTokens extends ThemeExtension<AppColorTokens> {
  const AppColorTokens({
    required this.primary,
    required this.primaryDark,
    required this.primaryLight,
    required this.primarySoft,
    required this.secondary,
    required this.secondarySoft,
    required this.scaffoldBg,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.successBg,
    required this.successFg,
    required this.warningBg,
    required this.warningFg,
    required this.infoBg,
    required this.infoFg,
    required this.dangerBg,
    required this.dangerFg,
    required this.neutralBg,
    required this.neutralFg,
  });
  final Color primary,
      primaryDark,
      primaryLight,
      primarySoft,
      secondary,
      secondarySoft,
      scaffoldBg,
      surface,
      surfaceSubtle,
      border,
      borderStrong,
      textPrimary,
      textSecondary,
      textMuted,
      successBg,
      successFg,
      warningBg,
      warningFg,
      infoBg,
      infoFg,
      dangerBg,
      dangerFg,
      neutralBg,
      neutralFg;
  static const light = AppColorTokens(
    primary: AppColors.primary,
    primaryDark: AppColors.primaryDark,
    primaryLight: AppColors.primaryLight,
    primarySoft: AppColors.primarySoft,
    secondary: AppColors.secondary,
    secondarySoft: AppColors.secondarySoft,
    scaffoldBg: AppColors.scaffoldBg,
    surface: AppColors.surface,
    surfaceSubtle: AppColors.surfaceSubtle,
    border: AppColors.border,
    borderStrong: AppColors.borderStrong,
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    textMuted: AppColors.textMuted,
    successBg: AppColors.successBg,
    successFg: AppColors.successFg,
    warningBg: AppColors.warningBg,
    warningFg: AppColors.warningFg,
    infoBg: AppColors.infoBg,
    infoFg: AppColors.infoFg,
    dangerBg: AppColors.dangerBg,
    dangerFg: AppColors.dangerFg,
    neutralBg: AppColors.neutralBg,
    neutralFg: AppColors.neutralFg,
  );
  static const dark = AppColorTokens(
    primary: Color(0xFF63CFD2),
    primaryDark: Color(0xFF8AE0E1),
    primaryLight: Color(0xFF8AE0E1),
    primarySoft: Color(0xFF173B3F),
    secondary: Color(0xFF7CCBFA),
    secondarySoft: Color(0xFF17364A),
    scaffoldBg: Color(0xFF101719),
    surface: Color(0xFF182225),
    surfaceSubtle: Color(0xFF202C30),
    border: Color(0xFF304044),
    borderStrong: Color(0xFF46585D),
    textPrimary: Color(0xFFE7F0F1),
    textSecondary: Color(0xFFB4C4C7),
    textMuted: Color(0xFF8FA2A6),
    successBg: Color(0xFF15372C),
    successFg: Color(0xFF6EE7B7),
    warningBg: Color(0xFF3A3017),
    warningFg: Color(0xFFFCD34D),
    infoBg: Color(0xFF172E47),
    infoFg: Color(0xFF93C5FD),
    dangerBg: Color(0xFF3D2223),
    dangerFg: Color(0xFFFCA5A5),
    neutralBg: Color(0xFF283438),
    neutralFg: Color(0xFFB4C4C7),
  );
  @override
  AppColorTokens copyWith({
    Color? primary,
    Color? primaryDark,
    Color? primaryLight,
    Color? primarySoft,
    Color? secondary,
    Color? secondarySoft,
    Color? scaffoldBg,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? successBg,
    Color? successFg,
    Color? warningBg,
    Color? warningFg,
    Color? infoBg,
    Color? infoFg,
    Color? dangerBg,
    Color? dangerFg,
    Color? neutralBg,
    Color? neutralFg,
  }) => AppColorTokens(
    primary: primary ?? this.primary,
    primaryDark: primaryDark ?? this.primaryDark,
    primaryLight: primaryLight ?? this.primaryLight,
    primarySoft: primarySoft ?? this.primarySoft,
    secondary: secondary ?? this.secondary,
    secondarySoft: secondarySoft ?? this.secondarySoft,
    scaffoldBg: scaffoldBg ?? this.scaffoldBg,
    surface: surface ?? this.surface,
    surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    textMuted: textMuted ?? this.textMuted,
    successBg: successBg ?? this.successBg,
    successFg: successFg ?? this.successFg,
    warningBg: warningBg ?? this.warningBg,
    warningFg: warningFg ?? this.warningFg,
    infoBg: infoBg ?? this.infoBg,
    infoFg: infoFg ?? this.infoFg,
    dangerBg: dangerBg ?? this.dangerBg,
    dangerFg: dangerFg ?? this.dangerFg,
    neutralBg: neutralBg ?? this.neutralBg,
    neutralFg: neutralFg ?? this.neutralFg,
  );
  @override
  AppColorTokens lerp(ThemeExtension<AppColorTokens>? other, double t) {
    if (other is! AppColorTokens) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColorTokens(
      primary: mix(primary, other.primary),
      primaryDark: mix(primaryDark, other.primaryDark),
      primaryLight: mix(primaryLight, other.primaryLight),
      primarySoft: mix(primarySoft, other.primarySoft),
      secondary: mix(secondary, other.secondary),
      secondarySoft: mix(secondarySoft, other.secondarySoft),
      scaffoldBg: mix(scaffoldBg, other.scaffoldBg),
      surface: mix(surface, other.surface),
      surfaceSubtle: mix(surfaceSubtle, other.surfaceSubtle),
      border: mix(border, other.border),
      borderStrong: mix(borderStrong, other.borderStrong),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
      successBg: mix(successBg, other.successBg),
      successFg: mix(successFg, other.successFg),
      warningBg: mix(warningBg, other.warningBg),
      warningFg: mix(warningFg, other.warningFg),
      infoBg: mix(infoBg, other.infoBg),
      infoFg: mix(infoFg, other.infoFg),
      dangerBg: mix(dangerBg, other.dangerBg),
      dangerFg: mix(dangerFg, other.dangerFg),
      neutralBg: mix(neutralBg, other.neutralBg),
      neutralFg: mix(neutralFg, other.neutralFg),
    );
  }
}
