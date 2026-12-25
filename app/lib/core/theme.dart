import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// GuardRails "refined glass terminal" palette, ported from the mobile PWA.
class AppColors {
  AppColors._();

  static const bg = Color(0xFF05070D);
  static const bg1 = Color(0xFF0A0F1A);
  static const surface = Color(0xFF0E1421);
  static const surface2 = Color(0xFF121A2B);
  static const surfaceSolid = Color(0xFF101726);

  static const ink = Color(0xFFDFE6F2);
  static const inkStrong = Color(0xFFF1F5FB);
  static const inkSoft = Color(0xFF9AA8C0);
  static const inkMute = Color(0xFF65738C);

  static const brand = Color(0xFF8B9CFF);
  static const brandSoft = Color(0xFFAAB6FF);
  static const brandDeep = Color(0xFF5B6CFF);
  static const teal = Color(0xFF5EEAD4);

  static const up = Color(0xFF35D6A4);
  static const down = Color(0xFFFB7185);
  static const warn = Color(0xFFF6C266);
  static const orange = Color(0xFFF6A54A);
  static const blue = Color(0xFF5B8CFF);

  static const line = Color(0x12FFFFFF);
  static const lineStrong = Color(0x21FFFFFF);
  static const glass = Color(0x0AFFFFFF);
  static const glassHi = Color(0x14FFFFFF);

  static const upSoft = Color(0x1F35D6A4);
  static const downSoft = Color(0x1FFB7185);
  static const brandSoftBg = Color(0x228B9CFF);
  static const warnSoft = Color(0x1FF6C266);

  static const chartBg = Color(0xFF080D16);
  static const chartGrid = Color(0xFF151D2B);
  static const chartAxis = Color(0xFF6E7C93);
}

class AppGradients {
  AppGradients._();

  static const brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7C8CFF), Color(0xFF4E5DF2)],
  );

  static const buy = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF3BE0AE), Color(0xFF1FA987)],
  );

  static const sell = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF8296), Color(0xFFE1526A)],
  );

  static const glass = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x0FFFFFFF), Color(0x05FFFFFF)],
  );

  static const header = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xCC172033), Color(0xBD0A0F1A)],
  );

  static const brandMark = RadialGradient(
    center: Alignment(-0.6, -0.8),
    radius: 1.3,
    colors: [Color(0x6B8B9CFF), Color(0x225EEAD4), Color(0x08FFFFFF)],
  );
}

class AppText {
  AppText._();

  static const _family = 'Manrope';
  static const _mono = 'JetBrainsMono';

  static const h1 = TextStyle(
    fontFamily: _family,
    fontSize: 26,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.9,
    height: 1.1,
    color: AppColors.inkStrong,
  );

  static const h2 = TextStyle(
    fontFamily: _family,
    fontSize: 19,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.45,
    height: 1.2,
    color: AppColors.inkStrong,
  );

  static const h3 = TextStyle(
    fontFamily: _family,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    height: 1.25,
    color: AppColors.inkStrong,
  );

  static const body = TextStyle(
    fontFamily: _family,
    fontSize: 13.5,
    fontWeight: FontWeight.w500,
    height: 1.45,
    color: AppColors.ink,
  );

  static const bodySoft = TextStyle(
    fontFamily: _family,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.45,
    color: AppColors.inkSoft,
  );

  static const small = TextStyle(
    fontFamily: _family,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: AppColors.inkSoft,
  );

  static const micro = TextStyle(
    fontFamily: _family,
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.7,
    height: 1.2,
    color: AppColors.inkMute,
  );

  static const label = TextStyle(
    fontFamily: _family,
    fontSize: 12.5,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.1,
    color: AppColors.ink,
  );

  static const button = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.15,
    color: Colors.white,
  );

  static const mono = TextStyle(
    fontFamily: _mono,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.25,
    color: AppColors.ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const monoSmall = TextStyle(
    fontFamily: _mono,
    fontSize: 10.5,
    fontWeight: FontWeight.w500,
    height: 1.2,
    color: AppColors.inkSoft,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const monoBig = TextStyle(
    fontFamily: _mono,
    fontSize: 21,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.6,
    height: 1.15,
    color: AppColors.inkStrong,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const monoHero = TextStyle(
    fontFamily: _mono,
    fontSize: 28,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.9,
    height: 1.1,
    color: AppColors.inkStrong,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: 'Manrope',
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: AppColors.surface,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.brand,
        onPrimary: Colors.white,
        secondary: AppColors.teal,
        onSecondary: Color(0xFF042019),
        surface: AppColors.surface,
        onSurface: AppColors.ink,
        error: AppColors.down,
        onError: Colors.white,
        outline: AppColors.lineStrong,
      ),
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
    );

    return base.copyWith(
      textTheme: base.textTheme
          .apply(bodyColor: AppColors.ink, displayColor: AppColors.inkStrong)
          .copyWith(
            headlineMedium: AppText.h1,
            titleLarge: AppText.h2,
            titleMedium: AppText.h3,
            bodyMedium: AppText.body,
            bodySmall: AppText.bodySoft,
            labelLarge: AppText.label,
            labelSmall: AppText.micro,
          ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: AppColors.ink),
        titleTextStyle: AppText.h3,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.line),
        ),
        titleTextStyle: AppText.h3,
        contentTextStyle: AppText.bodySoft,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF172133),
        contentTextStyle: AppText.body,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.lineStrong),
        ),
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.glass,
        hintStyle: AppText.bodySoft.copyWith(color: AppColors.inkMute),
        labelStyle: AppText.small,
        floatingLabelStyle: AppText.small.copyWith(color: AppColors.brandSoft),
        prefixIconColor: AppColors.inkMute,
        suffixIconColor: AppColors.inkMute,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.brand, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.down, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.down, width: 1.4),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        thickness: 1,
        space: 1,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.brandSoft,
          textStyle: AppText.label,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      iconTheme: const IconThemeData(color: AppColors.inkSoft, size: 20),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.brand,
        linearTrackColor: AppColors.line,
        circularTrackColor: AppColors.line,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.line),
        ),
        textStyle: AppText.small,
      ),
    );
  }
}
