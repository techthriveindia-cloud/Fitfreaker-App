import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/store.dart';
import '../features/auth/auth_service.dart';
import 'common.dart';

/// Exact prototype entry flow (App.tsx SplashScreen/LoginScreen/
/// FirstTimeSetup + theme.css .ff-entry/.ff-splash-*/.ff-step-in/
/// .ff-shake/.ff-check-*). Dummy OTP 123456 labelled only on OTP screen.
///
/// Tailwind metrics used throughout: text-sm = 14/20, text-base = 16/24,
/// text-[15px]/text-[13px] inherit the 1.5 preflight line-height,
/// leading-relaxed = 1.625, leading-snug = 1.375, leading-tight = 1.25,
/// tracking-tight = -0.025em, tracking-wide = 0.025em.

const _stepCurve = Cubic(0.22, 1, 0.36, 1); // ff-step-in / splash leave

bool _reducedMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Lucide outline glyphs (24 viewBox, stroke) painted exactly, instead of
/// filled Material icons: arrow-right, arrow-left, check, x, user,
/// chevron-down. Dumbbell has no Material outline equivalent and stays
/// LucideIcons.dumbbell (see _roleToggle).
enum _Glyph { arrowRight, arrowLeft, check, x, user, chevronDown }

class _Lucide extends StatelessWidget {
  const _Lucide(
    this.glyph, {
    required this.size,
    required this.color,
    this.strokeWidth = 2,
  });
  final _Glyph glyph;
  final double size;
  final Color color;
  final double strokeWidth; // in 24-unit viewBox terms, like Lucide
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LucidePainter(glyph, color, strokeWidth),
  );
}

class _LucidePainter extends CustomPainter {
  _LucidePainter(this.glyph, this.color, this.strokeWidth);
  final _Glyph glyph;
  final Color color;
  final double strokeWidth;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path line(List<Offset> pts) {
      final p = Path()..moveTo(pts.first.dx * s, pts.first.dy * s);
      for (final pt in pts.skip(1)) {
        p.lineTo(pt.dx * s, pt.dy * s);
      }
      return p;
    }

    switch (glyph) {
      case _Glyph.arrowRight:
        canvas.drawPath(line(const [Offset(5, 12), Offset(19, 12)]), paint);
        canvas.drawPath(
          line(const [Offset(12, 5), Offset(19, 12), Offset(12, 19)]),
          paint,
        );
      case _Glyph.arrowLeft:
        canvas.drawPath(line(const [Offset(19, 12), Offset(5, 12)]), paint);
        canvas.drawPath(
          line(const [Offset(12, 19), Offset(5, 12), Offset(12, 5)]),
          paint,
        );
      case _Glyph.check:
        canvas.drawPath(
          line(const [Offset(20, 6), Offset(9, 17), Offset(4, 12)]),
          paint,
        );
      case _Glyph.x:
        canvas.drawPath(line(const [Offset(18, 6), Offset(6, 18)]), paint);
        canvas.drawPath(line(const [Offset(6, 6), Offset(18, 18)]), paint);
      case _Glyph.chevronDown:
        canvas.drawPath(
          line(const [Offset(6, 9), Offset(12, 15), Offset(18, 9)]),
          paint,
        );
      case _Glyph.user:
        canvas.drawCircle(Offset(12 * s, 7 * s), 4 * s, paint);
        final p = Path()
          ..moveTo(19 * s, 21 * s)
          ..lineTo(19 * s, 19 * s)
          ..cubicTo(19 * s, 16.79 * s, 17.21 * s, 15 * s, 15 * s, 15 * s)
          ..lineTo(9 * s, 15 * s)
          ..cubicTo(6.79 * s, 15 * s, 5 * s, 16.79 * s, 5 * s, 19 * s)
          ..lineTo(5 * s, 21 * s);
        canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(_LucidePainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

/// ff-step-in: 340ms, opacity 0 + translateX(18px) -> none.
class _StepIn extends StatefulWidget {
  const _StepIn({super.key, required this.child});
  final Widget child;
  @override
  State<_StepIn> createState() => _StepInState();
}

class _StepInState extends State<_StepIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _stepCurve.transform(_c.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(18 * (1 - t), 0),
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}

/// ff-shake: 420ms, keyframes 0 / -7 / 6 / -4 / 3 / 0 px. Replays each
/// time [trigger] increments (prototype shakeKey).
class _Shake extends StatefulWidget {
  const _Shake({required this.trigger, required this.child});
  final int trigger;
  final Widget child;
  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  @override
  void didUpdateWidget(_Shake old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && widget.trigger > 0) {
      if (_reducedMotion(context)) return;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double get _dx {
    const pts = [
      (0.0, 0.0),
      (0.15, -7.0),
      (0.35, 6.0),
      (0.55, -4.0),
      (0.75, 3.0),
      (1.0, 0.0),
    ];
    final t = Curves.ease.transform(_c.value);
    for (var i = 1; i < pts.length; i++) {
      if (t <= pts[i].$1) {
        final (x0, y0) = pts[i - 1];
        final (x1, y1) = pts[i];
        return y0 + (y1 - y0) * ((t - x0) / (x1 - x0));
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) =>
        Transform.translate(offset: Offset(_dx, 0), child: child),
    child: widget.child,
  );
}

/// ff-splash-up / ff-fade-in: 600ms ease, opacity 0 + translateY(6px),
/// after [delayMs]. Used for splash wordmark/tagline and success copy.
class _FadeUp extends StatefulWidget {
  const _FadeUp({required this.delayMs, required this.child});
  final int delayMs;
  final Widget child;
  @override
  State<_FadeUp> createState() => _FadeUpState();
}

class _FadeUpState extends State<_FadeUp> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.delayMs + 600),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final total = widget.delayMs + 600;
      final raw = ((_c.value * total - widget.delayMs) / 600).clamp(0.0, 1.0);
      final t = Curves.ease.transform(raw);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}

/// ff-notice-in: 260ms, opacity 0 + translateY(-6px) scale(0.99).
class _NoticeIn extends StatefulWidget {
  const _NoticeIn({super.key, required this.child});
  final Widget child;
  @override
  State<_NoticeIn> createState() => _NoticeInState();
}

class _NoticeInState extends State<_NoticeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _stepCurve.transform(_c.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, -6 * (1 - t)),
          child: Transform.scale(scale: 0.99 + 0.01 * t, child: child),
        ),
      );
    },
    child: widget.child,
  );
}

/// OTP success check: SVG circle (r24/52, stroke 3) draws in 600ms,
/// check path (stroke 4) draws 420ms after a 460ms delay, round caps.
class _CheckDraw extends StatefulWidget {
  const _CheckDraw({this.size = 96});
  final double size;
  @override
  State<_CheckDraw> createState() => _CheckDrawState();
}

class _CheckDrawState extends State<_CheckDraw>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 880),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, __) => CustomPaint(
      size: Size.square(widget.size),
      painter: _CheckPainter(_c.value * 880),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.ms);
  final double ms;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 52;
    final circleT = Curves.ease.transform((ms / 600).clamp(0.0, 1.0));
    final pathT = Curves.ease.transform(((ms - 460) / 420).clamp(0.0, 1.0));
    final circlePaint = Paint()
      ..color = FFColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * s
      ..strokeCap = StrokeCap.round;
    if (circleT > 0) {
      // SVG dash starts at 3 o'clock and runs clockwise.
      canvas.drawArc(
        Rect.fromCircle(center: Offset(26 * s, 26 * s), radius: 24 * s),
        0,
        2 * math.pi * circleT,
        false,
        circlePaint,
      );
    }
    if (pathT > 0) {
      const pts = [Offset(15, 27), Offset(22.5, 34.5), Offset(37, 19)];
      final seg1 = (pts[1] - pts[0]).distance;
      final seg2 = (pts[2] - pts[1]).distance;
      var remaining = (seg1 + seg2) * pathT;
      final path = Path()..moveTo(pts[0].dx * s, pts[0].dy * s);
      if (remaining >= seg1) {
        path.lineTo(pts[1].dx * s, pts[1].dy * s);
        remaining -= seg1;
        final end = Offset.lerp(pts[1], pts[2], remaining / seg2)!;
        path.lineTo(end.dx * s, end.dy * s);
      } else {
        final end = Offset.lerp(pts[0], pts[1], remaining / seg1)!;
        path.lineTo(end.dx * s, end.dy * s);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = FFColors.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * s
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.ms != ms;
}

/// ff-sheet-in: 260ms, translateY(26px) + opacity .4 -> 1.
class _SheetIn extends StatefulWidget {
  const _SheetIn({required this.child});
  final Widget child;
  @override
  State<_SheetIn> createState() => _SheetInState();
}

class _SheetInState extends State<_SheetIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _stepCurve.transform(_c.value);
      return Opacity(
        opacity: 0.4 + 0.6 * t,
        child: Transform.translate(
          offset: Offset(0, 26 * (1 - t)),
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}

/// limeBtn as overridden on entry/onboarding CTAs: 48px button standard, px-5, gap-2, ArrowRight 19,
/// disabled:opacity-50. Entry CTAs are !shadow-none; the onboarding
/// footer keeps limeBtn's shadow-[0_8px_24px_rgba(143,224,0,0.28)].
/// Login passes a larger height/fontSize/arrowSize for its reference
/// CTA; the defaults keep every other caller unchanged.
Widget _limeCta(
  String label,
  VoidCallback? onTap, {
  bool busy = false,
  bool shadow = false,
  double height = FFDesign.buttonHeight,
  double fontSize = FFDesign.buttonFontSize,
  double arrowSize = 19,
}) {
  final button = SizedBox(
    width: double.infinity,
    height: height,
    child: FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: FFColors.accent,
        foregroundColor: FFColors.onAccent,
        disabledBackgroundColor: FFColors.accent.withValues(alpha: 0.5),
        disabledForegroundColor: FFColors.onAccent.withValues(alpha: 0.5),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
        minimumSize: Size(0, height),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          height: 1.25,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
        elevation: 0,
        shadowColor: Colors.transparent,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy) ...[
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: FFColors.onAccent,
                backgroundColor: FFColors.onAccent.withValues(alpha: 0.3),
              ),
            ),
            SizedBox(
              width: fontSize > FFDesign.textBody
                  ? FFDesign.spaceMd
                  : FFDesign.spaceSm,
            ),
          ],
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, softWrap: false),
            ),
          ),
          if (!busy) ...[
            SizedBox(
              width: fontSize > FFDesign.textBody
                  ? FFDesign.spaceMd
                  : FFDesign.spaceSm,
            ),
            _Lucide(
              _Glyph.arrowRight,
              size: arrowSize,
              color: onTap == null
                  ? FFColors.onAccent.withValues(alpha: 0.5)
                  : FFColors.onAccent,
            ),
          ],
        ],
      ),
    ),
  );
  if (!shadow || onTap == null) return button;
  return DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      boxShadow: [
        BoxShadow(
          color: FFColors.accent.withValues(alpha: 0.28),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: button,
  );
}

Widget _errorBox(String error, {Key? key}) => _NoticeIn(
  key: key,
  child: Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: FFColors.dangerBg.withValues(alpha: 0.4), // red-950/40
      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      border: Border.all(color: FFColors.dangerBorder), // red-900
    ),
    child: Text(
      error,
      style: const TextStyle(
        fontSize: FFDesign.textBody,
        fontWeight: FontWeight.w600,
        height: 1.5,
        color: FFColors.danger,
      ),
    ), // red-300
  ),
);

/// Entry frame: max-w-[430px] handset, full-bleed on a phone. On wider
/// screens the prototype shows the same gym photo blurred behind it.
/// resizeToAvoidBottomInset keeps the footer CTA above the keyboard
/// while the body scrolls.
class _EntryFrame extends StatelessWidget {
  const _EntryFrame({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: FFColors.bg,
    resizeToAvoidBottomInset: true,
    body: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final frame = Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: child,
            ),
          );
          if (constraints.maxWidth <= 430) return frame;
          return Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: 1.1,
                child: Image.asset(
                  'assets/brand/gym.jpg',
                  fit: BoxFit.cover,
                  opacity: const AlwaysStoppedAnimation(0.35),
                ),
              ),
              const ColoredBox(color: Color(0x8C050807)), // bg/55
              frame,
            ],
          );
        },
      ),
    ),
  );
}

/// Entry background (prototype .ff-entry): full-bleed gym photo at
/// objectPosition 62% center, ff-splash-bg scale 1.12 -> 1 over 2.4s,
/// gradient rgba(5,8,7,.28)->.58@38%->.92@78%->#050807, lime glow
/// accent/12 at the top (accent/10 on splash).
class _EntryBackground extends StatefulWidget {
  const _EntryBackground({required this.child, this.glowAlpha = 0.12});
  final Widget child;
  final double glowAlpha;
  @override
  State<_EntryBackground> createState() => _EntryBackgroundState();
}

class _EntryBackgroundState extends State<_EntryBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reducedMotion(context)) {
      _bg.value = 1;
    } else {
      _bg.forward();
    }
  }

  @override
  void dispose() {
    _bg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      AnimatedBuilder(
        animation: _bg,
        builder: (_, child) => Transform.scale(
          scale: 1.12 - 0.12 * Curves.easeOut.transform(_bg.value),
          child: child,
        ),
        child: Image.asset(
          'assets/brand/gym.jpg',
          fit: BoxFit.cover,
          alignment: const Alignment(0.24, 0),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x47050807), // rgba(5,8,7,0.28)
              Color(0x94050807), // rgba(5,8,7,0.58)
              Color(0xEB050807), // rgba(5,8,7,0.92)
              FFColors.bg,
            ],
            stops: [0, 0.38, 0.78, 1],
          ),
        ),
      ),
      Positioned(
        // h-80 w-80 disc, -top-40, blur-3xl: approximated with a radial
        // falloff over the disc plus its blur spread.
        top: -160 - 64,
        left: 0,
        right: 0,
        child: Center(
          child: SizedBox(
            width: 448,
            height: 448,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    FFColors.accent.withValues(alpha: widget.glowAlpha),
                    FFColors.accent.withValues(alpha: widget.glowAlpha),
                    FFColors.accent.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
      ),
      widget.child,
    ],
  );
}

/// Frosted glass surface (.ff-entry .bg-[var(--surface)]:
/// rgba(16,22,19,0.72) + backdrop blur(14px) saturate(1.2)) for the
/// entry toggle, phone field, OTP boxes and back button.
class _Glass extends StatelessWidget {
  const _Glass({
    required this.child,
    this.radius = FFDesign.fieldRadius,
    this.borderColor,
    this.ring = false,
  });
  final Widget child;
  final double radius;
  final Color? borderColor;
  final bool ring; // focus box-shadow 0 0 0 3px rgba(143,224,0,0.18)
  @override
  Widget build(BuildContext context) {
    // saturate(1.2) colour matrix
    const s = 1.2;
    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final sat = <double>[
      lr + (1 - lr) * s,
      lg - lg * s,
      lb - lb * s,
      0,
      0,
      lr - lr * s,
      lg + (1 - lg) * s,
      lb - lb * s,
      0,
      0,
      lr - lr * s,
      lg - lg * s,
      lb + (1 - lb) * s,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: ring
            ? [
                BoxShadow(
                  color: FFColors.accent.withValues(alpha: 0.18),
                  spreadRadius: 3,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            inner: ui.ColorFilter.matrix(sat),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: FFColors.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: borderColor ?? FFColors.border),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Client/Trainer pill toggle over the photo (welcome + login):
/// grid-cols-2 rounded-full border bg-surface p-1; buttons px-2,
/// text-sm font-extrabold, transition-colors. Welcome adds icons
/// (User/Dumbbell 16, gap-1.5) and py-3. Login passes an explicit
/// height/inset/fontSize/fontWeight for its larger reference toggle;
/// the defaults keep the welcome toggle unchanged.
Widget _roleToggle({
  required String role,
  required ValueChanged<String> onPick,
  required bool icons,
  required bool longLabels,
  double? height,
  double inset = 4,
  double fontSize = FFDesign.textBody,
  FontWeight fontWeight = FontWeight.w800,
}) => _Glass(
  radius: FFDesign.radiusPill,
  child: Padding(
    padding: EdgeInsets.all(inset),
    child: Row(
      children: [
        for (final r in const ['user', 'trainer'])
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onPick(r),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: height == null ? null : height - inset * 2,
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: height != null ? 0 : (icons ? 12 : 10),
                ),
                decoration: BoxDecoration(
                  color: role == r ? FFColors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  boxShadow: role == r
                      ? [
                          BoxShadow(
                            color: FFColors.accent.withValues(alpha: 0.3),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icons) ...[
                      if (r == 'user')
                        _Lucide(
                          _Glyph.user,
                          size: 16,
                          color: role == r ? FFColors.onAccent : FFColors.muted,
                        )
                      else
                        Icon(
                          LucideIcons.dumbbell,
                          size: 16,
                          color: role == r ? FFColors.onAccent : FFColors.muted,
                        ),
                      const SizedBox(width: FFDesign.spaceSm),
                    ],
                    Flexible(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 150),
                        style: TextStyle(
                          fontSize: fontSize,
                          fontWeight: fontWeight,
                          height: fontSize == FFDesign.textBody ? 20 / 14 : 1.2,
                          color: role == r ? FFColors.onAccent : FFColors.muted,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            longLabels
                              ? (r == 'user' ? "I'm a client" : "I'm a trainer")
                              : (r == 'user' ? 'Client' : 'Trainer'),
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  ),
);

/// Splash: fixed inset-0 overlay. Logo pops in (700ms
/// cubic-bezier(0.34,1.56,0.64,1), scale .7 + translateY 14 + fade),
/// wordmark/tagline fade up at 120/220ms, bar fills in 1.25s. After a
/// 650ms minimum (250ms reduced-motion) or a tap it slides up out
/// (-translate-y-full, 500ms) and only then hands over.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _logo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final AnimationController _bar = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  late final AnimationController _leave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  Timer? _timer;
  bool _started = false;
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduced = _reducedMotion(context);
    if (reduced) {
      _logo.value = 1;
      _bar.value = 1;
    } else {
      _logo.forward();
      _bar.forward();
    }
    _timer = Timer(Duration(milliseconds: reduced ? 250 : 650), _startLeave);
  }

  void _startLeave() {
    if (!mounted || _leaving) return;
    _leaving = true;
    _timer?.cancel();
    if (_reducedMotion(context)) {
      widget.onDone();
      return;
    }
    _leave.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _logo.dispose();
    _bar.dispose();
    _leave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: false,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _startLeave,
          child: AnimatedBuilder(
            animation: _leave,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, -height * _stepCurve.transform(_leave.value)),
              child: child,
            ),
            child: _EntryBackground(
              glowAlpha: 0.10,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedBuilder(
                        animation: _logo,
                        builder: (_, child) {
                          final t = const Cubic(
                            0.34,
                            1.56,
                            0.64,
                            1,
                          ).transform(_logo.value);
                          return Opacity(
                            opacity: _logo.value.clamp(0.0, 1.0),
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - t)),
                              child: Transform.scale(
                                scale: 0.7 + 0.3 * t,
                                child: child,
                              ),
                            ),
                          );
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(FFDesign.sheetRadius),
                          child: Image.asset(
                            'assets/brand/logo.jpg',
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceXl),
                      const _FadeUp(
                        delayMs: 120,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: 'FIT'),
                              TextSpan(
                                text: 'FREAKER',
                                style: TextStyle(color: FFColors.accent),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: FFDesign.textTitle,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            letterSpacing: 0.7, // tracking-wide
                            color: FFColors.text,
                          ),
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      const _FadeUp(
                        delayMs: 220,
                        child: Text(
                          'Train \u00b7 Track \u00b7 Transform',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w600,
                            height: 20 / 14,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Container(
                        width: 96,
                        height: 4,
                        decoration: BoxDecoration(
                          color: FFColors.text.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        alignment: Alignment.centerLeft,
                        child: AnimatedBuilder(
                          animation: _bar,
                          builder: (_, __) => FractionallySizedBox(
                            widthFactor: Curves.ease
                                .transform(_bar.value)
                                .clamp(0.0, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: FFColors.accent,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Slide {
  const _Slide(this.title, this.accent);
  final String title;
  final String accent;
}

/// Benefit lines under the welcome headline (prototype slides 2-3).
const _userSlides = [
  _Slide('Train at your gym.', 'Coached by FitFreaker.'),
  _Slide('Indian diet plans,', 'meal by meal.'),
  _Slide('See your', 'transformation.'),
];
const _trainerSlides = [
  _Slide('Coach clients,', 'online or at their gym.'),
  _Slide('Assign workout + diet', 'plans in minutes.'),
  _Slide('Monitor every', 'client, every day.'),
];

/// HARNESS-ONLY: the prototype opens straight on Login; this screen
/// is kept only for the app.dart design harness route.
/// Welcome (clean entry): logo, headline, two benefit lines,
/// Client/Trainer choice, Get started — over the gym photo background.
/// No cards, Skip or carousel. Content is vertically centred in the
/// space above the footer and scrolls on short screens (375x667).
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.initialRole,
    required this.onRole,
  });
  final String initialRole;
  final ValueChanged<String> onRole;
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late String _role = widget.initialRole;
  @override
  Widget build(BuildContext context) {
    final trainer = _role == 'trainer';
    final slides = trainer ? _trainerSlides : _userSlides;
    return _EntryFrame(
      child: _EntryBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 32,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(0.0, constraints.maxHeight - 64),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                              child: Image.asset(
                                'assets/brand/logo.jpg',
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceXl),
                            const Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: 'FIT'),
                                  TextSpan(
                                    text: 'FREAKER',
                                    style: TextStyle(color: FFColors.accent),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                                height: 20 / 14,
                                letterSpacing: 2.52, // tracking-[0.18em]
                                color: FFColors.text,
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceMd),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: trainer
                                        ? 'Coach clients,\n'
                                        : 'Train at your gym.\n',
                                  ),
                                  TextSpan(
                                    text: trainer
                                        ? 'online or at their gym.'
                                        : 'Coached by FitFreaker.',
                                    style: const TextStyle(
                                      color: FFColors.accent,
                                    ),
                                  ),
                                ],
                              ),
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                                letterSpacing: -0.8, // tracking-tight
                                color: FFColors.text,
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceMd),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: Text(
                                trainer
                                    ? 'Clients, workout and diet plans, and daily monitoring \u2014 in one app.'
                                    : 'Personal coaching, Indian diet plans and progress tracking \u2014 in one app.',
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  height: 1.625,
                                  color: FFColors.muted,
                                ),
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceXxl),
                            _StepIn(
                              key: ValueKey(_role),
                              child: Column(
                                children: [
                                  for (var i = 1; i < slides.length; i++) ...[
                                    if (i > 1) const SizedBox(height: FFDesign.spaceMd),
                                    Row(
                                      children: [
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: const BoxDecoration(
                                            color: FFColors.accent,
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: const _Lucide(
                                            _Glyph.check,
                                            size: 12,
                                            strokeWidth: 3.5,
                                            color: FFColors.onAccent,
                                          ),
                                        ),
                                        const SizedBox(width: FFDesign.spaceMd),
                                        Expanded(
                                          child: Text(
                                            '${slides[i].title} ${slides[i].accent}',
                                            style: const TextStyle(
                                              fontSize: FFDesign.textBody,
                                              fontWeight: FontWeight.w700,
                                              height: 20 / 14,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 32),
                            _roleToggle(
                              role: _role,
                              icons: true,
                              longLabels: true,
                              onPick: (r) {
                                if (r == _role) return;
                                HapticFeedback.lightImpact();
                                setState(() => _role = r);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: _limeCta('Get started', () {
                    HapticFeedback.lightImpact();
                    widget.onRole(_role);
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Login auto-detect + OTP + success, exact prototype copy/layout.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.store,
    required this.role,
    required this.onBack,
    required this.onVerified,
    this.onSwitchRole,
  });
  final FFStore store;
  final String role;
  final VoidCallback onBack;
  final void Function(String phone, bool isNew) onVerified;
  final ValueChanged<String>? onSwitchRole;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _phoneFocus = FocusNode();
  final _auth = DummyAuthService();
  final _errorKey = GlobalKey();
  bool _terms = false;
  String _view = 'login'; // login | otp | success
  bool _sending = false;
  String _error = '';
  int _shake = 0;
  String _successKind = 'welcome';

  String get _digits => _phone.text.replaceAll(RegExp(r'\D'), '');
  bool get _valid => RegExp(r'^[6-9]\d{9}$').hasMatch(_digits);
  bool get _exists =>
      _valid && widget.store.account(_digits, widget.role) != null;
  bool get _trainer => widget.role == 'trainer';

  String _format(String d) =>
      d.length > 5 ? '${d.substring(0, 5)} ${d.substring(5)}' : d;

  @override
  void initState() {
    super.initState();
    // Prototype prefills ff-last-phone; terms are never pre-ticked.
    final last = '${widget.store.db['lastPhone'] ?? ''}'.replaceAll(
      RegExp(r'\D'),
      '',
    );
    if (last.isNotEmpty) {
      _phone.text = _format(last.length > 10 ? last.substring(0, 10) : last);
    }
    _phoneFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(LoginScreen old) {
    super.didUpdateWidget(old);
    if (old.role != widget.role) _error = ''; // switchRole clears the error
  }

  @override
  void dispose() {
    _phone.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  void _fail(String msg) {
    HapticFeedback.vibrate();
    setState(() {
      _error = msg;
      _shake++;
    });
    // An error must be seen, not hidden below the fold under the CTA.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _errorKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    if (!_valid) {
      _fail('Enter a valid 10-digit Indian mobile number.');
      Future<void>.delayed(const Duration(milliseconds: 60), () {
        if (mounted) _phoneFocus.requestFocus();
      });
      return;
    }
    if (!_terms) {
      _fail('Accept the Terms and Privacy Policy to continue.');
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _error = '';
      _sending = true;
    });
    try {
      await _auth.sendOtp(_digits);
    } catch (_) {
      // Sanitized: never surface provider/auth internals to the UI.
      if (!mounted) return;
      setState(() => _sending = false);
      _fail('Could not send OTP. Please try again.');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    setState(() {
      _sending = false;
      _view = 'otp';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_view == 'otp') {
      return OtpScreen(
        phone: _digits,
        isNew: !_exists,
        auth: _auth,
        onBack: (focusPhone) {
          setState(() {
            _error = '';
            _view = 'login';
          });
          // Prototype Edit refocuses the phone field; back arrow does not.
          if (focusPhone) {
            Future<void>.delayed(const Duration(milliseconds: 80), () {
              if (mounted) _phoneFocus.requestFocus();
            });
          }
        },
        onVerified: () {
          setState(() {
            _successKind = _exists
                ? (widget.store.account(_digits, widget.role)?['onboarded'] ==
                          true
                      ? 'welcome'
                      : 'resume')
                : 'new';
            _view = 'success';
          });
          // Prototype remembers last role/phone + onboarding seen on verify.
          widget.store.db['lastPhone'] = _digits;
          widget.store.db['lastRole'] = widget.role;
          widget.store.db['onboardingSeen'] = true;
          Timer(const Duration(milliseconds: 500), () {
            if (mounted) widget.onVerified(_digits, !_exists);
          });
        },
      );
    }
    if (_view == 'success') {
      return _EntryFrame(
        child: _EntryBackground(
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _CheckDraw(size: 96),
                    const SizedBox(height: FFDesign.spaceXxl),
                    _FadeUp(
                      delayMs: 350,
                      child: Text(
                        _successKind == 'new'
                            ? 'Account created!'
                            : _successKind == 'resume'
                            ? 'Welcome back!'
                            : "You're in!",
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: FFDesign.textTitle,
                          fontWeight: FontWeight.w800,
                          height: 1.25,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    _FadeUp(
                      delayMs: 450,
                      child: Text(
                        _successKind == 'new'
                            ? "Let's set up your profile\u2026"
                            : _successKind == 'resume'
                            ? "Let's finish setting up your account\u2026"
                            : 'Opening ${_trainer ? 'Trainer App' : 'User App'}\u2026',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          height: 1.5,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Login, prototype layout at compact explicit sizes (insulated
    // from design-token changes): TRAIN-TRACK-TRANSFORM pill,
    // 33px headline, 15px subtitle, 36px feature chips in one row,
    // glass card (48px Client/Trainer toggle, 52px +91 phone field,
    // 12px helper, 13px Terms tick), then the 52px lime CTA below
    // the card. Fits one 390x844 screen without scrolling; the
    // ListView remains so small screens / the keyboard never overflow.
    // Existing account: Welcome back / Account found / Sign in.
    // New or empty numbers keep the same layout and copy states.
    final helper = _digits.isNotEmpty && !_valid
        ? (_digits.length < 10
              ? '${10 - _digits.length} more digit${10 - _digits.length > 1 ? 's' : ''} to go'
              : 'Indian mobile numbers start with 6, 7, 8 or 9')
        : _exists
        ? 'Account found'
        : _valid
        ? 'New number — account will be created'
        : "We'll send a 6-digit OTP.";
    // Prototype chips are the same in both apps. Flex shares keep all
    // three on one row at phone widths; the label scales down a touch
    // on narrow screens instead of wrapping or overflowing.
    const chips = [
      (LucideIcons.dumbbell, 'Workout', 11),
      (LucideIcons.salad, 'Diet', 8),
      (LucideIcons.heartPulse, 'Health reports', 16),
    ];
    return _EntryFrame(
      child: _EntryBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              20,
              24,
              20,
              20 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Shake(
                    trigger: _shake,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _StepIn(
                          key: ValueKey(widget.role),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.45,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: FFColors.text.withValues(
                                          alpha: 0.14,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: FFColors.accent,
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: FFColors.accent
                                                    .withValues(alpha: 0.45),
                                                blurRadius: 6,
                                                spreadRadius: 1,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Text(
                                          'TRAIN \u00b7 TRACK \u00b7 TRANSFORM',
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            height: 1.2,
                                            letterSpacing: 1.6,
                                            color: Color(0xE6FFFFFF),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                _exists
                                    ? 'Welcome back'
                                    : _valid
                                    ? 'Create your account'
                                    : 'Your fitness, one app.',
                                style: const TextStyle(
                                  fontSize: 33,
                                  fontWeight: FontWeight.w800,
                                  height: 1.12,
                                  letterSpacing: -0.8,
                                  color: FFColors.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Enter your mobile number to continue.',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  height: 1.4,
                                  color: FFColors.muted,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Row(
                                children: [
                                  for (var i = 0; i < chips.length; i++) ...[
                                    if (i > 0) const SizedBox(width: 8),
                                    Expanded(
                                      flex: chips[i].$3,
                                      child: _FadeUp(
                                        delayMs: 120 + i * 90,
                                        child: Container(
                                          height: 36,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.45,
                                            ),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: FFColors.text.withValues(
                                                alpha: 0.12,
                                              ),
                                            ),
                                          ),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  chips[i].$1,
                                                  size: 15,
                                                  color: FFColors.accent,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  chips[i].$2,
                                                  maxLines: 1,
                                                  softWrap: false,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    height: 1.2,
                                                    color: FFColors.text,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _SheetIn(
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x8C000000),
                                  blurRadius: 32,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: BackdropFilter(
                                filter: ui.ImageFilter.blur(
                                  sigmaX: 24,
                                  sigmaY: 24,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: FFColors.text.withValues(
                                        alpha: 0.12,
                                      ),
                                    ),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        FFColors.text.withValues(alpha: 0.09),
                                        FFColors.text.withValues(alpha: 0),
                                      ],
                                      stops: const [0, 0.42],
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _roleToggle(
                                        role: widget.role,
                                        icons: false,
                                        longLabels: false,
                                        height: 48,
                                        inset: 4,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        onPick: (r) {
                                          if (r == widget.role) return;
                                          HapticFeedback.lightImpact();
                                          widget.onSwitchRole?.call(r);
                                        },
                                      ),
                                      const SizedBox(height: 18),
                                      const Text(
                                        'Mobile number',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                          color: FFColors.text,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      _Glass(
                                        radius: 16,
                                        borderColor: _phoneFocus.hasFocus
                                            ? FFColors.accent
                                            : _error.isNotEmpty && !_valid
                                            ? const Color(0xFF991B1B) // red-800
                                            : null,
                                        child: SizedBox(
                                          height: 52,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: [
                                                const Text(
                                                  '+91',
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w800,
                                                    height: 1.2,
                                                    color: FFColors.text,
                                                  ),
                                                ),
                                                Container(
                                                  width: 1,
                                                  height: 24,
                                                  margin:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                      ),
                                                  color: FFColors.text
                                                      .withValues(alpha: 0.16),
                                                ),
                                                Expanded(
                                                  child: TextField(
                                                    textAlign: TextAlign.left,
                                                    textAlignVertical:
                                                        TextAlignVertical
                                                            .center,
                                                    cursorHeight: 20,
                                                    strutStyle:
                                                        const StrutStyle(
                                                          fontSize: 16,
                                                          height: 1.2,
                                                          forceStrutHeight:
                                                              true,
                                                        ),
                                                    controller: _phone,
                                                    focusNode: _phoneFocus,
                                                    keyboardType:
                                                        TextInputType.number,
                                                    textInputAction:
                                                        TextInputAction.send,
                                                    autofillHints: const [
                                                      AutofillHints
                                                          .telephoneNumberNational,
                                                    ],
                                                    scrollPadding:
                                                        const EdgeInsets.only(
                                                          bottom: 96,
                                                        ),
                                                    inputFormatters: [
                                                      FilteringTextInputFormatter
                                                          .digitsOnly,
                                                    ],
                                                    onSubmitted: (_) => _send(),
                                                    onChanged: (v) {
                                                      final d = v.replaceAll(
                                                        RegExp(r'\D'),
                                                        '',
                                                      );
                                                      final capped =
                                                          d.length > 10
                                                          ? d.substring(0, 10)
                                                          : d;
                                                      final formatted = _format(
                                                        capped,
                                                      );
                                                      if (formatted != v) {
                                                        _phone
                                                            .value = TextEditingValue(
                                                          text: formatted,
                                                          selection:
                                                              TextSelection.collapsed(
                                                                offset:
                                                                    formatted
                                                                        .length,
                                                              ),
                                                        );
                                                      }
                                                      setState(
                                                        () => _error = '',
                                                      );
                                                    },
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      height: 1.2,
                                                      letterSpacing: 0.5,
                                                      color: FFColors.text,
                                                    ),
                                                    decoration:
                                                        const InputDecoration(
                                                          hintText:
                                                              '10-digit number',
                                                          hintStyle: TextStyle(
                                                            fontSize: 16,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            height: 1.2,
                                                            color: FFColors
                                                                .placeholder,
                                                          ),
                                                          filled: false,
                                                          // isCollapsed drops the theme's
                                                          // min-height/content padding that
                                                          // pushed digits above centre.
                                                          isCollapsed: true,
                                                          constraints:
                                                              BoxConstraints(
                                                                minHeight: 0,
                                                              ),
                                                          border:
                                                              InputBorder.none,
                                                          enabledBorder:
                                                              InputBorder.none,
                                                          focusedBorder:
                                                              InputBorder.none,
                                                          contentPadding:
                                                              EdgeInsets.zero,
                                                        ),
                                                  ),
                                                ),
                                                if (_digits.isNotEmpty &&
                                                    !_valid) ...[
                                                  const SizedBox(width: 10),
                                                  GestureDetector(
                                                    behavior:
                                                        HitTestBehavior.opaque,
                                                    onTap: () {
                                                      setState(
                                                        () => _phone.clear(),
                                                      );
                                                      _phoneFocus
                                                          .requestFocus();
                                                    },
                                                    child: Container(
                                                      width: 36,
                                                      height: 36,
                                                      decoration:
                                                          const BoxDecoration(
                                                            color: FFColors
                                                                .surface2,
                                                            shape:
                                                                BoxShape.circle,
                                                          ),
                                                      alignment:
                                                          Alignment.center,
                                                      child: const _Lucide(
                                                        _Glyph.x,
                                                        size: 14,
                                                        color: FFColors.muted,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                                if (_valid) ...[
                                                  const SizedBox(width: 10),
                                                  const Icon(
                                                    LucideIcons.circleCheck,
                                                    size: 20,
                                                    color: FFColors.accent,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 16,
                                          ),
                                          child: Row(
                                            children: [
                                              if (_exists) ...[
                                                const Icon(
                                                  LucideIcons.circleCheck,
                                                  size: 14,
                                                  color: FFColors.accent,
                                                ),
                                                const SizedBox(width: 6),
                                              ] else if (_valid) ...[
                                                const Icon(
                                                  LucideIcons.sparkles,
                                                  size: 14,
                                                  color: FFColors.accent,
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  helper,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    height: 1.3,
                                                    color: FFColors.muted,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          HapticFeedback.lightImpact();
                                          setState(() {
                                            _terms = !_terms;
                                            _error = '';
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 4,
                                          ),
                                          child: Row(
                                            children: [
                                              AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 150,
                                                ),
                                                width: 22,
                                                height: 22,
                                                decoration: BoxDecoration(
                                                  color: _terms
                                                      ? FFColors.accent
                                                      : Colors.black.withValues(
                                                          alpha: 0.25,
                                                        ),
                                                  borderRadius:
                                                      BorderRadius.circular(7),
                                                  border: Border.all(
                                                    color: _terms
                                                        ? FFColors.accent
                                                        : FFColors.text
                                                              .withValues(
                                                                alpha: 0.28,
                                                              ),
                                                  ),
                                                ),
                                                alignment: Alignment.center,
                                                child: _terms
                                                    ? const _Lucide(
                                                        _Glyph.check,
                                                        size: 14,
                                                        strokeWidth: 3.2,
                                                        color:
                                                            FFColors.onAccent,
                                                      )
                                                    : null,
                                              ),
                                              const SizedBox(width: 10),
                                              const Expanded(
                                                child: Text.rich(
                                                  TextSpan(
                                                    children: [
                                                      TextSpan(
                                                        text: 'I accept the ',
                                                      ),
                                                      TextSpan(
                                                        text: 'Terms',
                                                        style: TextStyle(
                                                          color: FFColors.text,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                      TextSpan(text: ' and '),
                                                      TextSpan(
                                                        text: 'Privacy Policy',
                                                        style: TextStyle(
                                                          color: FFColors.text,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    color: FFColors.muted,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (_error.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        _errorBox(_error, key: _errorKey),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  _limeCta(
                    _sending
                        ? 'Sending OTP\u2026'
                        : _exists
                        ? 'Sign in'
                        : 'Continue with OTP',
                    _sending ? null : _send,
                    busy: _sending,
                    shadow: true,
                    height: 52,
                    fontSize: 15,
                    arrowSize: 19,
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

class OtpScreen extends StatefulWidget {
  const OtpScreen({
    super.key,
    required this.phone,
    required this.isNew,
    required this.auth,
    required this.onBack,
    required this.onVerified,
  });
  final String phone;
  final bool isNew;
  final AuthService auth;
  final ValueChanged<bool> onBack; // true = Edit (refocus phone)
  final VoidCallback onVerified;
  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _controllers = List.generate(6, (_) => TextEditingController());
  final _focus = List.generate(6, (_) => FocusNode());
  String _error = '';
  int _shake = 0;
  int _resendIn = 30;
  bool _verifying = false;
  bool _sending = false;
  int _attempts = 0;
  int _resends = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < _focus.length; i++) {
      final idx = i;
      _focus[i].addListener(() {
        if (mounted) setState(() {});
      });
      // Prototype onKeyDown: Backspace on an empty box moves to the
      // previous box without deleting it; arrows move between boxes.
      _focus[i].onKeyEvent = (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.backspace &&
            _controllers[idx].text.isEmpty &&
            idx > 0) {
          _focus[idx - 1].requestFocus();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft && idx > 0) {
          _focus[idx - 1].requestFocus();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight && idx < 5) {
          _focus[idx + 1].requestFocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      };
    }
    _startResend();
    Timer(const Duration(milliseconds: 380), () {
      if (mounted) _focus[0].requestFocus();
    });
  }

  void _startResend() {
    _timer?.cancel();
    _resendIn = 30;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn = _resendIn > 0 ? _resendIn - 1 : 0);
      if (_resendIn == 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  String get _code => _controllers.map((c) => c.text).join();
  String get _formattedPhone =>
      '${widget.phone.substring(0, 5)} ${widget.phone.substring(5)}';

  void _fail(String msg) {
    HapticFeedback.vibrate();
    setState(() {
      _error = msg;
      _shake++;
    });
  }

  Future<void> _verify() async {
    if (_verifying) return;
    if (_code.length != 6) {
      _fail('Enter the 6-digit OTP.');
      return;
    }
    if (_attempts >= 5) {
      _fail('Too many attempts. Go back and request a new OTP.');
      return;
    }
    setState(() => _verifying = true);
    bool ok;
    try {
      ok = await widget.auth.verifyOtp(widget.phone, _code);
    } catch (_) {
      ok = false; // sanitized generic failure below
    }
    if (!mounted) return;
    if (ok) {
      HapticFeedback.mediumImpact();
      widget.onVerified();
    } else {
      _attempts++;
      setState(() {
        _verifying = false;
        for (final c in _controllers) {
          c.clear();
        }
      });
      _fail(
        _attempts >= 5
            ? 'Too many attempts. Go back and request a new OTP.'
            : 'That code did not match. Check and try again.',
      );
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (mounted) _focus[0].requestFocus();
      });
    }
  }

  void _fill(String code, {int verifyDelayMs = 160}) =>
      _fillFrom(0, code, verifyDelayMs: verifyDelayMs, moveFocus: false);

  /// Prototype fillDigits(from, clean): paste fills from the box it was
  /// pasted into, truncates at 6, focus lands on min(from+len, 5).
  void _fillFrom(
    int from,
    String code, {
    int verifyDelayMs = 160,
    bool moveFocus = true,
  }) {
    final clean = code.replaceAll(RegExp(r'\D'), '');
    for (var j = 0; j < clean.length && from + j < 6; j++) {
      _controllers[from + j].text = clean[j];
    }
    setState(() => _error = '');
    if (moveFocus) {
      final target = from + clean.length > 5 ? 5 : from + clean.length;
      _focus[target].requestFocus();
    }
    if (_code.length == 6) {
      Timer(Duration(milliseconds: verifyDelayMs), _verify);
    }
  }

  Future<void> _resend() async {
    if (_resendIn > 0 || _sending || _verifying) return;
    if (_resends >= 3) {
      _fail('Too many resends. Go back and try again later.');
      return;
    }
    _resends++;
    _attempts = 0;
    HapticFeedback.lightImpact();
    setState(() => _sending = true);
    try {
      await widget.auth.sendOtp(widget.phone);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      _fail('Could not resend OTP. Please try again.');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = '';
      for (final c in _controllers) {
        c.clear();
      }
    });
    _startResend();
  }

  void _back({bool edit = false}) {
    HapticFeedback.lightImpact();
    for (final c in _controllers) {
      c.clear();
    }
    widget.onBack(edit);
  }

  @override
  Widget build(BuildContext context) => _EntryFrame(
    child: _EntryBackground(
      child: _StepIn(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _back,
                      child: const _Glass(
                        radius: FFDesign.radiusPill,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: _Lucide(
                              _Glyph.arrowLeft,
                              size: 19,
                              color: FFColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
                  children: [
                    const Text(
                      'Enter OTP',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        height: 1.12,
                        letterSpacing: -0.75,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Sent to ',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            color: FFColors.muted,
                            height: 1.625,
                          ),
                        ),
                        Text(
                          '+91 $_formattedPhone',
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            height: 1.625,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _back(edit: true),
                          child: const Text(
                            'Edit',
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              height: 1.625,
                              color: FFColors.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    _Shake(
                      trigger: _shake,
                      child: Row(
                        children: List.generate(6, (i) {
                          final focused = _focus[i].hasFocus;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: i == 5 ? 0 : 8),
                              child: _Glass(
                                ring: focused,
                                borderColor: focused
                                    ? FFColors.accent
                                    : _controllers[i].text.isNotEmpty
                                    ? FFColors.accent.withValues(alpha: 0.6)
                                    : null,
                                child: SizedBox(
                                  height: 56,
                                  child: TextField(
                                    controller: _controllers[i],
                                    focusNode: _focus[i],
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    textAlign: TextAlign.center,
                                    textAlignVertical: TextAlignVertical.center,
                                    autofillHints: i == 0
                                        ? const [AutofillHints.oneTimeCode]
                                        : null,
                                    scrollPadding: const EdgeInsets.only(
                                      bottom: 96,
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    cursorHeight: 24,
                                    strutStyle: const StrutStyle(
                                      fontSize: FFDesign.textSection,
                                      height: 1.1,
                                      forceStrutHeight: true,
                                    ),
                                    style: const TextStyle(
                                      fontSize: FFDesign.textSection,
                                      fontWeight: FontWeight.w800,
                                      height: 1.1,
                                    ),
                                    decoration: const InputDecoration(
                                      counterText: '',
                                      filled: false,
                                      isCollapsed: true,
                                      constraints: BoxConstraints(minHeight: 0),
                                      contentPadding: EdgeInsets.zero,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                    ),
                                    onSubmitted: (_) => _verify(),
                                    onChanged: (v) {
                                      final clean = v.replaceAll(
                                        RegExp(r'\D'),
                                        '',
                                      );
                                      if (clean.length > 1) {
                                        _fillFrom(i, clean);
                                        return;
                                      }
                                      _controllers[i].text = clean;
                                      // Keep cursor at end so the next
                                      // keystroke replaces via fill.
                                      _controllers[i].selection =
                                          TextSelection.collapsed(
                                            offset: clean.length,
                                          );
                                      setState(() => _error = '');
                                      if (clean.isNotEmpty && i < 5) {
                                        _focus[i + 1].requestFocus();
                                      }
                                      // Deleting a filled digit stays in
                                      // this box (prototype); only
                                      // Backspace on empty moves back.
                                      if (_code.length == 6) {
                                        Timer(
                                          const Duration(milliseconds: 160),
                                          _verify,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: FFDesign.spaceLg),
                      _errorBox(_error),
                    ],
                    const SizedBox(height: FFDesign.spaceXxl),
                    Row(
                      children: [
                        const Text(
                          "Didn't receive it?",
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            height: 1.5,
                            color: FFColors.muted,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _resend,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              _sending
                                  ? 'Sending\u2026'
                                  : _resendIn > 0
                                  ? 'Resend in 0:${_resendIn.toString().padLeft(2, '0')}'
                                  : 'Resend OTP',
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                height: 1.5,
                                fontWeight:
                                    _resendIn > 0 || _sending || _verifying
                                    ? FontWeight.w700
                                    : FontWeight.w800,
                                color: _resendIn > 0 || _sending || _verifying
                                    ? FFColors.muted
                                    : FFColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _fill(DummyAuthService.dummyCode, verifyDelayMs: 320);
                        },
                        child: const Text(
                          'Testing \u2014 tap to autofill ${DummyAuthService.dummyCode}',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            height: 1.5,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                  child: _limeCta(
                    _verifying ? 'Verifying\u2026' : 'Verify & Continue',
                    _code.length == 6 && !_verifying && !_sending
                        ? _verify
                        : null,
                    busy: _verifying,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// FirstTimeSetup field label: text-[11px] font-extrabold uppercase
/// tracking-[0.08em] text-dim, input below with pt-1.5.
Widget _ftueLabel(String label) => Text(
  label.toUpperCase(),
  style: const TextStyle(
    fontSize: FFDesign.textCaption,
    fontWeight: FontWeight.w800,
    height: 1.5,
    letterSpacing: 0.88,
    color: FFColors.muted,
  ),
);

/// inputCls: min-h-[50px] rounded-2xl border bg-well px-3.5 py-3
/// text-[15px], focus border accent + 3px ring rgba(143,224,0,0.18).
class _FtueField extends StatefulWidget {
  const _FtueField({
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
    this.onChanged,
    this.maxLines = 1,
    this.textInputAction,
    this.autofillHints,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final TextInputAction? textInputAction;
  final List<String>? autofillHints;
  @override
  State<_FtueField> createState() => _FtueFieldState();
}

class _FtueFieldState extends State<_FtueField> {
  final _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      borderSide: BorderSide(
        color: _focus.hasFocus ? FFColors.accent : FFColors.border,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ftueLabel(widget.label),
        const SizedBox(height: FFDesign.spaceSm),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            boxShadow: _focus.hasFocus
                ? [
                    BoxShadow(
                      color: FFColors.accent.withValues(alpha: 0.18),
                      spreadRadius: 3,
                    ),
                  ]
                : null,
          ),
          child: TextField(
            textAlign: TextAlign.left,
            textAlignVertical: widget.maxLines > 1
                ? TextAlignVertical.top
                : TextAlignVertical.center,
            controller: widget.controller,
            focusNode: _focus,
            keyboardType: widget.keyboardType,
            textInputAction:
                widget.textInputAction ??
                (widget.maxLines > 1
                    ? TextInputAction.newline
                    : TextInputAction.next),
            autofillHints: widget.autofillHints,
            onChanged: widget.onChanged,
            maxLines: widget.maxLines,
            // Stored-input bound (name/bio/etc.): prevents unbounded
            // local-DB/UI payloads. Counter hidden to keep design.
            maxLength: widget.maxLines > 1 ? 1000 : 200,
            scrollPadding: const EdgeInsets.only(bottom: 120),
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              height: 1.25,
              color: FFColors.text,
            ),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: const TextStyle(
                fontSize: FFDesign.textBody,
                height: 1.25,
                color: FFColors.placeholder,
              ),
              filled: true,
              fillColor: FFColors.well,
              isDense: false,
              constraints: BoxConstraints(
                minHeight: widget.maxLines > 1 ? 72 : FFDesign.fieldHeight,
              ),
              counterText: '',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 16,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: border,
            ),
          ),
        ),
      ],
    );
  }
}

/// Select rendered with inputCls in the prototype.
Widget _ftueSelect(
  String label,
  String value,
  List<String> options,
  ValueChanged<String> onPick,
) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    _ftueLabel(label),
    const SizedBox(height: FFDesign.spaceSm),
    Container(
      height: FFDesign.fieldHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: DropdownButton<String>(
        value: value,
        isExpanded: true,
        alignment: Alignment.centerLeft,
        underline: const SizedBox.shrink(),
        dropdownColor: FFColors.surface,
        icon: const _Lucide(
          _Glyph.chevronDown,
          size: 18,
          color: FFColors.muted,
        ),
        style: const TextStyle(fontSize: FFDesign.textBody, height: 1.25, color: FFColors.text),
        items: options
            .map((o) => DropdownMenuItem(value: o, child: Text(o)))
            .toList(),
        onChanged: (v) {
          if (v != null) onPick(v);
        },
      ),
    ),
  ],
);

/// FirstTimeSetup chip: rounded-full px-3.5 py-2.5 text-sm
/// font-extrabold (40 tall), transition-colors.
Widget _ftueChip(
  String label,
  bool active,
  VoidCallback onTap, {
  double? minWidth,
}) => GestureDetector(
  behavior: HitTestBehavior.opaque,
  onTap: onTap,
  child: AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    constraints: BoxConstraints(minWidth: minWidth ?? 0, minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: active ? FFColors.accent : FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: active ? null : Border.all(color: FFColors.border),
    ),
    child: Text(
      label,
      maxLines: 1,
      style: TextStyle(
        fontSize: FFDesign.textBody,
        fontWeight: FontWeight.w800,
        height: 20 / 14,
        color: active ? FFColors.onAccent : FFColors.muted,
      ),
    ),
  ),
);

/// Prototype TSeg: grid gap-1 rounded-full border bg-surface p-1;
/// options px-1 py-2.5 text-[13px] font-extrabold whitespace-nowrap.
Widget _ftueSeg(
  List<String> options,
  String value,
  ValueChanged<String> onChange,
) => Container(
  padding: const EdgeInsets.all(4),
  decoration: BoxDecoration(
    color: FFColors.surface,
    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    border: Border.all(color: FFColors.border),
  ),
  child: Row(
    children: [
      for (var i = 0; i < options.length; i++) ...[
        if (i > 0) const SizedBox(width: FFDesign.spaceXs),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChange(options[i]),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: options[i] == value
                    ? FFColors.accent
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              ),
              child: Text(
                options[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.5,
                  color: options[i] == value
                      ? FFColors.onAccent
                      : FFColors.muted,
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  ),
);

/// FirstTimeSetup 6-step flow (prototype FirstTimeSetup):
/// client Welcome -> Goal -> Targets -> Gym -> Photos -> Ready;
/// trainer Welcome -> Profile -> Service -> Availability -> Photos
/// -> Ready. Gym/Photos are optional (skip links); finishing marks
/// the account onboarded. [initialStep]/[onClose] let the Home FTUE
/// checklist replay a single step; [onDestination] receives the
/// Ready choice ('find' | 'home' | 'clients') when wired.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.store,
    required this.onDone,
    this.initialStep = 0,
    this.onClose,
    this.onDestination,
  });
  final FFStore store;
  final VoidCallback onDone;
  final int initialStep;
  final VoidCallback? onClose;
  final ValueChanged<String>? onDestination;
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late int _step = widget.initialStep.clamp(0, 5);
  String _error = '';
  final _scroll = ScrollController();
  final _errorKey = GlobalKey();
  final _name = TextEditingController();
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _target = TextEditingController();
  final _specialty = TextEditingController();
  final _experience = TextEditingController();
  final _transformations = TextEditingController();
  final _languages = TextEditingController();
  final _bio = TextEditingController();
  final _area = TextEditingController();
  final _city = TextEditingController();
  final _radius = TextEditingController(text: '8');
  final _sessionPrice = TextEditingController();
  final _travelFee = TextEditingController();
  final _consultFee = TextEditingController();
  final _gymName = TextEditingController();
  final _gymAddress = TextEditingController();
  final _slotTime = TextEditingController();
  String _chosenGymName = '';
  String _chosenGymAddress = '';
  String _photoPath = '';
  String _coverPath = '';
  String _slotError = '';
  String _goal = 'Muscle gain';
  String _level = 'Beginner';
  int _freq = 4;
  String _gender = 'Male';
  String _activity = 'Moderate';
  String _food = 'Non-vegetarian';
  final Set<String> _modes = {'Online Training', 'Offline Training'};
  final Set<String> _days = {'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'};
  final Set<String> _slots = {
    '06:00 AM',
    '07:00 AM',
    '08:00 AM',
    '10:00 AM',
    '05:00 PM',
    '06:00 PM',
    '07:00 PM',
    '08:00 PM',
  };

  bool get _trainer => widget.store.isTrainer;
  List<String> get _labels => _trainer
      ? const [
          'Welcome',
          'Profile',
          'Service',
          'Availability',
          'Photos',
          'Ready',
        ]
      : const ['Welcome', 'Goal', 'Targets', 'Gym', 'Photos', 'Ready'];
  String get _firstName {
    final n = _name.text.trim();
    return n.isEmpty ? (_trainer ? 'Coach' : 'Athlete') : n.split(' ').first;
  }

  int get _steps => _labels.length;

  static const _goals = [
    'Weight loss',
    'Fat loss',
    'Muscle gain',
    'Weight gain',
    'Strength',
    'General fitness',
    'Body recomposition',
  ];
  static const _goalHelp = {
    'Weight loss': 'Bring the scale down steadily with food + training.',
    'Fat loss': 'Lose body fat while keeping your muscle and strength.',
    'Muscle gain': 'Build visible muscle with training and enough protein.',
    'Weight gain': 'Gain healthy weight with a calorie surplus.',
    'Strength': 'Get stronger on the main lifts, week by week.',
    'General fitness': 'Energy, stamina and all-round health.',
    'Body recomposition':
        'Lose fat and build muscle at the same time — slower, steady change.',
  };

  @override
  void initState() {
    super.initState();
    final me = widget.store.me;
    if (me == null) return;
    String v(String k) => '${me[k] ?? ''}'.trim();
    _name.text = v('name');
    if (_goals.contains(v('goal'))) _goal = v('goal');
    if (['Beginner', 'Intermediate', 'Advanced'].contains(v('level'))) {
      _level = v('level');
    }
    final freq = (me['frequency'] as num?)?.toInt();
    if (freq != null && freq >= 2 && freq <= 6) _freq = freq;
    _age.text = v('age') == '0' ? '' : v('age');
    if (['Male', 'Female', 'Other'].contains(v('gender'))) {
      _gender = v('gender');
    }
    _height.text = v('heightCm') == '0' ? '' : v('heightCm');
    _weight.text = v('weightKg') == '0' ? '' : v('weightKg');
    _target.text = v('targetWeightKg');
    if ([
      'Sedentary',
      'Light',
      'Moderate',
      'Active',
      'Athlete',
    ].contains(v('activity'))) {
      _activity = v('activity');
    }
    if ([
      'Vegetarian',
      'Non-vegetarian',
      'Vegan',
      'Eggetarian',
    ].contains(v('foodPreference'))) {
      _food = v('foodPreference');
    }
    _specialty.text = v('specialty');
    _experience.text = v('experienceYears').isNotEmpty
        ? v('experienceYears')
        : v('experience');
    if (_experience.text == '0') _experience.text = '';
    _transformations.text = v('transformations') == '0'
        ? ''
        : v('transformations');
    _languages.text = v('languages');
    _bio.text = v('bio');
    _area.text = v('area').isNotEmpty ? v('area') : v('serviceArea');
    _city.text = v('city');
    if (v('radiusKm').isNotEmpty) _radius.text = v('radiusKm');
    _sessionPrice.text = v('sessionPrice') == '0' ? '' : v('sessionPrice');
    _travelFee.text = v('travelFee') == '0' ? '' : v('travelFee');
    _consultFee.text = v('consultFee') == '0' ? '' : v('consultFee');
    final modes = me['modes'];
    if (modes is List && modes.isNotEmpty) {
      _modes
        ..clear()
        ..addAll(modes.map((e) => '$e'));
    }
    final days = me['workingDays'] ?? me['availabilityDays'];
    if (days is List && days.isNotEmpty) {
      _days
        ..clear()
        ..addAll(days.map((e) => '$e'));
    }
    final slots = me['slots'];
    if (slots is List && slots.isNotEmpty) {
      _slots
        ..clear()
        ..addAll(slots.map((e) => '$e'));
    }
    // A labelled TEST dummy gym is never presented as the user's gym.
    if (me['dummyGym'] != true && v('gymName').isNotEmpty) {
      _chosenGymName = v('gymName');
      _chosenGymAddress = v('gymAddress');
    }
    _photoPath = v('photoPath').isNotEmpty ? v('photoPath') : v('photoUrl');
    _coverPath = v('coverPath').isNotEmpty ? v('coverPath') : v('coverUrl');
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final c in [
      _name,
      _age,
      _height,
      _weight,
      _target,
      _specialty,
      _experience,
      _transformations,
      _languages,
      _bio,
      _area,
      _city,
      _radius,
      _sessionPrice,
      _travelFee,
      _consultFee,
      _gymName,
      _gymAddress,
      _slotTime,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  ({int kcal, int protein, int carbs, int fat, int bmr, int tdee})?
  get _estimate {
    final age = double.tryParse(_age.text);
    final h = double.tryParse(_height.text);
    final w = double.tryParse(_weight.text);
    if (age == null || h == null || w == null) return null;
    if (age < 10 || age > 100 || h < 100 || h > 250 || w < 30 || w > 300)
      return null;
    final bmr = (10 * w + 6.25 * h - 5 * age + (_gender == 'Female' ? -161 : 5))
        .round();
    const factors = {
      'Sedentary': 1.2,
      'Light': 1.375,
      'Moderate': 1.55,
      'Active': 1.725,
      'Athlete': 1.9,
    };
    final tdee = (bmr * (factors[_activity] ?? 1.55)).round();
    final g = _goal.toLowerCase();
    final adjust = (g.contains('loss') || g.contains('fat'))
        ? -400
        : (g.contains('gain') || g.contains('muscle'))
        ? 300
        : 0;
    final kcal = (tdee + adjust) < 1200 ? 1200 : tdee + adjust;
    final protein =
        (w *
                ((g.contains('muscle') ||
                        g.contains('gain') ||
                        g.contains('strength'))
                    ? 2
                    : 1.6))
            .round();
    final fat = (kcal * 0.25 / 9).round();
    var carbs = ((kcal - protein * 4 - fat * 9) / 4).round();
    if (carbs < 50) carbs = 50;
    return (
      kcal: kcal,
      protein: protein,
      carbs: carbs,
      fat: fat,
      bmr: bmr,
      tdee: tdee,
    );
  }

  static String _inr0(int n) {
    final s = '$n';
    if (s.length <= 3) return s;
    final tail = s.substring(s.length - 3);
    var head = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (head.length > 2) {
      parts.insert(0, head.substring(head.length - 2));
      head = head.substring(0, head.length - 2);
    }
    if (head.isNotEmpty) parts.insert(0, head);
    return [...parts, tail].join(',');
  }

  Widget _head(String title, String sub) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: FFDesign.textTitle,
          fontWeight: FontWeight.w800,
          height: 1.15,
          letterSpacing: -0.55,
        ),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        sub,
        style: const TextStyle(
          fontSize: FFDesign.textBody,
          color: FFColors.muted,
          height: 1.375,
        ),
      ),
    ],
  );

  bool _validate() {
    String? err;
    if (!_trainer) {
      if (_step == 1 && _name.text.trim().isEmpty) {
        err = "Enter your name so your trainer knows who they're coaching.";
      } else if (_step == 3 &&
          (_gymName.text.trim().isEmpty != _gymAddress.text.trim().isEmpty)) {
        err = 'Enter both the gym name and address, or leave both blank to add it later.';
      } else if (_step == 2 &&
          (_estimate == null ||
              (_target.text.trim().isNotEmpty &&
                  ((double.tryParse(_target.text) ?? 0) < 30 ||
                      (double.tryParse(_target.text) ?? 0) > 300)))) {
        err = 'Enter age (10–100), height (100–250 cm) and weight (30–300 kg) to set your targets.';
      }
    } else {
      if (_step == 1) {
        if (_name.text.trim().isEmpty) {
          err = 'Enter your name — clients see it on your coach card.';
        } else if ((_experience.text.trim().isNotEmpty &&
                ((double.tryParse(_experience.text) ?? -1) < 0 ||
                    (double.tryParse(_experience.text) ?? 61) > 60)) ||
            (_transformations.text.trim().isNotEmpty &&
                ((double.tryParse(_transformations.text) ?? -1) < 0 ||
                    (double.tryParse(_transformations.text) ?? 100001) >
                        100000))) {
          err = 'Experience and transformations must be numbers.';
        }
      } else if (_step == 2) {
        if (_modes.isEmpty) {
          err = 'Choose at least one way you coach — Online, Offline, or both.';
        } else if ((_radius.text.trim().isNotEmpty &&
                ((double.tryParse(_radius.text) ?? 0) < 1 ||
                    (double.tryParse(_radius.text) ?? 0) > 100)) ||
            [_sessionPrice, _travelFee, _consultFee].any(
              (c) =>
                  c.text.trim().isNotEmpty &&
                  ((double.tryParse(c.text) ?? -1) < 0 ||
                      (double.tryParse(c.text) ?? 1000001) > 1000000),
            )) {
          err = 'Radius and prices must be numbers (radius 1–100 km).';
        }
      } else if (_step == 3 && (_days.isEmpty || _slots.isEmpty)) {
        err = 'Pick at least one working day and one daily slot.';
      }
    }
    setState(() => _error = err ?? '');
    if (err != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _errorKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: const Duration(milliseconds: 300),
          );
        }
      });
    }
    return err == null;
  }

  void _goStep(int step) {
    setState(() {
      _step = step;
      _error = '';
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Prototype saves every onboarding step to the account record as it
  /// is completed (resume/checklist see it); only finishing onboards.
  static String _cap(String v, int n) =>
      v.trim().length <= n ? v.trim() : v.trim().substring(0, n);

  List<String> get _sortedSlots {
    int mins(String slot) {
      final m = RegExp(r'(\d+):(\d+)\s*(AM|PM)').firstMatch(slot);
      if (m == null) return 0;
      var h = int.parse(m.group(1)!) % 12;
      if (m.group(3) == 'PM') h += 12;
      return h * 60 + int.parse(m.group(2)!);
    }

    return _slots.toList()..sort((a, b) => mins(a).compareTo(mins(b)));
  }

  void _persistGym(Map<String, dynamic> me) {
    final name = _gymName.text.trim();
    final address = _gymAddress.text.trim();
    if (name.isNotEmpty && address.isNotEmpty) {
      final id =
          'gym-${widget.store.phone ?? ''}-${name.toLowerCase().hashCode}';
      final gyms = widget.store.db['gyms'];
      final entry = <String, dynamic>{
        'id': id,
        'name': _cap(name, 120),
        'address': _cap(address, 300),
        'lat': null,
        'lng': null,
        'accessNotes': '',
        'ownerKey': widget.store.phone ?? '',
      };
      if (gyms is List) {
        final i = gyms.indexWhere((g) => g is Map && g['id'] == id);
        if (i >= 0) {
          gyms[i] = entry;
        } else {
          gyms.add(entry);
        }
      } else {
        widget.store.db['gyms'] = <dynamic>[entry];
      }
      me['gymId'] = id;
      me['gymName'] = entry['name'];
      me['gymAddress'] = entry['address'];
      me.remove('dummyGym');
      _chosenGymName = entry['name'] as String;
      _chosenGymAddress = entry['address'] as String;
      _gymName.clear();
      _gymAddress.clear();
    } else if (_chosenGymName.isNotEmpty) {
      me['gymName'] = _chosenGymName;
      me['gymAddress'] = _chosenGymAddress;
      me.remove('dummyGym');
    }
  }

  void _persistPhotos(Map<String, dynamic> me) {
    if (_photoPath.isNotEmpty) {
      me['photoPath'] = _photoPath;
      me['photoUrl'] = _photoPath;
    }
    if (_coverPath.isNotEmpty) {
      me['coverPath'] = _coverPath;
      me['coverUrl'] = _coverPath;
    }
  }

  void _persistStep() {
    final me = widget.store.me;
    if (me == null) return;
    me['name'] = _cap(_name.text, 80);
    if (_step == 4) _persistPhotos(me);
    if (_trainer) {
      if (_step == 1) {
        me['specialty'] = _cap(_specialty.text, 120);
        me['experienceYears'] = double.tryParse(_experience.text) ?? 0;
        me['experience'] = me['experienceYears'];
        me['experience'] = me['experienceYears'];
        me['transformations'] = double.tryParse(_transformations.text) ?? 0;
        me['languages'] = _cap(_languages.text, 200);
        me['bio'] = _cap(_bio.text, 1000);
      } else if (_step == 2) {
        me['modes'] = _modes.toList();
        me['serviceArea'] = _cap(_area.text, 200);
        me['area'] = _cap(_area.text, 200);
        me['area'] = _cap(_area.text, 200);
        me['city'] = _cap(_city.text, 100);
        me['radiusKm'] = _radius.text.trim().isEmpty
            ? 8
            : double.tryParse(_radius.text) ?? 8;
        me['sessionPrice'] = double.tryParse(_sessionPrice.text) ?? 0;
        me['travelFee'] = double.tryParse(_travelFee.text) ?? 0;
        me['consultationFee'] = double.tryParse(_consultFee.text) ?? 0;
        me['consultFee'] = me['consultationFee'];
        me['consultFee'] = me['consultationFee'];
      } else if (_step == 3) {
        // Prototype saves days/slots in canonical DAYS/SLOTS order.
        me['availabilityDays'] = daysShort.where(_days.contains).toList();
        me['workingDays'] = me['availabilityDays'];
        me['slots'] = _sortedSlots;
      }
    } else if (_step == 3) {
      _persistGym(me);
    } else if (_step == 1) {
      me['goal'] = _goal;
      me['level'] = _level;
      me['workoutsPerWeek'] = _freq;
      me['frequency'] = _freq;
    } else if (_step == 2) {
      final est = _estimate;
      me['age'] = double.tryParse(_age.text) ?? 0;
      me['gender'] = _gender;
      me['heightCm'] = double.tryParse(_height.text) ?? 0;
      me['weightKg'] = double.tryParse(_weight.text) ?? 0;
      me['targetWeightKg'] = _target.text.trim().isEmpty
          ? null
          : double.tryParse(_target.text);
      me['activity'] = _activity;
      me['foodPreference'] = _food;
      if (est != null) {
        me['calorieTarget'] = est.kcal;
        me['proteinTarget'] = est.protein;
        me['carbsTarget'] = est.carbs;
        me['fatTarget'] = est.fat;
        me['bmr'] = est.bmr;
        me['tdee'] = est.tdee;
      }
      me['assessedAt'] = todayKey();
    }
    widget.store.save();
  }

  void _finish([String destination = 'home']) {
    final me = widget.store.me;
    if (me != null) {
      me['name'] = _cap(_name.text, 80);
      if (_trainer) {
        me['specialty'] = _cap(_specialty.text, 120);
        me['experienceYears'] = double.tryParse(_experience.text) ?? 0;
        me['transformations'] = double.tryParse(_transformations.text) ?? 0;
        me['languages'] = _cap(_languages.text, 200);
        me['bio'] = _cap(_bio.text, 1000);
        me['modes'] = _modes.toList();
        me['serviceArea'] = _cap(_area.text, 200);
        me['city'] = _cap(_city.text, 100);
        me['radiusKm'] = _radius.text.trim().isEmpty
            ? 8
            : double.tryParse(_radius.text) ?? 8;
        me['sessionPrice'] = double.tryParse(_sessionPrice.text) ?? 0;
        me['travelFee'] = double.tryParse(_travelFee.text) ?? 0;
        me['consultationFee'] = double.tryParse(_consultFee.text) ?? 0;
        me['availabilityDays'] = daysShort.where(_days.contains).toList();
        me['workingDays'] = me['availabilityDays'];
        me['slots'] = _sortedSlots;
      } else {
        _persistGym(me);
        final est = _estimate;
        me['goal'] = _goal;
        me['level'] = _level;
        me['workoutsPerWeek'] = _freq;
        me['frequency'] = _freq;
        me['age'] = double.tryParse(_age.text) ?? 0;
        me['gender'] = _gender;
        me['heightCm'] = double.tryParse(_height.text) ?? 0;
        me['weightKg'] = double.tryParse(_weight.text) ?? 0;
        me['targetWeightKg'] = _target.text.trim().isEmpty
            ? null
            : double.tryParse(_target.text);
        me['activity'] = _activity;
        me['foodPreference'] = _food;
        if (est != null) {
          me['calorieTarget'] = est.kcal;
          me['proteinTarget'] = est.protein;
          me['carbsTarget'] = est.carbs;
          me['fatTarget'] = est.fat;
          me['bmr'] = est.bmr;
          me['tdee'] = est.tdee;
        }
        me['assessedAt'] = todayKey();
        final w = double.tryParse(_weight.text);
        final alreadyLogged = widget.store
            .list('weights')
            .any(
              (r) =>
                  r['phone'] == widget.store.phone &&
                  r['date'] == todayKey() &&
                  r['kg'] == w,
            );
        if (w != null &&
            w > 0 &&
            widget.store.phone != null &&
            !alreadyLogged) {
          widget.store.addTo('weights', <String, dynamic>{
            'phone': widget.store.phone,
            'date': todayKey(),
            'kg': w,
          });
        }
      }
      _persistPhotos(me);
      me['onboarded'] = true;
      if (_trainer && me['approvalStatus'] == null)
        me['approvalStatus'] = 'pending';
      me[_trainer ? 'ftueTrainerDoneAt' : 'ftueClientDoneAt'] = todayKey();
    }
    widget.store.save();
    // Prototype finish notice (new-account wording).
    toast(
      context,
      _trainer
          ? 'Application submitted, $_firstName — Admin approval is needed '
                'before you go live and can take clients.'
          : 'Account created — welcome to FitFreaker, $_firstName.',
    );
    if (widget.onDestination != null) {
      widget.onDestination!(destination);
    } else {
      widget.onDone();
    }
  }

  Widget _bullet(IconData icon, String title, String sub) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: FFColors.accentSoft2,
            borderRadius: BorderRadius.circular(FFDesign.radiusInner),
          ),
          child: Icon(icon, size: 18, color: FFColors.accent),
        ),
        const SizedBox(width: FFDesign.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.375,
                ),
              ),
              Text(
                sub,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  color: FFColors.muted,
                  height: 1.375,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _welcomeStep() {
    final approved = widget.store.me?['approvalStatus'] == 'approved';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 160,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/brand/gym.jpg',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(color: FFColors.well),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0x59000000),
                      Color(0xE6000000),
                    ],
                    stops: [0, 0.55, 1],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: FFColors.accent, width: 2),
                      ),
                      child: Avatar(
                        _name.text.trim().isEmpty
                            ? 'FitFreaker'
                            : _name.text.trim(),
                        size: 56,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Eyebrow('New account onboarding'),
                            Text(
                              _trainer
                                  ? 'Welcome, Coach${_name.text.trim().isEmpty ? '' : ' $_firstName'}'
                                  : 'Welcome${_name.text.trim().isEmpty ? ' to FitFreaker' : ', $_firstName'}',
                              style: const TextStyle(
                                fontSize: FFDesign.textSection,
                                fontWeight: FontWeight.w800,
                                height: 1.25,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          _trainer
              ? "Your account is created. A few quick steps set up your coaching profile — how clients find you, where you coach and when you're available. Then Admin reviews your application: you go live only after approval."
              : 'Your account is created. A few quick steps set up your coaching — your goal, daily targets, gym and profile. Gym and photos are optional.',
          style: const TextStyle(
            fontSize: FFDesign.textBody,
            color: FFColors.muted,
            height: 1.375,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (!_trainer) ...[
          _bullet(
            LucideIcons.target,
            'Goal & daily targets',
            'Calories, protein and water set from your body and goal.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.mapPin,
            'Your gym',
            'Offline trainers are matched to the gym you train at.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.users,
            'Chat first, then enroll',
            'Ask a trainer your doubts before you pay for a package.',
          ),
        ] else ...[
          if (approved)
            _bullet(
              LucideIcons.users,
              'Clients enroll themselves',
              'Enquiries chat first; enrolled clients appear in Clients.',
            )
          else
            _bullet(
              LucideIcons.shieldCheck,
              'Admin approval first',
              'Submit your profile and documents — you go live in Get a Coach only after Admin approves you.',
            ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.clipboardList,
            'Assign workout + diet plans',
            'Per-set weights, exercise previews and meal-by-meal diet.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.chartColumn,
            'Monitor every day',
            'Diet adherence and workout progression inside each client.',
          ),
        ],
      ],
    );
  }

  Widget _gymStep() {
    final saved = widget.store
        .list('gyms')
        .where((g) => g['dummySeed'] != true)
        .where((g) => '${g['name'] ?? ''}' != _chosenGymName)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _head(
          'Where do you train?',
          "Offline trainers visit your gym, so they're matched to its area. Online coaching works anywhere — skip this if you only want online.",
        ),
        if (_chosenGymName.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: FFColors.accentSoft,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.accent.withValues(alpha: 0.5)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Icon(
                    LucideIcons.mapPin,
                    size: 20,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _chosenGymName,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.accent,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                            child: const Text(
                              'YOUR GYM',
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                color: FFColors.onAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        _chosenGymAddress,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          color: FFColors.muted,
                          height: 1.375,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (saved.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          _ftueLabel('Choose your gym'),
          const SizedBox(height: FFDesign.spaceSm),
          for (final g in saved) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _chosenGymName = '${g['name'] ?? ''}';
                _chosenGymAddress = '${g['address'] ?? ''}';
                _error = '';
              }),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FFColors.surface,
                  borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.mapPin,
                      size: 17,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${g['name'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${g['address'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              color: FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Text(
                      'Use this gym',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
          ],
        ],
        const SizedBox(height: FFDesign.spaceMd),
        _ftueLabel('Your gym not listed? Add it (optional)'),
        const SizedBox(height: FFDesign.spaceMd),
        _FtueField(
          controller: _gymName,
          label: 'Gym name',
          hint: 'e.g. Cult.fit Electronic City',
          onChanged: (_) => setState(() => _error = ''),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _FtueField(
          controller: _gymAddress,
          label: 'Gym address',
          hint: 'Street, area, city, PIN',
          onChanged: (_) => setState(() => _error = ''),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'You can change your gym anytime from Home or Account — upcoming offline sessions move with you and your trainer is notified.',
          style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted, height: 1.625),
        ),
      ],
    );
  }

  Future<void> _pickPhoto({required bool cover}) async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final cropped = await showFFPhotoCrop(
        context,
        path: picked.path,
        aspect: cover ? 3 : 1,
        title: cover ? 'Crop cover photo' : 'Crop profile photo',
      );
      if (!mounted) return;
      final path = cropped ?? picked.path;
      setState(() {
        if (cover) {
          _coverPath = path;
        } else {
          _photoPath = path;
        }
        _error = '';
      });
      final me = widget.store.me;
      if (me != null) {
        _persistPhotos(me);
        // Small photos also ride as base64 so other surfaces that read
        // photoBase64 (Home avatar) see them after a relaunch.
        if (!cover) {
          try {
            final bytes = await File(path).readAsBytes();
            if (bytes.length <= 350000) {
              me['photoBase64'] = base64Encode(bytes);
            }
          } catch (_) {
            // Path copy above still applies.
          }
        }
        widget.store.save();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = "Photo uploaded but couldn't save — try Continue again.",
        );
      }
    }
  }

  Widget _photoTile({
    required String label,
    required String path,
    required bool cover,
  }) {
    final has = path.isNotEmpty && File(path).existsSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ftueLabel(label),
        const SizedBox(height: FFDesign.spaceSm),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _pickPhoto(cover: cover),
          child: Container(
            height: cover ? 132 : 112,
            width: double.infinity,
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: has
                ? Image.file(File(path), fit: BoxFit.cover)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        LucideIcons.camera,
                        size: 24,
                        color: FFColors.accent,
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        cover ? 'Add cover photo' : 'Add profile picture',
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (has)
          Row(
            children: [
              TextButton(
                onPressed: () => _pickPhoto(cover: cover),
                child: const Text('Change photo'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  if (cover) {
                    _coverPath = '';
                  } else {
                    _photoPath = '';
                  }
                  final me = widget.store.me;
                  if (me != null) {
                    if (cover) {
                      me['coverPath'] = '';
                      me['coverUrl'] = '';
                    } else {
                      me['photoPath'] = '';
                      me['photoUrl'] = '';
                      me['photoBase64'] = '';
                    }
                    widget.store.save();
                  }
                }),
                child: const Text('Remove'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _photoStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _head(
        'Profile picture & cover',
        _trainer
            ? 'Users trust a coach they can see. These show on your coach card and profile in Get a Coach once Admin approves you.'
            : 'So your trainer recognises you in Clients and chat. Crop and adjust each photo after choosing it — or skip and add later in Account.',
      ),
      const SizedBox(height: FFDesign.spaceMd),
      _photoTile(label: 'Profile picture', path: _photoPath, cover: false),
      const SizedBox(height: FFDesign.spaceMd),
      _photoTile(label: 'Cover photo', path: _coverPath, cover: true),
      const SizedBox(height: FFDesign.spaceMd),
      Text(
        _trainer
            ? 'Users see these on your coach card and profile in Get a Coach. Drag to position, pinch or slide to zoom, rotate — only the framed area is saved.'
            : 'Your trainer sees these in Clients and chat. Drag to position, pinch or slide to zoom, rotate — only the framed area is saved.',
        style: const TextStyle(
          fontSize: FFDesign.textCaption,
          color: FFColors.muted,
          height: 1.625,
        ),
      ),
    ],
  );

  Widget _readyStep() {
    final est = _estimate;
    final approved = widget.store.me?['approvalStatus'] == 'approved';
    final summary = _trainer
        ? <(String, String)>[
            (
              'Profile',
              '${_specialty.text.trim().isEmpty ? 'Coach' : _specialty.text.trim()}'
                  '${_experience.text.trim().isEmpty ? '' : ' · ${_experience.text.trim()} yrs'}'
                  '${_transformations.text.trim().isEmpty ? '' : ' · ${_transformations.text.trim()} transformations'}',
            ),
            (
              'Coaching',
              '${_modes.map((m) => m.startsWith('Online') ? 'Online' : 'Offline').join(' + ')}'
                  '${_area.text.trim().isEmpty ? '' : ' · ${_area.text.trim()}'}'
                  '${_city.text.trim().isEmpty ? '' : ', ${_city.text.trim()}'}',
            ),
            (
              'Availability',
              '${_days.length} days/week · ${_slots.length} slots/day',
            ),
            (
              'KYC & bank',
              widget.store.me?['kycStatus'] == 'verified'
                  ? 'Verified'
                  : widget.store.me?['kycStatus'] == 'in_review'
                  ? 'Submitted for verification'
                  : 'Mandatory — not completed',
            ),
          ]
        : <(String, String)>[
            ('Goal', '$_goal · $_level · $_freq workouts/week'),
            (
              'Daily targets',
              est != null
                  ? '${_inr0(est.kcal)} kcal · ${est.protein} g protein'
                  : 'Set in Account',
            ),
            (
              'Next',
              'Chat with a trainer, then enroll — add your gym anytime from Home',
            ),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Column(
            children: [
              const _CheckDraw(size: 80),
              const SizedBox(height: FFDesign.spaceLg),
              Text(
                "You're ready, $_firstName",
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: FFDesign.textTitle,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  _trainer
                      ? approved
                            ? "Here's your setup. Clients can now find you, chat with enquiries and enroll in your packages."
                            : "Here's your application. Admin approval is needed before clients can find you in Get a Coach and you can take bookings, plans and chat."
                      : "Here's your setup. Next, chat with a trainer and enroll — your workout and diet plans appear here once assigned.",
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    color: FFColors.muted,
                    height: 1.375,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < summary.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary[i].$1,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                          color: FFColors.muted,
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: Text(
                          summary[i].$2,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (!_trainer) ...[
          _bullet(
            LucideIcons.dumbbell,
            'One workout per day',
            "Record sets, weight and reps. Modify today's data anytime the same day.",
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.salad,
            'Tick every meal',
            'As planned, ate something different with AI log, or a meal photo.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.messageCircle,
            'Chat, call, video',
            'Chat before enrolling; voice and video unlock after.',
          ),
        ] else ...[
          _bullet(
            LucideIcons.messageCircle,
            'Enquiries stay separate',
            'Unenrolled chats live in Chat · Enquiries, never mixed with clients.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.clipboardList,
            'Inside each client',
            'Schedule sessions, assign and modify workout + diet plans.',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _bullet(
            LucideIcons.chartColumn,
            'Monitor Diet & Workout',
            'Date-wise adherence, photos, weights and progression.',
          ),
        ],
      ],
    );
  }

  Widget _clientStep() {
    if (_step == 3) return _gymStep();
    if (_step == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head(
            "What's your goal?",
            'Create your own workout and diet plans around this — or a trainer will build personalised ones that replace yours. Change it anytime in Account.',
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _FtueField(
            controller: _name,
            label: 'Your name',
            hint: 'e.g. Mahesh',
            autofillHints: const [AutofillHints.name],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _ftueLabel('Fitness goal'),
          const SizedBox(height: FFDesign.spaceMd),
          // grid-cols-2 gap-2; the odd last goal keeps its half-width cell
          for (var i = 0; i < _goals.length; i += 2) ...[
            if (i > 0) const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: _ftueChip(
                    _goals[i],
                    _goal == _goals[i],
                    () => setState(() => _goal = _goals[i]),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: i + 1 < _goals.length
                      ? _ftueChip(
                          _goals[i + 1] == 'Body recomposition'
                              ? 'Recomposition'
                              : _goals[i + 1],
                          _goal == _goals[i + 1],
                          () => setState(() => _goal = _goals[i + 1]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$_goal: ',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: FFColors.text,
                  ),
                ),
                TextSpan(
                  text:
                      '${_goalHelp[_goal]} You can fine-tune this in your own plans, or a trainer can with you.',
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              color: FFColors.muted,
              height: 1.375,
            ),
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _ftueLabel('Experience level'),
          const SizedBox(height: FFDesign.spaceMd),
          _ftueSeg(
            const ['Beginner', 'Intermediate', 'Advanced'],
            _level,
            (v) => setState(() => _level = v),
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _ftueLabel('Workouts per week'),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [2, 3, 4, 5, 6]
                .map(
                  (n) => _ftueChip(
                    '$n',
                    _freq == n,
                    () => setState(() => _freq = n),
                    minWidth: 48,
                  ),
                )
                .toList(),
          ),
        ],
      );
    }
    final est = _estimate;
    Widget numField(
      TextEditingController c,
      String label,
      String hint, {
      bool decimal = true,
    }) => _FtueField(
      controller: c,
      label: label,
      hint: hint,
      // Prototype: age inputMode=numeric, body measures decimal.
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      onChanged: (_) => setState(() {}),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _head(
          'Body & daily targets',
          'We estimate your calorie and protein targets from these — your trainer fine-tunes them in your diet plan.',
        ),
        const SizedBox(height: FFDesign.spaceXl),
        // grid-cols-2 gap-3
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: numField(_age, 'Age (years)', '28', decimal: false),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: _ftueSelect('Gender (for estimate)', _gender, const [
                'Male',
                'Female',
                'Other',
              ], (v) => setState(() => _gender = v)),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: numField(_height, 'Height (cm)', '172')),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(child: numField(_weight, 'Current weight (kg)', '72')),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: numField(_target, 'Target weight (kg, optional)', '68'),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: _ftueSelect('Activity level', _activity, const [
                'Sedentary',
                'Light',
                'Moderate',
                'Active',
                'Athlete',
              ], (v) => setState(() => _activity = v)),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _ftueSelect('Food preference', _food, const [
          'Vegetarian',
          'Non-vegetarian',
          'Vegan',
          'Eggetarian',
        ], (v) => setState(() => _food = v)),
        const SizedBox(height: FFDesign.spaceXl),
        if (est != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: FFColors.accentSoft,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.accent.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Your estimated daily targets'),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    for (final item in [
                      (_inr0(est.kcal), 'kcal / day'),
                      ('${est.protein} g', 'protein'),
                      ('${est.carbs} g', 'carbs'),
                    ])
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              item.$1,
                              style: const TextStyle(
                                fontSize: FFDesign.textSection,
                                fontWeight: FontWeight.w800,
                                height: 1.4,
                              ),
                            ),
                            Text(
                              item.$2,
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w700,
                                height: 1.5,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  'Estimate for ${_goal.toLowerCase()} (BMR ${_inr0(est.bmr)} · TDEE ${_inr0(est.tdee)} kcal), not a medical prescription.',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    color: FFColors.muted,
                    height: 1.625,
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: const Text(
              'Enter age, height and weight to see your estimated daily targets here.',
              style: TextStyle(
                fontSize: FFDesign.textBody,
                height: 20 / 14,
                color: FFColors.muted,
              ),
            ),
          ),
      ],
    );
  }

  Widget _trainerStep() {
    if (_step == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head(
            'Your coach profile',
            'This is what clients see in Get a Coach before they chat and enroll.',
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _FtueField(
            controller: _name,
            label: 'Your name',
            hint: 'e.g. Yedhu Murali',
            autofillHints: const [AutofillHints.name],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _FtueField(
            controller: _specialty,
            label: 'Specialty',
            hint: 'e.g. Transformation coaching',
          ),
          const SizedBox(height: FFDesign.spaceXl),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _FtueField(
                  controller: _experience,
                  label: 'Experience (years)',
                  hint: '6',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: _FtueField(
                  controller: _transformations,
                  label: 'Transformations done',
                  hint: '68',
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _FtueField(
            controller: _languages,
            label: 'Languages',
            hint: 'English, Hindi, Malayalam',
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _FtueField(
            controller: _bio,
            label: 'About you',
            hint: 'How you coach, who you help, what clients can expect…',
            maxLines: 3,
          ),
        ],
      );
    }
    if (_step == 2) {
      Widget modeCard(String title, String sub) {
        final active = _modes.contains(title);
        return Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(
              () => active ? _modes.remove(title) : _modes.add(title),
            ),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: active ? FFColors.accentSoft : FFColors.surface,
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(
                  color: active ? FFColors.accent : FFColors.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            height: 20 / 14,
                          ),
                        ),
                      ),
                      if (active)
                        const _Lucide(
                          _Glyph.check,
                          size: 15,
                          strokeWidth: 3,
                          color: FFColors.accent,
                        ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceXs),
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      height: 1.5,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head(
            'Where & how you coach',
            "Online packages need no slot booking. Offline, you visit the client's gym within your service radius.",
          ),
          const SizedBox(height: FFDesign.spaceXl),
          _ftueLabel('Coaching modes'),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              modeCard('Online Training', 'Coach from anywhere'),
              const SizedBox(width: FFDesign.spaceSm),
              modeCard('Offline Training', "Visit client's gym"),
            ],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _FtueField(
                  controller: _area,
                  label: 'Service area',
                  hint: 'Electronic City',
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: _FtueField(
                  controller: _city,
                  label: 'City',
                  hint: 'Bengaluru',
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _FtueField(
                  controller: _radius,
                  label: 'Service radius (km)',
                  hint: '8',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: _FtueField(
                  controller: _sessionPrice,
                  label: 'Session price ₹ (optional)',
                  hint: '499',
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _FtueField(
                  controller: _travelFee,
                  label: 'Travel fee ₹ (optional)',
                  hint: '100',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: _FtueField(
                  controller: _consultFee,
                  label: 'Consultation fee ₹ (optional)',
                  hint: '299',
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          const Text(
            'Package prices (1 Session to 1 Year, online & offline) are managed separately — clients see them in Get a Coach.',
            style: TextStyle(
              fontSize: FFDesign.textCaption,
              color: FFColors.muted,
              height: 1.625,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _head(
          'When are you available?',
          'Clients pick from these days and slots for offline gym visits once Admin approves you. Block specific dates later in Profile.',
        ),
        const SizedBox(height: FFDesign.spaceXl),
        _ftueLabel('Working days'),
        const SizedBox(height: FFDesign.spaceMd),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: daysShort
              .map(
                (d) => _ftueChip(
                  d,
                  _days.contains(d),
                  () => setState(
                    () => _days.contains(d) ? _days.remove(d) : _days.add(d),
                  ),
                  minWidth: 56,
                ),
              )
              .toList(),
        ),
        const SizedBox(height: FFDesign.spaceXl),
        _ftueLabel('Daily slots'),
        const SizedBox(height: FFDesign.spaceMd),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              <String>{
                    '06:00 AM',
                    '07:00 AM',
                    '08:00 AM',
                    '10:00 AM',
                    '05:00 PM',
                    '06:00 PM',
                    '07:00 PM',
                    '08:00 PM',
                    ..._slots,
                  }
                  .map(
                    (s) => _ftueChip(
                      s,
                      _slots.contains(s),
                      () => setState(
                        () => _slots.contains(s)
                            ? _slots.remove(s)
                            : _slots.add(s),
                      ),
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _FtueField(
                controller: _slotTime,
                label: 'Add a daily slot (HH:MM)',
                hint: 'e.g. 06:30',
                keyboardType: TextInputType.datetime,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final m = RegExp(r'^(\d{1,2}):(\d{2})$')
                    .firstMatch(_slotTime.text.trim());
                if (m == null) {
                  setState(
                    () => _slotError = 'Pick a time first, then tap Add slot.',
                  );
                  return;
                }
                var h = int.parse(m.group(1)!) % 24;
                final min = int.parse(m.group(2)!);
                final ampm = h >= 12 ? 'PM' : 'AM';
                var h12 = h % 12;
                if (h12 == 0) h12 = 12;
                final slot = '$h12:${min.toString().padLeft(2, '0')} $ampm';
                if (_slots.contains(slot)) {
                  setState(
                    () => _slotError =
                        '$slot is already one of your daily slots.',
                  );
                  return;
                }
                setState(() {
                  _slots.add(slot);
                  _slotTime.clear();
                  _slotError = '';
                  _error = '';
                });
              },
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.plus, size: 15),
                    SizedBox(width: FFDesign.spaceSm),
                    Text(
                      'Add slot',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          _slotError.isNotEmpty ? _slotError : 'Need another time? Pick it and tap Add slot — keep adding as many daily slots as you need. Tap a slot to remove it.',
          style: TextStyle(
            fontSize: _slotError.isNotEmpty
                ? FFDesign.textBody
                : FFDesign.textCaption,
            fontWeight: _slotError.isNotEmpty
                ? FontWeight.w700
                : FontWeight.w400,
            color: _slotError.isNotEmpty ? FFColors.danger : FFColors.muted,
            height: 1.625,
          ),
        ),
        const SizedBox(height: FFDesign.spaceXl),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Text(
            '${_days.length} day${_days.length == 1 ? '' : 's'} a week · ${_slots.length} slot${_slots.length == 1 ? '' : 's'} a day'
            '${_days.length == 7 ? ' — remember to keep a rest day for yourself.' : ''}',
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              height: 20 / 14,
              color: FFColors.muted,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final last = _step >= _steps - 1;
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: true,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Row(
                      children: [
                        if (_step > 0)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _goStep(_step - 1),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: FFColors.surface,
                                shape: BoxShape.circle,
                                border: Border.all(color: FFColors.border),
                              ),
                              alignment: Alignment.center,
                              child: const _Lucide(
                                _Glyph.arrowLeft,
                                size: 17,
                                color: FFColors.text,
                              ),
                            ),
                          )
                        else
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                              border: Border.all(color: FFColors.border),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                              child: Image.asset(
                                'assets/brand/logo.jpg',
                                width: 40,
                                height: 40,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: List.generate(_steps, (i) {
                                    return Expanded(
                                      child: AnimatedContainer(
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        height: 6,
                                        margin: EdgeInsets.only(
                                          right: i == _steps - 1 ? 0 : 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: i <= _step
                                              ? FFColors.accent
                                              : FFColors.surface2,
                                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                                const SizedBox(height: FFDesign.spaceSm),
                                Text(
                                  'Step ${_step + 1} of $_steps · ${_labels[_step]}'
                                      .toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w800,
                                    height: 1.5,
                                    letterSpacing: 1.1,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      children: [
                        _StepIn(
                          key: ValueKey(_step),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_step == 0)
                                _welcomeStep()
                              else if (_step == 4)
                                _photoStep()
                              else if (_step == 5)
                                _readyStep()
                              else
                                _trainer ? _trainerStep() : _clientStep(),
                              if (_error.isNotEmpty) ...[
                                const SizedBox(height: FFDesign.spaceXl),
                                _errorBox(_error, key: _errorKey),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      child: Builder(
                        builder: (context) {
                          final approved =
                              widget.store.me?['approvalStatus'] == 'approved';
                          final primary = _step == 0
                              ? 'Start setup'
                              : last
                              ? _trainer
                                    ? approved
                                          ? 'View my clients'
                                          : 'Check status'
                                    : 'Get a Coach'
                              : 'Continue';
                          final secondary = _step == 3 && !_trainer
                              ? 'Skip gym for now'
                              : _step == 4
                              ? 'Skip photos for now'
                              : last
                              ? _trainer && !approved
                                    ? 'Open Trainer App'
                                    : 'Explore Home'
                              : null;
                          void advance({bool skip = false}) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            if (!skip && !_validate()) return;
                            _persistStep();
                            if (last) {
                              _finish(
                                skip
                                    ? 'home'
                                    : _trainer
                                    ? approved
                                          ? 'clients'
                                          : 'home'
                                    : 'find',
                              );
                            } else {
                              _goStep(_step + 1);
                            }
                          }

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _limeCta(primary, () => advance(), shadow: true),
                              if (secondary != null) ...[
                                const SizedBox(height: FFDesign.spaceMd),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => advance(skip: true),
                                  child: Container(
                                    height: 48,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                                      border: Border.all(
                                        color: FFColors.border,
                                      ),
                                    ),
                                    child: Text(
                                      secondary,
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontSize: FFDesign.textBody,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              if (widget.onClose != null && _step == 0) ...[
                                const SizedBox(height: FFDesign.spaceMd),
                                TextButton(
                                  onPressed: widget.onClose,
                                  child: const Text('Close'),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One FTUE checklist item (prototype ftueItems). [step] opens that
/// onboarding step; [tab] switches shell tab ('find' | 'profile').
class FtueItem {
  const FtueItem({
    required this.key,
    required this.label,
    required this.sub,
    required this.done,
    this.step,
    this.tab,
  });
  final String key;
  final String label;
  final String sub;
  final bool done;
  final int? step;
  final String? tab;
}

/// FTUE data hook for Home: derives the checklist from this login's
/// own account only. Trainer items mirror the prototype guide steps
/// (Welcome 0, Profile 1, Availability 3, Photos 4, showcase tab).
List<FtueItem> ftueItems(FFStore store) {
  final me = store.me ?? const <String, dynamic>{};
  String v(String k) => '${me[k] ?? ''}'.trim();
  final hasPhoto =
      v('photoPath').isNotEmpty ||
      v('photoUrl').isNotEmpty ||
      v('photoBase64').isNotEmpty;
  if (store.isTrainer) {
    final hasProfile =
        v('specialty').isNotEmpty &&
        (v('area').isNotEmpty || v('serviceArea').isNotEmpty) &&
        v('languages').isNotEmpty;
    final days = me['workingDays'] ?? me['availabilityDays'];
    final slots = me['slots'];
    final hasAvailability =
        days is List && days.isNotEmpty && slots is List && slots.isNotEmpty;
    final hasShowcase = store
        .list('transformations')
        .any(
          (t) =>
              '${t['trainerPhone'] ?? t['ownerKey'] ?? ''}' == store.phone ||
              '${t['trainerName'] ?? ''}' == v('name'),
        );
    return [
      if (v('specialty').isEmpty)
        const FtueItem(
          key: 'register',
          label: 'Register as trainer',
          sub: 'Qualifications & documents — Admin approval before you go live',
          done: false,
          step: 0,
        ),
      FtueItem(
        key: 'profile',
        label: 'Complete coach profile',
        sub: hasProfile
            ? v('specialty')
            : 'Specialty, area and languages clients search by',
        done: hasProfile,
        step: 1,
      ),
      FtueItem(
        key: 'availability',
        label: 'Set availability',
        sub: hasAvailability
            ? '${(days as List).length} days/week · ${(slots as List).length} slots/day'
            : 'Working days and daily slots for offline visits',
        done: hasAvailability,
        step: 3,
      ),
      FtueItem(
        key: 'photo',
        label: 'Profile & cover photos',
        sub: hasPhoto
            ? 'Users can recognise you'
            : 'Users trust a coach they can see',
        done: hasPhoto,
        step: 4,
      ),
      FtueItem(
        key: 'showcase',
        label: 'Add a transformation',
        sub: hasShowcase
            ? 'Showcased on your profile'
            : 'Proof of results on your coach profile',
        done: hasShowcase,
        tab: 'profile',
      ),
    ];
  }
  final assessed = v('assessedAt').isNotEmpty;
  final kcal = (me['calorieTarget'] as num?)?.round();
  final gym = me['dummyGym'] == true ? '' : v('gymName');
  final hired = store.list('enrollments').where((e) {
    final mine =
        '${e['clientPhone'] ?? e['ownerKey'] ?? e['phone'] ?? ''}' ==
        store.phone;
    final active =
        e['status'] == null || e['status'] == 'active' || e['active'] == true;
    return mine && active;
  }).toList();
  final coachName = hired.isEmpty
      ? ''
      : '${hired.first['trainerName'] ?? hired.first['proName'] ?? ''}';
  return [
    FtueItem(
      key: 'goal',
      label: 'Set goal & targets',
      sub: assessed
          ? '${v('goal')}${kcal != null ? ' · $kcal kcal/day' : ''}'
          : '2-minute assessment sets calories, protein & water',
      done: assessed,
      step: 1,
    ),
    FtueItem(
      key: 'gym',
      label: 'Select your gym',
      sub: gym.isNotEmpty ? gym : 'Matches offline trainers who visit your gym',
      done: gym.isNotEmpty,
      step: 3,
    ),
    FtueItem(
      key: 'photo',
      label: 'Profile & cover photos',
      sub: hasPhoto
          ? 'Your trainer can recognise you'
          : 'So your trainer recognises you in Clients & chat',
      done: hasPhoto,
      step: 4,
    ),
    FtueItem(
      key: 'coach',
      label: 'Get a Coach',
      sub: coachName.isNotEmpty
          ? 'Coaching with $coachName'
          : "Create your own plans now — a trainer's plans replace them",
      done: hired.isNotEmpty,
      tab: 'find',
    ),
  ];
}

/// Home FTUE checklist card (prototype FtueChecklistCard): hidden
/// when dismissed or all done. Wire on Home with [ftueItems];
/// [onOpenStep] should open OnboardingScreen(initialStep: step).
class FtueChecklistCard extends StatelessWidget {
  const FtueChecklistCard({
    super.key,
    required this.store,
    required this.onOpenStep,
    required this.onOpenTab,
  });
  final FFStore store;
  final ValueChanged<int> onOpenStep;
  final ValueChanged<String> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final items = ftueItems(store);
    final dismissed =
        '${store.me?['ftueChecklistDismissedAt'] ?? ''}'.isNotEmpty;
    if (dismissed || items.every((i) => i.done)) {
      return const SizedBox.shrink();
    }
    const icons = <String, IconData>{
      'goal': LucideIcons.target,
      'gym': LucideIcons.mapPin,
      'photo': LucideIcons.camera,
      'coach': LucideIcons.users,
      'register': LucideIcons.clipboardList,
      'profile': LucideIcons.user,
      'availability': LucideIcons.clock,
      'showcase': LucideIcons.image,
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: FFColors.accentSoft2,
                  borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                ),
                child: const Icon(
                  LucideIcons.sparkles,
                  size: 18,
                  color: FFColors.accent,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Finish setting up',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Row(
                      children: [
                        for (final i in items)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i.done
                                  ? FFColors.accent
                                  : FFColors.surface2,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  final me = store.me;
                  if (me != null) {
                    me['ftueChecklistDismissedAt'] = todayKey();
                    store.save();
                  }
                  toast(
                    context,
                    'Setup checklist hidden. Replay the first-time guide anytime from Account.',
                  );
                },
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(LucideIcons.x, size: 18, color: FFColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceSm),
          for (final item in items)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: item.done
                  ? null
                  : () {
                      if (item.step != null) {
                        onOpenStep(item.step!);
                      } else if (item.tab != null) {
                        onOpenTab(item.tab!);
                      }
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: item.done
                            ? FFColors.accent
                            : FFColors.accentSoft2,
                      ),
                      child: Icon(
                        item.done
                            ? LucideIcons.check
                            : icons[item.key] ?? LucideIcons.circle,
                        size: 15,
                        color: item.done ? FFColors.onAccent : FFColors.accent,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Text(
                        item.label,
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                          color: item.done ? FFColors.muted : FFColors.text,
                          decoration: item.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                    if (!item.done)
                      const Icon(
                        LucideIcons.chevronRight,
                        size: 18,
                        color: FFColors.muted,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Load-error state (prototype): shown when the store fails to load.
/// [onUseAnotherNumber] only when a session exists.
class LoadErrorScreen extends StatelessWidget {
  const LoadErrorScreen({
    super.key,
    this.message,
    required this.onRetry,
    this.onUseAnotherNumber,
  });
  final String? message;
  final VoidCallback onRetry;
  final VoidCallback? onUseAnotherNumber;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FFColors.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      border: Border.all(color: FFColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/brand/logo.jpg',
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceXl),
                  const Text(
                    "Couldn't load FitFreaker.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: FFDesign.textTitle,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    (message == null || message!.trim().isEmpty)
                        ? 'Check your connection and try again.'
                        : message!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      color: FFColors.muted,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceXxl),
                  _limeCta('Retry', onRetry, shadow: true),
                  if (onUseAnotherNumber != null) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onUseAnotherNumber,
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          border: Border.all(color: FFColors.border),
                        ),
                        child: const Text(
                          'Use another number',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
