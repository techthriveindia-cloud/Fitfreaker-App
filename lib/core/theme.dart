import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Exact prototype tokens (fitfreaker-new-app/client/src/theme.css).
/// Mahesh: "This exact I need" — do not drift from these values.
abstract final class FFColors {
  static const bg = Color(0xFF050807); // --bg
  static const surface = Color(0xFF0F1511); // --surface
  static const surface2 = Color(0xFF141B16); // --surface2
  static const well = Color(0xFF0A0F0C); // --well
  static const sheet = Color(0xFF0D120F); // Sheet panel bg
  static const text = Color(0xFFFFFFFF);
  static const muted = Color(0xFFB4C3B7); // --dim
  static const border = Color(0xFF1E2A22); // --border
  static const accent = Color(0xFF8FE000); // --accent
  static const accent2 = Color(0xFFA6F750); // --accent2
  static const accentSoft = Color(0xFF14240A); // --accent-soft
  static const accentSoft2 = Color(0xFF1D3A0A); // --accent-soft2
  static const onAccent = Color(0xFF0A1400); // --on-accent
  static const danger = Color(0xFFFCA5A5); // --danger
  static const dangerSoft = Color(0xFFFECACA);
  static const dangerBg = Color(0xFF450A0A);
  static const dangerBorder = Color(0xFF7F1D1D);
  static const warning = Color(0xFFFBBF24);
  static const warningSoft = Color(0xFFFCD34D);
  static const warningPale = Color(0xFFFDE68A);
  static const warningBg = Color(0xFF171204);
  static const surfaceAlt = Color(0xFF101613);
  static const green = accent;
  static const placeholder = Color(0xFF93A596);
  static const barTrack = Color(0xFF223028);
}

/// Single native design source (prototype fitfreaker-new-app, 2026-12-30).
/// All screens must use these tokens; do not hard-code button sizes.
abstract final class FFDesign {
  // ONE design system for Client + Trainer (Mahesh 2027-01-01:
  // "Maintain consistency entire app"). Typography is exactly four
  // sizes at the PROTOTYPE compact scale (docs/PROTOTYPE_TOKEN_DIFF.md):
  // header/title 20, section 16, body 14, caption 12. The previous
  // 28/20/16/12 scale inflated every screen vs the prototype (build 13
  // screenshot: nav + type too big / not fitted). Only graphical hero
  // numbers (gauge %, calorie ring, splash/auth display) may exceed
  // textTitle, with an explicit size at that call site. Buttons are
  // the prototype 15px standard, not textBody.
  static const textTitle = 20.0;
  static const textSection = 16.0;
  static const textBody = 14.0;
  static const textCaption = 12.0;
  // Spacing grid (4pt): xs/sm/md/lg/xl/xxl.
  static const spaceXs = 4.0;
  static const spaceSm = 8.0;
  static const spaceMd = 12.0;
  static const spaceLg = 16.0;
  static const spaceXl = 20.0;
  static const spaceXxl = 24.0;
  // Radii: pill controls, cards, sheets, fields, inner tiles, small.
  static const radiusPill = 999.0;
  static const radiusInner = 12.0;
  static const radiusSmall = 6.0;
  // Prototype icon centre: 15 most-used, 18 header/chevron, 23 nav.
  static const iconSm = 15.0;
  static const iconMd = 18.0;
  static const iconLg = 23.0;
  // Compact prototype standard (2026-12-31): 48px buttons, p-3.5 cards.
  static const buttonHeight = 48.0;
  static const buttonFontSize = 15.0;
  static const buttonPaddingH = 20.0;
  static const fieldHeight = 52.0;
  static const pagePadding = 20.0;
  static const cardPadding = 14.0;
  static const sectionGap = 20.0;
  static const itemGap = 12.0;
  static const headerTitleSize = textTitle;
  static const headerActionSize = 40.0;
  // Bottom nav, exact prototype (App.tsx nav + .ff-bottomnav):
  // wrapper px-20 / mb-12 / max-w-520, bar radius 20 padding 6
  // well@0.95 blur 18 border, tab min-h-56 radius 20 py-8 gap-4,
  // icon 23, label 11 bold leading-none.
  static const navMaxWidth = 520.0;
  static const navRadius = 20.0;
  static const navPadding = 6.0;
  static const navTabMinHeight = 56.0;
  static const navLabelSize = 11.0;
  static const cardRadius = 20.0;
  static const sheetRadius = 28.0;
  static const fieldRadius = 16.0;
  static const minTapTarget = 44.0;
}

/// ff-card gradient: linear-gradient(165deg, surface2 0%, surface 52%)
const ffCardGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [FFColors.surface, FFColors.surface],
  stops: [0, 1],
);

/// ff-pkg-recommended gradient.
const ffPkgGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [FFColors.accentSoft, FFColors.surface],
  stops: [0, 0.7],
);

/// Body radial lime glows over --bg (theme.css body background).
class FFBackground extends StatelessWidget {
  const FFBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(color: FFColors.bg),
    child: SizedBox.expand(child: child),
  );
}

ThemeData? _ffThemeCache;

/// Memoized: ThemeData is immutable and this was rebuilt on every
/// MaterialApp build. Same tokens, same instance.
ThemeData ffTheme() => _ffThemeCache ??= _buildFFTheme();

ThemeData _buildFFTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  // Prototype font stack (theme.css): -apple-system/system-ui first —
  // there is NO Plus Jakarta Sans in the prototype, so bundling it would
  // diverge. Null fontFamily = SF on iOS, Roboto on Android, matching
  // the prototype stack order exactly.
  const body = TextStyle(
    color: FFColors.text,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  return base.copyWith(
    scaffoldBackgroundColor: FFColors.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: FFColors.accent,
      selectionColor: FFColors.accent.withValues(alpha: 0.35),
      selectionHandleColor: FFColors.accent,
    ),
    colorScheme: const ColorScheme.dark(
      primary: FFColors.accent,
      onPrimary: FFColors.onAccent,
      surface: FFColors.surface,
      onSurface: FFColors.text,
      error: FFColors.danger,
    ),
    textTheme: TextTheme(
      displayLarge: body.copyWith(
        fontSize: FFDesign.textTitle,
        height: 1.3,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.54,
      ),
      headlineLarge: body.copyWith(
        fontSize: FFDesign.textTitle,
        height: 1.3,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.45,
      ),
      headlineMedium: body.copyWith(
        fontSize: FFDesign.textTitle,
        height: 1.25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.39,
      ),
      headlineSmall: body.copyWith(
        fontSize: FFDesign.textTitle,
        height: 1.3,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.36,
      ),
      titleLarge: body.copyWith(
        fontSize: FFDesign.textSection,
        height: 1.3,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
      titleMedium: body.copyWith(
        fontSize: FFDesign.textSection,
        height: 1.3,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.25,
      ),
      titleSmall: body.copyWith(
        fontSize: FFDesign.textBody,
        height: 1.35,
        fontWeight: FontWeight.w800,
      ),
      bodyLarge: body.copyWith(fontSize: FFDesign.textBody, height: 1.3),
      bodyMedium: body.copyWith(fontSize: FFDesign.textBody, height: 1.3),
      bodySmall: body.copyWith(
        fontSize: FFDesign.textCaption,
        height: 1.3,
        color: FFColors.muted,
      ),
      labelLarge: body.copyWith(
        fontSize: FFDesign.textBody,
        height: 1.25,
        fontWeight: FontWeight.w800,
      ),
      labelMedium: body.copyWith(
        fontSize: FFDesign.textCaption,
        height: 1.3,
        fontWeight: FontWeight.w700,
      ),
      labelSmall: body.copyWith(
        fontSize: FFDesign.textCaption,
        height: 1.3,
        fontWeight: FontWeight.w800,
      ),
    ),
    iconTheme: const IconThemeData(
      color: FFColors.text,
      size: FFDesign.iconMd,
    ),
    cardTheme: const CardThemeData(
      color: FFColors.surface,
      margin: EdgeInsets.zero,
      elevation: 0,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: FFColors.bg,
      foregroundColor: FFColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    // Button standard (prototype 2026-12-31): primary/secondary are 48 tall,
    // 15px extrabold, one line. Stacked buttons are full-width at call sites.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: FFColors.accent,
        foregroundColor: FFColors.onAccent,
        disabledBackgroundColor: FFColors.accent.withValues(alpha: 0.5),
        disabledForegroundColor: FFColors.onAccent.withValues(alpha: 0.7),
        minimumSize: const Size(0, FFDesign.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        elevation: 0,
        shadowColor: Colors.transparent,
        textStyle: const TextStyle(
          fontSize: FFDesign.buttonFontSize,
          height: 1.25,
          fontWeight: FontWeight.w800,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
      ),
    ),
    // Secondary: same 48 / 15 extrabold standard as primary.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: FFColors.surface,
        disabledForegroundColor: Colors.white.withValues(alpha: 0.5),
        side: const BorderSide(color: FFColors.border),
        minimumSize: const Size(0, FFDesign.buttonHeight),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        elevation: 0,
        textStyle: const TextStyle(
          fontSize: FFDesign.buttonFontSize,
          height: 1.25,
          fontWeight: FontWeight.w800,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: FFColors.accent,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontSize: FFDesign.buttonFontSize,
          height: 1.25,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: FFColors.surface,
      selectedColor: FFColors.accent,
      labelStyle: const TextStyle(
        fontSize: FFDesign.textCaption,
        height: 1.25,
        fontWeight: FontWeight.w800,
      ),
      side: const BorderSide(color: FFColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    // Fields: 52 tall, text vertically centred + left aligned. A tight
    // 1.25 line-height (not 1.5) keeps glyphs centred in the box.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: FFColors.well,
      isDense: false,
      constraints: const BoxConstraints(minHeight: FFDesign.fieldHeight),
      labelStyle: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption),
      // Prototype inputCls is 16px semibold — explicit, not textBody,
      // so the compact body scale does not shrink field text/hints.
      hintStyle: const TextStyle(
        color: FFColors.placeholder,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.5,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        borderSide: const BorderSide(color: FFColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        borderSide: const BorderSide(color: FFColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        borderSide: const BorderSide(color: FFColors.accent),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        borderSide: const BorderSide(color: FFColors.danger),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: FFColors.accentSoft,
      contentTextStyle: const TextStyle(
        color: FFColors.text,
        fontSize: FFDesign.textBody,
        height: 1.3,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        side: BorderSide(color: FFColors.accent.withValues(alpha: 0.5)),
      ),
      insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: FFColors.sheet,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.sheetRadius)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: FFColors.sheet,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: FFColors.border,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: FFColors.accent,
      linearTrackColor: FFColors.barTrack,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? FFColors.onAccent
            : FFColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? FFColors.accent
            : FFColors.surface2,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(FFColors.border),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? FFColors.accent
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(FFColors.onAccent),
      side: const BorderSide(color: FFColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusSmall)),
    ),
    radioTheme: const RadioThemeData(
      fillColor: WidgetStatePropertyAll(FFColors.accent),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: FFColors.accent,
      inactiveTrackColor: Color(0xFF33463A),
      thumbColor: FFColors.accent,
      overlayColor: Color(0x298FE000),
      trackHeight: 6,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: const WidgetStatePropertyAll(Color(0xFF2C3D31)),
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(FFDesign.radiusPill),
    ),
  );
}
