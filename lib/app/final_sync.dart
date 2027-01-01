import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../core/theme.dart';
import '../data/store.dart';
import 'common.dart';
import 'exercise_animation_map.dart';

export 'exercise_animation_map.dart';

/// Final prototype sync (2026-12-31 evening -> 2027-01-01): clean graphical
/// client/trainer additions that landed after TestFlight build 10.
/// Kept in one module so existing flows stay intact; every widget reads and
/// writes the shared local store, so client and trainer see the same records.


/// Press feedback for GestureDetector chips/rows (prototype active:scale
/// + dim): theme splash/highlight are transparent, so bare detectors
/// otherwise give no touch response. Opacity 0.72 + scale 0.98, 120ms.
class FFPressDim extends StatefulWidget {
  const FFPressDim({super.key, required this.onTap, required this.child});
  final VoidCallback? onTap;
  final Widget child;
  @override
  State<FFPressDim> createState() => _FFPressDimState();
}

class _FFPressDimState extends State<FFPressDim> {
  bool _down = false;
  void _set(bool v) { if (mounted && _down != v) setState(() => _down = v); }
  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.98 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: _down ? 0.72 : 1,
          duration: const Duration(milliseconds: 120),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Pressed-state overlay for Material buttons in these modules: the
/// theme sets NoSplash + transparent highlight, so without this a
/// primary/ghost button shows no dim while pressed.
WidgetStateProperty<Color?> ffPressOverlay(Color c) =>
    WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed)
          ? c.withValues(alpha: 0.16)
          : null,
    );

TextStyle _t(double s, FontWeight w, {Color? c, double h = 1.3}) =>
    TextStyle(fontSize: s, fontWeight: w, color: c ?? FFColors.text, height: h);

Widget fsBtn(
  String label,
  VoidCallback? onTap, {
  bool primary = true,
  IconData? icon,
}) => SizedBox(
  height: 48,
  child: FilledButton.icon(
    onPressed: onTap,
    icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: FFDesign.iconMd),
    label: Text(label, maxLines: 1, softWrap: false),
    style: FilledButton.styleFrom(
      backgroundColor: primary ? FFColors.accent : FFColors.surface,
      foregroundColor: primary ? FFColors.onAccent : FFColors.text,
      textStyle: const TextStyle(fontSize: FFDesign.buttonFontSize, fontWeight: FontWeight.w800),
      overlayColor: ffPressOverlay(primary ? FFColors.onAccent : FFColors.text),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        side: primary
            ? BorderSide.none
            : const BorderSide(color: FFColors.border),
      ),
    ),
  ),
);

Widget fsChip(String label, {bool on = false, VoidCallback? onTap}) =>
    FFPressDim(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: on ? FFColors.accent : FFColors.surface2,
          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
          border: Border.all(color: on ? FFColors.accent : FFColors.border),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: _t(
            FFDesign.textCaption,
            FontWeight.w800,
            c: on ? FFColors.onAccent : FFColors.muted,
          ),
        ),
      ),
    );

Widget fsRing(double pct, String label, {double size = 76}) => SizedBox(
  width: size,
  height: size,
  child: Stack(
    alignment: Alignment.center,
    children: [
      SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          value: (pct / 100).clamp(0, 1).toDouble(),
          strokeWidth: 7,
          backgroundColor: FFColors.barTrack,
          color: FFColors.accent,
        ),
      ),
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${pct.round()}%', style: _t(FFDesign.textSection, FontWeight.w800, h: 1.1)),
          Text(
            label.toUpperCase(),
            style: _t(FFDesign.textCaption, FontWeight.w800, c: FFColors.muted, h: 1.1),
          ),
        ],
      ),
    ],
  ),
);

String _s(dynamic v, [String f = '']) {
  final s = '${v ?? ''}'.trim();
  return s.isEmpty || s == 'null' ? f : s;
}

void _notify(
  FFStore store,
  String phone,
  String title,
  String body,
  String route,
) {
  store.addTo('notifications', {
    'id': 'n-${DateTime.now().microsecondsSinceEpoch}',
    'phone': phone,
    'title': title,
    'body': body,
    'route': route,
    'read': false,
    'createdAt': DateTime.now().toIso8601String(),
  });
}

// ---------------------------------------------------------------- dashboard

/// Home Nutrition widget — exact prototype (UserHome): px-4 pt-3.5 pb-4,
/// NUTRITION 13/800 ls.14em + ArrowRight 22, mt-4 baseline row
/// 32/800 kcal + 15/600 dim "kcal consumed", right italic left/over,
/// 3px amber bar on the divider, footer px-4 py-3 insight + P x/yg.
class FinalNutritionWidget extends StatelessWidget {
  const FinalNutritionWidget({
    super.key,
    required this.consumed,
    required this.target,
    required this.protein,
    required this.proteinTarget,
    this.onTap,
  });
  final int consumed, target, protein, proteinTarget;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final left = target - consumed;
    final pct = target <= 0 ? 0.0 : (consumed / target).clamp(0, 1).toDouble();
    final proteinPct = proteinTarget <= 0 ? 0 : protein / proteinTarget * 100;
    final kcalPct = target <= 0 ? 0 : consumed / target * 100;
    final insight = protein >= proteinTarget
        ? 'Protein target reached — great work'
        : consumed <= 0
        ? 'Log your first meal today'
        : proteinPct < kcalPct - 15
        ? 'Add protein to your next meal'
        : 'Protein on track — ${proteinTarget - protein}g to go';
    String n(int v) => v.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d\d)+\d$)'),
      (m) => '${m[1]},',
    );
    return FFCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'NUTRITION',
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.82,
                              height: 1.3,
                            ),
                          ),
                        ),
                        Icon(LucideIcons.arrowRight, size: FFDesign.iconLg),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          n(consumed),
                          style: _t(
                            32,
                            FontWeight.w800,
                            h: 1,
                          ).copyWith(letterSpacing: -0.48),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Text(
                            'kcal consumed',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w600,
                              c: FFColors.muted,
                              h: 1.3,
                            ),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            '${n(left.abs())} kcal ${left >= 0 ? 'left' : 'over'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w600,
                              c: left >= 0
                                  ? FFColors.muted
                                  : FFColors.warningSoft,
                              h: 1.3,
                            ).copyWith(fontStyle: FontStyle.italic),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  height: 3,
                  color: FFColors.barTrack,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: pct,
                    child: Container(color: FFColors.warning),
                  ),
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: FFColors.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    insight,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted, h: 1.3),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Text(
                  'P $protein/${proteinTarget}g',
                  style: _t(FFDesign.textCaption, FontWeight.w800, c: FFColors.muted, h: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Today's Workout card — exact prototype: px-4 py-3.5, label 12/800
/// uppercase ls.04em + 44px ArrowRight 22, mt-1.5 name 24/800 (+Done
/// 13 accent2), mt-2.5 h-11 px-4 14/800 pill, MuscleBodyPair h-88,
/// 3px accent progress bar on bottom edge when progress > 0.
class FinalTodayWorkoutCard extends StatelessWidget {
  const FinalTodayWorkoutCard({
    super.key,
    required this.name,
    required this.done,
    this.onStart,
    this.muscles = const [],
    this.progressPct = 0,
    this.hasPlan = true,
  });
  final String name;
  final bool done;
  final VoidCallback? onStart;
  final List<String> muscles;
  final double progressPct;
  final bool hasPlan;
  @override
  Widget build(BuildContext context) => FFCard(
    padding: EdgeInsets.zero,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              "TODAY'S WORKOUT",
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.48,
                                height: 1.35,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: onStart,
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(LucideIcons.arrowRight, size: FFDesign.iconLg),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: FFDesign.spaceSm,
                        children: [
                          Text(
                            name,
                            style: _t(
                              FFDesign.textTitle,
                              FontWeight.w800,
                              h: 1.25,
                            ).copyWith(letterSpacing: -0.36),
                          ),
                          if (done)
                            Text(
                              'Done',
                              style: _t(
                                FFDesign.textBody,
                                FontWeight.w800,
                                c: FFColors.accent2,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: onStart,
                          icon: Icon(
                            done
                                ? LucideIcons.pencil
                                : hasPlan
                                ? LucideIcons.play
                                : LucideIcons.plus,
                            size: FFDesign.iconSm,
                          ),
                          label: Text(
                            done
                                ? 'Modify'
                                : hasPlan
                                ? 'Start'
                                : 'Create',
                            maxLines: 1,
                            softWrap: false,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: FFColors.accent,
                            foregroundColor: FFColors.onAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            textStyle: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                FinalMuscleBody(muscles: muscles, height: 88),
              ],
            ),
          ),
          if (progressPct > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 3,
                color: FFColors.barTrack,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (progressPct / 100).clamp(0, 1).toDouble(),
                  child: Container(color: FFColors.accent),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// MuscleBodyPair — exact prototype: front + back uploaded figures
/// (assets/brand/muscle-front.jpg / muscle-back.jpg, same files as
/// prototype), each aspect 1/2, gap 4, mix-blend-screen, lime ellipse
/// highlights at prototype viewBox 100x200 spots, opacity .88.
class FinalMuscleBody extends StatelessWidget {
  const FinalMuscleBody({super.key, this.muscles = const [], this.height = 76});
  final List<String> muscles;
  final double height;

  Widget _figure(bool front) {
    // Canonicalise native muscle strings to prototype MUSCLE_GROUPS.
    final set = <String>{};
    for (final raw in muscles) {
      final m = raw.toLowerCase();
      if (m.contains('full')) set.add('Full body');
      if (m.contains('chest') || m.contains('pec')) set.add('Chest');
      if (m.contains('back') || m.contains('lat') || m.contains('trap')) {
        set.add('Back');
      }
      if (m.contains('shoulder') || m.contains('delt')) set.add('Shoulders');
      if (m.contains('bicep')) set.add('Biceps');
      if (m.contains('tricep')) set.add('Triceps');
      if (m.contains('quad') || m.contains('leg')) set.add('Quads');
      if (m.contains('hamstring') || m.contains('leg')) set.add('Hamstrings');
      if (m.contains('glute') || m.contains('leg')) set.add('Glutes');
      if (m.contains('calf') || m.contains('calves') || m.contains('leg')) {
        set.add('Calves');
      }
      if (m.contains('core') || m.contains('abs') || m.contains('abdominal')) {
        set.add('Core');
      }
      if (m.contains('cardio')) set.add('Cardio');
      set.add(raw);
    }
    bool has(String m) => set.contains(m) || set.contains('Full body');
    final spots = <(double, double, double, double)>[];
    void pair(double cx, double cy, double rx, double ry) {
      spots.add((cx, cy, rx, ry));
      spots.add((100 - cx, cy, rx, ry));
    }

    if (front) {
      if (has('Chest')) pair(40, 45, 9.5, 7.5);
      if (has('Shoulders')) pair(28, 38, 6, 6);
      if (has('Biceps')) pair(26.5, 56, 4.5, 8);
      if (has('Core')) spots.add((50, 64, 8, 13));
      if (has('Quads')) pair(39, 108, 7.5, 15);
      if (has('Calves') || has('Cardio')) pair(39, 145, 5, 12);
    } else {
      if (has('Back')) {
        pair(43, 42, 7, 11);
        pair(40, 62, 8, 13);
      }
      if (has('Shoulders')) pair(29, 40, 6, 6);
      if (has('Triceps')) pair(25.5, 56, 4.5, 8);
      if (has('Glutes')) pair(41, 92, 8.5, 8);
      if (has('Hamstrings')) pair(40, 116, 6.5, 13);
      if (has('Calves') || has('Cardio')) pair(40, 144, 6, 12);
    }
    return SizedBox(
      width: height / 2,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Prototype mix-blend-screen: black bg disappears on dark card.
          // Flutter Image has no background blend; luminance->alpha matrix
          // gives the same result for white-on-black artwork.
          ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              1, 0, 0, 0, 0, //
              0, 1, 0, 0, 0,
              0, 0, 1, 0, 0,
              0.333, 0.333, 0.333, 0, 0,
            ]),
            child: Image.asset(
              front
                  ? 'assets/brand/muscle-front.jpg'
                  : 'assets/brand/muscle-back.jpg',
              // Figure is height/2 wide on screen; decode at 3x that
              // instead of the full 440x880 asset, every row.
              cacheWidth: (height * 1.5).round(),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          CustomPaint(painter: _MuscleHighlightPainter(spots)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [_figure(true), const SizedBox(width: FFDesign.spaceXs), _figure(false)],
  );
}

class _MuscleHighlightPainter extends CustomPainter {
  _MuscleHighlightPainter(this.spots);
  final List<(double, double, double, double)> spots;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = FFColors.accent.withValues(alpha: 0.88);
    for (final (cx, cy, rx, ry) in spots) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx / 100 * size.width, cy / 200 * size.height),
          width: rx * 2 / 100 * size.width,
          height: ry * 2 / 200 * size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MuscleHighlightPainter old) => old.spots != spots;
}

// ------------------------------------------------------------ exercise library

/// Bundled offline catalogue: 625 exercises (549 open-exercises-3d v1.2.0
/// + 76 FitFreaker additions) in assets/exercises/catalogue.json, with an
/// animation mapping per exercise. No network/CDN is used anywhere in the
/// library. Animation files resolve to
/// assets/exercises/media/<animationId>/animation.webp (still.webp for
/// holds); the .webp binaries are bundled (549 files, listed in
/// pubspec.yaml). See assets/exercises/ATTRIBUTION.md.
const finalExerciseCatalogueAsset = 'assets/exercises/catalogue.json';
const finalExerciseCredit =
    'Exercises: open-exercises-3d (CC BY-SA 4.0), from wger, '
    'Everkinetic and exercises-dataset. Body: Z-Anatomy and '
    'BodyParts3D, © The Database Center for Life Science.';

class FinalExercise {
  const FinalExercise({
    required this.id,
    required this.name,
    required this.muscle,
    required this.equipment,
    this.secondaryMuscles = const [],
    this.steps = const [],
    this.hold = false,
    this.animationId = '',
    this.animationFile = 'animation.webp',
    this.hasAnimation = true,
    this.source = 'open-exercises-3d',
    this.custom = false,
    this.demoType = '',
    this.demoUrl = '',
  });

  final String id, name, muscle, equipment;
  final List<String> secondaryMuscles;
  final List<String> steps;
  final bool hold;
  final String animationId, animationFile;
  final bool hasAnimation;
  final String source;
  final bool custom;
  final String demoType, demoUrl;

  String get effectiveAnimationId => animationId.isEmpty ? id : animationId;
  String get animationAsset =>
      'assets/exercises/media/$effectiveAnimationId/$animationFile';

  factory FinalExercise.fromJson(Map<String, dynamic> m) => FinalExercise(
    id: _s(m['id']),
    name: _s(m['name']),
    muscle: _s(m['muscle'], 'Full body'),
    equipment: _s(m['equipment'], 'Bodyweight'),
    secondaryMuscles: [
      for (final x in (m['secondaryMuscles'] as List? ?? const [])) '$x',
    ],
    steps: [for (final x in (m['steps'] as List? ?? const [])) '$x'],
    hold: m['hold'] == true,
    animationId: _s(m['animationId']),
    animationFile: _s(m['animationFile'], 'animation.webp'),
    hasAnimation: m['hasAnimation'] != false,
    source: _s(m['source'], 'open-exercises-3d'),
  );

  /// Plan/session exercise shape the workout player and monitor already
  /// read (sets/setDetails/rest/instructions/demo*), plus the catalogue
  /// ids so the bundled animation can be resolved anywhere.
  Map<String, dynamic> toPlanExercise({
    int sets = 3,
    String reps = '10',
    int restSec = 60,
  }) {
    final repsInt =
        int.tryParse(RegExp(r'\d+').firstMatch(reps)?.group(0) ?? '') ?? 10;
    return <String, dynamic>{
      'name': name,
      'exerciseId': id,
      'animationId': effectiveAnimationId,
      'muscle': muscle,
      'equipment': equipment,
      'rest': restSec,
      'instructions': steps.join(' '),
      'demo': demoUrl.isNotEmpty ? demoUrl : animationAsset,
      'demoType': demoType.isNotEmpty ? demoType : 'bundled_animation',
      'demoUrl': demoUrl.isNotEmpty ? demoUrl : animationAsset,
      'sets': List.generate(
        sets,
        (_) => <String, dynamic>{'kg': 0, 'reps': repsInt, 'done': false},
      ),
      'setDetails': List.generate(
        sets,
        (_) => <String, dynamic>{'weight': '', 'reps': reps},
      ),
    };
  }
}

List<FinalExercise> parseFinalExerciseCatalogue(String raw) {
  final decoded = jsonDecode(raw);
  final list = decoded is Map ? decoded['exercises'] : decoded;
  if (list is! List) return const [];
  return [
    for (final e in list.whereType<Map>())
      FinalExercise.fromJson(e.cast<String, dynamic>()),
  ].where((e) => e.id.isNotEmpty && e.name.isNotEmpty).toList();
}

Future<List<FinalExercise>>? _catalogueFuture;

/// Loads the bundled catalogue once per app run (offline, rootBundle).
Future<List<FinalExercise>> loadFinalExerciseCatalogue() =>
    _catalogueFuture ??= rootBundle
        .loadString(finalExerciseCatalogueAsset)
        .then(parseFinalExerciseCatalogue);

List<FinalExercise> filterFinalExercises(
  List<FinalExercise> all, {
  String query = '',
  String muscle = 'All',
  String equipment = 'All',
}) {
  final q = query.trim().toLowerCase();
  return all.where((e) {
    if (muscle != 'All' && e.muscle != muscle) return false;
    if (equipment != 'All' && e.equipment != equipment) return false;
    if (q.isEmpty) return true;
    return e.name.toLowerCase().contains(q) ||
        e.muscle.toLowerCase().contains(q) ||
        e.equipment.toLowerCase().contains(q) ||
        e.secondaryMuscles.any((m) => m.toLowerCase().contains(q));
  }).toList();
}

/// Looping bundled animation (still for holds), muscle-figure
/// fallback for the two exercises with no upstream animation.
Widget finalExerciseAnimation(
  FinalExercise e, {
  double height = 64,
  BoxFit fit = BoxFit.cover,
}) {
  Widget fallback() => Container(
    height: height,
    color: FFColors.well,
    alignment: Alignment.center,
    child: FinalMuscleBody(muscles: [e.muscle], height: height * 0.9),
  );
  if (!e.hasAnimation) return fallback();
  // No cacheWidth here: resizing an animated WebP through
  // ResizeImage can drop it to a still frame. The bundled files are
  // already ~256-320px; lazy sliver rows keep off-screen animations
  // unbuilt, and the boundary keeps each loop's repaint local.
  return RepaintBoundary(
    child: Image.asset(
      e.animationAsset,
      height: height,
      width: double.infinity,
      fit: fit,
      errorBuilder: (_, __, ___) => fallback(),
    ),
  );
}

/// Bundled animation for any exercise map: explicit animationId/asset
/// first, then the prototype name/alias map, so seed, template, custom
/// and trainer-typed exercises play without carrying demo fields.
/// Null = genuinely custom/no-media exercise (human-body fallback).
FinalBundledAnimation? finalBundledAnimationForExercise(
  Map<String, dynamic> e,
) {
  // Two upstream exercises have no media at all.
  const noMedia = {'wger-279', 'wger-1582'};
  if (noMedia.contains('${e['animationId'] ?? ''}') ||
      noMedia.contains('${e['exerciseId'] ?? ''}')) {
    return null;
  }
  // Prototype resolves by exercise name first: catalogue/template
  // animationIds disagree with the prototype map for 22 names, and
  // the prototype choice is the one Mahesh approved.
  final byName = finalBundledAnimationForName('${e['name'] ?? ''}');
  if (byName != null) return byName;
  final demoUrl = '${e['demoUrl'] ?? ''}';
  if (demoUrl.startsWith('assets/exercises/media/')) {
    return FinalBundledAnimation(
      demoUrl,
      animated: demoUrl.endsWith('animation.webp'),
      closest: e['animationMatch'] == 'closest',
    );
  }
  final id = '${e['animationId'] ?? ''}';
  if (id.isNotEmpty) {
    // animationId alone: still.webp exists for holds, animation.webp
    // otherwise; the card's errorBuilder falls back if neither exists.
    final hold = e['hold'] == true;
    return FinalBundledAnimation(
      'assets/exercises/media/$id/${hold ? 'still' : 'animation'}.webp',
      animated: !hold,
      closest: e['animationMatch'] == 'closest',
    );
  }
  return finalBundledAnimationForName('${e['name'] ?? ''}');
}

/// Prototype ExerciseAnimation card: white h-240 media, Minimize +
/// Play/Pause pills, caption muscle · equipment · closest animation ·
/// open-exercises-3d CC BY-SA credit. Attached GIF/video/image media
/// (passed as [attached]) replaces the bundled animation inside the
/// card; an attached YouTube video never does — it renders below.
class FinalExerciseAnimationCard extends StatefulWidget {
  const FinalExerciseAnimationCard({
    super.key,
    required this.exercise,
    this.muscle = '',
    this.equipment = '',
    this.attached,
  });
  final Map<String, dynamic> exercise;
  final String muscle;
  final String equipment;
  final Widget? attached;
  @override
  State<FinalExerciseAnimationCard> createState() =>
      _FinalExerciseAnimationCardState();
}

class _FinalExerciseAnimationCardState
    extends State<FinalExerciseAnimationCard> {
  bool? _playing;
  bool _minimized = false;
  ui.Image? _poster;

  FinalBundledAnimation? get _anim =>
      finalBundledAnimationForExercise(widget.exercise);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _playing ??= !MediaQuery.of(context).disableAnimations;
    // Poster frame is only needed when paused (or reduced motion):
    // don't read + decode the whole animation up front for every
    // card that is simply playing.
    if (_playing == false) _loadPoster();
  }

  @override
  void dispose() {
    _poster?.dispose();
    super.dispose();
  }

  Future<void> _loadPoster() async {
    final anim = _anim;
    if (anim == null || !anim.animated || _poster != null) return;
    try {
      final bytes = await rootBundle.load(anim.asset);
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(),
        targetWidth: 640,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (mounted) {
        setState(() => _poster = frame.image);
      } else {
        frame.image.dispose();
      }
    } catch (_) {
      // Pause falls back to the still asset / body figure.
    }
  }

  Widget _media() {
    if (widget.attached != null) return widget.attached!;
    final anim = _anim;
    if (anim == null) {
      return Container(
        color: FFColors.well,
        alignment: Alignment.center,
        child: FinalMuscleBody(muscles: [widget.muscle], height: 200),
      );
    }
    if (!anim.animated) {
      return Image.asset(
        anim.asset,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Container(
          color: FFColors.well,
          alignment: Alignment.center,
          child: FinalMuscleBody(muscles: [widget.muscle], height: 200),
        ),
      );
    }
    if (_playing == false && _poster != null) {
      return RawImage(image: _poster, fit: BoxFit.contain);
    }
    return Image.asset(
      anim.asset,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => Container(
        color: FFColors.well,
        alignment: Alignment.center,
        child: FinalMuscleBody(muscles: [widget.muscle], height: 200),
      ),
    );
  }

  Widget _pill(IconData icon, String label, VoidCallback onTap) => Material(
    color: Colors.black.withValues(alpha: 0.72),
    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: FFDesign.iconSm, color: FFColors.text),
            const SizedBox(width: FFDesign.spaceSm),
            Text(
              label,
              style: const TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                color: FFColors.text,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final anim = _anim;
    final name = '${widget.exercise['name'] ?? 'Exercise'}';
    final caption = [
      if (widget.muscle.isNotEmpty) widget.muscle,
      if (widget.equipment.isNotEmpty) widget.equipment,
      if (widget.attached == null && anim?.closest == true) 'closest animation',
      if (widget.attached == null && anim != null) finalExerciseCredit,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_minimized)
          Material(
            color: FFColors.surface2,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            child: InkWell(
              onTap: () => setState(() => _minimized = false),
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.play,
                      size: FFDesign.iconSm,
                      color: FFColors.accent2,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Show $name animation',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronDown,
                      size: FFDesign.iconMd,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            child: Container(
              height: 240,
              width: double.infinity,
              color: FFColors.text,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _media(),
                  Positioned(
                    left: 10,
                    bottom: 10,
                    child: _pill(
                      LucideIcons.minimize2,
                      'Minimize',
                      () => setState(() => _minimized = true),
                    ),
                  ),
                  if (widget.attached == null && anim != null)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: anim.animated
                          ? _pill(
                              _playing == false
                                  ? LucideIcons.play
                                  : LucideIcons.pause,
                              _playing == false ? 'Play' : 'Pause',
                              () {
                                setState(() => _playing = !(_playing ?? true));
                                if (_playing == false) _loadPoster();
                              },
                            )
                          : _pill(LucideIcons.pause, 'Hold position', () {}),
                    ),
                ],
              ),
            ),
          ),
        if (caption.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            caption,
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w600,
              color: FFColors.muted,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

/// Prototype ExerciseThumb: looping bundled animation (still for
/// holds) by name/id, human-body fallback for custom exercises.
class FinalExerciseThumb extends StatelessWidget {
  const FinalExerciseThumb({
    super.key,
    required this.exercise,
    this.muscle = '',
    this.size = 56,
  });
  final Map<String, dynamic> exercise;
  final String muscle;
  final double size;
  @override
  Widget build(BuildContext context) {
    final anim = finalBundledAnimationForExercise(exercise);
    final reduce = MediaQuery.of(context).disableAnimations;
    Widget fallback() => Container(
      width: size,
      height: size,
      color: FFColors.well,
      alignment: Alignment.center,
      child: FinalMuscleBody(muscles: [muscle], height: size * 0.9),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: RepaintBoundary(
          child: anim == null
              ? fallback()
              : Image.asset(
                  anim.asset,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  // Reduced motion: still frame via cacheWidth trick is
                  // not possible for animated WebP; keep looping only
                  // when animations are allowed.
                  frameBuilder: reduce
                      ? (context, child, frame, _) => child
                      : null,
                  errorBuilder: (_, __, ___) => fallback(),
                ),
        ),
      ),
    );
  }
}

/// In-app YouTube preview (review bug 19).
///
/// youtube_player_flutter v11 (youtube_player engine): the old setup
/// cued the video with `autoPlay: false` and sound on, so iOS left it
/// parked at 00:00 behind YouTube's own "Watch on YouTube" card.
/// The preview only expands after the user taps "Watch preview" (or
/// opens the record screen), so it now:
///  * autoplays muted (`autoPlay: true` + `mute: true` — muted is
///    what platform autoplay policy requires), inline on iOS
///    (`playsInline: true`), with YouTube controls + fullscreen;
///  * starts immediately instead of waiting for the polite
///    half-visible autoplay gate (`autoPlayWhenVisible: false`),
///    because expanding the preview was already the user's tap;
///  * shows a big in-app tap-to-play overlay whenever playback is
///    paused/cued/blocked — tapping it unmutes and calls
///    `playVideo()` (or `loadVideoById` when nothing is cued yet),
///    never opening YouTube externally;
///  * shows a "Tap for sound" chip while muted autoplay is playing;
///  * turns embed restrictions (owner-disabled embedding, some
///    Shorts/music/age/region limits) and load failures into a clear
///    in-app message with Retry, instead of a dead 00:00 player.
class FinalEmbeddedYouTube extends StatefulWidget {
  const FinalEmbeddedYouTube({required this.videoId});
  final String videoId;
  @override
  State<FinalEmbeddedYouTube> createState() => FinalEmbeddedYouTubeState();
}

class FinalEmbeddedYouTubeState extends State<FinalEmbeddedYouTube> {
  late final YoutubePlayerController _c;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _c = YoutubePlayerController.fromVideoId(
      videoId: widget.videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        mute: true,
        playsInline: true,
        showControls: true,
        showFullscreenButton: true,
        loop: true,
      ),
      onLoadError: (_) {
        if (mounted) setState(() => _loadFailed = true);
      },
    );
  }

  @override
  void didUpdateWidget(FinalEmbeddedYouTube old) {
    super.didUpdateWidget(old);
    if (old.videoId != widget.videoId) {
      _loadFailed = false;
      _c.loadVideoById(videoId: widget.videoId);
    }
  }

  @override
  void dispose() {
    _c.close();
    super.dispose();
  }

  void _play({required bool cued}) {
    // User tap: sound is allowed now, and playback must start inside
    // the app. loadVideoById both loads and plays when the player
    // never got as far as cueing (blocked/failed first load).
    _c.unMute();
    if (cued) {
      _c.playVideo();
    } else {
      _c.loadVideoById(videoId: widget.videoId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return YoutubeValueBuilder(
      controller: _c,
      builder: (context, value) {
        final state = value.playerState;
        final playing = state == PlayerState.playing;
        final buffering = state == PlayerState.buffering;
        final cued =
            value.isReady &&
            state != PlayerState.unknown &&
            state != PlayerState.unStarted;
        final restricted = value.hasError;
        final failed = _loadFailed || value.loadError != null;
        return AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              YoutubePlayer(
                controller: _c,
                aspectRatio: 16 / 9,
                autoPlayWhenVisible: false,
              ),
              if (restricted || failed)
                Container(
                  color: Colors.black.withValues(alpha: 0.88),
                  padding: const EdgeInsets.all(FFDesign.cardPadding),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        LucideIcons.circleHelp,
                        size: 28,
                        color: FFColors.warningSoft,
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      Text(
                        restricted
                            ? 'This video cannot play inside apps — the owner has restricted embedding (common for some Shorts and music videos). Ask your trainer to attach a different YouTube link, or upload the video/GIF instead.'
                            : 'This preview could not load. Check your connection and try again.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          height: 1.45,
                          color: FFColors.text,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: FFColors.accent,
                          foregroundColor: FFColors.onAccent,
                          minimumSize: const Size(0, 44),
                          textStyle: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          ),
                        ),
                        onPressed: () {
                          setState(() => _loadFailed = false);
                          _play(cued: false);
                        },
                        child: const Text(
                          'Retry in app',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ],
                  ),
                )
              else if (!playing && !buffering)
                // Tap-to-play overlay: covers the parked 00:00 frame so
                // the tap goes to playVideo(), not "Watch on YouTube".
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _play(cued: cued),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.35),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(
                            color: FFColors.accent,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            LucideIcons.play,
                            size: 30,
                            color: FFColors.onAccent,
                          ),
                        ),
                        const SizedBox(height: FFDesign.spaceMd),
                        Text(
                          value.isAutoplayBlocked
                              ? 'Tap to play in app'
                              : 'Play preview',
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            color: FFColors.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (playing && value.isMuted)
                Positioned(
                  left: 10,
                  top: 10,
                  child: GestureDetector(
                    onTap: _c.unMute,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.volumeX,
                            size: FFDesign.iconSm,
                            color: FFColors.text,
                          ),
                          SizedBox(width: FFDesign.spaceSm),
                          Text(
                            'Tap for sound',
                            style: TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w800,
                              color: FFColors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Exercise library: search + muscle/equipment filters + detail sheet.
/// Default mode adds the exercise as Extra to today's workout (same
/// session/history the trainer monitors). [pickOnly] mode is the
/// template/plan builder picker: it returns the chosen [FinalExercise]
/// via Navigator.pop and writes nothing — library-only selection, no
/// free-text exercise names.
class FinalExerciseLibraryPage extends StatefulWidget {
  const FinalExerciseLibraryPage({
    super.key,
    required this.store,
    this.pickOnly = false,
  });
  final FFStore store;
  final bool pickOnly;
  @override
  State<FinalExerciseLibraryPage> createState() =>
      _FinalExerciseLibraryPageState();
}

/// Prototype ExerciseLibrarySection: search + grid toggle, Filters
/// (equipment + Favourites only), muscle chips, Create your own
/// exercise, list/grid rows with star + add-to-today, detail sheet
/// with Last time / Personal record / Next target. Favourites and
/// custom exercises are kept per login in the shared store
/// (exerciseFavourites / customExercises).
class _FinalExerciseLibraryPageState extends State<FinalExerciseLibraryPage> {
  List<FinalExercise> _catalogue = const [];
  bool _loading = true;
  String _q = '';
  String _muscle = 'All';
  String _equipment = 'All';
  bool _favOnly = false;
  bool _showFilters = false;
  bool _grid = false;
  int _shown = 6;

  FFStore get store => widget.store;
  String get _phone => store.phone ?? '';

  @override
  void initState() {
    super.initState();
    loadFinalExerciseCatalogue().then((v) {
      if (mounted) {
        setState(() {
          _catalogue = v;
          _loading = false;
        });
      }
    });
  }

  List<FinalExercise> get _custom => store
      .list('customExercises')
      .where((e) => e['phone'] == _phone && _s(e['name']).isNotEmpty)
      .map(
        (e) => FinalExercise(
          id: _s(e['id'], 'custom-${_s(e['name']).toLowerCase()}'),
          name: _s(e['name']),
          muscle: _s(e['muscle'], 'Full body'),
          equipment: _s(e['equipment'], 'Bodyweight'),
          steps: [_s(e['cue'])].where((s) => s.isNotEmpty).toList(),
          animationId: _s(e['animationId']),
          hasAnimation: finalBundledAnimationForName(_s(e['name'])) != null,
          source: 'custom',
          custom: true,
          demoType: _s(e['demoType']),
          demoUrl: _s(e['demoUrl']),
        ),
      )
      .toList();

  List<FinalExercise> get _all {
    final custom = _custom;
    final names = custom.map((e) => e.name.toLowerCase()).toSet();
    return [
      ...custom,
      ..._catalogue.where((e) => !names.contains(e.name.toLowerCase())),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  Set<String> get _favs => store
      .list('exerciseFavourites')
      .where((e) => e['phone'] == _phone)
      .map((e) => _s(e['name']))
      .toSet();

  void _toggleFav(FinalExercise e) {
    final list = store.db['exerciseFavourites'];
    if (list is List) {
      final i = list.indexWhere(
        (x) => x is Map && x['phone'] == _phone && x['name'] == e.name,
      );
      if (i >= 0) {
        list.removeAt(i);
      } else {
        list.add({'phone': _phone, 'name': e.name});
      }
    } else {
      store.db['exerciseFavourites'] = [
        {'phone': _phone, 'name': e.name},
      ];
    }
    store.save();
    setState(() {});
  }

  List<String> get _muscles => [
    'All',
    ...{for (final e in _all) e.muscle}.toList()..sort(),
  ];

  List<String> get _equipments => [
    'All',
    ...{for (final e in _all) e.equipment}.toList()..sort(),
  ];

  List<FinalExercise> get _filtered {
    final favs = _favs;
    return filterFinalExercises(
      _all,
      query: _q,
      muscle: _muscle,
      equipment: _equipment,
    ).where((e) => !_favOnly || favs.contains(e.name)).toList();
  }

  Set<String> get _addedIds => store
      .list('extraExercises')
      .where((e) => e['date'] == todayKey() && e['phone'] == _phone)
      .map((e) => '${e['exerciseId']}')
      .toSet();

  Set<String> get _addedNames => store
      .list('extraExercises')
      .where((e) => e['date'] == todayKey() && e['phone'] == _phone)
      .map((e) => _s(e['name']).toLowerCase())
      .toSet();

  bool _isExtra(FinalExercise e) =>
      _addedIds.contains(e.id) || _addedNames.contains(e.name.toLowerCase());

  /// Prototype prFor / progressionFor from recorded sessions.
  List<Map<String, dynamic>> _mySessions() =>
      store
          .list('workoutSessions')
          .where((s) => s['clientPhone'] == _phone)
          .toList()
        ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));

  ({String last, String pr, String target}) _stats(
    FinalExercise e, [
    List<Map<String, dynamic>>? sessionsArg,
  ]) {
    final sessions = sessionsArg ?? _mySessions();
    final hits = <({double kg, int reps})>[];
    for (final s in sessions) {
      for (final a in mapList(s['exercises'] ?? s['actuals'])) {
        if (_s(a['name']).toLowerCase() != e.name.toLowerCase()) continue;
        final sets = mapList(a['sets'] ?? a['setsDetail'])
            .where(
              (x) =>
                  x['done'] == true &&
                  _s(x['type']) != 'warmup' &&
                  _s(x['type']) != 'timed' &&
                  _s(x['type']) != 'cardio',
            )
            .toList();
        if (sets.isEmpty) continue;
        sets.sort((x, y) {
          final kx = asDouble(x['kg'] ?? x['weight']);
          final ky = asDouble(y['kg'] ?? y['weight']);
          return ky != kx
              ? ky.compareTo(kx)
              : asInt(y['reps']).compareTo(asInt(x['reps']));
        });
        hits.add((
          kg: asDouble(sets.first['kg'] ?? sets.first['weight']),
          reps: asInt(sets.first['reps']),
        ));
      }
    }
    if (hits.isEmpty) {
      return (
        last: 'Not logged yet',
        pr: 'No PR yet',
        target: 'First session sets your baseline',
      );
    }
    String fmt(({double kg, int reps}) h) =>
        h.kg > 0 ? '${_fmtNum(h.kg)} kg × ${h.reps}' : '${h.reps} reps';
    final last = hits.last;
    var best = hits.first;
    for (final h in hits) {
      if (h.kg > best.kg || (h.kg == best.kg && h.reps > best.reps)) best = h;
    }
    final target = last.kg > 0
        ? last.reps >= 12
              ? 'Try ${_fmtNum(last.kg + 2.5)} kg × ${math.max(6, last.reps - 4)}'
              : 'Beat ${_fmtNum(last.kg)} kg × ${last.reps} — one more rep'
        : 'Beat ${last.reps} reps';
    return (last: fmt(last), pr: fmt(best), target: target);
  }

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

  String _rowSub(
    FinalExercise e, {
    List<Map<String, dynamic>>? sessions,
    bool? extra,
  }) {
    final st = _stats(e, sessions);
    final state = (extra ?? _isExtra(e)) ? " · Extra in today's workout" : '';
    final pr = st.pr != 'No PR yet'
        ? ' · PR ${st.pr.split(' ×').first}'
        : st.last != 'Not logged yet'
        ? ' · last ${st.last}'
        : '';
    return '${e.muscle == 'Cardio' ? 'Cardiovascular System' : e.muscle} · '
        '${e.equipment == 'Bodyweight' ? 'Body Weight' : e.equipment}'
        '${e.custom ? ' · Yours' : ''}$state$pr';
  }

  void _toggleToday(FinalExercise e) {
    if (widget.pickOnly) {
      Navigator.pop(context, e);
      return;
    }
    if (_isExtra(e)) {
      final list = store.db['extraExercises'];
      if (list is List) {
        list.removeWhere(
          (x) =>
              x is Map &&
              x['date'] == todayKey() &&
              x['phone'] == _phone &&
              ('${x['exerciseId']}' == e.id ||
                  _s(x['name']).toLowerCase() == e.name.toLowerCase()),
        );
      }
      for (final s in store.list('workoutSessions')) {
        if (s['date'] == todayKey() && s['clientPhone'] == _phone) {
          final exs = mapList(s['exercises']);
          exs.removeWhere(
            (x) =>
                x['extra'] == true &&
                _s(x['name']).toLowerCase() == e.name.toLowerCase() &&
                !mapList(x['sets']).any((set) => set['done'] == true),
          );
          s['exercises'] = exs;
        }
      }
      store.save();
      setState(() {});
      toast(context, "${e.name} removed from today's workout");
      return;
    }
    store.addTo('extraExercises', {
      'id': 'extra-${DateTime.now().microsecondsSinceEpoch}',
      'phone': _phone,
      'date': todayKey(),
      'exerciseId': e.id,
      'animationId': e.effectiveAnimationId,
      'name': e.name,
      'muscle': e.muscle,
      'equipment': e.equipment,
      'extra': true,
      'sets': [
        {'kg': 0, 'reps': 10, 'done': false},
        {'kg': 0, 'reps': 10, 'done': false},
        {'kg': 0, 'reps': 10, 'done': false},
      ],
    });
    for (final s in store.list('workoutSessions')) {
      if (s['date'] == todayKey() && s['clientPhone'] == _phone) {
        final exs = (s['exercises'] as List?) ?? <dynamic>[];
        exs.add({...e.toPlanExercise(), 'extra': true});
        s['exercises'] = exs;
      }
    }
    store.save();
    setState(() {});
    toast(context, "${e.name} added to today's workout as Extra");
  }

  @override
  Widget build(BuildContext context) {
    // Computed once per build: _all sorts the 625-exercise catalogue,
    // and each getter below used to re-sort / re-scan the store.
    final all = _all;
    final favs = _favs;
    final list = filterFinalExercises(
      all,
      query: _q,
      muscle: _muscle,
      equipment: _equipment,
    ).where((e) => !_favOnly || favs.contains(e.name)).toList();
    final shown = list.take(_shown).toList();
    final muscles = [
      'All',
      ...{for (final e in all) e.muscle}.toList()..sort(),
    ];
    final equipments = [
      'All',
      ...{for (final e in all) e.equipment}.toList()..sort(),
    ];
    final addedIds = _addedIds;
    final addedNames = _addedNames;
    final sessions = _mySessions();
    bool extraOf(FinalExercise e) =>
        addedIds.contains(e.id) || addedNames.contains(e.name.toLowerCase());
    final doneToday = store.workoutSessionFor(_phone, todayKey()) != null;
    final hasPlan = store
        .list('workoutPlans')
        .any((p) => p['clientPhone'] == _phone && p['active'] != false);
    final purpose = doneToday
        ? "Finished today's workout? Tap + to add extra exercises to the same workout."
        : hasPlan
        ? "Tap + to add extra exercises to today's workout — they play after the planned exercises."
        : "Tap + to build today's workout from the library.";
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text(
          widget.pickOnly ? 'Choose exercise' : 'Add extra workout',
          style: _t(FFDesign.textTitle, FontWeight.w800),
        ),
      ),
      // Sliver body: Show-more pagination stays (6, then +36), but
      // only rows near the viewport are built, so expanding towards
      // all 625 exercises no longer mounts every animated thumbnail.
      body: CustomScrollView(
        cacheExtent: 600,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _loading
                        ? 'Loading exercise library…'
                        : '$purpose ${all.length} exercises in the library.',
                    style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          textAlign: TextAlign.left,
                          textAlignVertical: TextAlignVertical.center,
                          onChanged: (v) => setState(() {
                            _q = v;
                            _shown = 6;
                          }),
                          style: _t(FFDesign.textBody, FontWeight.w600),
                          decoration: InputDecoration(
                            hintText: 'Search exercises',
                            hintStyle: _t(
                              FFDesign.textBody,
                              FontWeight.w500,
                              c: FFColors.muted,
                            ),
                            prefixIcon: const Icon(
                              LucideIcons.search,
                              size: FFDesign.iconMd,
                              color: FFColors.muted,
                            ),
                            filled: true,
                            fillColor: FFColors.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      IconButton(
                        tooltip: _grid
                            ? 'Show exercises as list'
                            : 'Show exercises as grid',
                        onPressed: () => setState(() => _grid = !_grid),
                        icon: Icon(
                          _grid ? LucideIcons.list : LucideIcons.layoutGrid,
                          color: FFColors.text,
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: FFColors.surface2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          ),
                          minimumSize: const Size(52, 52),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        fsChip(
                          'Filters${(_equipment != 'All' || _favOnly) ? ' · on' : ''}',
                          on: _showFilters || _equipment != 'All' || _favOnly,
                          onTap: () =>
                              setState(() => _showFilters = !_showFilters),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        for (final m in muscles) ...[
                          fsChip(
                            m,
                            on: _muscle == m,
                            onTap: () => setState(() {
                              _muscle = m;
                              _shown = 6;
                            }),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                        ],
                      ],
                    ),
                  ),
                  if (_showFilters) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    _chipRow(equipments, _equipment, (m) => _equipment = m),
                    const SizedBox(height: FFDesign.spaceSm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: fsChip(
                        'Favourites only',
                        on: _favOnly,
                        onTap: () => setState(() {
                          _favOnly = !_favOnly;
                          _shown = 6;
                        }),
                      ),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  FFCard(
                    padding: const EdgeInsets.all(12),
                    onTap: _createOwn,
                    child: Row(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: FFColors.surface2,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          ),
                          child: const Icon(
                            LucideIcons.plus,
                            size: FFDesign.iconLg,
                            color: FFColors.muted,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Create your own exercise',
                                style: _t(FFDesign.textBody, FontWeight.w600),
                              ),
                              Text(
                                'Name, body part, optional photo or video',
                                style: _t(
                                  FFDesign.textBody,
                                  FontWeight.w500,
                                  c: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(LucideIcons.plus, size: FFDesign.iconLg),
                      ],
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Text(
                    '${list.length} exercise${list.length == 1 ? '' : 's'}'
                    '${addedNames.isEmpty ? '' : " · ${addedNames.length} extra in today's workout"}',
                    style: _t(FFDesign.textCaption, FontWeight.w700, c: FFColors.muted),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                ],
              ),
            ),
          ),
          if (!_loading && list.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
              sliver: SliverToBoxAdapter(
                child: Text(
                  _favOnly && favs.isEmpty
                      ? 'No favourites yet — tap the star on any exercise.'
                      : 'Nothing matches. Try clearing a filter.',
                  style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
                ),
              ),
            )
          else if (_grid)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 0.82,
                ),
                itemCount: shown.length,
                itemBuilder: (_, i) => _gridCard(
                  shown[i],
                  favs,
                  sessions: sessions,
                  extra: extraOf(shown[i]),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _rowCard(
                    shown[i],
                    favs,
                    sessions: sessions,
                    extra: extraOf(shown[i]),
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (list.length > shown.length)
                    TextButton(
                      onPressed: () => setState(() => _shown += 36),
                      child: Text(
                        'Show more (${shown.length} of ${list.length})',
                        style: _t(FFDesign.textBody, FontWeight.w800, c: FFColors.accent),
                      ),
                    )
                  else if (list.length > 6)
                    TextButton(
                      onPressed: () => setState(() => _shown = 6),
                      child: Text(
                        'Show less',
                        style: _t(FFDesign.textBody, FontWeight.w800, c: FFColors.accent),
                      ),
                    ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    finalExerciseCredit,
                    style: _t(FFDesign.textCaption, FontWeight.w500, c: FFColors.muted),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _star(FinalExercise e, Set<String> favs) => IconButton(
    tooltip: favs.contains(e.name)
        ? 'Remove ${e.name} from favourites'
        : 'Add ${e.name} to favourites',
    constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
    padding: EdgeInsets.zero,
    onPressed: () => _toggleFav(e),
    icon: Icon(
      LucideIcons.star,
      size: FFDesign.iconMd,
      color: favs.contains(e.name) ? FFColors.accent : FFColors.muted,
    ),
  );

  Widget _addBtn(FinalExercise e, {bool? extra}) {
    final added = !widget.pickOnly && (extra ?? _isExtra(e));
    return IconButton(
      tooltip: added
          ? "Remove extra from today's workout: ${e.name}"
          : "Add extra to today's workout: ${e.name}",
      onPressed: () => _toggleToday(e),
      icon: Icon(
        added ? LucideIcons.check : LucideIcons.plus,
        color: added ? FFColors.onAccent : FFColors.text,
      ),
      style: IconButton.styleFrom(
        backgroundColor: added ? FFColors.accent : FFColors.surface2,
        shape: const CircleBorder(),
      ),
    );
  }

  Widget _rowCard(
    FinalExercise e,
    Set<String> favs, {
    List<Map<String, dynamic>>? sessions,
    bool? extra,
  }) => FFCard(
    padding: const EdgeInsets.all(12),
    onTap: () => _detail(e),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
          child: SizedBox(
            width: 64,
            child: e.custom && e.demoUrl.isNotEmpty && e.demoType == 'image'
                ? Image.file(
                    File(e.demoUrl),
                    height: 64,
                    cacheWidth: 192,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        finalExerciseAnimation(e, height: 64),
                  )
                : finalExerciseAnimation(e, height: 64),
          ),
        ),
        const SizedBox(width: FFDesign.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.name,
                style: _t(FFDesign.textBody, FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                _rowSub(e, sessions: sessions, extra: extra),
                style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        _star(e, favs),
        _addBtn(e, extra: extra),
      ],
    ),
  );

  Widget _gridCard(
    FinalExercise e,
    Set<String> favs, {
    List<Map<String, dynamic>>? sessions,
    bool? extra,
  }) => FFCard(
    padding: const EdgeInsets.all(12),
    onTap: () => _detail(e),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              child: finalExerciseAnimation(e, height: 96),
            ),
            Positioned(right: 0, top: 0, child: _addBtn(e, extra: extra)),
          ],
        ),
        const SizedBox(height: FFDesign.spaceSm),
        Row(
          children: [
            Expanded(
              child: Text(
                e.name,
                style: _t(FFDesign.textBody, FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            _star(e, favs),
          ],
        ),
        Text(
          _rowSub(e, sessions: sessions, extra: extra),
          style: _t(FFDesign.textCaption, FontWeight.w500, c: FFColors.muted),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );

  Widget _chipRow(
    List<String> values,
    String selected,
    void Function(String) apply,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final m in values) ...[
          fsChip(
            m,
            on: selected == m,
            onTap: () => setState(() {
              apply(m);
              _shown = 6;
            }),
          ),
          const SizedBox(width: FFDesign.spaceSm),
        ],
      ],
    ),
  );

  void _createOwn() {
    final name = TextEditingController();
    var muscle = 'Chest';
    var equipment = 'Bodyweight';
    var demoType = '';
    var demoUrl = '';
    var error = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: FFColors.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (c, setLocal) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(c).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Create your own exercise',
                    style: _t(FFDesign.textTitle, FontWeight.w800),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  TextField(
                    controller: name,
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: const InputDecoration(
                      labelText: 'Exercise name',
                      hintText: 'e.g. Cable Woodchopper',
                    ),
                    onChanged: (_) => setLocal(() => error = ''),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: muscle,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Body part',
                          ),
                          items: [
                            for (final m in _muscles.where((m) => m != 'All'))
                              DropdownMenuItem(
                                value: m,
                                child: Text(m, maxLines: 1),
                              ),
                          ],
                          onChanged: (v) =>
                              setLocal(() => muscle = v ?? muscle),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: equipment,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Equipment',
                          ),
                          items: [
                            for (final m in _equipments.where(
                              (m) => m != 'All',
                            ))
                              DropdownMenuItem(
                                value: m,
                                child: Text(m, maxLines: 1),
                              ),
                          ],
                          onChanged: (v) =>
                              setLocal(() => equipment = v ?? equipment),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  if (demoUrl.isNotEmpty && demoType == 'image')
                    ClipRRect(
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      child: Image.file(
                        File(demoUrl),
                        height: 176,
                        width: double.infinity,
                        cacheHeight: 528,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    )
                  else
                    Container(
                      height: 176,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: FFColors.text,
                        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      ),
                      alignment: Alignment.center,
                      child: FinalMuscleBody(muscles: [muscle], height: 150),
                    ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await FilePicker.platform.pickFiles(
                              type: FileType.media,
                            );
                            final f = picked?.files.firstOrNull;
                            if (f?.path == null) return;
                            final isVideo =
                                (f!.extension ?? '').toLowerCase() == 'mp4' ||
                                (f.extension ?? '').toLowerCase() == 'mov' ||
                                (f.extension ?? '').toLowerCase() == 'webm';
                            if (f.size > (isVideo ? 25000000 : 5000000)) {
                              setLocal(
                                () => error = isVideo
                                    ? '"${f.name}" is over 25 MB — upload a shorter clip.'
                                    : '"${f.name}" is over 5 MB — upload a smaller photo or GIF.',
                              );
                              return;
                            }
                            setLocal(() {
                              demoUrl = f.path!;
                              demoType = isVideo
                                  ? 'video'
                                  : (f.extension ?? '').toLowerCase() == 'gif'
                                  ? 'gif'
                                  : 'image';
                              error = '';
                            });
                          },
                          icon: const Icon(LucideIcons.imagePlus, size: FFDesign.iconSm),
                          label: Text(
                            demoUrl.isEmpty
                                ? 'Add photo or video'
                                : 'Change photo / video',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      if (demoUrl.isNotEmpty) ...[
                        const SizedBox(width: FFDesign.spaceSm),
                        OutlinedButton(
                          onPressed: () => setLocal(() {
                            demoUrl = '';
                            demoType = '';
                          }),
                          child: const Text('Remove', maxLines: 1),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    'No photo? The animation above plays in the library and loops in your workout preview.',
                    style: _t(FFDesign.textCaption, FontWeight.w600, c: FFColors.muted),
                  ),
                  if (error.isNotEmpty) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Text(
                      error,
                      style: _t(FFDesign.textBody, FontWeight.w700, c: FFColors.danger),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  SizedBox(
                    width: double.infinity,
                    child: fsBtn('Add to my library', () {
                      final clean = name.text.trim();
                      if (clean.isEmpty) {
                        setLocal(() => error = 'Give your exercise a name.');
                        return;
                      }
                      if (_all.any(
                        (x) => x.name.toLowerCase() == clean.toLowerCase(),
                      )) {
                        setLocal(
                          () => error = '"$clean" is already in the library.',
                        );
                        return;
                      }
                      final ex = {
                        'id': 'custom-${DateTime.now().microsecondsSinceEpoch}',
                        'phone': _phone,
                        'name': clean,
                        'muscle': muscle,
                        'equipment': equipment,
                        'cue': 'Controlled form, full range.',
                        'demoType': demoType,
                        'demoUrl': demoUrl,
                        'custom': true,
                      };
                      store.addTo('customExercises', ex);
                      store.save();
                      Navigator.pop(sheetContext);
                      setState(() {
                        _q = clean;
                        _muscle = 'All';
                        _equipment = 'All';
                        _favOnly = false;
                        _shown = 6;
                      });
                      final created = _custom.firstWhere(
                        (x) => x.name == clean,
                      );
                      if (!widget.pickOnly && !_isExtra(created)) {
                        _toggleToday(created);
                      }
                    }, icon: LucideIcons.plus),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _detail(FinalExercise e) {
    final stats = _stats(e);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: FFColors.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (c, setLocal) {
          final fav = _favs.contains(e.name);
          final added = !widget.pickOnly && _isExtra(e);
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.82,
            maxChildSize: 0.95,
            builder: (_, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              children: [
                Text(e.name, style: _t(FFDesign.textTitle, FontWeight.w800)),
                const SizedBox(height: FFDesign.spaceMd),
                FinalExerciseAnimationCard(
                  exercise: e.toPlanExercise(),
                  muscle: e.muscle,
                  equipment: e.equipment,
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Wrap(
                  spacing: FFDesign.spaceSm,
                  runSpacing: FFDesign.spaceSm,
                  children: [
                    for (final chip in [
                      e.muscle == 'Cardio' ? 'Cardiovascular System' : e.muscle,
                      e.equipment == 'Bodyweight' ? 'Body Weight' : e.equipment,
                      if (e.hold) 'Timed',
                      if (e.custom) 'Your exercise',
                      for (final s in e.secondaryMuscles) '+ $s',
                    ])
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.surface2,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: Text(
                          chip,
                          style: _t(FFDesign.textCaption, FontWeight.w800, c: FFColors.muted),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  e.steps.isEmpty
                      ? 'Follow the animation with controlled form.'
                      : e.steps.join(' '),
                  style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (label, value) in [
                      ('Last time', stats.last),
                      ('Personal record', stats.pr),
                      ('Next target', stats.target),
                    ]) ...[
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: FFColors.well,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label.toUpperCase(),
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w800,
                                  c: FFColors.muted,
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceXs),
                              Text(value, style: _t(FFDesign.textBody, FontWeight.w800)),
                            ],
                          ),
                        ),
                      ),
                      if (label != 'Next target') const SizedBox(width: FFDesign.spaceSm),
                    ],
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Expanded(
                      child: fsBtn(
                        widget.pickOnly
                            ? 'Use this exercise'
                            : added
                            ? "Extra in today's workout — tap to remove"
                            : "Add extra to today's workout",
                        () {
                          Navigator.pop(sheetContext);
                          _toggleToday(e);
                        },
                        icon: added ? LucideIcons.check : LucideIcons.plus,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    OutlinedButton.icon(
                      onPressed: () {
                        _toggleFav(e);
                        setLocal(() {});
                      },
                      icon: Icon(
                        LucideIcons.star,
                        size: FFDesign.iconSm,
                        color: fav ? FFColors.accent : null,
                      ),
                      label: Text(
                        fav ? 'Favourited' : 'Favourite',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
                if (e.custom)
                  TextButton(
                    onPressed: () {
                      if (_isExtra(e)) _toggleToday(e);
                      final list = store.db['customExercises'];
                      if (list is List) {
                        list.removeWhere(
                          (x) =>
                              x is Map &&
                              x['phone'] == _phone &&
                              x['name'] == e.name,
                        );
                      }
                      store.save();
                      Navigator.pop(sheetContext);
                      setState(() {});
                    },
                    child: Text(
                      'Delete my exercise',
                      style: _t(FFDesign.textBody, FontWeight.w800, c: FFColors.danger),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ templates

/// Full built-in templates (prototype): 49 workout templates with real
/// exercises/sets/reps/rest and 12 diet templates with real
/// meals/times/macros. Assigning one creates a populated plan — never an
/// empty shell. Exercise ids/animation ids point into the bundled
/// 625-exercise catalogue, so every template exercise has its animation.
class FinalTemplateExercise {
  const FinalTemplateExercise(
    this.name,
    this.exerciseId,
    this.muscle,
    this.sets,
    this.reps,
    this.restSec, {
    this.animationId = '',
  });
  final String name, exerciseId, muscle, reps;
  final int sets, restSec;
  final String animationId;

  /// Upstream holds/stretches: still.webp only, no animation.webp
  /// (open-exercises-3d v1.2.0). Everything else loops.
  static const _stillOnly = {
    'everkinetic-122',
    'gw-running-man-hold',
    'gw-single-leg-balance',
    'gw-spanish-squat-hold',
    'gw-thumb-isometric',
    'wger-1002',
    'wger-1230',
    'wger-1231',
    'wger-1232',
    'wger-1233',
    'wger-1239',
    'wger-1274',
    'wger-1307',
    'wger-1452',
    'wger-1615',
    'wger-1733',
    'wger-1861',
    'wger-1867',
    'wger-1868',
    'wger-1869',
    'wger-1870',
    'wger-1872',
    'wger-1873',
    'wger-1874',
    'wger-1875',
    'wger-1876',
    'wger-1916',
    'wger-2006',
    'wger-297',
    'wger-31',
    'wger-458',
    'wger-580',
    'wger-804',
  };

  Map<String, dynamic> toMap() {
    final repsInt =
        int.tryParse(RegExp(r'\d+').firstMatch(reps)?.group(0) ?? '') ?? 10;
    final anim = animationId.isEmpty ? exerciseId : animationId;
    final asset =
        'assets/exercises/media/$anim/'
        '${_stillOnly.contains(anim) ? 'still' : 'animation'}.webp';
    return <String, dynamic>{
      'name': name,
      'exerciseId': exerciseId,
      'animationId': anim,
      'muscle': muscle,
      'rest': restSec,
      'instructions': '',
      'demo': asset,
      'demoType': 'bundled_animation',
      'demoUrl': asset,
      'sets': List.generate(
        sets,
        (_) => <String, dynamic>{'kg': 0, 'reps': repsInt, 'done': false},
      ),
      'setDetails': List.generate(
        sets,
        (_) => <String, dynamic>{'weight': '', 'reps': reps},
      ),
    };
  }
}

class FinalWorkoutTemplate {
  const FinalWorkoutTemplate(
    this.name,
    this.category,
    this.focus,
    this.minutes,
    this.exercises,
  );
  final String name, category, focus;
  final int minutes;
  final List<FinalTemplateExercise> exercises;
}

class FinalTemplateMeal {
  const FinalTemplateMeal(
    this.title,
    this.time,
    this.itemsText,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre,
    this.alternative,
  );

  /// Renameable meal title (Breakfast/Lunch/…); the plan slot stays
  /// Meal 1, Meal 2… in time order.
  final String title, time, itemsText, alternative;
  final int kcal;
  final double protein, carbs, fat, fibre;

  Map<String, dynamic> toMap(int index) => <String, dynamic>{
    'slot': 'Meal ${index + 1}',
    'title': title,
    'time': time,
    'name': itemsText,
    'itemsText': itemsText,
    'items': <dynamic>[],
    'qty': 1,
    'unit': 'serving',
    'kcal': kcal,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'fibre': fibre,
    'micros': <String, dynamic>{'fibre': fibre},
    'alternative': alternative,
  };
}

class FinalDietTemplate {
  const FinalDietTemplate(this.name, this.meals);
  final String name;
  final List<FinalTemplateMeal> meals;
  int get kcal => meals.fold(0, (a, m) => a + m.kcal);
  double get protein => meals.fold(0.0, (a, m) => a + m.protein);
  double get carbs => meals.fold(0.0, (a, m) => a + m.carbs);
  double get fat => meals.fold(0.0, (a, m) => a + m.fat);
  double get fibre => meals.fold(0.0, (a, m) => a + m.fibre);
}

/// Shared exercise pool: (name, catalogue id, muscle, sets, reps, rest).
/// ff-* ids are the FitFreaker catalogue additions; their animationId is
/// the closest open-exercises-3d animation from the bundled mapping.
const _pool = <String, FinalTemplateExercise>{
  'bench': FinalTemplateExercise(
    'Barbell Bench Press',
    'wger-73',
    'Chest',
    4,
    '8-10',
    90,
  ),
  'bench5': FinalTemplateExercise(
    'Barbell Bench Press',
    'wger-73',
    'Chest',
    5,
    '5',
    150,
  ),
  'inclineDb': FinalTemplateExercise(
    'Incline Dumbbell Press',
    'everkinetic-350',
    'Chest',
    3,
    '10-12',
    60,
  ),
  'machinePress': FinalTemplateExercise(
    'Machine Chest Press',
    'everkinetic-305',
    'Chest',
    3,
    '10-12',
    60,
  ),
  'cableFly': FinalTemplateExercise(
    'Cable Fly',
    'everkinetic-273',
    'Chest',
    3,
    '12-15',
    45,
  ),
  'dbFly': FinalTemplateExercise(
    'Dumbbell Fly',
    'wger-238',
    'Chest',
    3,
    '12',
    45,
  ),
  'pecDeck': FinalTemplateExercise(
    'Machine Pec Deck',
    'ff-070',
    'Chest',
    3,
    '12-15',
    45,
    animationId: 'wger-135',
  ),
  'pushup': FinalTemplateExercise(
    'Push-Ups',
    'everkinetic-340',
    'Chest',
    3,
    '12-15',
    60,
  ),
  'inclinePushup': FinalTemplateExercise(
    'Incline Push-Up',
    'ff-038',
    'Chest',
    3,
    '12-15',
    60,
    animationId: 'everkinetic-340',
  ),
  'dips': FinalTemplateExercise('Dips', 'wger-194', 'Triceps', 3, '8-12', 60),
  'ohp': FinalTemplateExercise(
    'Overhead Press',
    'wger-1893',
    'Shoulders',
    4,
    '6-8',
    90,
  ),
  'dbPress': FinalTemplateExercise(
    'Dumbbell Shoulder Press',
    'everkinetic-137',
    'Shoulders',
    3,
    '10-12',
    60,
  ),
  'arnold': FinalTemplateExercise(
    'Arnold Press',
    'ff-069',
    'Shoulders',
    3,
    '10',
    60,
    animationId: 'everkinetic-137',
  ),
  'lateral': FinalTemplateExercise(
    'Lateral Raises',
    'wger-348',
    'Shoulders',
    3,
    '15',
    45,
  ),
  'frontRaise': FinalTemplateExercise(
    'Front Dumbbell Raise',
    'everkinetic-146',
    'Shoulders',
    3,
    '12',
    45,
  ),
  'rearFly': FinalTemplateExercise(
    'Cable Rear Delt Fly',
    'wger-822',
    'Shoulders',
    3,
    '15',
    45,
  ),
  'facePull': FinalTemplateExercise(
    'Face Pull',
    'ff-068',
    'Shoulders',
    3,
    '15',
    45,
    animationId: 'gw-cable-face-pull',
  ),
  'shrug': FinalTemplateExercise(
    'Cable Shrugs',
    'everkinetic-59',
    'Back',
    3,
    '12-15',
    45,
  ),
  'uprightRow': FinalTemplateExercise(
    'Upright Barbell Row',
    'everkinetic-75',
    'Shoulders',
    3,
    '10-12',
    60,
  ),
  'pushdown': FinalTemplateExercise(
    'Tricep Pushdown',
    'everkinetic-955',
    'Triceps',
    3,
    '12-15',
    45,
    animationId: 'wger-1900',
  ),
  'ropePushdown': FinalTemplateExercise(
    'Rope Pushdown',
    'wger-1900',
    'Triceps',
    3,
    '12-15',
    45,
  ),
  'skull': FinalTemplateExercise(
    'Lying Tricep Extension',
    'everkinetic-929',
    'Triceps',
    3,
    '10-12',
    60,
  ),
  'closeGrip': FinalTemplateExercise(
    'Close Grip Bench Press',
    'everkinetic-238',
    'Triceps',
    3,
    '8-10',
    90,
  ),
  'diamond': FinalTemplateExercise(
    'Diamond Push-Up',
    'ff-040',
    'Triceps',
    3,
    '10-12',
    60,
    animationId: 'everkinetic-937',
  ),
  'deadlift': FinalTemplateExercise(
    'Deadlift',
    'ff-066',
    'Back',
    4,
    '5',
    150,
    animationId: 'wger-184',
  ),
  'pullup': FinalTemplateExercise(
    'Pull-Up',
    'ff-065',
    'Back',
    4,
    '6-10',
    90,
    animationId: 'wger-152',
  ),
  'chinup': FinalTemplateExercise('Chin-Up', 'wger-152', 'Back', 3, '8-10', 90),
  'latPulldown': FinalTemplateExercise(
    'Lat Pulldown',
    'ff-064',
    'Back',
    4,
    '10-12',
    60,
    animationId: 'wger-158',
  ),
  'bbRow': FinalTemplateExercise(
    'Barbell Bent Over Row',
    'everkinetic-119',
    'Back',
    4,
    '8-10',
    90,
  ),
  'cableRow': FinalTemplateExercise(
    'Seated Cable Row',
    'wger-1117',
    'Back',
    3,
    '10-12',
    60,
  ),
  'tbar': FinalTemplateExercise('T-Bar Row', 'wger-919', 'Back', 3, '10', 60),
  'chestRow': FinalTemplateExercise(
    'Chest-Supported Row',
    'ff-061',
    'Back',
    3,
    '10-12',
    60,
    animationId: 'wger-1117',
  ),
  'bodyRow': FinalTemplateExercise(
    'Body Row',
    'everkinetic-371',
    'Back',
    3,
    '10-12',
    60,
  ),
  'pullover': FinalTemplateExercise(
    'Dumbbell Pullover',
    'everkinetic-228',
    'Back',
    3,
    '12',
    45,
  ),
  'goodMorning': FinalTemplateExercise(
    'Good Morning',
    'wger-1392',
    'Back',
    3,
    '10',
    60,
  ),
  'backExt': FinalTemplateExercise('Superman', 'wger-636', 'Back', 3, '12', 45),
  'bbCurl': FinalTemplateExercise(
    'Barbell Curl',
    'ff-067',
    'Biceps',
    3,
    '10-12',
    60,
    animationId: 'everkinetic-968',
  ),
  'dbCurl': FinalTemplateExercise(
    'Alternating Dumbbell Curl',
    'wger-2046',
    'Biceps',
    3,
    '12',
    45,
  ),
  'hammer': FinalTemplateExercise(
    'Hammer Curl',
    'everkinetic-966',
    'Biceps',
    3,
    '12',
    45,
  ),
  'preacher': FinalTemplateExercise(
    'Preacher Curl',
    'wger-2020',
    'Biceps',
    3,
    '10-12',
    45,
  ),
  'cableCurl': FinalTemplateExercise(
    'Cable Curl',
    'everkinetic-967',
    'Biceps',
    3,
    '12-15',
    45,
  ),
  'squat': FinalTemplateExercise(
    'Barbell Squat',
    'everkinetic-485',
    'Legs',
    4,
    '6-8',
    120,
  ),
  'squat5': FinalTemplateExercise(
    'Barbell Squat',
    'everkinetic-485',
    'Legs',
    5,
    '5',
    150,
  ),
  'frontSquat': FinalTemplateExercise(
    'Front Squat',
    'everkinetic-889',
    'Legs',
    3,
    '8',
    90,
  ),
  'legPress': FinalTemplateExercise(
    'Leg Press',
    'wger-371',
    'Legs',
    3,
    '12',
    90,
  ),
  'hackSquat': FinalTemplateExercise(
    'Hack Squat',
    'everkinetic-870',
    'Legs',
    3,
    '10-12',
    90,
  ),
  'goblet': FinalTemplateExercise(
    'Goblet Squat',
    'ff-050',
    'Legs',
    3,
    '10-12',
    60,
    animationId: 'everkinetic-881',
  ),
  'dbSquat': FinalTemplateExercise(
    'Dumbbell Squat',
    'everkinetic-881',
    'Legs',
    3,
    '12',
    60,
  ),
  'rdl': FinalTemplateExercise(
    'Romanian Deadlift',
    'wger-507',
    'Legs',
    3,
    '10',
    90,
  ),
  'dbRdl': FinalTemplateExercise(
    'Dumbbell Romanian Deadlift',
    'wger-1652',
    'Legs',
    3,
    '10-12',
    60,
  ),
  'sumo': FinalTemplateExercise(
    'Sumo Deadlift',
    'wger-630',
    'Legs',
    3,
    '8',
    90,
  ),
  'lunge': FinalTemplateExercise(
    'Walking Lunges',
    'everkinetic-480',
    'Legs',
    3,
    '12 / leg',
    60,
  ),
  'revLunge': FinalTemplateExercise(
    'Reverse Lunges',
    'wger-999',
    'Legs',
    3,
    '10 / leg',
    60,
  ),
  'dbLunge': FinalTemplateExercise(
    'Dumbbell Lunges',
    'everkinetic-462',
    'Legs',
    3,
    '10 / leg',
    60,
  ),
  'bulgarian': FinalTemplateExercise(
    'Bulgarian Split Squat',
    'ff-051',
    'Legs',
    3,
    '10 / leg',
    60,
    animationId: 'wger-1651',
  ),
  'legExt': FinalTemplateExercise(
    'Leg Extension',
    'wger-369',
    'Legs',
    3,
    '12-15',
    45,
  ),
  'legCurl': FinalTemplateExercise(
    'Leg Curl',
    'wger-364',
    'Legs',
    3,
    '12-15',
    45,
  ),
  'seatCurl': FinalTemplateExercise(
    'Seated Leg Curl',
    'everkinetic-474',
    'Legs',
    3,
    '12',
    45,
  ),
  'hipThrust': FinalTemplateExercise(
    'Barbell Hip Thrust',
    'ff-058',
    'Glutes',
    4,
    '10-12',
    90,
    animationId: 'wger-1642',
  ),
  'gluteBridge': FinalTemplateExercise(
    'Glute Bridge',
    'wger-265',
    'Glutes',
    3,
    '15',
    45,
  ),
  'kickback': FinalTemplateExercise(
    'Cable Kickback',
    'ff-059',
    'Glutes',
    3,
    '12 / leg',
    45,
    animationId: 'everkinetic-886',
  ),
  'abduction': FinalTemplateExercise(
    'Hip Abduction Machine',
    'ff-060',
    'Glutes',
    3,
    '15',
    45,
    animationId: 'wger-2005',
  ),
  'calf': FinalTemplateExercise(
    'Standing Calf Raises',
    'wger-622',
    'Calves',
    4,
    '15',
    45,
  ),
  'seatCalf': FinalTemplateExercise(
    'Seated Calf Raise',
    'ff-071',
    'Calves',
    3,
    '15',
    45,
    animationId: 'wger-2015',
  ),
  'kbSwing': FinalTemplateExercise(
    'Kettlebell Swing',
    'wger-960',
    'Glutes',
    4,
    '15',
    60,
  ),
  'kbDeadlift': FinalTemplateExercise(
    'Kettlebell Deadlift',
    'ff-076',
    'Back',
    3,
    '12',
    60,
    animationId: 'wger-1003',
  ),
  'cleanPress': FinalTemplateExercise(
    'Clean and Press',
    'wger-1901',
    'Full body',
    4,
    '6',
    90,
  ),
  'pushPress': FinalTemplateExercise(
    'Push Press',
    'wger-478',
    'Shoulders',
    3,
    '8',
    90,
  ),
  'plank': FinalTemplateExercise('Plank', 'wger-458', 'Core', 3, '45s', 45),
  'sidePlank': FinalTemplateExercise(
    'Side Plank',
    'wger-580',
    'Core',
    3,
    '30s / side',
    45,
  ),
  'crunch': FinalTemplateExercise('Crunches', 'wger-167', 'Core', 3, '15', 45),
  'revCrunch': FinalTemplateExercise(
    'Reverse Crunch',
    'ff-030',
    'Core',
    3,
    '12',
    45,
    animationId: 'wger-167',
  ),
  'bicycle': FinalTemplateExercise(
    'Bicycle Crunch',
    'ff-031',
    'Core',
    3,
    '20',
    45,
    animationId: 'everkinetic-1041',
  ),
  'legRaise': FinalTemplateExercise(
    'Flat Bench Leg Raises',
    'everkinetic-99',
    'Core',
    3,
    '12',
    45,
  ),
  'hangRaise': FinalTemplateExercise(
    'Hanging Knee Raise',
    'ff-028',
    'Core',
    3,
    '10-12',
    60,
    animationId: 'everkinetic-99',
  ),
  'russian': FinalTemplateExercise(
    'Russian Twist',
    'wger-1193',
    'Core',
    3,
    '20',
    45,
  ),
  'deadBug': FinalTemplateExercise(
    'Dead Bug',
    'ff-025',
    'Core',
    3,
    '10 / side',
    45,
    animationId: 'wger-1572',
  ),
  'birdDog': FinalTemplateExercise(
    'Bird Dog',
    'wger-1572',
    'Core',
    3,
    '10 / side',
    45,
  ),
  'hollow': FinalTemplateExercise(
    'Hollow Hold',
    'wger-297',
    'Core',
    3,
    '30s',
    45,
  ),
  'pallof': FinalTemplateExercise(
    'Pallof Press',
    'wger-1194',
    'Core',
    3,
    '10 / side',
    45,
  ),
  'shoulderTap': FinalTemplateExercise(
    'Plank Shoulder Taps',
    'wger-1091',
    'Core',
    3,
    '20',
    45,
  ),
  'mtClimber': FinalTemplateExercise(
    'Mountain Climbers',
    'ff-034',
    'Core',
    3,
    '30s',
    45,
    animationId: 'wger-983',
  ),
  'burpee': FinalTemplateExercise(
    'Burpee',
    'ff-046',
    'Full body',
    3,
    '10',
    60,
    animationId: 'wger-1982',
  ),
  'jumpJack': FinalTemplateExercise(
    'Jumping Jacks',
    'wger-320',
    'Cardio',
    3,
    '30s',
    30,
  ),
  'highKnees': FinalTemplateExercise(
    'High Knees',
    'wger-983',
    'Cardio',
    3,
    '30s',
    30,
  ),
  'skipping': FinalTemplateExercise(
    'Skipping Rope',
    'ff-006',
    'Cardio',
    4,
    '60s',
    45,
    animationId: 'wger-320',
  ),
  'bike': FinalTemplateExercise(
    'Stationary Bike',
    'wger-1618',
    'Cardio',
    1,
    '15 min',
    0,
  ),
  'walk': FinalTemplateExercise(
    'Treadmill Walk',
    'ff-001',
    'Cardio',
    1,
    '20 min',
    0,
    animationId: 'gw-brisk-walk',
  ),
  'inclineWalk': FinalTemplateExercise(
    'Incline Treadmill Walk',
    'ff-002',
    'Cardio',
    1,
    '20 min',
    0,
    animationId: 'gw-brisk-walk',
  ),
  'rower': FinalTemplateExercise(
    'Rowing Machine',
    'ff-004',
    'Cardio',
    4,
    '2 min',
    60,
    animationId: 'wger-1117',
  ),
  'battleRopes': FinalTemplateExercise(
    'Battle Ropes',
    'ff-007',
    'Cardio',
    4,
    '30s',
    45,
    animationId: 'wger-983',
  ),
  'sled': FinalTemplateExercise(
    'Sled Push',
    'ff-008',
    'Legs',
    4,
    '20 m',
    60,
    animationId: 'everkinetic-480',
  ),
  'farmer': FinalTemplateExercise(
    'Farmer Carry',
    'ff-010',
    'Forearms',
    3,
    '40 m',
    60,
    animationId: 'gw-bear-hug-carry',
  ),
  'boxJump': FinalTemplateExercise(
    'Box Jump',
    'ff-075',
    'Legs',
    3,
    '8',
    90,
    animationId: 'wger-320',
  ),
  'wallSit': FinalTemplateExercise(
    'Wall Sit',
    'ff-037',
    'Legs',
    3,
    '45s',
    45,
    animationId: 'wger-1951',
  ),
  'chairStand': FinalTemplateExercise(
    'Chair Stand',
    'ff-043',
    'Legs',
    3,
    '12',
    45,
    animationId: 'everkinetic-884',
  ),
  'slowSquat': FinalTemplateExercise(
    'Slow Squat',
    'wger-1951',
    'Legs',
    3,
    '12',
    45,
  ),
  'catCow': FinalTemplateExercise(
    'Cat-Cow Stretch',
    'ff-013',
    'Back',
    2,
    '10',
    30,
    animationId: 'wger-1572',
  ),
  'hipStretch': FinalTemplateExercise(
    'Hip Flexor Stretch',
    'wger-1867',
    'Legs',
    2,
    '30s / side',
    15,
  ),
  'hamStretch': FinalTemplateExercise(
    'Lying Hamstring Stretch',
    'wger-1870',
    'Legs',
    2,
    '30s / side',
    15,
  ),
  'quadStretch': FinalTemplateExercise(
    'Quad Stretch',
    'wger-1873',
    'Legs',
    2,
    '30s / side',
    15,
  ),
  'calfStretch': FinalTemplateExercise(
    'Standing Calf Stretch',
    'wger-1239',
    'Calves',
    2,
    '30s / side',
    15,
  ),
  'deepSquat': FinalTemplateExercise(
    'Deep Squat Hold',
    'ff-023',
    'Legs',
    2,
    '60s',
    30,
    animationId: 'wger-1951',
  ),
  'worldStretch': FinalTemplateExercise(
    "World's Greatest Stretch",
    'ff-014',
    'Mobility',
    2,
    '5 / side',
    30,
    animationId: 'wger-1874',
  ),
};

FinalWorkoutTemplate _wt(
  String name,
  String category,
  String focus,
  int minutes,
  List<String> codes,
) => FinalWorkoutTemplate(name, category, focus, minutes, [
  for (final c in codes) _pool[c]!,
]);

final finalWorkoutTemplates = <FinalWorkoutTemplate>[
  _wt('Push Day', 'Push', 'Chest · Shoulders · Triceps', 55, [
    'bench',
    'inclineDb',
    'ohp',
    'cableFly',
    'lateral',
    'pushdown',
  ]),
  _wt('Pull Day', 'Pull', 'Back · Biceps · Rear delts', 55, [
    'deadlift',
    'pullup',
    'bbRow',
    'cableRow',
    'facePull',
    'bbCurl',
  ]),
  _wt('Leg Day', 'Legs', 'Quads · Glutes · Calves', 60, [
    'squat',
    'legPress',
    'rdl',
    'lunge',
    'legExt',
    'calf',
  ]),
  _wt('Upper Body Power', 'Upper', 'Push · Pull · Arms', 55, [
    'bench',
    'bbRow',
    'ohp',
    'latPulldown',
    'closeGrip',
    'bbCurl',
  ]),
  _wt('Lower Body Strength', 'Legs', 'Squat · Hinge · Calves', 60, [
    'squat5',
    'rdl',
    'legPress',
    'seatCurl',
    'calf',
  ]),
  _wt('Chest & Triceps', 'Push', 'Chest · Triceps', 50, [
    'bench',
    'inclineDb',
    'cableFly',
    'dips',
    'skull',
    'ropePushdown',
  ]),
  _wt('Back & Biceps', 'Pull', 'Back · Biceps', 50, [
    'pullup',
    'bbRow',
    'latPulldown',
    'cableRow',
    'bbCurl',
    'hammer',
  ]),
  _wt('Shoulders & Arms', 'Arms', 'Shoulders · Biceps · Triceps', 50, [
    'ohp',
    'lateral',
    'rearFly',
    'bbCurl',
    'pushdown',
    'hammer',
  ]),
  _wt('Arms Day', 'Arms', 'Biceps · Triceps · Forearms', 45, [
    'bbCurl',
    'closeGrip',
    'hammer',
    'skull',
    'cableCurl',
    'ropePushdown',
  ]),
  _wt('Glutes Focus', 'Legs', 'Glutes · Hamstrings', 50, [
    'hipThrust',
    'rdl',
    'bulgarian',
    'kickback',
    'abduction',
    'gluteBridge',
  ]),
  _wt('Beginner Full Body', 'Beginner', 'Full body basics', 40, [
    'goblet',
    'machinePress',
    'latPulldown',
    'gluteBridge',
    'plank',
  ]),
  _wt('Home Bodyweight', 'Home', 'No equipment', 35, [
    'slowSquat',
    'pushup',
    'revLunge',
    'gluteBridge',
    'mtClimber',
    'plank',
  ]),
  _wt('Core & Abs', 'Core', 'Abs · Obliques · Stability', 30, [
    'crunch',
    'legRaise',
    'russian',
    'deadBug',
    'sidePlank',
    'plank',
  ]),
  _wt('Cardio & Conditioning', 'Cardio', 'Heart · Lungs · Legs', 40, [
    'inclineWalk',
    'rower',
    'battleRopes',
    'skipping',
    'bike',
  ]),
  _wt('Upper A', 'Upper', 'Chest · Back · Shoulders', 55, [
    'bench',
    'bbRow',
    'inclineDb',
    'latPulldown',
    'lateral',
    'bbCurl',
  ]),
  _wt('Upper B', 'Upper', 'Shoulders · Back · Arms', 55, [
    'ohp',
    'pullup',
    'machinePress',
    'cableRow',
    'rearFly',
    'pushdown',
  ]),
  _wt('Lower A', 'Legs', 'Squat focus', 55, [
    'squat',
    'legPress',
    'lunge',
    'legExt',
    'calf',
  ]),
  _wt('Lower B', 'Legs', 'Hinge focus', 55, [
    'deadlift',
    'hipThrust',
    'seatCurl',
    'bulgarian',
    'seatCalf',
  ]),
  _wt('Push Strength', 'Strength', 'Heavy push', 60, [
    'bench5',
    'ohp',
    'closeGrip',
    'inclineDb',
    'lateral',
  ]),
  _wt('Pull Strength', 'Strength', 'Heavy pull', 60, [
    'deadlift',
    'pullup',
    'bbRow',
    'shrug',
    'bbCurl',
  ]),
  _wt('Chest Focus', 'Push', 'Chest volume', 50, [
    'bench',
    'inclineDb',
    'machinePress',
    'cableFly',
    'pecDeck',
    'pushup',
  ]),
  _wt('Back Focus', 'Pull', 'Back width · thickness', 55, [
    'pullup',
    'latPulldown',
    'bbRow',
    'tbar',
    'cableRow',
    'pullover',
  ]),
  _wt('Shoulder Focus', 'Arms', 'Delts all round', 45, [
    'ohp',
    'arnold',
    'lateral',
    'frontRaise',
    'rearFly',
    'facePull',
  ]),
  _wt('Fat Loss Circuit', 'Fat loss', 'Full body circuit', 40, [
    'goblet',
    'pushup',
    'kbSwing',
    'mtClimber',
    'burpee',
    'bike',
  ]),
  _wt('Fat Loss Strength', 'Fat loss', 'Strength + finisher', 50, [
    'squat',
    'bench',
    'bbRow',
    'rdl',
    'inclineWalk',
  ]),
  _wt('HIIT Burn', 'Cardio', 'Intervals', 30, [
    'burpee',
    'highKnees',
    'jumpJack',
    'mtClimber',
    'skipping',
  ]),
  _wt('5x5 Strength', 'Strength', 'Squat · Bench · Row', 60, [
    'squat5',
    'bench5',
    'bbRow',
    'ohp',
    'deadlift',
  ]),
  _wt('Powerlifting Base', 'Strength', 'Squat · Bench · Deadlift', 70, [
    'squat5',
    'bench5',
    'deadlift',
    'goodMorning',
    'legPress',
  ]),
  _wt('Dumbbell Full Body', 'Home', 'Dumbbells only', 45, [
    'goblet',
    'dbPress',
    'dbRdl',
    'dbCurl',
    'gluteBridge',
    'plank',
  ]),
  _wt('Dumbbell Push', 'Push', 'Dumbbell push', 45, [
    'inclineDb',
    'dbPress',
    'dbFly',
    'lateral',
    'skull',
  ]),
  _wt('Dumbbell Pull', 'Pull', 'Dumbbell pull', 45, [
    'dbRdl',
    'chestRow',
    'rearFly',
    'dbCurl',
    'hammer',
  ]),
  _wt('Home Strength', 'Home', 'Bodyweight strength', 40, [
    'bulgarian',
    'pushup',
    'diamond',
    'gluteBridge',
    'sidePlank',
  ]),
  _wt('Bodyweight Basics', 'Beginner', 'Start here', 30, [
    'chairStand',
    'inclinePushup',
    'gluteBridge',
    'birdDog',
    'walk',
  ]),
  _wt('Low Impact Toning', 'Beginner', 'Joint friendly', 35, [
    'slowSquat',
    'wallSit',
    'inclinePushup',
    'gluteBridge',
    'deadBug',
  ]),
  _wt('Toning Full Body', 'Full body', 'Light · controlled', 45, [
    'goblet',
    'machinePress',
    'cableRow',
    'kickback',
    'lateral',
    'crunch',
  ]),
  _wt('Athletic Conditioning', 'Cardio', 'Power · speed · carry', 45, [
    'boxJump',
    'kbSwing',
    'sled',
    'farmer',
    'battleRopes',
  ]),
  _wt('Core Strength', 'Core', 'Brace · anti-rotation', 30, [
    'pallof',
    'deadBug',
    'hollow',
    'shoulderTap',
    'sidePlank',
  ]),
  _wt('Mobility & Stretch', 'Core', 'Hips · spine · ankles', 25, [
    'catCow',
    'worldStretch',
    'deepSquat',
    'hipStretch',
    'hamStretch',
    'calfStretch',
  ]),
  _wt('Full Body A', 'Full body', 'Squat · Push · Pull', 55, [
    'squat',
    'bench',
    'bbRow',
    'rdl',
    'plank',
  ]),
  _wt('Full Body B', 'Full body', 'Hinge · Press · Row', 55, [
    'deadlift',
    'ohp',
    'latPulldown',
    'lunge',
    'crunch',
  ]),
  _wt('Full Body C', 'Full body', 'Machines · cables', 50, [
    'legPress',
    'machinePress',
    'cableRow',
    'seatCurl',
    'lateral',
    'calf',
  ]),
  _wt('Legs & Glutes', 'Legs', 'Glutes · quads', 55, [
    'hipThrust',
    'squat',
    'bulgarian',
    'kickback',
    'abduction',
    'calf',
  ]),
  _wt('Posterior Chain', 'Pull', 'Back · glutes · hamstrings', 55, [
    'deadlift',
    'rdl',
    'hipThrust',
    'seatCurl',
    'backExt',
    'facePull',
  ]),
  _wt('Vertical Push Pull', 'Upper', 'Overhead · pull-up', 50, [
    'ohp',
    'pullup',
    'dbPress',
    'latPulldown',
    'lateral',
    'bbCurl',
  ]),
  _wt('Horizontal Push Pull', 'Upper', 'Bench · row', 50, [
    'bench',
    'bbRow',
    'inclineDb',
    'cableRow',
    'cableFly',
    'rearFly',
  ]),
  _wt('Squat Focus', 'Strength', 'Squat variations', 55, [
    'squat5',
    'frontSquat',
    'legPress',
    'legExt',
    'calf',
  ]),
  _wt('Deadlift Focus', 'Strength', 'Hinge variations', 55, [
    'deadlift',
    'sumo',
    'rdl',
    'goodMorning',
    'farmer',
  ]),
  _wt('Bench Focus', 'Strength', 'Bench variations', 55, [
    'bench5',
    'closeGrip',
    'inclineDb',
    'dips',
    'pushdown',
  ]),
  _wt('Express 30 Min', 'Full body', 'Short · complete', 30, [
    'goblet',
    'pushup',
    'cableRow',
    'kbSwing',
    'plank',
  ]),
];

final finalDietTemplates = <FinalDietTemplate>[
  FinalDietTemplate('Fat Loss Veg', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Idli 3 + Sambar 1 bowl + Whey shake 1 scoop',
      450,
      36,
      59,
      8,
      6.4,
      'Poha + Whey shake',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Roti 2 + Dal 1 bowl + Mixed veg + Curd 100g',
      520,
      24,
      78,
      13,
      13,
      'Rice 1 bowl + Dal + Sabzi',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Roasted chana 40g + Buttermilk 1 glass',
      210,
      11,
      28,
      5,
      5,
      'Sprouts salad',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Paneer bhurji 120g + Roti 1 + Salad',
      380,
      28,
      28,
      16,
      5,
      'Tofu stir fry + Roti 1',
    ),
  ]),
  FinalDietTemplate('Fat Loss Non-Veg', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Egg white omelette 4 + Whole egg 1 + Toast 1',
      320,
      30,
      18,
      13,
      2,
      'Idli + Egg curry',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Grilled chicken 150g + Rice 1 bowl + Salad',
      560,
      52,
      62,
      10,
      4,
      'Chicken curry + Roti 2',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Whey shake 1 scoop + Apple 1',
      215,
      25,
      28,
      2,
      4,
      'Greek yogurt 150g',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Fish curry 150g + Roti 2 + Veg sabzi',
      480,
      42,
      48,
      13,
      7,
      'Egg curry + Roti 2',
    ),
  ]),
  FinalDietTemplate('Muscle Gain Veg', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Oats 80g + Milk 300ml + Peanut butter 2 tbsp + Banana',
      720,
      30,
      95,
      25,
      12,
      'Poha + Whey + Banana',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Rice 2 bowls + Dal + Paneer 100g + Curd + Ghee 1 tsp',
      850,
      38,
      110,
      28,
      10,
      'Roti 4 + Rajma + Paneer',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Whey shake + Dates 4 + Roasted chana 40g',
      420,
      34,
      55,
      7,
      8,
      'Sprouts + Milk',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Roti 3 + Soya curry 60g dry + Veg + Milk 250ml',
      680,
      45,
      80,
      20,
      12,
      'Khichdi + Paneer',
    ),
  ]),
  FinalDietTemplate('Muscle Gain Non-Veg', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Eggs 4 + Oats 60g + Milk 250ml + Banana',
      700,
      42,
      70,
      27,
      8,
      'Egg bhurji + Toast 2 + Milk',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Chicken 200g + Rice 2 bowls + Dal + Salad',
      880,
      68,
      105,
      18,
      8,
      'Mutton curry + Rice',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Whey shake + Peanut butter sandwich',
      450,
      35,
      45,
      14,
      5,
      'Chicken sandwich',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Fish 180g + Roti 3 + Veg + Curd',
      650,
      55,
      70,
      16,
      9,
      'Egg curry + Roti 3',
    ),
  ]),
  FinalDietTemplate('High Protein Indian', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Moong dal chilla 2 + Curd 150g + Whey shake',
      520,
      48,
      55,
      12,
      8,
      'Idli + Sambar + Whey',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Roti 3 + Chicken/Paneer 150g + Dal + Salad',
      700,
      55,
      75,
      18,
      12,
      'Rice + Rajma + Paneer',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Sprouts salad 1 bowl + Buttermilk',
      240,
      15,
      32,
      4,
      7,
      'Roasted chana + Milk',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Soya/egg curry + Roti 2 + Veg',
      560,
      42,
      58,
      16,
      11,
      'Dal khichdi + Curd',
    ),
  ]),
  FinalDietTemplate('Balanced Maintenance', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Poha 1 plate + Milk 200ml + Fruit',
      450,
      15,
      70,
      12,
      7,
      'Upma + Curd',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Roti 3 + Dal + Sabzi + Curd + Salad',
      650,
      26,
      95,
      18,
      14,
      'Rice + Sambar + Veg',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Tea/coffee + Roasted makhana 30g',
      180,
      6,
      28,
      5,
      3,
      'Fruit + Nuts 20g',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Khichdi 1.5 bowls + Kadhi + Papad',
      620,
      22,
      92,
      17,
      10,
      'Roti 2 + Paneer sabzi',
    ),
  ]),
  FinalDietTemplate('Low Carb', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Egg/paneer bhurji + Avocado or nuts 20g',
      420,
      28,
      12,
      30,
      5,
      'Greek yogurt + Berries',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Grilled chicken/paneer 180g + Big salad + Olive oil',
      560,
      50,
      18,
      32,
      8,
      'Fish + Stir fry veg',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Whey shake + Walnuts 20g',
      260,
      28,
      8,
      13,
      2,
      'Cheese + Cucumber',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Cauliflower rice + Dal/egg curry + Veg',
      460,
      34,
      30,
      22,
      10,
      'Soup + Grilled paneer',
    ),
  ]),
  FinalDietTemplate('Diabetic Friendly', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Vegetable oats upma + Buttermilk',
      360,
      14,
      52,
      10,
      9,
      'Moong chilla + Curd',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Brown rice 1 bowl + Dal + Leafy veg + Salad first',
      560,
      24,
      78,
      15,
      14,
      'Roti 2 + Rajma + Salad',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Roasted chana 30g + Green tea',
      150,
      7,
      20,
      4,
      5,
      'Sprouts small bowl',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Roti 2 + Paneer/egg sabzi + Veg soup',
      500,
      30,
      55,
      17,
      11,
      'Millet khichdi + Curd',
    ),
  ]),
  FinalDietTemplate('PCOS Friendly', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Moong dal chilla 2 + Mint curd dip',
      400,
      20,
      50,
      13,
      9,
      'Vegetable poha + Milk',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Millet rice 1 bowl + Dal + Veg + Curd',
      600,
      27,
      82,
      17,
      13,
      'Roti 2 + Chole + Salad',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Sprouts salad + Buttermilk',
      220,
      13,
      28,
      5,
      7,
      'Roasted chana + Fruit',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Roti 2 + Soya/paneer sabzi + Salad',
      520,
      32,
      58,
      17,
      12,
      'Soup + Grilled tofu',
    ),
  ]),
  FinalDietTemplate('Beginner Simple', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Idli 3 + Sambar + Milk 200ml',
      480,
      18,
      72,
      12,
      7,
      'Poha + Milk',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Rice 1.5 bowls + Dal + Sabzi + Curd',
      680,
      25,
      102,
      17,
      11,
      'Roti 3 + Dal + Sabzi',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Banana + Roasted chana 30g',
      240,
      8,
      45,
      4,
      7,
      'Fruit + Milk',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Roti 2 + Egg/paneer curry + Veg',
      520,
      30,
      58,
      18,
      9,
      'Khichdi + Curd',
    ),
  ]),
  FinalDietTemplate('Athlete Performance', [
    FinalTemplateMeal(
      'Breakfast',
      '07:30',
      'Oats 100g + Whey + Banana + Peanut butter',
      800,
      45,
      105,
      24,
      13,
      'Eggs 4 + Toast 3 + Juice',
    ),
    FinalTemplateMeal(
      'Pre-workout',
      '10:30',
      'Dates 4 + Black coffee + Banana',
      280,
      3,
      68,
      1,
      6,
      'Toast + Jam',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:30',
      'Chicken 200g + Rice 2.5 bowls + Dal + Salad',
      950,
      70,
      125,
      18,
      9,
      'Paneer + Rice + Rajma',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Whey shake + Sandwich + Milk 250ml',
      520,
      42,
      60,
      13,
      5,
      'Sprouts + Eggs 2',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:30',
      'Fish/paneer 200g + Roti 3 + Veg + Curd',
      720,
      58,
      78,
      20,
      11,
      'Egg curry + Rice',
    ),
  ]),
  FinalDietTemplate('Weight Gain', [
    FinalTemplateMeal(
      'Breakfast',
      '08:00',
      'Paratha 2 + Curd + Milk 300ml + Banana',
      780,
      24,
      105,
      30,
      8,
      'Oats + Peanut butter + Milk',
    ),
    FinalTemplateMeal(
      'Lunch',
      '13:00',
      'Rice 2 bowls + Dal with ghee + Paneer/egg curry',
      880,
      36,
      118,
      29,
      10,
      'Roti 4 + Rajma + Curd',
    ),
    FinalTemplateMeal(
      'Snacks',
      '17:00',
      'Milkshake with dates + Nuts 30g',
      480,
      16,
      62,
      20,
      6,
      'Peanut butter sandwich + Milk',
    ),
    FinalTemplateMeal(
      'Dinner',
      '20:00',
      'Roti 3 + Soya/chicken curry + Veg + Milk',
      720,
      44,
      85,
      23,
      12,
      'Khichdi + Ghee + Paneer',
    ),
  ]),
];

/// Back-compat name lists (counts shown in the Templates hub).
final finalWorkoutTemplateNames = <(String, String)>[
  for (final t in finalWorkoutTemplates) (t.name, t.category),
];
final finalDietTemplateNames = <(String, int)>[
  for (final t in finalDietTemplates) (t.name, t.kcal),
];

Map<String, dynamic> _deepCopyMap(Map<String, dynamic> m) =>
    (jsonDecode(jsonEncode(m)) as Map).cast<String, dynamic>();

/// Assign a template to a client as a fully populated plan with
/// start/end dates. The trainer plan replaces the client's own plan of
/// the same kind (kept, labelled) and supersedes the previous template
/// plan of that kind. Returns the created plan record.
Map<String, dynamic> assignFinalTemplate(
  FFStore store, {
  required String kind, // workout | diet
  required String name,
  required String clientPhone,
  String clientName = '',
  required String startDate,
  required String endDate,
  FinalWorkoutTemplate? workout,
  FinalDietTemplate? diet,
  Map<String, dynamic>? myTemplate,
}) {
  final key = kind == 'diet' ? 'dietPlans' : 'workoutPlans';
  final exercises = <Map<String, dynamic>>[
    if (workout != null)
      for (final e in workout.exercises) e.toMap()
    else if (myTemplate != null)
      for (final e in mapList(myTemplate['exercises'])) _deepCopyMap(e),
  ];
  final meals = <Map<String, dynamic>>[
    if (diet != null)
      for (var i = 0; i < diet.meals.length; i++) diet.meals[i].toMap(i)
    else if (myTemplate != null)
      for (final m in mapList(myTemplate['meals'])) _deepCopyMap(m),
  ];
  // Normalise meal slots to Meal 1, Meal 2… in time order, keep titles.
  meals.sort((a, b) => _s(a['time']).compareTo(_s(b['time'])));
  for (var i = 0; i < meals.length; i++) {
    if (_s(meals[i]['title']).isEmpty) {
      final slot = _s(meals[i]['slot']);
      meals[i]['title'] =
          slot.isEmpty ||
              RegExp(r'^meal\s*\d+$', caseSensitive: false).hasMatch(slot)
          ? 'Meal ${i + 1}'
          : slot;
    }
    meals[i]['slot'] = 'Meal ${i + 1}';
  }
  for (final p in store.list(key)) {
    if (p['clientPhone'] != clientPhone) continue;
    if (p['origin'] == 'self' || p['selfPlan'] == true) {
      if (p['replaced'] != true) {
        p['replaced'] = true;
        p['active'] = false;
        p['replacedAt'] = todayKey();
        p['statusLabel'] = 'Replaced by trainer plan';
      }
    } else if (_s(p['template']).isNotEmpty && p['active'] != false) {
      p['active'] = false;
      p['supersededAt'] = todayKey();
      p['statusLabel'] = 'Replaced by new template plan';
    }
  }
  double sumMeals(String k) => meals.fold(0.0, (a, m) => a + asDouble(m[k]));
  final plan = <String, dynamic>{
    'id': 'plan-${DateTime.now().microsecondsSinceEpoch}',
    'clientPhone': clientPhone,
    'assignedName': clientName,
    'trainerPhone': store.phone,
    'assignedBy': store.myName,
    'origin': 'trainer',
    'title': name,
    'template': name,
    'templateKind': kind,
    'focus': workout?.focus ?? '',
    'minutes': workout?.minutes ?? 0,
    'date': startDate,
    'startDate': startDate,
    'endDate': endDate,
    'active': true,
    'version': 1,
    'history': <dynamic>[],
    'assignedAt': todayKey(),
    'modifiedAt': todayKey(),
    'exercises': exercises,
    'meals': meals,
    if (kind == 'diet') ...{
      'kcalTarget': sumMeals('kcal').round(),
      'proteinTarget': sumMeals('protein').round(),
      'carbsTarget': sumMeals('carbs').round(),
      'fatTarget': sumMeals('fat').round(),
      'fibreTarget': sumMeals('fibre').round(),
      'supplements': <dynamic>[],
    },
  };
  store.addTo(key, plan);
  _notify(
    store,
    clientPhone,
    'New $kind plan',
    '$name · ${fmtDate(startDate)} to ${fmtDate(endDate)}',
    kind,
  );
  store.save();
  return plan;
}

/// Templates hub: 49 workout + 12 diet built-ins (full preview), plus
/// trainer-created templates built in [FinalTemplateBuilderPage].
class FinalTemplatesPage extends StatefulWidget {
  const FinalTemplatesPage({super.key, required this.store});
  final FFStore store;
  @override
  State<FinalTemplatesPage> createState() => _FinalTemplatesPageState();
}

class _FinalTemplatesPageState extends State<FinalTemplatesPage> {
  String _tab = 'Workout';
  String _q = '';
  String _cat = 'All';

  List<Map<String, dynamic>> get _mine => widget.store
      .list('myTemplates')
      .where(
        (t) =>
            t['trainerPhone'] == widget.store.phone &&
            t['kind'] == _tab.toLowerCase() &&
            (_q.isEmpty ||
                _s(t['name']).toLowerCase().contains(_q.toLowerCase())),
      )
      .toList();

  Future<void> _create() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FinalTemplateBuilderPage(
          store: widget.store,
          kind: _tab.toLowerCase(),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _edit(Map<String, dynamic> t) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FinalTemplateBuilderPage(
          store: widget.store,
          kind: _tab.toLowerCase(),
          existing: t,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  void _previewWorkout(FinalWorkoutTemplate t) => _previewSheet(
    title: t.name,
    subtitle: '${t.focus} · ${t.minutes} min · ${t.exercises.length} exercises',
    lines: [
      for (final e in t.exercises)
        '${e.name} — ${e.sets} × ${e.reps} · rest ${e.restSec}s',
    ],
    exercises: [for (final e in t.exercises) e.toMap()],
    onAssign: () => _assign(name: t.name, workout: t),
  );

  void _previewDiet(FinalDietTemplate t) => _previewSheet(
    title: t.name,
    subtitle:
        '${t.kcal} kcal · P ${t.protein.round()}g · C ${t.carbs.round()}g · '
        'F ${t.fat.round()}g · Fibre ${t.fibre.round()}g',
    lines: [
      for (final m in t.meals)
        '${m.title} ${m.time} — ${m.itemsText} · ${m.kcal} kcal · '
            'P ${m.protein.round()} C ${m.carbs.round()} F ${m.fat.round()}',
    ],
    onAssign: () => _assign(name: t.name, diet: t),
  );

  void _previewMine(Map<String, dynamic> t) {
    final isDiet = _tab == 'Diet';
    final items = isDiet ? mapList(t['meals']) : mapList(t['exercises']);
    _previewSheet(
      title: _s(t['name']),
      subtitle:
          'My template · ${items.length} ${isDiet ? 'meals' : 'exercises'}'
          '${_s(t['startDate']).isEmpty ? '' : ' · ${fmtDate(_s(t['startDate']))} to ${fmtDate(_s(t['endDate']))}'}',
      lines: [
        for (final m in items)
          isDiet
              ? '${_s(m['title'], _s(m['slot']))} ${_s(m['time'])} — '
                    '${_s(m['itemsText'], _s(m['name']))} · ${asInt(m['kcal'])} kcal'
              : '${_s(m['name'])} — ${(m['sets'] as List? ?? const []).length} sets · '
                    'rest ${asInt(m['rest'], 60)}s',
      ],
      onAssign: () => _assign(name: _s(t['name']), myTemplate: t),
      exercises: isDiet ? const [] : items,
    );
  }

  void _previewSheet({
    required String title,
    required String subtitle,
    required List<String> lines,
    required VoidCallback onAssign,
    List<Map<String, dynamic>> exercises = const [],
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: FFColors.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      ),
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          children: [
            Text(title, style: _t(FFDesign.textTitle, FontWeight.w800)),
            const SizedBox(height: FFDesign.spaceXs),
            Text(subtitle, style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted)),
            const SizedBox(height: FFDesign.spaceMd),
            for (var i = 0; i < lines.length; i++) ...[
              FFCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    if (i < exercises.length) ...[
                      FinalExerciseThumb(
                        exercise: exercises[i],
                        muscle: _s(exercises[i]['muscle']),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                    ],
                    Expanded(
                      child: Text(
                        lines[i],
                        style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
            ],
            if (exercises.isNotEmpty) ...[
              Text(
                finalExerciseCredit,
                style: _t(FFDesign.textCaption, FontWeight.w500, c: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceSm),
            ],
            const SizedBox(height: FFDesign.spaceSm),
            SizedBox(
              width: double.infinity,
              child: fsBtn('Assign to client', () {
                Navigator.pop(c);
                onAssign();
              }),
            ),
          ],
        ),
      ),
    );
  }

  void _assign({
    required String name,
    FinalWorkoutTemplate? workout,
    FinalDietTemplate? diet,
    Map<String, dynamic>? myTemplate,
  }) async {
    final clients = widget.store.enrolledClients;
    if (clients.isEmpty) {
      toast(context, 'No enrolled clients yet');
      return;
    }
    var client = clients.first;
    var start = DateTime.now();
    var end = start.add(const Duration(days: 29));
    final savedStart = _s(myTemplate?['startDate']);
    final savedEnd = _s(myTemplate?['endDate']);
    if (savedStart.length == 10) start = parseKey(savedStart);
    if (savedEnd.length == 10) end = parseKey(savedEnd);
    final summary = workout != null
        ? '${workout.exercises.length} exercises · ${workout.minutes} min'
        : diet != null
        ? '${diet.meals.length} meals · ${diet.kcal} kcal/day'
        : _tab == 'Diet'
        ? '${mapList(myTemplate?['meals']).length} meals'
        : '${mapList(myTemplate?['exercises']).length} exercises';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: FFColors.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      ),
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Assign $name', style: _t(FFDesign.textTitle, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceXs),
              Text(summary, style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted)),
              const SizedBox(height: FFDesign.spaceMd),
              Wrap(
                spacing: FFDesign.spaceSm,
                runSpacing: FFDesign.spaceSm,
                children: [
                  for (final cl in clients)
                    fsChip(
                      _s(cl['name'], 'Client'),
                      on: client['phone'] == cl['phone'],
                      onTap: () => setLocal(() => client = cl),
                    ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: fsBtn('Start ${fmtDate(dateKey(start))}', () async {
                      final p = await showDatePicker(
                        context: c,
                        initialDate: start,
                        firstDate: DateTime.now().subtract(
                          const Duration(days: 30),
                        ),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (p != null) {
                        setLocal(() {
                          start = p;
                          if (end.isBefore(start)) end = start;
                        });
                      }
                    }, primary: false),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: fsBtn('End ${fmtDate(dateKey(end))}', () async {
                      final p = await showDatePicker(
                        context: c,
                        initialDate: end,
                        firstDate: start,
                        lastDate: DateTime.now().add(const Duration(days: 730)),
                      );
                      if (p != null) setLocal(() => end = p);
                    }, primary: false),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Wrap(
                spacing: FFDesign.spaceSm,
                children: [
                  for (final d in [7, 14, 30, 60, 90])
                    fsChip(
                      '$d days',
                      onTap: () => setLocal(
                        () => end = start.add(Duration(days: d - 1)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              SizedBox(
                width: double.infinity,
                child: fsBtn('Assign template', () {
                  assignFinalTemplate(
                    widget.store,
                    kind: _tab.toLowerCase(),
                    name: name,
                    clientPhone: '${client['phone']}',
                    clientName: _s(client['name']),
                    startDate: dateKey(start),
                    endDate: dateKey(end),
                    workout: workout,
                    diet: diet,
                    myTemplate: myTemplate,
                  );
                  Navigator.pop(c);
                  toast(context, '$name assigned with full plan');
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = _tab == 'Workout'
        ? [
            'All',
            'My templates',
            'Push',
            'Pull',
            'Legs',
            'Upper',
            'Full body',
            'Arms',
            'Core',
            'Cardio',
            'Home',
            'Beginner',
            'Fat loss',
            'Strength',
          ]
        : ['All', 'My templates'];
    final workout = finalWorkoutTemplates
        .where(
          (t) =>
              (_cat == 'All' || t.category == _cat) &&
              (_q.isEmpty || t.name.toLowerCase().contains(_q.toLowerCase())),
        )
        .toList();
    final diet = finalDietTemplates
        .where(
          (t) => _q.isEmpty || t.name.toLowerCase().contains(_q.toLowerCase()),
        )
        .toList();
    final mine = (_cat == 'All' || _cat == 'My templates')
        ? _mine
        : const <Map<String, dynamic>>[];
    final catalogueCount = _cat == 'My templates'
        ? 0
        : _tab == 'Workout'
        ? workout.length
        : diet.length;
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text('Templates', style: _t(FFDesign.textTitle, FontWeight.w800)),
      ),
      // Sliver list: template cards (49 workout + 12 diet + mine)
      // build only near the viewport instead of all up front.
      body: CustomScrollView(
        cacheExtent: 600,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: fsBtn(
                          'Workout (${finalWorkoutTemplates.length})',
                          () => setState(() {
                            _tab = 'Workout';
                            _cat = 'All';
                          }),
                          primary: _tab == 'Workout',
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: fsBtn(
                          'Diet (${finalDietTemplates.length})',
                          () => setState(() {
                            _tab = 'Diet';
                            _cat = 'All';
                          }),
                          primary: _tab == 'Diet',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    onChanged: (v) => setState(() => _q = v),
                    style: _t(FFDesign.textBody, FontWeight.w600),
                    decoration: InputDecoration(
                      hintText: 'Search templates',
                      hintStyle: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                      prefixIcon: const Icon(
                        LucideIcons.search,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                      filled: true,
                      fillColor: FFColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final c in cats) ...[
                          fsChip(
                            c,
                            on: _cat == c,
                            onTap: () => setState(() => _cat = c),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  SizedBox(
                    width: double.infinity,
                    child: fsBtn(
                      'Create my template',
                      _create,
                      primary: false,
                      icon: LucideIcons.plus,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
            sliver: SliverList.builder(
              itemCount: mine.length + catalogueCount,
              itemBuilder: (context, i) {
                final Widget card;
                if (i < mine.length) {
                  final t = mine[i];
                  card = FFCard(
                    onTap: () => _previewMine(t),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _s(t['name']),
                                style: _t(FFDesign.textBody, FontWeight.w800),
                              ),
                              Text(
                                'My template · '
                                '${_tab == 'Diet' ? mapList(t['meals']).length : mapList(t['exercises']).length} '
                                '${_tab == 'Diet' ? 'meals' : 'exercises'}',
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w600,
                                  c: FFColors.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => _edit(t),
                          icon: const Icon(
                            LucideIcons.pencil,
                            color: FFColors.muted,
                            size: FFDesign.iconMd,
                          ),
                        ),
                        fsBtn(
                          'Assign',
                          () => _assign(name: _s(t['name']), myTemplate: t),
                        ),
                      ],
                    ),
                  );
                } else if (_tab == 'Workout') {
                  final t = workout[i - mine.length];
                  card = FFCard(
                    onTap: () => _previewWorkout(t),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.dumbbell,
                          color: FFColors.accent,
                          size: FFDesign.iconMd,
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.name, style: _t(FFDesign.textBody, FontWeight.w800)),
                              Text(
                                '${t.category} · ${t.exercises.length} exercises · ${t.minutes} min',
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w600,
                                  c: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        fsBtn(
                          'Assign',
                          () => _assign(name: t.name, workout: t),
                        ),
                      ],
                    ),
                  );
                } else {
                  final t = diet[i - mine.length];
                  card = FFCard(
                    onTap: () => _previewDiet(t),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.utensils,
                          color: FFColors.accent,
                          size: FFDesign.iconMd,
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.name, style: _t(FFDesign.textBody, FontWeight.w800)),
                              Text(
                                '${t.kcal} kcal/day · P ${t.protein.round()}g · '
                                '${t.meals.map((m) => m.title).join(' · ')}',
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w600,
                                  c: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        fsBtn('Assign', () => _assign(name: t.name, diet: t)),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: card,
                );
              },
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

/// Trainer-created template builder. Workout exercises come only from
/// the bundled library (no free-text names) with sets/reps/rest per
/// exercise. Diet meals have renameable titles, trainer-set times and
/// macros. Start/end dates are saved on the template and prefill the
/// assign sheet.
class FinalTemplateBuilderPage extends StatefulWidget {
  const FinalTemplateBuilderPage({
    super.key,
    required this.store,
    required this.kind,
    this.existing,
  });
  final FFStore store;
  final String kind; // workout | diet
  final Map<String, dynamic>? existing;
  @override
  State<FinalTemplateBuilderPage> createState() =>
      _FinalTemplateBuilderPageState();
}

class _MealDraft {
  _MealDraft(Map<String, dynamic> m)
    : title = TextEditingController(
        text: _s(m['title'], _s(m['slot'], 'Meal')),
      ),
      items = TextEditingController(text: _s(m['itemsText'], _s(m['name']))),
      kcal = TextEditingController(text: '${asInt(m['kcal'])}'),
      protein = TextEditingController(
        text: '${asDouble(m['protein']).round()}',
      ),
      carbs = TextEditingController(text: '${asDouble(m['carbs']).round()}'),
      fat = TextEditingController(text: '${asDouble(m['fat']).round()}'),
      fibre = TextEditingController(text: '${asDouble(m['fibre']).round()}'),
      alternative = TextEditingController(text: _s(m['alternative'])),
      time = _s(m['time'], '08:00');
  final TextEditingController title, items, kcal, protein, carbs, fat, fibre;
  final TextEditingController alternative;
  String time;
  void dispose() {
    for (final c in [
      title,
      items,
      kcal,
      protein,
      carbs,
      fat,
      fibre,
      alternative,
    ]) {
      c.dispose();
    }
  }
}

class _FinalTemplateBuilderPageState extends State<FinalTemplateBuilderPage> {
  late final TextEditingController _name;
  late DateTime _start, _end;
  final List<Map<String, dynamic>> _exercises = [];
  final List<_MealDraft> _meals = [];

  bool get _isDiet => widget.kind == 'diet';

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _name = TextEditingController(text: _s(ex?['name']));
    final s = _s(ex?['startDate']), e = _s(ex?['endDate']);
    _start = s.length == 10 ? parseKey(s) : DateTime.now();
    _end = e.length == 10 ? parseKey(e) : _start.add(const Duration(days: 29));
    for (final m in mapList(ex?['exercises'])) {
      _exercises.add(_deepCopyMap(m));
    }
    final meals = mapList(ex?['meals']);
    if (_isDiet && meals.isEmpty) {
      for (final (title, time) in [
        ('Breakfast', '08:00'),
        ('Lunch', '13:00'),
        ('Snacks', '17:00'),
        ('Dinner', '20:00'),
      ]) {
        _meals.add(_MealDraft({'title': title, 'time': time}));
      }
    } else {
      for (final m in meals) {
        _meals.add(_MealDraft(m));
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final m in _meals) {
      m.dispose();
    }
    super.dispose();
  }

  Future<void> _pickExercise() async {
    final picked = await Navigator.push<FinalExercise>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            FinalExerciseLibraryPage(store: widget.store, pickOnly: true),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _exercises.add(picked.toPlanExercise()));
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Give the template a name');
      return;
    }
    if (!_isDiet && _exercises.isEmpty) {
      toast(context, 'Add exercises from the library');
      return;
    }
    if (_isDiet && _meals.every((m) => m.items.text.trim().isEmpty)) {
      toast(context, 'Add at least one meal');
      return;
    }
    final meals = <Map<String, dynamic>>[];
    final sorted = [..._meals]..sort((a, b) => a.time.compareTo(b.time));
    for (var i = 0; i < sorted.length; i++) {
      final m = sorted[i];
      if (m.items.text.trim().isEmpty) continue;
      meals.add({
        'slot': 'Meal ${meals.length + 1}',
        'title': m.title.text.trim().isEmpty
            ? 'Meal ${meals.length + 1}'
            : m.title.text.trim(),
        'time': m.time,
        'name': m.items.text.trim(),
        'itemsText': m.items.text.trim(),
        'items': <dynamic>[],
        'qty': 1,
        'unit': 'serving',
        'kcal': int.tryParse(m.kcal.text.trim()) ?? 0,
        'protein': double.tryParse(m.protein.text.trim()) ?? 0,
        'carbs': double.tryParse(m.carbs.text.trim()) ?? 0,
        'fat': double.tryParse(m.fat.text.trim()) ?? 0,
        'fibre': double.tryParse(m.fibre.text.trim()) ?? 0,
        'micros': {'fibre': double.tryParse(m.fibre.text.trim()) ?? 0},
        'alternative': m.alternative.text.trim(),
      });
    }
    final record = <String, dynamic>{
      'id': _s(widget.existing?['id']).isEmpty
          ? 'tpl-${DateTime.now().microsecondsSinceEpoch}'
          : widget.existing!['id'],
      'trainerPhone': widget.store.phone,
      'kind': widget.kind,
      'name': _name.text.trim(),
      'exercises': _isDiet ? <dynamic>[] : _exercises,
      'meals': _isDiet ? meals : <dynamic>[],
      'startDate': dateKey(_start),
      'endDate': dateKey(_end),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    final existing = widget.existing;
    if (existing != null) {
      existing
        ..clear()
        ..addAll(record);
    } else {
      widget.store.addTo('myTemplates', record);
    }
    widget.store.save();
    Navigator.pop(context);
    toast(context, 'Template saved');
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      TextField(
        textAlign: TextAlign.left,
        textAlignVertical: TextAlignVertical.center,
        controller: c,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        style: _t(FFDesign.textBody, FontWeight.w600),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
          filled: true,
          fillColor: FFColors.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            borderSide: BorderSide.none,
          ),
        ),
      );

  Widget _stepper(String label, int value, ValueChanged<int> onChange) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: _t(FFDesign.textCaption, FontWeight.w700, c: FFColors.muted)),
      IconButton(
        onPressed: () => onChange(value - 1),
        icon: const Icon(LucideIcons.minus, size: FFDesign.iconSm, color: FFColors.accent),
      ),
      Text('$value', style: _t(FFDesign.textBody, FontWeight.w800)),
      IconButton(
        onPressed: () => onChange(value + 1),
        icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm, color: FFColors.accent),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text(
          '${widget.existing == null ? 'New' : 'Edit'} '
          '${_isDiet ? 'diet' : 'workout'} template',
          style: _t(FFDesign.textTitle, FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _field(_name, 'Template name'),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: fsBtn('Start ${fmtDate(dateKey(_start))}', () async {
                  final p = await showDatePicker(
                    context: context,
                    initialDate: _start,
                    firstDate: DateTime.now().subtract(
                      const Duration(days: 30),
                    ),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (p != null) {
                    setState(() {
                      _start = p;
                      if (_end.isBefore(_start)) _end = _start;
                    });
                  }
                }, primary: false),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: fsBtn('End ${fmtDate(dateKey(_end))}', () async {
                  final p = await showDatePicker(
                    context: context,
                    initialDate: _end,
                    firstDate: _start,
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (p != null) setState(() => _end = p);
                }, primary: false),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          if (!_isDiet) ...[
            Text('Exercises', style: _t(FFDesign.textBody, FontWeight.w800)),
            const SizedBox(height: FFDesign.spaceXs),
            Text(
              'Picked from the exercise library only, so every exercise '
              'keeps its animation.',
              style: _t(FFDesign.textCaption, FontWeight.w600, c: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            for (var i = 0; i < _exercises.length; i++) ...[
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _s(_exercises[i]['name']),
                            style: _t(FFDesign.textBody, FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              setState(() => _exercises.removeAt(i)),
                          icon: const Icon(
                            LucideIcons.trash2,
                            size: FFDesign.iconMd,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: FFDesign.spaceMd,
                      children: [
                        _stepper(
                          'Sets',
                          (_exercises[i]['sets'] as List? ?? const []).length,
                          (v) => setState(() {
                            final sets = (_exercises[i]['sets'] as List)
                                .cast<Map<String, dynamic>>();
                            final details =
                                (_exercises[i]['setDetails'] as List)
                                    .cast<Map<String, dynamic>>();
                            final target = v.clamp(1, 8);
                            while (sets.length < target) {
                              sets.add({'kg': 0, 'reps': 10, 'done': false});
                              details.add({'weight': '', 'reps': '10'});
                            }
                            while (sets.length > target) {
                              sets.removeLast();
                              details.removeLast();
                            }
                          }),
                        ),
                        _stepper(
                          'Reps',
                          asInt(
                            ((_exercises[i]['sets'] as List).first
                                as Map)['reps'],
                            10,
                          ),
                          (v) => setState(() {
                            final target = v.clamp(1, 100);
                            for (final s
                                in (_exercises[i]['sets'] as List)
                                    .cast<Map<String, dynamic>>()) {
                              s['reps'] = target;
                            }
                            for (final s
                                in (_exercises[i]['setDetails'] as List)
                                    .cast<Map<String, dynamic>>()) {
                              s['reps'] = '$target';
                            }
                          }),
                        ),
                        _stepper(
                          'Rest s',
                          asInt(_exercises[i]['rest'], 60),
                          (v) => setState(
                            () => _exercises[i]['rest'] = v.clamp(0, 600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            SizedBox(
              width: double.infinity,
              child: fsBtn(
                'Add exercise from library',
                _pickExercise,
                primary: false,
                icon: LucideIcons.plus,
              ),
            ),
          ] else ...[
            Text('Meals', style: _t(FFDesign.textBody, FontWeight.w800)),
            const SizedBox(height: FFDesign.spaceXs),
            Text(
              'Rename meal titles freely; clients see Meal 1, Meal 2… '
              'with your title and time.',
              style: _t(FFDesign.textCaption, FontWeight.w600, c: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            for (var i = 0; i < _meals.length; i++) ...[
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Meal ${i + 1}',
                            style: _t(FFDesign.textBody, FontWeight.w800),
                          ),
                        ),
                        fsChip(
                          _meals[i].time,
                          onTap: () async {
                            final parts = _meals[i].time.split(':');
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay(
                                hour: int.tryParse(parts.first) ?? 8,
                                minute: parts.length > 1
                                    ? int.tryParse(parts[1]) ?? 0
                                    : 0,
                              ),
                            );
                            if (picked != null) {
                              setState(
                                () => _meals[i].time =
                                    '${picked.hour.toString().padLeft(2, '0')}:'
                                    '${picked.minute.toString().padLeft(2, '0')}',
                              );
                            }
                          },
                        ),
                        IconButton(
                          onPressed: () => setState(() {
                            _meals[i].dispose();
                            _meals.removeAt(i);
                          }),
                          icon: const Icon(
                            LucideIcons.trash2,
                            size: FFDesign.iconMd,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _field(_meals[i].title, 'Meal title (renameable)'),
                    const SizedBox(height: FFDesign.spaceMd),
                    _field(_meals[i].items, 'Foods / items'),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      children: [
                        Expanded(
                          child: _field(_meals[i].kcal, 'kcal', number: true),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _field(
                            _meals[i].protein,
                            'Protein g',
                            number: true,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _field(
                            _meals[i].carbs,
                            'Carbs g',
                            number: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      children: [
                        Expanded(
                          child: _field(_meals[i].fat, 'Fat g', number: true),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _field(
                            _meals[i].fibre,
                            'Fibre g',
                            number: true,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        const Spacer(),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _field(_meals[i].alternative, 'Alternative (optional)'),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            SizedBox(
              width: double.infinity,
              child: fsBtn(
                'Add meal',
                () => setState(
                  () => _meals.add(
                    _MealDraft({
                      'title': 'Meal ${_meals.length + 1}',
                      'time': '08:00',
                    }),
                  ),
                ),
                primary: false,
                icon: LucideIcons.plus,
              ),
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn('Save template', _save),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- KYC / bank / share

class FinalKycBankPage extends StatefulWidget {
  const FinalKycBankPage({super.key, required this.store});
  final FFStore store;
  @override
  State<FinalKycBankPage> createState() => _FinalKycBankPageState();
}

class _FinalKycBankPageState extends State<FinalKycBankPage> {
  final _pan = TextEditingController();
  final _holder = TextEditingController();
  final _account = TextEditingController();
  final _ifsc = TextEditingController();
  String _idType = 'Aadhaar';
  String _panFile = '', _idFile = '';

  Map<String, dynamic> get _me => widget.store.me ?? {};

  Future<String> _pick() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
    );
    return r?.files.single.name ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final status = _s(_me['kycStatus'], 'not_submitted');
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text('KYC & bank', style: _t(FFDesign.textTitle, FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.shieldCheck, color: FFColors.accent),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Text(
                        'KYC is mandatory',
                        style: _t(FFDesign.textBody, FontWeight.w800),
                      ),
                    ),
                    fsChip(
                      status.replaceAll('_', ' '),
                      on: status == 'verified',
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Trainer account approval and auto settlement need verified KYC. '
                  'Documents stay private to you and Admin.',
                  style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text('Identity', style: _t(FFDesign.textBody, FontWeight.w800)),
          const SizedBox(height: FFDesign.spaceMd),
          _field(_pan, 'PAN number'),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn(
              _panFile.isEmpty ? 'Upload PAN (PDF/photo)' : 'PAN: $_panFile',
              () async {
                final f = await _pick();
                setState(() => _panFile = f);
              },
              primary: false,
              icon: LucideIcons.upload,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            children: [
              for (final t in [
                'Aadhaar',
                'Passport',
                'Driving licence',
                'Voter ID',
              ])
                fsChip(
                  t,
                  on: _idType == t,
                  onTap: () => setState(() => _idType = t),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn(
              _idFile.isEmpty
                  ? 'Upload $_idType (PDF/photo)'
                  : '$_idType: $_idFile',
              () async {
                final f = await _pick();
                setState(() => _idFile = f);
              },
              primary: false,
              icon: LucideIcons.upload,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text('Bank for auto settlement', style: _t(FFDesign.textBody, FontWeight.w800)),
          const SizedBox(height: FFDesign.spaceMd),
          _field(_holder, 'Account holder name'),
          const SizedBox(height: FFDesign.spaceMd),
          _field(_account, 'Account number', number: true),
          const SizedBox(height: FFDesign.spaceMd),
          _field(_ifsc, 'IFSC code'),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn('Submit KYC & bank', () {
              if (_pan.text.trim().length < 10 ||
                  _panFile.isEmpty ||
                  _idFile.isEmpty ||
                  _holder.text.trim().isEmpty ||
                  _account.text.trim().length < 9 ||
                  _ifsc.text.trim().length < 11) {
                toast(context, 'Complete PAN, ID upload and bank details');
                return;
              }
              final me = widget.store.me;
              if (me != null) {
                me['kycStatus'] = 'submitted';
                me['kycIdType'] = _idType;
                me['kycPanFile'] = _panFile;
                me['kycIdFile'] = _idFile;
                // Store only masked bank reference in local prototype data.
                final acc = _account.text.trim();
                me['bankMasked'] = '••••${acc.substring(acc.length - 4)}';
                me['bankHolder'] = _holder.text.trim();
                me['bankIfsc'] = _ifsc.text.trim().toUpperCase();
              }
              widget.store.save();
              setState(() {});
              toast(context, 'KYC submitted for Admin verification');
            }),
          ),
          if (_s(_me['bankMasked']).isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              'Settlement account ${_me['bankMasked']} · ${_s(_me['bankIfsc'])}',
              style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {bool number = false}) =>
      TextField(
        textAlign: TextAlign.left,
        textAlignVertical: TextAlignVertical.center,
        controller: c,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        style: _t(FFDesign.textBody, FontWeight.w600),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.muted),
          filled: true,
          fillColor: FFColors.surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            borderSide: BorderSide.none,
          ),
        ),
      );
}

/// Branded share poster preview + caption copy (share sheet via clipboard
/// fallback; native share plugin is not bundled in this build).
class FinalShareProfilePage extends StatelessWidget {
  const FinalShareProfilePage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) {
    final me = store.me ?? {};
    final name = _s(me['name'], store.myName);
    final caption =
        'Train with $name on FitFreaker. '
        'Personalised workout + diet, online and offline. Free on iOS & Android · fitfreaker.com';
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text('Share profile', style: _t(FFDesign.textTitle, FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          AspectRatio(
            aspectRatio: 4 / 5,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [FFColors.accentSoft2, FFColors.bg],
                ),
                borderRadius: BorderRadius.circular(FFDesign.sheetRadius),
                border: Border.all(
                  color: FFColors.accent.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                        child: Image.asset(
                          'assets/brand/logo.jpg',
                          width: 40,
                          height: 40,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Text('FitFreaker', style: _t(FFDesign.textSection, FontWeight.w800)),
                    ],
                  ),
                  const Spacer(),
                  Avatar(name, size: 56),
                  const SizedBox(height: FFDesign.spaceMd),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textTitle, FontWeight.w800, h: 1.15),
                  ),
                  Text(
                    _s(
                      me['headline'],
                      'Personal Trainer · Workout + Nutrition',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textBody, FontWeight.w600, c: FFColors.accent2),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Wrap(
                    spacing: FFDesign.spaceSm,
                    children: [
                      fsChip('Online', on: true),
                      fsChip('Offline at your gym'),
                      fsChip('Workout + Diet'),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    'Free on iOS & Android · fitfreaker.com',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textBody, FontWeight.w800, c: FFColors.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Text(
              caption,
              style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn('Copy caption', () async {
              await Clipboard.setData(ClipboardData(text: caption));
              if (context.mounted)
                toast(context, 'Caption copied — paste it with your poster');
            }, icon: LucideIcons.copy),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'Poster is 1080×1350 style. Screenshot this card or copy the caption for WhatsApp, Instagram, Facebook and Threads.',
            style: _t(FFDesign.textCaption, FontWeight.w500, c: FFColors.muted),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------- attention / diet comments

class FinalAttentionToggle extends StatelessWidget {
  const FinalAttentionToggle({
    super.key,
    required this.store,
    required this.client,
  });
  final FFStore store;
  final Map<String, dynamic> client;
  @override
  Widget build(BuildContext context) {
    final mark = _s(client['trainerMark']);
    void set(String v) {
      client['trainerMark'] = v;
      store.save();
      toast(
        context,
        v == 'attention' ? 'Marked Needs attention' : 'Marked On track',
      );
    }

    return Row(
      children: [
        Expanded(
          child: fsBtn(
            'Needs attention',
            () => set('attention'),
            primary: mark == 'attention',
            icon: LucideIcons.triangleAlert,
          ),
        ),
        const SizedBox(width: FFDesign.spaceMd),
        Expanded(
          child: fsBtn(
            'On track',
            () => set('on_track'),
            primary: mark == 'on_track',
            icon: LucideIcons.circleCheck,
          ),
        ),
      ],
    );
  }
}

/// Date-wise diet comments, kept last on the diet monitor. Trainer comment
/// notifies client and vice versa.
class FinalDietComments extends StatefulWidget {
  const FinalDietComments({
    super.key,
    required this.store,
    required this.clientPhone,
    required this.date,
  });
  final FFStore store;
  final String clientPhone;
  final String date;
  @override
  State<FinalDietComments> createState() => _FinalDietCommentsState();
}

class _FinalDietCommentsState extends State<FinalDietComments> {
  final _text = TextEditingController();
  String _meal = 'Whole day';
  @override
  Widget build(BuildContext context) {
    final comments = widget.store
        .list('dietComments')
        .where(
          (c) =>
              c['clientPhone'] == widget.clientPhone &&
              c['date'] == widget.date,
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Diet comments', style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceMd),
        if (comments.isEmpty)
          Text(
            'No comments for ${fmtDate(widget.date)} yet.',
            style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
          ),
        for (final c in comments) ...[
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _s(c['authorName'], 'User'),
                      style: _t(FFDesign.textBody, FontWeight.w800),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    fsChip(_s(c['meal'], 'Whole day')),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  _s(c['text']),
                  style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        Wrap(
          spacing: FFDesign.spaceSm,
          children: [
            for (final m in [
              'Whole day',
              'Breakfast',
              'Lunch',
              'Snacks',
              'Dinner',
            ])
              fsChip(m, on: _meal == m, onTap: () => setState(() => _meal = m)),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: _text,
                style: _t(FFDesign.textBody, FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'Add a comment',
                  hintStyle: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
                  filled: true,
                  fillColor: FFColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            fsBtn('Send', () {
              final text = _text.text.trim();
              if (text.isEmpty) return;
              final isTrainer = widget.store.isTrainer;
              widget.store.addTo('dietComments', {
                'id': 'dc-${DateTime.now().microsecondsSinceEpoch}',
                'clientPhone': widget.clientPhone,
                'date': widget.date,
                'meal': _meal,
                'text': text,
                'authorPhone': widget.store.phone,
                'authorName': widget.store.myName,
                'authorRole': isTrainer ? 'trainer' : 'user',
                'createdAt': DateTime.now().toIso8601String(),
              });
              // Notify the other side.
              String? other;
              if (isTrainer) {
                other = widget.clientPhone;
              } else {
                for (final e in widget.store.list('enrollments')) {
                  if (e['clientPhone'] == widget.clientPhone)
                    other = '${e['trainerPhone']}';
                }
              }
              if (other != null && other.isNotEmpty && other != 'null') {
                _notify(
                  widget.store,
                  other,
                  isTrainer
                      ? 'Your trainer commented on your diet'
                      : 'Client commented on diet',
                  text,
                  'diet',
                );
              }
              widget.store.save();
              _text.clear();
              setState(() {});
            }),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ schedule sessions

/// Trainer scheduling: daily sessions with start/end, purchased 1-session
/// manual schedule. Auto-assign happens in coach payment flow.
class FinalScheduleSessionPage extends StatefulWidget {
  const FinalScheduleSessionPage({super.key, required this.store});
  final FFStore store;
  @override
  State<FinalScheduleSessionPage> createState() =>
      _FinalScheduleSessionPageState();
}

class _FinalScheduleSessionPageState extends State<FinalScheduleSessionPage> {
  String _type = 'Daily workout session';
  Map<String, dynamic>? _client;
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  DateTime _end = DateTime.now().add(const Duration(days: 30));
  String _slot = '06:00 PM';
  String _mode = 'Online';

  @override
  Widget build(BuildContext context) {
    final clients = widget.store.enrolledClients;
    _client ??= clients.isEmpty ? null : clients.first;
    final days = _end.difference(_start).inDays + 1;
    var sessions = 0, skipped = 0;
    for (var i = 0; i < days; i++) {
      final d = _start.add(Duration(days: i));
      if (d.weekday == DateTime.sunday) {
        skipped++;
      } else {
        sessions++;
      }
    }
    if (_type == 'Purchased 1 session') {
      sessions = 1;
      skipped = 0;
    }
    return Scaffold(
      backgroundColor: FFColors.bg,
      appBar: AppBar(
        backgroundColor: FFColors.bg,
        title: Text('Schedule session', style: _t(FFDesign.textTitle, FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Wrap(
            spacing: FFDesign.spaceSm,
            runSpacing: FFDesign.spaceSm,
            children: [
              for (final t in ['Daily workout session', 'Purchased 1 session'])
                fsChip(
                  t,
                  on: _type == t,
                  onTap: () => setState(() => _type = t),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text('Client', style: _t(FFDesign.textBody, FontWeight.w800)),
          const SizedBox(height: FFDesign.spaceSm),
          if (clients.isEmpty)
            Text(
              'No enrolled clients yet.',
              style: _t(FFDesign.textBody, FontWeight.w500, c: FFColors.muted),
            )
          else
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final c in clients)
                  fsChip(
                    _s(c['name'], 'Client'),
                    on: _client?['phone'] == c['phone'],
                    onTap: () => setState(() => _client = c),
                  ),
              ],
            ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: fsBtn('Start ${fmtDate(dateKey(_start))}', () async {
                  final p = await showDatePicker(
                    context: context,
                    initialDate: _start,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (p != null)
                    setState(() {
                      _start = p;
                      if (_end.isBefore(p)) _end = p;
                    });
                }, primary: false),
              ),
              if (_type == 'Daily workout session') ...[
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: fsBtn('End ${fmtDate(dateKey(_end))}', () async {
                    final p = await showDatePicker(
                      context: context,
                      initialDate: _end,
                      firstDate: _start,
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (p != null) setState(() => _end = p);
                  }, primary: false),
                ),
              ],
            ],
          ),
          if (_type == 'Daily workout session') ...[
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: FFDesign.spaceSm,
              children: [
                for (final d in [7, 14, 30, 60, 90])
                  fsChip(
                    '$d days',
                    onTap: () => setState(
                      () => _end = _start.add(Duration(days: d - 1)),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            runSpacing: FFDesign.spaceSm,
            children: [
              for (final s in [
                '06:00 AM',
                '07:00 AM',
                '08:00 AM',
                '05:00 PM',
                '06:00 PM',
                '07:00 PM',
                '08:00 PM',
              ])
                fsChip(
                  s,
                  on: _slot == s,
                  onTap: () => setState(() => _slot = s),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            children: [
              for (final m in ['Online', 'At gym'])
                fsChip(
                  m,
                  on: _mode == m,
                  onTap: () => setState(() => _mode = m),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Text(
              _type == 'Daily workout session'
                  ? '$sessions sessions · $skipped Sunday rest skipped · ${fmtDate(dateKey(_start))} to ${fmtDate(dateKey(_end))}'
                  : '1 session · ${fmtDate(dateKey(_start))} · $_slot',
              style: _t(FFDesign.textBody, FontWeight.w700),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: fsBtn('Schedule', () {
              final client = _client;
              if (client == null) {
                toast(context, 'Select a client');
                return;
              }
              var count = 0;
              final totalDays = _type == 'Purchased 1 session' ? 1 : days;
              for (var i = 0; i < totalDays; i++) {
                final d = _start.add(Duration(days: i));
                if (_type == 'Daily workout session' &&
                    d.weekday == DateTime.sunday)
                  continue;
                widget.store.addTo('bookings', {
                  'id': 'bk-${DateTime.now().microsecondsSinceEpoch}-$i',
                  'clientPhone': client['phone'],
                  'clientName': client['name'],
                  'trainerPhone': widget.store.phone,
                  'date': dateKey(d),
                  'slot': _slot,
                  'mode': _mode.toLowerCase(),
                  'type': _type,
                  'sessionType': _type,
                  'rangeStart': dateKey(_start),
                  'rangeEnd': dateKey(_end),
                  'status': 'confirmed',
                });
                count++;
              }
              _notify(
                widget.store,
                '${client['phone']}',
                'Session scheduled',
                '$_type · $_slot · $_mode',
                'bookings',
              );
              widget.store.save();
              Navigator.pop(context);
              toast(
                context,
                '$count session${count == 1 ? '' : 's'} scheduled',
              );
            }),
          ),
        ],
      ),
    );
  }
}
