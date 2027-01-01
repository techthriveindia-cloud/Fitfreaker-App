import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:video_player/video_player.dart';

import '../core/theme.dart';
import '../data/store.dart';
import '../features/nutrition/ai_nutrition.dart' as ai_nutrition;
import 'chat.dart';
import 'common.dart';
import 'final_sync.dart';
import 'phase2.dart';

/// Trainer App — exact prototype parity (fitfreaker-new-app TrainerHome,
/// ProBookings, ClientsTab, ClientDetail + Diet/Workout Monitor, PlansHub,
/// PlanSheet, DietPlanSheet + MealBuilderSheet, ProProfileTab).
/// Five calm tabs: Home / Bookings / Clients / Plans / Profile.
/// Enrolled clients only — no manual Add client anywhere. One assigned
/// workout per client per day (assign by date, no rotation assign).

// ---------------------------------------------------------------- helpers

String _s(dynamic v, [String fallback = '']) =>
    v == null || '$v'.isEmpty ? fallback : '$v';

String _fmtY(String key) {
  if (key.length < 10) return key;
  final d = parseKey(key.substring(0, 10));
  return '${daysShort[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]} ${d.year}';
}

String _addDays(String key, int n) =>
    dateKey(parseKey(key).add(Duration(days: n)));

int _daysBetween(String a, String b) =>
    parseKey(b).difference(parseKey(a)).inDays;

String _fmt1(num v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? '${r.round()}' : r.toStringAsFixed(1);
}

const _slots = [
  '06:00 AM',
  '07:00 AM',
  '08:00 AM',
  '10:00 AM',
  '05:00 PM',
  '06:00 PM',
  '07:00 PM',
  '08:00 PM',
];
const _daysFull = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _mealSlots = ['Meal 1', 'Meal 2', 'Meal 3', 'Meal 4', 'Meal 5', 'Meal 6'];
const _bookingLabel = <String, String>{
  'pending': 'Pending',
  'accepted': 'Accepted',
  'payment_pending': 'Payment pending',
  'confirmed': 'Confirmed',
  'in_progress': 'In progress',
  'completed': 'Completed',
  'rejected': 'Rejected',
  'cancelled': 'Cancelled',
  'no_show': 'No-show',
  'refund_pending': 'Refund pending',
  'refunded': 'Refunded',
  'disputed': 'Disputed',
};
const _activeBooking = {
  'pending',
  'accepted',
  'payment_pending',
  'confirmed',
  'in_progress',
};

List<String> _strList(dynamic v) =>
    v is List ? v.map((e) => '$e').toList() : <String>[];

/// Trainer approval state (prototype TrainerApprovalGate): pending |
/// rejected | suspended | approved. Existing onboarded trainers with no
/// approvalStatus stay live; new signups carry 'pending' until Admin
/// approves from the Admin portal (never from this app).
String _approvalStatus(Map<String, dynamic>? me) {
  if (me == null) return 'pending';
  final raw = _s(me['approvalStatus'], _s(me['status'])).toLowerCase();
  return switch (raw) {
    'rejected' => 'rejected',
    'suspended' => 'suspended',
    'approved' || 'active' || '' => 'approved',
    _ => 'pending',
  };
}

bool _trainerLive(FFStore store) => _approvalStatus(store.me) == 'approved';

/// Minutes since midnight for a slot label like '06:00 AM' / '18:30'.
int _slotMinutes(String slot) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?')
      .firstMatch(slot.trim());
  if (m == null) return 0;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  final ap = (m.group(3) ?? '').toUpperCase();
  if (ap == 'PM' && h < 12) h += 12;
  if (ap == 'AM' && h == 12) h = 0;
  return h * 60 + min;
}

String _slotLabel(TimeOfDay t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour >= 12 ? 'PM' : 'AM'}';
}

/// Open an external link (maps directions, WhatsApp) through the host
/// app's link channel; without a registered handler, copy the link so
/// nothing is silently lost. Returns true when the host opened it.
/// Pick a PDF/photo document; returns (name, path) or null.
Future<(String, String)?> _pickDocumentFile(BuildContext context) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
  );
  final file = result?.files.single;
  if (file == null) return null;
  final isPdf = file.extension?.toLowerCase() == 'pdf';
  if (file.size > (isPdf ? 8000000 : 5000000)) {
    if (context.mounted) {
      toast(
        context,
        isPdf
            ? 'PDF is too large (max 8 MB).'
            : 'Photo is too large (max 5 MB).',
      );
    }
    return null;
  }
  return (file.name, file.path ?? '');
}

Future<bool> _openExternalLink(String url) async {
  try {
    return await const MethodChannel('fitfreaker/links')
            .invokeMethod<bool>('openUrl', {'url': url}) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

String _mapsUrl(Map<String, dynamic> b) {
  final lat = asDouble(b['gymLat'], double.nan);
  final lng = asDouble(b['gymLng'], double.nan);
  final dest = (!lat.isNaN && !lng.isNaN && (lat != 0 || lng != 0))
      ? '$lat,$lng'
      : [
          _s(b['gymName']),
          _s(b['gymAddress']),
        ].where((x) => x.isNotEmpty).join(', ');
  return 'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(dest)}';
}

void _supportSheet(BuildContext context) {
  showFFSheet(
    context,
    title: 'Contact support',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Email support@fitfreaker.com — we reply within one working day.',
          style: TextStyle(fontSize: FFDesign.textBody, height: 1.45),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _fullWidth(
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                const ClipboardData(text: 'support@fitfreaker.com'),
              );
              if (context.mounted) {
                Navigator.pop(context);
                toast(context, 'Support email copied.');
              }
            },
            style: _limeStyle(),
            icon: const Icon(LucideIcons.copy, size: 15),
            label: const Text('Copy support email'),
          ),
        ),
      ],
    ),
  );
}

/// One checklist row (approval gate / KYC): check or clock disc, label,
/// hint, DONE / ADD.
Widget _checkRow(String label, bool done, String hint) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10),
  child: Row(
    children: [
      Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: done
              ? FFColors.accent
              : FFColors.warning.withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: Icon(
          done ? LucideIcons.check : LucideIcons.clock,
          size: 14,
          color: done ? FFColors.onAccent : FFColors.warningSoft,
        ),
      ),
      const SizedBox(width: FFDesign.spaceMd),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
                height: 1.3,
              ),
            ),
            Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
            ),
          ],
        ),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Text(
        done ? 'DONE' : 'ADD',
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w800,
          color: done ? FFColors.accent2 : FFColors.warningSoft,
        ),
      ),
    ],
  ),
);

Map<String, dynamic>? _clientAccount(FFStore store, String phone) =>
    store.account(phone, 'user');

String _clientName(FFStore store, String phone) {
  final n = _clientAccount(store, phone)?['name'] as String?;
  return (n != null && n.trim().isNotEmpty) ? n : 'Client';
}

Map<String, dynamic>? _latestEnrollment(FFStore store, String phone) {
  final list = store.enrollmentsForClient(phone);
  return list.isEmpty ? null : list.last;
}

String _enrollmentNote(Map<String, dynamic>? e) {
  if (e == null) return 'Enrolled member';
  final expiry = _s(e['endDate'], _s(e['expiresAt'], _s(e['expiry'])));
  final parts = <String>[
    if (_s(e['planTitle'], _s(e['package'])).isNotEmpty)
      _s(e['planTitle'], _s(e['package'])),
    if (_s(e['slot']).isNotEmpty) _s(e['slot']),
    if (_s(e['mode']).isNotEmpty)
      _s(e['mode']) == 'online' ? 'Online' : 'Offline',
    if (expiry.length >= 10) 'till ${fmtDate(expiry.substring(0, 10))}',
  ];
  return parts.isEmpty ? 'Enrolled member' : parts.join(' · ');
}

void _notifyClient(
  FFStore store,
  String phone,
  String title,
  String body, {
  String kind = 'plans',
}) {
  ffAddNotification(
    store,
    toRole: 'user',
    toClientPhone: phone,
    title: title,
    body: body,
    kind: kind,
  );
}

// ---- meal logs (user side writes kind/detail or source/name shapes) ----

Map<String, dynamic>? _mealLogFor(
  FFStore store,
  String phone,
  String date,
  Map<String, dynamic> meal,
) {
  for (final key in [_s(meal['slot']), _s(meal['name'])]) {
    if (key.isEmpty) continue;
    final log = store.mealLog(phone, date, key);
    if (log != null) return log;
  }
  return null;
}

List<Map<String, dynamic>> _mealLogsOn(
  FFStore store,
  String phone,
  String date,
) {
  final out = <Map<String, dynamic>>[];
  store.mapOf('mealLogs').forEach((k, v) {
    final parts = k.split('|');
    if (parts.length == 3 &&
        parts[0] == phone &&
        parts[1] == date &&
        v is Map) {
      out.add(<String, dynamic>{
        ...v.cast<String, dynamic>(),
        '_mealKey': parts[2],
      });
    }
  });
  return out;
}

Set<String> _mealLogDates(FFStore store, String phone) {
  final out = <String>{};
  for (final k in store.mapOf('mealLogs').keys) {
    final parts = k.split('|');
    if (parts.length == 3 && parts[0] == phone) out.add(parts[1]);
  }
  return out;
}

String _logSource(Map<String, dynamic> log) {
  final src = _s(log['source']);
  if (src.isNotEmpty) return src;
  return switch (_s(log['kind'])) {
    'planned' => 'plan',
    'photo' => 'ai_photo',
    'different' => 'different',
    _ => 'plan',
  };
}

bool _ateDifferent(Map<String, dynamic> log) => _logSource(log) != 'plan';

String _logName(Map<String, dynamic> log) =>
    _s(log['name'], _s(log['detail'], 'Meal'));

String? _logPhoto(Map<String, dynamic> log) {
  for (final k in const [
    'photoPath',
    'photoUrl',
    'photo',
    'imagePath',
    'imageUrl',
    'image',
  ]) {
    final v = log[k];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  final b64 = log['photoBase64'];
  if (b64 is String && b64.trim().isNotEmpty) {
    final v = b64.trim();
    return v.startsWith('data:image') ? v : 'data:image/jpeg;base64,$v';
  }
  return null;
}

/// Meal heading: the trainer's renameable meal title (Breakfast, Lunch,
/// Snacks, Dinner, or their own words) when set, else Meal 1, Meal 2…
/// from the slot, with the trainer-set time. Legacy slot names that are
/// not Meal N and carry no title fall back to list position.
String _mealSlotLabel(Map<String, dynamic> meal, int index) {
  final slot = _s(meal['slot']).trim();
  final m = RegExp(r'^meal\s*(\d+)$', caseSensitive: false).firstMatch(slot);
  return 'Meal ${m != null ? m.group(1) : index + 1}';
}

String _mealTimeLabel(String raw) {
  final t = raw.trim();
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(t);
  if (m == null) return t;
  final h = int.parse(m.group(1)!);
  final min = m.group(2)!;
  if (RegExp(r'[aApP][mM]').hasMatch(t)) return t.toUpperCase();
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$min ${h >= 12 ? 'PM' : 'AM'}';
}

String _mealTitle(Map<String, dynamic> meal, int index) {
  final title = _s(meal['title']).trim();
  return title.isNotEmpty ? title : _mealSlotLabel(meal, index);
}

String _mealHeading(Map<String, dynamic> meal, int index) {
  final time = _mealTimeLabel(_s(meal['time']));
  return '${_mealTitle(meal, index)}${time.isEmpty ? '' : ' · $time'}';
}

/// Extra (outside-plan) logs: keep Meal N keys, never show legacy names.
String _extraMealLabel(String key) =>
    RegExp(r'^meal\s*\d+$', caseSensitive: false).hasMatch(key.trim())
    ? key.trim().replaceFirstMapped(
        RegExp(r'^meal\s*', caseSensitive: false),
        (_) => 'Meal ',
      )
    : 'Extra meal';

/// Prototype askConfirm: destructive booking actions always ask first,
/// with the consequence in plain words.
void _askConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  required VoidCallback onConfirm,
}) {
  showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: FFColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.cardRadius)),
      title: Text(
        title,
        style: const TextStyle(fontSize: FFDesign.textSection, fontWeight: FontWeight.w800),
      ),
      content: Text(
        body,
        style: const TextStyle(
          fontSize: FFDesign.textBody,
          height: 1.45,
          color: FFColors.muted,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(c);
            onConfirm();
          },
          style: _dangerStyle(),
          child: Text(confirmLabel, maxLines: 1, softWrap: false),
        ),
      ],
    ),
  );
}

/// Tap-to-enlarge client meal photo (pinch zoom, standard close button).
void _showMealPhoto(BuildContext context, String photo, String title) {
  showDialog<void>(
    context: context,
    builder: (c) => Dialog(
      backgroundColor: FFColors.surface,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.cardRadius)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(c),
                  icon: const Icon(LucideIcons.x, size: FFDesign.iconMd),
                  tooltip: 'Close',
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            ClipRRect(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: ffStoredImage(
                  photo,
                  width: double.infinity,
                  height: 380,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(c),
                style: _limeStyle(),
                child: const Text('Close', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Meal photo thumbnail with a clear tap-to-enlarge affordance.
Widget _mealPhotoThumb(
  BuildContext context,
  String photo,
  String title, {
  double size = 52,
}) => Semantics(
  button: true,
  label: 'View meal photo',
  child: GestureDetector(
    onTap: () => _showMealPhoto(context, photo, title),
    child: Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(FFDesign.radiusInner),
          child: ffStoredImage(photo, width: size, height: size),
        ),
        Positioned(
          right: 3,
          bottom: 3,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
            ),
            child: const Icon(
              LucideIcons.zoomIn,
              size: 11,
              color: FFColors.text,
            ),
          ),
        ),
      ],
    ),
  ),
);

Widget _sourceBadge(String source) {
  final (label, bg, fg, icon) = switch (source) {
    'ai_photo' => (
      'AI photo',
      FFColors.accentSoft2,
      FFColors.accent2,
      LucideIcons.sparkles,
    ),
    'ai_text' => (
      'AI log',
      FFColors.accentSoft,
      FFColors.accent2,
      LucideIcons.sparkles,
    ),
    'different' => (
      'Ate different',
      FFColors.surface2,
      FFColors.text,
      null,
    ),
    'plan' => ('As per plan', FFColors.accentSoft2, FFColors.accent2, null),
    'catalogue' => ('Catalogue', FFColors.surface2, FFColors.muted, null),
    'favourite' => (
      'Favourite',
      const Color(0xFF2A1218),
      const Color(0xFFFDA4AF),
      LucideIcons.heart,
    ),
    'recipe' => (
      'Recipe',
      FFColors.accentSoft,
      FFColors.accent2,
      LucideIcons.salad,
    ),
    _ => ('', FFColors.surface2, FFColors.muted, null),
  };
  if (label.isEmpty) return const SizedBox.shrink();
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: FFDesign.spaceXs),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ],
    ),
  );
}

// ---- diet plan period / versions ----

({String start, String end, int days})? _dietPeriod(
  Map<String, dynamic>? plan,
) {
  final start = _s(plan?['startDate']);
  final end = _s(plan?['endDate']);
  if (start.length < 10 || end.length < 10) return null;
  return (
    start: start.substring(0, 10),
    end: end.substring(0, 10),
    days: _daysBetween(start.substring(0, 10), end.substring(0, 10)) + 1,
  );
}

({String state, String label})? _dietStatus(Map<String, dynamic>? plan) {
  final per = _dietPeriod(plan);
  if (per == null) return null;
  final today = todayKey();
  if (today.compareTo(per.start) < 0) {
    final n = _daysBetween(today, per.start);
    return (
      state: 'upcoming',
      label: n == 1 ? 'Starts tomorrow' : 'Starts in $n days',
    );
  }
  if (today.compareTo(per.end) > 0) {
    final n = _daysBetween(per.end, today);
    return (
      state: 'ended',
      label: n == 1 ? 'Ended yesterday' : 'Ended $n days ago',
    );
  }
  final day = _daysBetween(per.start, today) + 1;
  final left = _daysBetween(today, per.end);
  return (
    state: 'active',
    label: left == 0
        ? 'Day $day of ${per.days} · last day today'
        : 'Day $day of ${per.days} · $left day${left == 1 ? '' : 's'} left',
  );
}

Widget _dietPeriodLine(Map<String, dynamic> plan) {
  final per = _dietPeriod(plan);
  if (per == null) {
    return const Text(
      'No start / end date set — tap Update to add the plan period.',
      style: TextStyle(
        fontSize: FFDesign.textCaption,
        fontWeight: FontWeight.w700,
        color: FFColors.text,
      ),
    );
  }
  final status = _dietStatus(plan);
  return Text.rich(
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    TextSpan(
      children: [
        TextSpan(text: '${fmtDate(per.start)} → ${fmtDate(per.end)}'),
        if (status != null)
          TextSpan(
            text:
                ' · ${status.label.replaceAll(RegExp(r'Day (\d+) of (\d+)'), r'Day $1/$2').replaceAll(' · last day today', ' · last day')}',
            style: const TextStyle(
              color: FFColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
      ],
    ),
    style: TextStyle(
      fontSize: FFDesign.textCaption,
      fontWeight: FontWeight.w700,
      color: status?.state == 'ended'
          ? FFColors.text
          : FFColors.accent2,
    ),
  );
}

Map<String, dynamic> _planSnapshot(Map<String, dynamic> plan) =>
    <String, dynamic>{
      'version': asInt(plan['version'], 1),
      'savedAt': todayKey(),
      'title': _s(plan['title']),
      'date': _s(plan['date']),
      'focus': _s(plan['focus']),
      if (plan['exercises'] != null) 'exercises': plan['exercises'],
      if (plan['meals'] != null) 'meals': plan['meals'],
      'startDate': _s(plan['startDate']),
      'endDate': _s(plan['endDate']),
      'active': plan['active'] != false,
    };

/// Snapshot current version into history, bump version (prototype
/// revisedPlanPayload). Call before applying a modify patch.
void _pushPlanHistory(Map<String, dynamic> plan) {
  final history = plan['history'];
  final snap = _planSnapshot(plan);
  if (history is List) {
    history.add(snap);
  } else {
    plan['history'] = <dynamic>[snap];
  }
  plan['version'] = asInt(plan['version'], 1) + 1;
  plan['modifiedAt'] = todayKey();
}

void _restorePlanVersion(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> plan,
  Map<String, dynamic> snap,
) {
  _pushPlanHistory(plan);
  plan['title'] = _s(snap['title'], _s(plan['title']));
  if (snap['exercises'] != null) {
    plan['exercises'] = snap['exercises'];
    if (_s(snap['date']).isNotEmpty) plan['date'] = snap['date'];
    plan['focus'] = snap['focus'];
  }
  if (snap['meals'] != null) {
    plan['meals'] = snap['meals'];
    plan['startDate'] = snap['startDate'];
    plan['endDate'] = snap['endDate'];
  }
  plan['active'] = true;
  store.save();
  toast(
    context,
    'Restored v${snap['version']} of "${_s(plan['title'])}" as the new current version. The version it replaced is kept in history.',
  );
}

Widget _planVersionHistory(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> plan,
) {
  final history = mapList(plan['history']).reversed.toList();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: FFDesign.spaceMd),
      const Divider(height: 1),
      const SizedBox(height: FFDesign.spaceMd),
      _DetailsToggle(
        label: 'Previous versions (${history.length}) — kept when you modify',
        children: [
          const SizedBox(height: FFDesign.spaceMd),
          if (history.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'None yet — replaced versions stay here when you modify.',
                style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
              ),
            )
          else
            for (final h in history)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: FFColors.well,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'v${h['version']} · ${_s(h['title'])}',
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Replaced on ${_s(h['savedAt']).isEmpty ? '—' : fmtDate(_s(h['savedAt']))}'
                                '${h['meals'] != null ? ' · ${mapList(h['meals']).length} meals · ${mapList(h['meals']).fold<int>(0, (a, m) => a + asInt(m['kcal']))} kcal/day' : ''}'
                                '${h['exercises'] != null ? ' · ${mapList(h['exercises']).length} exercises' : ''}'
                                '${_s(h['startDate']).isNotEmpty && _s(h['endDate']).isNotEmpty ? ' · ${fmtDate(_s(h['startDate']))} → ${fmtDate(_s(h['endDate']))}' : ''}'
                                '${_s(h['date']).isNotEmpty ? ' · for ${fmtDate(_s(h['date']))}' : ''}',
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  color: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        OutlinedButton(
                          onPressed: () =>
                              _restorePlanVersion(context, store, plan, h),
                          style: _ghostStyle(),
                          child: const Text('Restore'),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    _DetailsToggle(
                      label:
                          'Compare v${h['version']} vs current v${asInt(plan['version'], 1)}',
                      children: [
                        const SizedBox(height: FFDesign.spaceSm),
                        for (final m in mapList(h['meals']))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${_s(m['slot'], _s(m['name']))}${_s(m['time']).isNotEmpty ? ' ${_s(m['time'])}' : ''} — ${_s(m['name'])} · ${asInt(m['kcal'])} kcal · P ${_fmt1(asDouble(m['protein']))}g · C ${_fmt1(asDouble(m['carbs']))}g · F ${_fmt1(asDouble(m['fat']))}g',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                color: FFColors.muted,
                              ),
                            ),
                          ),
                        for (final e in mapList(h['exercises']))
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${_s(e['name'])} — ${_exercisePrescription(e)}${_restLabel(e).isNotEmpty ? ' · rest ${_restLabel(e)}' : ''}${_demoLabel(e).isNotEmpty ? ' · ${_demoLabel(e)}' : ''}',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                color: FFColors.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    ],
  );
}

// ---- workout exercise shapes ----

/// Normalised set rows: kg (0 = bodyweight/not fixed), reps label, done.
List<({double kg, String reps, bool done})> _exSets(Map<String, dynamic> e) {
  final sets = mapList(e['sets']);
  if (sets.isNotEmpty) {
    return sets
        .map(
          (s) => (
            kg: asDouble(s['kg'] ?? s['weight']),
            reps: _s(s['reps'], '10'),
            done: s['done'] == true,
          ),
        )
        .toList();
  }
  final details = mapList(e['setDetails']);
  if (details.isNotEmpty) {
    return details
        .map(
          (s) => (
            kg: asDouble(s['weight'] ?? s['kg']),
            reps: _s(s['reps'], '10'),
            done: false,
          ),
        )
        .toList();
  }
  final count = asInt(e['sets'], 3).clamp(1, 20);
  return List.generate(
    count,
    (_) => (kg: 0.0, reps: _s(e['reps'], '10'), done: false),
  );
}

String _repsLabel(String reps) =>
    RegExp(r'[a-zA-Z]').hasMatch(reps) ? reps : '$reps reps';

String _setLabel(({double kg, String reps, bool done}) s, int i) =>
    'Set ${i + 1} · ${s.kg > 0 ? '${_fmt1(s.kg)} kg × ' : ''}${_repsLabel(s.reps)}';

String _exercisePrescription(Map<String, dynamic> e) {
  final sets = _exSets(e);
  return '${sets.length} set${sets.length == 1 ? '' : 's'} — '
      '${sets.asMap().entries.map((en) => _setLabel(en.value, en.key)).join(' · ')}';
}

String _restLabel(Map<String, dynamic> e) {
  final r = e['rest'];
  if (r == null || '$r'.isEmpty) return '';
  if (r is num) return '${r.round()}s';
  return '$r';
}

/// One clean summary line: "3 sets × 10 reps · 20 kg · rest 60s".
/// Varying sets collapse to reps list + top weight instead of a paragraph.
String _setsSummary(
  List<({double kg, String reps, bool done})> sets,
  String rest,
) {
  if (sets.isEmpty) return rest.isEmpty ? '' : 'Rest $rest';
  final reps = sets.map((s) => s.reps).toSet();
  final weights = sets.map((s) => s.kg).where((k) => k > 0).toList();
  final parts = <String>[
    if (reps.length == 1)
      '${sets.length} set${sets.length == 1 ? '' : 's'} × ${_repsLabel(reps.first)}'
    else
      '${sets.length} sets · ${sets.map((s) => s.reps).join('/')} reps',
    if (weights.isEmpty)
      'bodyweight'
    else if (weights.toSet().length == 1)
      '${_fmt1(weights.first)} kg'
    else
      'top ${_fmt1(weights.reduce(math.max))} kg',
    if (rest.isNotEmpty) 'rest $rest',
  ];
  return parts.join(' · ');
}

String _exerciseSummary(Map<String, dynamic> e) =>
    _setsSummary(_exSets(e), _restLabel(e));

int _restSeconds(Map<String, dynamic> e) {
  final r = e['rest'];
  if (r is num) return r.round().clamp(5, 600);
  final n = double.tryParse(RegExp(r'[\d.]+').firstMatch('$r')?.group(0) ?? '');
  if (n == null || n <= 0) return 60;
  return (RegExp(r'min', caseSensitive: false).hasMatch('$r') ? n * 60 : n)
      .round()
      .clamp(5, 600);
}

String? _youtubeId(String url) => RegExp(
  r'(?:youtube\.com/(?:watch\?[^#]*v=|shorts/|embed/|live/)|youtu\.be/)([A-Za-z0-9_-]{6,})',
).firstMatch(url.trim())?.group(1);

({String type, String url})? _demoOf(Map<String, dynamic> e) {
  var url = _s(e['demoUrl'], _s(e['demo'])).trim();
  final t = _s(e['demoType']);
  // Bundled open-exercises-3d animation (catalogue/template exercises):
  // resolve from animationId when the asset path was not carried over.
  if (t == 'bundled_animation' || url.startsWith('assets/exercises/media/')) {
    if (url.isEmpty && _s(e['animationId']).isNotEmpty) {
      url =
          'assets/exercises/media/${_s(e['animationId'])}/'
          '${e['hold'] == true ? 'still' : 'animation'}.webp';
    }
    if (url.isNotEmpty) return (type: 'bundled_animation', url: url);
  }
  if (url.isEmpty) return null;
  if (_youtubeId(url) != null) return (type: 'youtube', url: url);
  if (const {'video', 'gif', 'image', 'youtube'}.contains(t)) {
    return (type: t, url: url);
  }
  if (RegExp(
    r'\.(mp4|webm|mov|m4v)(\?|#|$)',
    caseSensitive: false,
  ).hasMatch(url)) {
    return (type: 'video', url: url);
  }
  return (
    type: RegExp(r'\.gif(\?|#|$)', caseSensitive: false).hasMatch(url)
        ? 'gif'
        : 'image',
    url: url,
  );
}

String _demoKindLabel(String type) => switch (type) {
  'youtube' => 'YouTube',
  'video' => 'Video',
  'gif' => 'GIF',
  'bundled_animation' => 'Animation',
  _ => 'Image',
};

String _demoLabel(Map<String, dynamic> e) {
  final d = _demoOf(e);
  if (d == null) return '';
  return switch (d.type) {
    'youtube' => 'YouTube preview',
    'video' => 'Video preview',
    'gif' => 'GIF preview',
    'bundled_animation' => 'Animation preview',
    _ => 'Preview image',
  };
}

/// Watch preview chip + inline preview (prototype ExerciseAnimation +
/// ExerciseDemo): bundled animation card first, resolved by
/// animationId or exercise name; attached GIF/video/image inside the
/// card; attached YouTube below it, playing in-app.
class _DemoPreview extends StatefulWidget {
  const _DemoPreview({required this.exercise});
  final Map<String, dynamic> exercise;
  @override
  State<_DemoPreview> createState() => _DemoPreviewState();
}

class _DemoPreviewState extends State<_DemoPreview> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final demo = _demoOf(widget.exercise);
    final name = _s(widget.exercise['name'], 'exercise');
    final isYoutube = demo?.type == 'youtube';
    final kind = demo == null || demo.type == 'bundled_animation'
        ? 'Animation'
        : _demoKindLabel(demo.type);
    Widget? attached;
    if (demo != null && !isYoutube && demo.type != 'bundled_animation') {
      attached = demo.type == 'video'
          ? _DemoVideo(url: demo.url, name: name)
          : ffStoredImage(demo.url, width: double.infinity, height: 240);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => setState(() => _open = !_open),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: FFColors.accentSoft2,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.play,
                    size: 13,
                    color: FFColors.accent2,
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Flexible(
                    child: Text(
                      _open ? 'Hide preview' : 'Watch preview · $kind',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_open) ...[
            const SizedBox(height: FFDesign.spaceMd),
            FinalExerciseAnimationCard(
              key: ValueKey('anim-$name-${demo?.url ?? ''}'),
              exercise: widget.exercise,
              muscle: _s(widget.exercise['muscle']),
              equipment: _s(widget.exercise['equipment']),
              attached: attached,
            ),
            if (isYoutube) ...[
              const SizedBox(height: FFDesign.spaceMd),
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(color: FFColors.border),
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  ),
                  child: _youtubeId(demo!.url) != null
                      ? FinalEmbeddedYouTube(videoId: _youtubeId(demo.url)!)
                      : const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 24,
                          ),
                          child: Text(
                            'This YouTube link is not valid, so it cannot play in the app. Re-attach a youtube.com/watch, youtu.be or Shorts link.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Uploaded/linked demo video: muted looping in-app playback with
/// tap to play/pause (prototype ExerciseDemo). Local paths are this
/// device only until cloud storage lands.
class _DemoVideo extends StatefulWidget {
  const _DemoVideo({required this.url, required this.name});
  final String url;
  final String name;
  @override
  State<_DemoVideo> createState() => _DemoVideoState();
}

class _DemoVideoState extends State<_DemoVideo> {
  VideoPlayerController? _c;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    final u = widget.url;
    _c = u.startsWith('http')
        ? VideoPlayerController.networkUrl(Uri.parse(u))
        : VideoPlayerController.file(File(u));
    _c!
        .initialize()
        .then((_) {
          if (!mounted) return;
          _c!
            ..setLooping(true)
            ..setVolume(0)
            ..play();
          setState(() {});
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null || !c.value.isInitialized) {
      return Container(
        height: 150,
        width: double.infinity,
        color: Colors.black,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              LucideIcons.circlePlay,
              size: 44,
              color: FFColors.accent,
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              '${widget.name} preview video',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              _failed
                  ? 'Preview unavailable on this device (test build local file)'
                  : 'Loading preview…',
              style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
            ),
          ],
        ),
      );
    }
    return GestureDetector(
      onTap: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
      child: AspectRatio(
        aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
        child: Stack(
          alignment: Alignment.center,
          children: [
            VideoPlayer(c),
            if (!c.value.isPlaying)
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: FFColors.accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.play,
                  size: 26,
                  color: FFColors.onAccent,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget _setChips(Map<String, dynamic> e) {
  final sets = _exSets(e);
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i < sets.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: FFColors.accentSoft2,
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            ),
            child: Text(
              _setLabel(sets[i], i),
              style: const TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w700,
                color: FFColors.accent2,
              ),
            ),
          ),
      ],
    ),
  );
}

// ---- shared trainer widgets (THead / TSection / flat / chips) ----

class _THead extends StatelessWidget {
  const _THead({required this.title, this.sub, this.action});
  final String title;

  /// Kept for call-site compatibility; prototype headers are title-only.
  final String? sub;
  final Widget? action;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: FFDesign.headerActionSize),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: FFDesign.headerTitleSize,
              fontWeight: FontWeight.w800,
              height: 1.15,
              letterSpacing: -0.5,
            ),
          ),
        ),
        if (action != null) ...[const SizedBox(width: FFDesign.spaceMd), action!],
      ],
    ),
  );
}

class _TSection extends StatelessWidget {
  const _TSection({
    required this.title,
    this.actionLabel,
    this.onAction,
    required this.child,
  });
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: FFDesign.textSection,
                fontWeight: FontWeight.w700,
                height: 1.25,
                letterSpacing: -0.25,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            GestureDetector(
              onTap: onAction,
              child: Container(
                constraints:
                    const BoxConstraints(minHeight: FFDesign.minTapTarget),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: FFColors.accentSoft,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
                child: Text(
                  actionLabel!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: FFColors.accent2,
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: FFDesign.spaceMd),
      child,
    ],
  );
}

Widget _flatBox({required Widget child, EdgeInsets? padding}) => Container(
  width: double.infinity,
  padding: padding ?? const EdgeInsets.all(FFDesign.cardPadding),
  decoration: BoxDecoration(
    color: FFColors.surface,
    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
    border: Border.all(color: FFColors.border),
  ),
  child: child,
);

Widget _chip(
  String label,
  bool active,
  VoidCallback onTap, {
  double fontSize = FFDesign.textBody,
  double height = 44,
}) => FFPressDim(
  onTap: onTap,
  child: Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: active ? FFColors.accent : FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: Border.all(color: active ? FFColors.accent : FFColors.border),
    ),
    child: Center(
      widthFactor: 1,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          height: 1.2,
          color: active ? FFColors.onAccent : FFColors.muted,
        ),
      ),
    ),
  ),
);

Widget _fieldLabel(String label) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    label,
    style: const TextStyle(
      fontSize: FFDesign.textCaption,
      fontWeight: FontWeight.w800,
      color: FFColors.muted,
    ),
  ),
);

Widget _select({
  required String label,
  required String value,
  required List<({String value, String label})> options,
  required ValueChanged<String> onChanged,
}) {
  final safeValue = options.any((o) => o.value == value)
      ? value
      : options.first.value;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _fieldLabel(label),
      Container(
        height: FFDesign.fieldHeight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: FFColors.well,
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
          border: Border.all(color: FFColors.border),
        ),
        child: DropdownButton<String>(
          value: safeValue,
          isExpanded: true,
          isDense: true,
          alignment: Alignment.centerLeft,
          underline: const SizedBox.shrink(),
          dropdownColor: FFColors.surface,
          iconSize: FFDesign.iconMd,
          icon: const Icon(LucideIcons.chevronDown, color: FFColors.muted),
          style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w600, color: FFColors.text),
          items: options
              .map(
                (o) => DropdownMenuItem(
                  value: o.value,
                  child: Text(
                    o.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    ],
  );
}

Widget _dateField({
  required BuildContext context,
  required String label,
  required String value,
  required ValueChanged<String> onPick,
  bool futureOnly = false,
}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (label.isNotEmpty) _fieldLabel(label),
      GestureDetector(
        onTap: () async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            initialDate: value.length >= 10 ? parseKey(value) : now,
            firstDate: futureOnly
                ? DateTime(now.year, now.month, now.day)
                : DateTime(now.year - 2),
            lastDate: DateTime(now.year + 2),
          );
          if (picked != null) onPick(dateKey(picked));
        },
        child: Container(
          width: double.infinity,
          height: FFDesign.fieldHeight,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: FFColors.well,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Text(
            value.length >= 10 ? _fmtY(value) : 'Select date',
            maxLines: 1,
            textAlign: TextAlign.left,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w600, height: 1.2),
          ),
        ),
      ),
    ],
  );
}

/// Button standard: every trainer button is FFDesign.buttonHeight high,
/// same padding, same textBody text, pill shape. Stacked buttons are always
/// full-width (see [_fullWidth]); side-by-side pairs use Expanded so both
/// halves match exactly.
ButtonStyle _limeStyle() => FilledButton.styleFrom(
  minimumSize: const Size(0, FFDesign.buttonHeight),
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  overlayColor: ffPressOverlay(FFColors.onAccent),
  textStyle: const TextStyle(
    fontSize: FFDesign.buttonFontSize,
    fontWeight: FontWeight.w800,
    height: 1.25,
  ),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
);

ButtonStyle _ghostStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size(0, FFDesign.buttonHeight),
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  overlayColor: ffPressOverlay(FFColors.text),
  backgroundColor: FFColors.surface,
  foregroundColor: FFColors.text,
  side: const BorderSide(color: FFColors.border),
  textStyle: const TextStyle(
    fontSize: FFDesign.buttonFontSize,
    fontWeight: FontWeight.w800,
    height: 1.25,
  ),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
);

ButtonStyle _dangerStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size(0, FFDesign.buttonHeight),
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  overlayColor: ffPressOverlay(FFColors.danger),
  backgroundColor: FFColors.dangerBg.withValues(alpha: 0.4),
  foregroundColor: FFColors.danger,
  side: const BorderSide(color: FFColors.dangerBorder),
  textStyle: const TextStyle(
    fontSize: FFDesign.buttonFontSize,
    fontWeight: FontWeight.w800,
    height: 1.25,
  ),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FFDesign.radiusPill)),
);

/// Stacked action buttons always span the full card/screen width.
Widget _fullWidth(Widget child) =>
    SizedBox(width: double.infinity, child: child);

/// Inline text action: text-sm font-bold text-accent, py-1.
ButtonStyle _textActionStyle({Color color = FFColors.accent}) =>
    TextButton.styleFrom(
      minimumSize: Size.zero,
      padding: const EdgeInsets.symmetric(vertical: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: color,
      textStyle: const TextStyle(
        fontSize: FFDesign.textBody,
        fontWeight: FontWeight.w700,
        height: 1.3,
      ),
    );

/// Small status pill: rounded-full px-2.5 py-1 text-[11px] font-extrabold.
Widget _miniPill(String label, Color bg, Color fg, {bool border = false}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: border ? Border.all(color: FFColors.border) : null,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w800,
          height: 1.3,
          color: fg,
        ),
      ),
    );

/// Prototype TSeg: well track, p-1, gap-1, 44px, 14/800 labels.
Widget _tSeg({
  required List<({String id, String label})> options,
  required String value,
  required ValueChanged<String> onChange,
}) => Container(
  padding: const EdgeInsets.all(4),
  decoration: BoxDecoration(
    color: FFColors.well,
    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    border: Border.all(color: FFColors.border),
  ),
  child: Row(
    children: [
      for (var i = 0; i < options.length; i++) ...[
        if (i > 0) const SizedBox(width: FFDesign.spaceXs),
        Expanded(
          child: FFPressDim(
            onTap: () => onChange(options[i].id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: options[i].id == value
                    ? FFColors.accent
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              ),
              child: Text(
                options[i].label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  color: options[i].id == value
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

/// Prototype DotRow: lime check circles / numbered outline circles, gap-2.
Widget _dotRow(int total, int done, {double size = 22}) {
  if (total <= 0) return const SizedBox.shrink();
  final shown = total > 14 ? 14 : total;
  return Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (var i = 0; i < shown; i++)
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: i < done ? FFColors.accent : Colors.transparent,
            shape: BoxShape.circle,
            border: i < done
                ? null
                : Border.all(color: const Color(0xFF2C3D31), width: 2),
          ),
          child: i < done
              ? Icon(
                  LucideIcons.check,
                  size: (size * 0.55).roundToDouble(),
                  color: FFColors.onAccent,
                )
              : Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: size >= 32 ? FFDesign.textBody : FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: FFColors.muted,
                  ),
                ),
        ),
      if (total > 14)
        Text(
          '+${total - 14}',
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            color: FFColors.muted,
          ),
        ),
    ],
  );
}

/// Prototype MiniTile: radius18 p-3.5, label row, 24 value, 6px bar, line.
Widget _miniTile({
  required IconData icon,
  required String label,
  required String value,
  String? unit,
  required double pct,
  required String line,
  required VoidCallback onTap,
}) => GestureDetector(
  onTap: onTap,
  child: Container(
    padding: const EdgeInsets.all(FFDesign.cardPadding),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 16,
          child: Row(
            children: [
              Icon(icon, size: 14, color: FFColors.accent),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    letterSpacing: 0.96,
                    color: FFColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        SizedBox(
          height: 28,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    letterSpacing: -0.36,
                  ),
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: FFDesign.spaceSm),
                Text(
                  unit,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        ClipRRect(
          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
          child: Container(
            height: 6,
            color: FFColors.barTrack,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (pct / 100).clamp(0, 1).toDouble(),
              child: Container(color: FFColors.accent),
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          line,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w700,
            height: 1,
            color: FFColors.muted,
          ),
        ),
      ],
    ),
  ),
);

/// Prototype booking/client icon chip: well bg, px-2 py-0.5, 11/800.
Widget _iconChip(
  IconData? icon,
  String label, {
  Color? bg,
  Color? fg,
  bool compact = false,
}) => Container(
  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 2 : 6),
      decoration: BoxDecoration(
        color: bg ?? FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 11 : 12, color: fg ?? FFColors.accent),
            const SizedBox(width: FFDesign.spaceXs),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                height: compact ? 1.45 : 1.2,
                color: fg ?? FFColors.muted,
              ),
            ),
          ),
        ],
      ),
    );

/// Short date like prototype fmtDateShort: "Fri, 1 Jan".
String _fmtShort(String key) {
  if (key.length < 10) return key;
  final d = parseKey(key.substring(0, 10));
  return '${daysShort[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]}';
}

/// Details/summary toggle: text-xs font-extrabold text-accent, no chevron.
class _DetailsToggle extends StatefulWidget {
  const _DetailsToggle({
    required this.label,
    required this.children,
    this.asButton = false,
    this.hideLabel,
  });
  final String label;
  final List<Widget> children;

  /// Render as a full-width standard button (e.g. View meals) instead of
  /// a small text link.
  final bool asButton;
  final String? hideLabel;
  @override
  State<_DetailsToggle> createState() => _DetailsToggleState();
}

class _DetailsToggleState extends State<_DetailsToggle> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.asButton)
        _fullWidth(
          OutlinedButton.icon(
            onPressed: () => setState(() => _open = !_open),
            style: _ghostStyle(),
            icon: Icon(
              _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
              size: FFDesign.iconSm,
              color: FFColors.accent,
            ),
            label: Text(
              _open ? (widget.hideLabel ?? 'Hide') : widget.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
      else
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    height: 16 / 12,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceXs),
                Icon(
                  _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 13,
                  color: FFColors.accent,
                ),
              ],
            ),
          ),
        ),
      if (_open) ...widget.children,
    ],
  );
}

/// Dismiss keyboard on scroll drag / tap outside fields (alignment fix).
Widget _keyboardDismiss(Widget child) =>
    NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        if (n.direction != ScrollDirection.idle) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
        return false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: child,
      ),
    );

/// Builder page header: 20 w800 title + 40 close circle.
Widget _builderHeader(BuildContext context, String title) => Row(
  children: [
    Expanded(
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: FFDesign.textTitle,
          fontWeight: FontWeight.w800,
          height: 1.15,
          letterSpacing: -0.45,
        ),
      ),
    ),
    const SizedBox(width: FFDesign.spaceMd),
    GestureDetector(
      onTap: () => Navigator.maybePop(context),
      child: Container(
        width: FFDesign.headerActionSize,
        height: FFDesign.headerActionSize,
        decoration: BoxDecoration(
          color: FFColors.surface2,
          shape: BoxShape.circle,
          border: Border.all(color: FFColors.border),
        ),
        child: const Icon(LucideIcons.x, size: FFDesign.iconMd, color: FFColors.muted),
      ),
    ),
  ],
);

/// Shared field standard: fieldHeight, theme padding, centred text.
InputDecoration _inputDeco(String hint) => InputDecoration(
  hintText: hint,
  constraints: const BoxConstraints(minHeight: FFDesign.fieldHeight),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
);

Widget _coverBox(String? photo, {double height = 112}) {
  final p = photo?.trim() ?? '';
  return SizedBox(
    height: height,
    width: double.infinity,
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (p.isNotEmpty)
          ffStoredImage(p, height: height, fit: BoxFit.cover)
        else ...[
          Container(color: FFColors.well),
          Opacity(
            opacity: 0.55,
            child: Image.asset('assets/brand/gym.jpg', fit: BoxFit.cover),
          ),
        ],
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0xBF000000), Color(0x40000000), Color(0x00000000)],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Graphical meal dots: lime = ticked, track = pending. No words needed.
Widget _mealDots(int done, int total) => total <= 0
    ? const SizedBox.shrink()
    : Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: FFDesign.spaceXs),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: i < done ? FFColors.accent : FFColors.barTrack,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ],
      );

/// One-week strip: day initial, session count in a circle, today in lime.
Widget _weekStrip(List<({String label, int count, bool today})> days) => Row(
  children: [
    for (final d in days)
      Expanded(
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: d.today
                    ? FFColors.accent
                    : d.count > 0
                    ? FFColors.accentSoft2
                    : FFColors.well,
                shape: BoxShape.circle,
                border: Border.all(
                  color: d.today ? FFColors.accent : FFColors.border,
                ),
              ),
              child: Text(
                d.count > 0 ? '${d.count}' : '·',
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  color: d.today
                      ? FFColors.onAccent
                      : d.count > 0
                      ? FFColors.accent2
                      : FFColors.muted,
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              d.label,
              maxLines: 1,
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                color: d.today ? FFColors.accent : FFColors.muted,
              ),
            ),
          ],
        ),
      ),
  ],
);

/// Bottom numbers row for button cards: value over tiny label, divided.
Widget _numbersRow(List<({String value, String label})> items) => Row(
  children: [
    for (var i = 0; i < items.length; i++)
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: i > 0
              ? const BoxDecoration(
                  border: Border(left: BorderSide(color: FFColors.border)),
                )
              : null,
          child: Column(
            children: [
              Text(
                items[i].value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              Text(
                items[i].label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
  ],
);

Widget _iconCircle(IconData icon, {bool filled = false, double size = 40}) =>
    Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? FFColors.accent : FFColors.accentSoft2,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: size * 0.45,
        color: filled ? FFColors.onAccent : FFColors.accent,
      ),
    );

/// Compact enquiries entry — unenrolled chats stay separate from enrolled
/// clients; the full thread list lives in Chat · Enquiries.
Widget _enquiriesRow(FFStore store, VoidCallback onChat) {
  final enquiries = store
      .chatsFor(trainerSide: true)
      .where((c) => c['kind'] == 'enquiry')
      .toList();
  if (enquiries.isEmpty) return const SizedBox.shrink();
  final unread = enquiries.fold(0, (a, c) => a + ffChatUnread(store, c));
  return GestureDetector(
    onTap: onChat,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: FFColors.warning.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              LucideIcons.messageCircle,
              size: 17,
              color: FFColors.warningSoft,
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${enquiries.length} enquir${enquiries.length == 1 ? 'y' : 'ies'} waiting',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
                  ),
                ),
                Text(
                  'Reply in Messages${unread > 0 ? ' · $unread unread' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    height: 1.25,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(LucideIcons.chevronRight, size: 17, color: FFColors.muted),
        ],
      ),
    ),
  );
}

// ---- earnings (enrollments are test-mode payments, labelled) ----

({
  int monthGross,
  int gross,
  int commission,
  int net,
  int paidOut,
  int pending,
  int? commissionPct,
})
_earnings(FFStore store) {
  final month = todayKey().substring(0, 7);
  var gross = 0;
  var monthGross = 0;
  for (final e in store.trainerList('enrollments')) {
    final price = asInt(e['price']);
    gross += price;
    if (_s(e['date']).startsWith(month)) monthGross += price;
  }
  for (final b in store.trainerList('bookings')) {
    if (b['status'] == 'completed' &&
        b['paymentStatus'] == 'paid' &&
        b['includedInPackage'] != true) {
      final total = asInt(b['total'] ?? b['price']);
      gross += total;
      if (_s(b['date']).startsWith(month)) monthGross += total;
    }
  }
  final pctRaw = store.db['commissionPct'];
  // Prototype default platform commission is 15% until Admin configures it.
  final pct = pctRaw is num ? pctRaw.round() : 15;
  final commission = (gross * pct / 100).round();
  final paidOut = store
      .trainerList('payments')
      .where((p) => p['kindNote'] == 'payout')
      .fold(0, (a, p) => a + asInt(p['amount']));
  final net = gross - commission;
  return (
    monthGross: monthGross,
    gross: gross,
    commission: commission,
    net: net,
    paidOut: paidOut,
    pending: math.max(0, net - paidOut),
    commissionPct: pct,
  );
}

// ---- bookings ----

String _bSlot(Map<String, dynamic> b) => _s(b['slot'], _s(b['time']));

/// Normalise mode spellings written by the different booking flows
/// ('online' / 'offline' / 'At gym' / 'at gym').
String _bMode(Map<String, dynamic> b) {
  final raw = _s(b['mode'], _s(b['service'], 'offline')).toLowerCase();
  return raw.contains('gym') || raw.contains('offline') ? 'offline' : 'online';
}

String _bStatus(Map<String, dynamic> b) => _s(b['status'], 'confirmed');

/// Session kind label: purchased single vs daily range vs package session.
String _bKind(Map<String, dynamic> b) {
  final type = _s(b['type'], _s(b['sessionType'])).toLowerCase();
  if (type.contains('purchased')) return 'Purchased 1 session';
  if (type.contains('daily')) return 'Daily workout session';
  if (_s(b['rangeStart']).isNotEmpty && _s(b['rangeEnd']).isNotEmpty) {
    return 'Daily workout session';
  }
  if (b['includedInPackage'] == true) return 'Daily workout session';
  return 'Single session';
}

bool _bIsDaily(Map<String, dynamic> b) => _bKind(b) == 'Daily workout session';

/// Bookings tab grouping: needs_reply | upcoming | past.
String _bGroup(Map<String, dynamic> b) {
  final status = _bStatus(b);
  if (status == 'pending') return 'needs_reply';
  final date = _s(b['date'], todayKey());
  if (_activeBooking.contains(status) && date.compareTo(todayKey()) >= 0) {
    return 'upcoming';
  }
  return 'past';
}

/// Daily-range collapse key: one card per client + range + slot + mode.
/// Status is part of the key so a range that is part completed and part
/// upcoming collapses separately inside each tab group.
String _bRangeKey(Map<String, dynamic> b) => [
  _s(b['clientPhone']),
  _s(b['rangeStart'], _s(b['date'])),
  _s(b['rangeEnd'], _s(b['date'])),
  _bSlot(b),
  _bMode(b),
  _bStatus(b),
].join('|');

void _bookingTransition(
  FFStore store,
  Map<String, dynamic> b,
  String status,
  String note, {
  Map<String, dynamic>? patch,
}) {
  b['status'] = status;
  if (patch != null) b.addAll(patch);
  final history = b['history'];
  final entry = '$note · ${fmtDate(todayKey())}';
  if (history is List) {
    history.add(entry);
  } else {
    b['history'] = <dynamic>[entry];
  }
  _notifyClient(
    store,
    _s(b['clientPhone']),
    'Booking ${_bookingLabel[status] ?? status}',
    '${store.myName} · ${fmtDate(_s(b['date'], todayKey()))} · ${_bSlot(b)}',
    kind: 'booking',
  );
  store.save();
}

class _BookingCard extends StatefulWidget {
  const _BookingCard({required this.store, required this.booking});
  final FFStore store;
  final Map<String, dynamic> booking;
  @override
  State<_BookingCard> createState() => _BookingCardState();
}

class _BookingCardState extends State<_BookingCard> {
  final _note = TextEditingController();
  bool _showHistory = false;
  bool _moreOpen = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _call(String type, String name) {
    final chat = widget.store.ensureChat(
      _s(widget.booking['clientPhone']),
      'enrolled',
    );
    widget.store.save();
    showFFCallScreen(
      context,
      store: widget.store,
      chat: chat,
      callType: type,
      peerName: name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final b = widget.booking;
    final status = _bStatus(b);
    final phone = _s(b['clientPhone']);
    final name = _s(b['userName']).isNotEmpty
        ? _s(b['userName'])
        : _s(b['clientName']).isNotEmpty
        ? _s(b['clientName'])
        : _clientName(store, phone);
    final mode = _bMode(b);
    final included = b['includedInPackage'] == true;
    final total = asInt(b['total'] ?? b['price']);

    // One action row only: primary action + More. Every other action
    // keeps its exact logic inside the More sheet.
    final actions =
        <({String label, IconData? icon, bool primary, VoidCallback onTap})>[];
    void add(
      String label,
      VoidCallback onTap, {
      IconData? icon,
      bool primary = false,
    }) =>
        actions.add((label: label, icon: icon, primary: primary, onTap: onTap));

    if (status == 'pending') {
      add(
        'Accept',
        () => _bookingTransition(
          store,
          b,
          included || b['paymentStatus'] == 'paid'
              ? 'confirmed'
              : 'payment_pending',
          included || b['paymentStatus'] == 'paid'
              ? 'Accepted by ${store.myName} — included in paid package'
              : 'Accepted by ${store.myName} — payment pending',
        ),
        icon: LucideIcons.check,
        primary: true,
      );
      add(
        'Reject',
        () => _askConfirm(
          context,
          title: 'Reject this request?',
          body:
              '$name · ${_fmtShort(_s(b['date'], todayKey()))} · ${_bSlot(b)} will be told the request was rejected. This cannot be undone.',
          confirmLabel: 'Reject request',
          onConfirm: () => _bookingTransition(
            store,
            b,
            'rejected',
            'Rejected by ${store.myName}',
          ),
        ),
        icon: LucideIcons.x,
      );
    }
    if (mode == 'offline' &&
        (asDouble(b['gymLat']) != 0 ||
            _s(b['gymName']).isNotEmpty ||
            _s(b['gymAddress']).isNotEmpty)) {
      add('Directions', () async {
        final url = _mapsUrl(b);
        if (!await _openExternalLink(url)) {
          await Clipboard.setData(ClipboardData(text: url));
          if (context.mounted) {
            toast(
              context,
              'Directions link copied — open it in Maps for ${_s(b['gymName'], 'the gym')}.',
            );
          }
        }
      }, icon: LucideIcons.navigation);
    }
    if (mode == 'online' &&
        (status == 'confirmed' || status == 'in_progress')) {
      add(
        'Join video',
        () => _call('video', name),
        icon: LucideIcons.video,
        primary: true,
      );
      add('Call', () => _call('voice', name), icon: LucideIcons.phone);
    }
    if (status == 'confirmed') {
      if (_s(b['checkedInAt']).isEmpty) {
        add('Check in', () {
          final now = DateTime.now();
          final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
          _bookingTransition(
            store,
            b,
            'confirmed',
            'Trainer checked in at gym',
            patch: {
              'checkedInAt':
                  '$h:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'pm' : 'am'}',
            },
          );
        }, icon: LucideIcons.mapPin);
      }
      add(
        'Start session',
        () => _bookingTransition(store, b, 'in_progress', 'Session started'),
        icon: LucideIcons.play,
        primary: mode != 'online',
      );
    }
    if (status == 'in_progress') {
      add(
        'Mark complete',
        () => _bookingTransition(
          store,
          b,
          'completed',
          'Session marked complete by professional',
          patch: {
            'sessionNote': _note.text.trim().isEmpty
                ? _s(b['sessionNote'])
                : _note.text.trim(),
          },
        ),
        icon: LucideIcons.check,
        primary: mode != 'online',
      );
    }
    if (_activeBooking.contains(status)) {
      add(
        'User no-show',
        () => _askConfirm(
          context,
          title: 'Mark as no-show?',
          body:
              '$name will be marked as not attending the ${_fmtShort(_s(b['date'], todayKey()))} · ${_bSlot(b)} session. This cannot be undone.',
          confirmLabel: 'Mark no-show',
          onConfirm: () => _bookingTransition(
            store,
            b,
            'no_show',
            'User did not attend',
            patch: {'noShowBy': 'user'},
          ),
        ),
      );
      add('Cancel booking', () {
        final paid = b['paymentStatus'] == 'paid';
        _askConfirm(
          context,
          title: 'Cancel this booking?',
          body:
              '$name · ${_fmtShort(_s(b['date'], todayKey()))} · ${_bSlot(b)}.${paid ? ' This booking is paid, so cancelling starts a refund.' : ''} This cannot be undone.',
          confirmLabel: 'Cancel booking',
          onConfirm: () => _bookingTransition(
            store,
            b,
            paid ? 'refund_pending' : 'cancelled',
            paid
                ? 'Cancelled by trainer — refund pending'
                : 'Cancelled by trainer',
          ),
        );
      });
    }
    add(
      _showHistory ? 'Hide history' : 'History',
      () => setState(() => _showHistory = !_showHistory),
      icon: LucideIcons.history,
    );

    // Terminal states have no primary action: only the ellipsis
    // (History etc.) shows, as in the prototype.
    final primary = actions.where((a) => a.primary).firstOrNull;
    final rest = actions.where((a) => a != primary).toList();

    Widget actionButton(
      ({String label, IconData? icon, bool primary, VoidCallback onTap}) a, {
      bool inSheet = false,
    }) {
      final onTap = inSheet
          ? () {
              Navigator.pop(context);
              a.onTap();
            }
          : a.onTap;
      return a.primary && !inSheet
          ? FilledButton.icon(
              onPressed: onTap,
              style: _limeStyle(),
              icon: a.icon == null
                  ? const SizedBox.shrink()
                  : Icon(a.icon, size: 15),
              label: Text(a.label, maxLines: 1, softWrap: false),
            )
          : OutlinedButton.icon(
              onPressed: onTap,
              style: _ghostStyle(),
              icon: a.icon == null
                  ? const SizedBox.shrink()
                  : Icon(a.icon, size: 15, color: FFColors.accent),
              label: Text(a.label, maxLines: 1, softWrap: false),
            );
    }

    // Prototype trainer card: avatar40, name15, icon-chip row, status
    // pill; actions 44px/14px, More is a 44px ellipsis circle.
    final chips = <Widget>[
      _iconChip(
        LucideIcons.clock,
        '${_s(b['date']) == todayKey() ? 'Today' : _fmtShort(_s(b['date'], todayKey()))} · ${_bSlot(b)}',
        compact: true,
      ),
      _iconChip(
        mode == 'offline' ? LucideIcons.mapPin : LucideIcons.video,
        mode == 'offline' ? 'Gym' : 'Online',
        compact: true,
      ),
      _iconChip(
        _bIsDaily(b) ? LucideIcons.dumbbell : LucideIcons.badgeCheck,
        _bIsDaily(b) ? 'Daily workout' : 'Purchased 1 session',
        bg: _bIsDaily(b)
            ? FFColors.accentSoft2
            : FFColors.warning.withValues(alpha: 0.15),
        fg: _bIsDaily(b) ? FFColors.accent2 : FFColors.warningSoft,
      ),
      if ((_s(b['scheduleStartDate']).isNotEmpty ||
              _s(b['rangeStart']).isNotEmpty) &&
          (_s(b['scheduleEndDate']).isNotEmpty || _s(b['rangeEnd']).isNotEmpty))
        _iconChip(
          LucideIcons.calendarDays,
          '${_fmtShort(_s(b['scheduleStartDate'], _s(b['rangeStart'])))} → ${_fmtShort(_s(b['scheduleEndDate'], _s(b['rangeEnd'])))}',
          bg: FFColors.accentSoft,
          fg: FFColors.accent2,
          compact: true,
        ),
      if (!included && total > 0)
        _iconChip(
          LucideIcons.indianRupee,
          '${inr(total).replaceAll('₹', '')}${b['paymentStatus'] == 'paid' ? ' paid' : ''}',
          compact: true,
        ),
      if (_s(b['checkedInAt']).isNotEmpty)
        _iconChip(
          LucideIcons.check,
          'Checked in',
          bg: FFColors.accentSoft2,
          fg: FFColors.accent2,
          compact: true,
        ),
      if (b['autoAssigned'] == true)
        _iconChip(
          LucideIcons.badgeCheck,
          'Auto-assigned',
          bg: FFColors.warning.withValues(alpha: 0.15),
          fg: FFColors.warningSoft,
          compact: true,
        ),
      if (b['userSelectedSlot'] == true)
        _iconChip(
          LucideIcons.calendarCheck,
          'Selected by client',
          bg: FFColors.accentSoft,
          fg: FFColors.accent2,
          compact: true,
        ),
    ];

    ButtonStyle compact(ButtonStyle base) => base.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800, height: 1.2),
      ),
    );

    // Pending shows Accept + Reject inline (prototype); other states
    // show their primary action. The rest stays behind ellipsis More.
    final inline =
        <({String label, IconData? icon, bool primary, VoidCallback onTap})>[
          if (primary != null) primary,
          if (status == 'pending') ...rest.where((a) => a.label == 'Reject'),
          if (mode == 'online') ...rest.where((a) => a.label == 'Call'),
          if (mode == 'offline')
            ...rest.where((a) => a.label == 'Directions'),
        ];
    final moreActions = rest.where((a) => !inline.contains(a)).toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              FFPersonAvatar(
                name,
                photo: ffPhotoOf(_clientAccount(store, phone)),
                size: 40,
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              StatusPill(status),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              for (var i = 0; i < inline.length; i++) ...[
                if (i > 0) const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: inline[i].primary
                      ? FilledButton(
                          onPressed: inline[i].onTap,
                          style: compact(_limeStyle()),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (inline[i].icon != null) ...[
                                Icon(inline[i].icon, size: 15),
                                const SizedBox(width: FFDesign.spaceSm),
                              ],
                              Flexible(
                                child: Text(
                                  inline[i].label == 'Mark complete'
                                      ? 'Complete'
                                      : inline[i].label == 'Start session'
                                      ? 'Start'
                                      : inline[i].label == 'Call'
                                      ? ''
                                      : inline[i].label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        )
                      : OutlinedButton(
                          onPressed: inline[i].onTap,
                          style: compact(
                            inline[i].label == 'Reject'
                                ? _dangerStyle()
                                : _ghostStyle(),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (inline[i].icon != null) ...[
                                Icon(
                                  inline[i].icon,
                                  size: 15,
                                  color: FFColors.accent,
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                              ],
                              Flexible(
                                child: Text(
                                  inline[i].label == 'Call'
                                      ? ''
                                      : inline[i].label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
              if (status == 'completed' && asDouble(b['rating']) > 0) ...[
                const SizedBox(width: FFDesign.spaceSm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.accentSoft,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.star,
                        size: 14,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Text(
                        'Rated ${_fmt1(asDouble(b['rating']))}/5',
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (moreActions.isNotEmpty) ...[
                const SizedBox(width: FFDesign.spaceSm),
                GestureDetector(
                  onTap: () => setState(() => _moreOpen = !_moreOpen),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: FFColors.border),
                    ),
                    child: const Icon(
                      LucideIcons.ellipsis,
                      size: 17,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (status == 'in_progress') ...[
            const SizedBox(height: FFDesign.spaceSm),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: _note,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w600,
                color: FFColors.text,
              ),
              decoration: const InputDecoration(
                isDense: true,
                constraints: BoxConstraints(minHeight: 52),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                hintText: 'Session notes (saved on completion)',
              ),
            ),
          ],
          if (_moreOpen && _s(b['sessionNote']).isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceSm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    LucideIcons.fileText,
                    size: 13,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    _s(b['sessionNote']),
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      height: 1.375,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_moreOpen && moreActions.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final a in moreActions) actionButton(a)]),
          ],
          if (_showHistory) ...[
            const SizedBox(height: FFDesign.spaceSm),
            const Divider(height: 1),
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              'Ref ${_s(b['ref'], '—')}${included
                  ? ' · Included in ${_s(b['packageTitle'], 'package')}'
                  : total > 0
                  ? ' · ${inr(total)}${b['paymentStatus'] == 'paid' ? ' · paid' : ''}'
                  : ''}${_s(b['gymName']).isNotEmpty ? ' · ${_s(b['gymName'])}' : ''}${_s(b['gymAddress']).isNotEmpty ? ' · ${_s(b['gymAddress'])}' : ''}${_s(b['checkedInAt']).isNotEmpty ? ' · checked in ${_s(b['checkedInAt'])}' : ''}${_s(b['noShowBy']).isNotEmpty ? ' · no-show: ${_s(b['noShowBy'])}' : ''}',
              style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
            ),
            for (final h in _strList(b['history']))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '• $h',
                  style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Collapsed daily range: many daily-session records for one client/range
/// show as one card; expanding lists each day with its own actions.
class _DailyRangeCard extends StatefulWidget {
  const _DailyRangeCard({required this.store, required this.bookings});
  final FFStore store;
  final List<Map<String, dynamic>> bookings;
  @override
  State<_DailyRangeCard> createState() => _DailyRangeCardState();
}

class _DailyRangeCardState extends State<_DailyRangeCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final list = [...widget.bookings]
      ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));
    final first = list.first;
    final phone = _s(first['clientPhone']);
    final name = _s(first['userName']).isNotEmpty
        ? _s(first['userName'])
        : _s(first['clientName']).isNotEmpty
        ? _s(first['clientName'])
        : _clientName(store, phone);
    final rangeStart = _s(
      first['scheduleStartDate'],
      _s(first['rangeStart'], _s(first['date'])),
    );
    final rangeEnd = _s(
      first['scheduleEndDate'],
      _s(first['rangeEnd'], _s(list.last['date'])),
    );
    final next = list.where((b) => _s(b['date']).compareTo(todayKey()) >= 0);
    return FFCard(
      flat: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FFPersonAvatar(
                name,
                photo: ffPhotoOf(_clientAccount(store, phone)),
                size: 40,
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${fmtDate(rangeStart)} to ${fmtDate(rangeEnd)} · ${_bSlot(first)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        color: FFColors.muted,
                      ),
                    ),
                    Text(
                      'Daily · ${list.length} sessions'
                      '${next.isNotEmpty ? ' · next ${fmtDate(_s(next.first['date']))}' : ''}'
                      ' · ${_bMode(first) == 'offline' ? 'Offline' : 'Online'}',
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
              const SizedBox(width: FFDesign.spaceSm),
              StatusPill(_bStatus(first)),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            OutlinedButton.icon(
              onPressed: () => setState(() => _open = !_open),
              style: _ghostStyle(),
              icon: Icon(
                _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: FFDesign.iconSm,
                color: FFColors.accent,
              ),
              label: Text(
                _open ? 'Hide days' : 'Show ${list.length} days',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
          if (_open)
            for (final b in list) ...[
              const SizedBox(height: FFDesign.spaceMd),
              _BookingCard(store: store, booking: b),
            ],
        ],
      ),
    );
  }
}

List<String> _trainerSlots(FFStore store) {
  final slots = _strList(store.me?['slots']);
  return slots.isEmpty ? _slots : slots;
}

/// Schedule a session — the one unified prototype ScheduleSessionSheet,
/// used from Home, Bookings and inside a client (preset client).
/// Client picker, session type (daily workout range / purchased
/// 1 session), daily start→end range with bookable-day preview, custom
/// time, mode, note and every guard the prototype has.
void _scheduleSheet(
  BuildContext context,
  FFStore store, {
  String? clientPhone,
}) {
  final clients = store.enrolledClients;
  String packageOf(String phone) {
    final e = _latestEnrollment(store, phone);
    return '${_s(e?['packageKey'])} ${_s(e?['package'])} ${_s(e?['planTitle'])}'
        .toLowerCase();
  }

  var phone =
      clientPhone ?? (clients.isEmpty ? '' : '${clients.first['phone']}');
  var date = _addDays(todayKey(), 1);
  var startDate = _addDays(todayKey(), 1);
  var endDate = _addDays(todayKey(), 30);
  var slot = '';
  var customTime = '';
  var service = 'online';
  var sessionType =
      packageOf(phone).contains('1-session') ||
          packageOf(phone).contains('1 session')
      ? 'purchased-1-session'
      : 'daily-workout';
  var error = '';
  var busy = false;
  final note = TextEditingController();

  showFFSheet(
    context,
    title: 'Schedule session',
    child: StatefulBuilder(
      builder: (context, setLocal) {
        if (clients.isEmpty) {
          return const EmptyState(
            icon: LucideIcons.users,
            title: 'No clients yet',
            body: 'Clients appear here after enrolling in your package. Then you can schedule sessions with them.',
          );
        }
        final name = _clientName(store, phone);
        final acc = _clientAccount(store, phone);
        final enrollment = _latestEnrollment(store, phone);
        final isDaily = sessionType == 'daily-workout';
        final periodDays = endDate.compareTo(startDate) >= 0
            ? _daysBetween(startDate, endDate) + 1
            : 0;
        final workDays = _strList(
          store.me?['workingDays'] ?? store.me?['availabilityDays'],
        );
        final blocked = _strList(store.me?['blockedDates']).toSet();
        bool isRest(String iso) =>
            workDays.isNotEmpty &&
            !workDays.contains(daysShort[parseKey(iso).weekday - 1]);
        final bookings = store.trainerList('bookings');
        final clashDates = bookings
            .where(
              (b) =>
                  _activeBooking.contains(_bStatus(b)) &&
                  _bSlot(b) == slot &&
                  _s(b['clientPhone']) == phone,
            )
            .map((b) => _s(b['date']))
            .toSet();
        final trainerClash = bookings
            .where(
              (b) => _activeBooking.contains(_bStatus(b)) && _bSlot(b) == slot,
            )
            .map((b) => _s(b['date']))
            .toSet();
        final nowMinutes = DateTime.now().hour * 60 + DateTime.now().minute;
        final dailyDays = <String>[];
        var skipped = 0;
        if (isDaily && slot.isNotEmpty && periodDays > 0 && periodDays <= 366) {
          for (var i = 0; i < periodDays; i++) {
            final d = _addDays(startDate, i);
            if (isRest(d) ||
                blocked.contains(d) ||
                clashDates.contains(d) ||
                trainerClash.contains(d) ||
                (d == todayKey() && _slotMinutes(slot) <= nowMinutes)) {
              skipped++;
            } else {
              dailyDays.add(d);
            }
          }
        }
        final taken = bookings
            .where(
              (b) =>
                  _s(b['date']) == date && _activeBooking.contains(_bStatus(b)),
            )
            .map(_bSlot)
            .toSet();
        Map<String, dynamic>? autoOne;
        for (final b in bookings) {
          if (_s(b['clientPhone']) == phone &&
              (b['autoAssigned'] == true ||
                  b['userSelectedSlot'] == true ||
                  _s(b['sessionType']) == 'purchased-1-session') &&
              _activeBooking.contains(_bStatus(b)) &&
              _s(b['date']).compareTo(todayKey()) >= 0) {
            autoOne = b;
            break;
          }
        }
        final autoOneHow = autoOne?['userSelectedSlot'] == true
            ? 'booked for their selected'
            : 'already auto-assigned for';

        void submit() {
          String? err;
          if (phone.isEmpty) {
            err = 'Select a client first. Clients appear here after enrolling in your package.';
          } else if (slot.isEmpty) {
            err = 'Select a time for the session.';
          } else if (isDaily) {
            if (startDate.compareTo(todayKey()) < 0) {
              err = "Start date can't be in the past — select today or a future date.";
            } else if (endDate.compareTo(startDate) < 0) {
              err = 'End date cannot be before the start date — pick an end date on or after the start date.';
            } else if (periodDays > 366) {
              err = 'Daily sessions can be scheduled for up to 366 days at a time — shorten the date range.';
            } else if (dailyDays.isEmpty) {
              err =
                  'No session can be scheduled at $slot between ${fmtDate(startDate)} and ${fmtDate(endDate)} — every day is a rest/blocked day or that time is already booked. Pick another time or date range.';
            }
          } else if (autoOne != null) {
            err =
                "$name's purchased 1 session is $autoOneHow ${fmtDate(_s(autoOne['date']))} · ${_bSlot(autoOne)}. Cancel it in Bookings first if you want to schedule a different date/time yourself.";
          } else if (date.compareTo(todayKey()) < 0) {
            err = 'Select today or a future date.';
          } else if (date == todayKey() && _slotMinutes(slot) <= nowMinutes) {
            err = 'That time has already passed today — pick a later time.';
          } else if (taken.contains(slot)) {
            err = 'That time is already booked — choose another time.';
          } else if (blocked.contains(date) || isRest(date)) {
            err =
                '${fmtDate(date)} is your rest/blocked day — choose another date.';
          }
          if (err != null) {
            setLocal(() => error = err!);
            return;
          }
          setLocal(() => busy = true);
          final days = isDaily ? dailyDays : [date];
          final groupId = isDaily
              ? 'FFD-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}'
              : '';
          final typeLabel = isDaily
              ? 'Daily workout session'
              : 'Purchased 1 session';
          for (final d in days) {
            store.addTo('bookings', <String, dynamic>{
              'ref':
                  'FFB-${DateTime.now().microsecondsSinceEpoch.toRadixString(36).toUpperCase()}',
              'clientPhone': phone,
              'userName': name,
              'trainerPhone': store.phone,
              'trainerName': store.myName,
              'proName': store.myName,
              'proType': 'trainer',
              'mode': service,
              'service': service,
              'date': d,
              'time': slot,
              'slot': slot,
              'sessions': 1,
              'amount': 0,
              'travelFee': 0,
              'discount': 0,
              'total': 0,
              'includedInPackage': true,
              'packageTitle': _s(
                enrollment?['planTitle'],
                _s(enrollment?['package'], 'Coaching package'),
              ),
              'status': 'confirmed',
              'paymentStatus': 'paid',
              'scheduledByTrainer': true,
              'sessionType': sessionType,
              'sessionNote': note.text.trim(),
              if (isDaily) ...{
                'scheduleStartDate': startDate,
                'scheduleEndDate': endDate,
                'scheduleGroupId': groupId,
                'rangeStart': startDate,
                'rangeEnd': endDate,
              },
              if (service == 'offline') ...{
                'gymName': _s(acc?['gymName']),
                'gymAddress': _s(acc?['gymAddress']),
                'gymLat': acc?['gymLat'],
                'gymLng': acc?['gymLng'],
              },
              'history': <dynamic>[
                isDaily
                    ? '$typeLabel scheduled by ${store.myName} for $name · daily $startDate → $endDate · $d $slot ($service)'
                    : '$typeLabel scheduled by ${store.myName} for $name · $d $slot ($service)',
              ],
            });
          }
          final when = isDaily
              ? 'Daily · ${fmtDate(startDate)} → ${fmtDate(endDate)} · $slot · ${service == 'offline' ? _s(acc?['gymName'], 'At gym') : 'Online'} · ${days.length} session${days.length == 1 ? '' : 's'}'
              : '${fmtDate(date)} · $slot · ${service == 'offline' ? _s(acc?['gymName'], 'At gym') : 'Online'}';
          _notifyClient(
            store,
            phone,
            '$typeLabel scheduled',
            '$when${note.text.trim().isNotEmpty ? ' · ${note.text.trim()}' : ''}',
            kind: 'booking',
          );
          store.save();
          Navigator.pop(context);
          toast(
            context,
            isDaily
                ? 'Daily workout sessions scheduled for $name · ${fmtDate(startDate)} → ${fmtDate(endDate)} · $slot (${service == 'offline' ? 'at gym' : 'online'}) · ${days.length} session${days.length == 1 ? '' : 's'}${skipped > 0 ? ' · $skipped day${skipped == 1 ? '' : 's'} skipped (rest/blocked or already booked)' : ''}.'
                : '$typeLabel scheduled for $name · ${fmtDate(date)} · $slot (${service == 'offline' ? 'at gym' : 'online'}).',
          );
        }

        Widget typeCard(
          String id,
          String label,
          String sub,
          IconData icon,
        ) => Expanded(
          child: GestureDetector(
            onTap: () => setLocal(() {
              sessionType = id;
              error = '';
            }),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: sessionType == id ? FFColors.accentSoft : FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                border: Border.all(
                  color: sessionType == id ? FFColors.accent : FFColors.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 14, color: FFColors.accent),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceXs),
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                      color: FFColors.muted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _fieldLabel('Client'),
            Container(
              constraints: const BoxConstraints(maxHeight: 176),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (var i = 0; i < clients.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setLocal(() {
                        phone = '${clients[i]['phone']}';
                        sessionType =
                            packageOf(phone).contains('1-session') ||
                                packageOf(phone).contains('1 session')
                            ? 'purchased-1-session'
                            : 'daily-workout';
                        error = '';
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            FFPersonAvatar(
                              '${clients[i]['name']}',
                              photo: ffPhotoOf(
                                _clientAccount(store, '${clients[i]['phone']}'),
                              ),
                              size: 36,
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(
                              child: Text(
                                '${clients[i]['name']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (phone == '${clients[i]['phone']}')
                              const Icon(
                                LucideIcons.check,
                                size: 18,
                                color: FFColors.accent,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _fieldLabel('Session type'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                typeCard(
                  'daily-workout',
                  'Daily workout session',
                  'Regular training with your customer',
                  LucideIcons.dumbbell,
                ),
                const SizedBox(width: FFDesign.spaceSm),
                typeCard(
                  'purchased-1-session',
                  'Purchased 1 session',
                  'Client bought a single session',
                  LucideIcons.badgeCheck,
                ),
              ],
            ),
            if (!isDaily && autoOne != null) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FFColors.warningBg,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(
                    color: FFColors.warning.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  "$name's purchased 1 session is $autoOneHow ${fmtDate(_s(autoOne['date']))} · ${_bSlot(autoOne)} (${_bMode(autoOne) == 'offline' ? 'at gym' : 'online'}). Confirm it in Bookings — or cancel it there and schedule a different date/time here.",
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                    color: FFColors.warningPale,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            if (isDaily)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FFColors.well,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _dateField(
                            context: context,
                            label: 'Start date',
                            value: startDate,
                            futureOnly: true,
                            onPick: (v) => setLocal(() {
                              startDate = v;
                              error = '';
                              if (endDate.compareTo(v) < 0) {
                                endDate = _addDays(
                                  v,
                                  periodDays > 0 ? periodDays - 1 : 29,
                                );
                              }
                            }),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: _dateField(
                            context: context,
                            label: 'End date',
                            value: endDate,
                            futureOnly: true,
                            onPick: (v) => setLocal(() {
                              endDate = v;
                              error = '';
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      children: [
                        for (final d in [7, 14, 30, 60, 90]) ...[
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setLocal(() {
                                final st = startDate.compareTo(todayKey()) >= 0
                                    ? startDate
                                    : _addDays(todayKey(), 1);
                                startDate = st;
                                endDate = _addDays(st, d - 1);
                                error = '';
                              }),
                              child: Container(
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: periodDays == d
                                      ? FFColors.accentSoft2
                                      : FFColors.surface,
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                  border: Border.all(
                                    color: periodDays == d
                                        ? FFColors.accent
                                        : FFColors.border,
                                  ),
                                ),
                                child: Text(
                                  '$d days',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: periodDays == d
                                        ? FFColors.accent2
                                        : FFColors.muted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (d != 90) const SizedBox(width: FFDesign.spaceSm),
                        ],
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    if (periodDays > 0)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${fmtDate(startDate)} → ${fmtDate(endDate)}  ',
                              style: const TextStyle(
                                color: FFColors.accent2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            TextSpan(
                              text:
                                  '$periodDays day${periodDays == 1 ? '' : 's'}${slot.isNotEmpty ? ' · ${dailyDays.length} session${dailyDays.length == 1 ? '' : 's'}${skipped > 0 ? ' · $skipped skipped (rest/blocked or already booked)' : ''}' : ' · pick a time below'}',
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                          height: 1.5,
                        ),
                      )
                    else
                      const Text(
                        'Pick a start date and an end date on or after it.',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                          color: FFColors.warningSoft,
                        ),
                      ),
                  ],
                ),
              )
            else
              _dateField(
                context: context,
                label: 'Date',
                value: date,
                futureOnly: true,
                onPick: (v) => setLocal(() {
                  date = v;
                  error = '';
                }),
              ),
            const SizedBox(height: FFDesign.spaceMd),
            _fieldLabel('Time'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final x in _trainerSlots(store))
                  GestureDetector(
                    onTap: (!isDaily && taken.contains(x))
                        ? null
                        : () => setLocal(() {
                            slot = x;
                            customTime = '';
                            error = '';
                          }),
                    child: Opacity(
                      opacity: (!isDaily && taken.contains(x)) ? 0.35 : 1,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: slot == x
                              ? FFColors.accentSoft2
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          border: Border.all(
                            color: slot == x
                                ? FFColors.accent
                                : FFColors.border,
                          ),
                        ),
                        child: Text(
                          x,
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            color: slot == x
                                ? FFColors.accent2
                                : FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                const Text(
                  'Or any time',
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.now(),
                      );
                      if (t == null) return;
                      setLocal(() {
                        customTime = _slotLabel(t);
                        slot = customTime;
                        error = '';
                      });
                    },
                    style: _ghostStyle(),
                    icon: const Icon(LucideIcons.clock, size: 15),
                    label: Text(
                      customTime.isEmpty ? 'Custom time' : customTime,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _fieldLabel('Mode'),
            TSeg(
              options: const [
                (id: 'online', label: 'Online'),
                (id: 'offline', label: 'At gym'),
              ],
              value: service,
              onChange: (v) => setLocal(() => service = v),
            ),
            if (service == 'offline') ...[
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                _s(acc?['gymName']).isNotEmpty
                    ? _s(acc?['gymName'])
                    : "Client's gym will be confirmed in chat.",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w600,
                  color: FFColors.muted,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: note,
              label: 'Note (optional)',
              hint: 'e.g. Leg day — squat form check',
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                error,
                style: const TextStyle(
                  color: FFColors.danger,
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            _fullWidth(
              FilledButton.icon(
                onPressed: busy ? null : submit,
                style: _limeStyle(),
                icon: const Icon(LucideIcons.calendarCheck, size: 15),
                label: Text(
                  busy
                      ? 'Scheduling…'
                      : isDaily
                      ? 'Schedule sessions'
                      : 'Schedule session',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              '$name gets a notification and the session${isDaily ? 's appear' : ' appears'} in both bookings.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w600,
                color: FFColors.muted,
              ),
            ),
          ],
        );
      },
    ),
  );
}

// ---------------------------------------------------------------- shell

/// Floating top actions on the title line (prototype shell): chat /
/// notifications / account, 44px circles, gap-1.5, lime badges.
Widget _topActions(FFStore store, VoidCallback onChat) => TopActions(
  store: store,
  onChat: onChat,
  chatBadge: ffTotalChatUnread(store),
  notifBadge: ffUnreadNotifications(store),
);

// ---------------------------------------------------------------- approval gate

/// Prototype TrainerApprovalGate: a trainer who is not Admin-approved
/// yet is not live — this screen is their whole Trainer App until
/// approval. Application summary + 7-item checklist, edit application,
/// profile/cover photos, schedule, mandatory KYC & bank, locked list,
/// check approval status, resubmit (rejected), support and log out.
/// Stateful host so the approval gate's Edit application page can
/// switch profile segments (Details/Schedule/KYC…) itself.
class _GateEditPage extends StatefulWidget {
  const _GateEditPage({required this.store, required this.onChat});
  final FFStore store;
  final VoidCallback onChat;
  @override
  State<_GateEditPage> createState() => _GateEditPageState();
}

class _GateEditPageState extends State<_GateEditPage> {
  String _seg = 'profile';
  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: FFBackground(
      child: SafeArea(
        bottom: false,
        child: _TrainerProfile(
          store: widget.store,
          onChat: widget.onChat,
          seg: _seg,
          onSeg: (seg) => setState(() => _seg = seg),
        ),
      ),
    ),
  );
}

class _TrainerApprovalGate extends StatefulWidget {
  const _TrainerApprovalGate({required this.store, required this.onChat});
  final FFStore store;
  final VoidCallback onChat;
  @override
  State<_TrainerApprovalGate> createState() => _TrainerApprovalGateState();
}

class _TrainerApprovalGateState extends State<_TrainerApprovalGate> {
  String _busy = '';

  FFStore get store => widget.store;
  Map<String, dynamic> get _me => store.me ?? <String, dynamic>{};

  void _persist(Map<String, dynamic> patch) {
    final account = store.account(store.phone ?? '', 'trainer');
    if (account != null) account.addAll(patch);
    store.save();
    if (mounted) setState(() {});
  }

  Future<void> _pickPhoto(String key, ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null || !mounted) return;
    final cropped = await showFFPhotoCrop(
      context,
      path: picked.path,
      aspect: key == 'coverPath' ? 3 : 1,
      title: key == 'coverPath' ? 'Crop cover photo' : 'Crop profile photo',
    );
    if (cropped == null || !mounted) return;
    _persist({
      key: cropped,
      if (key == 'photoPath') 'photoUrl': cropped,
      if (key == 'coverPath') 'coverUrl': cropped,
    });
    toast(
      context,
      key == 'photoPath'
          ? 'Profile picture saved for your application.'
          : 'Cover photo saved for your application.',
    );
  }

  Future<void> _checkStatus() async {
    setState(() => _busy = 'check');
    await store.load();
    if (!mounted) return;
    setState(() => _busy = '');
    final status = _approvalStatus(_me);
    toast(
      context,
      status == 'rejected'
          ? 'Checked — your application still needs an update and resubmission for Admin approval.'
          : status == 'suspended'
          ? 'Checked — your trainer account is still suspended. Contact support for help.'
          : status == 'approved'
          ? 'Checked — you are approved and live in Get a Coach.'
          : 'Checked — your application is still waiting for Admin approval. We will let you know as soon as you are approved.',
    );
  }

  Future<void> _resubmit() async {
    setState(() => _busy = 'resubmit');
    _persist({
      'approvalStatus': 'pending',
      'resubmittedAt': todayKey(),
      'appliedAt': _s(_me['appliedAt'], todayKey()),
    });
    if (!mounted) return;
    setState(() => _busy = '');
    toast(
      context,
      'Application resubmitted — Admin will review it again. You go live only after Admin approves you.',
    );
  }

  Widget _photos() {
    final me = _me;
    final hasPhoto = ffPhotoOf(me) != null;
    final hasCover = _s(me['coverUrl'], _s(me['coverPath'])).isNotEmpty;
    Widget action(String label, VoidCallback onTap) => OutlinedButton(
      onPressed: onTap,
      style: _ghostStyle(),
      child: Text(label, maxLines: 1, softWrap: false),
    );
    return _flatBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FFPersonAvatar(
                _s(me['name'], store.myName),
                photo: ffPhotoOf(me),
                size: 48,
                ring: true,
              ),
              const SizedBox(width: FFDesign.spaceMd),
              const Expanded(
                child: Text(
                  'Users see these on your coach card and profile in Get a Coach once Admin approves you.',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              action(
                hasPhoto ? 'Change profile photo' : 'Add profile photo',
                () => _pickPhoto('photoPath', ImageSource.gallery),
              ),
              action(
                'Camera',
                () => _pickPhoto('photoPath', ImageSource.camera),
              ),
              if (hasPhoto)
                action('Remove photo', () {
                  _persist({'photoPath': '', 'photoUrl': ''});
                  toast(context, 'Profile picture removed.');
                }),
              action(
                hasCover ? 'Change cover photo' : 'Add cover photo',
                () => _pickPhoto('coverPath', ImageSource.gallery),
              ),
              if (hasCover)
                action('Remove cover', () {
                  _persist({'coverPath': '', 'coverUrl': ''});
                  toast(context, 'Cover photo removed.');
                }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _schedule() {
    final me = _me;
    final days = _strList(me['workingDays'] ?? me['availabilityDays']);
    final slots = _strList(me['slots']);
    final blocked = _strList(me['blockedDates']);
    return _flatBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Working days, slots & blocked dates. Tap to change — saves instantly.',
            style: TextStyle(
              fontSize: FFDesign.textBody,
              color: FFColors.muted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fieldLabel('Working days'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in daysShort)
                _chip(d, days.contains(d), () {
                  final next = days.contains(d)
                      ? days.where((x) => x != d).toList()
                      : [...days, d];
                  _persist({'workingDays': next, 'availabilityDays': next});
                  toast(context, 'Working days updated.');
                }),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fieldLabel(
            'Daily slots · session duration ${asInt(me['sessionMinutes'] ?? me['sessionDurationMin'], 60)} min',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s
                  in {..._slots, ...slots}.toList()..sort(
                    (a, b) => _slotMinutes(a).compareTo(_slotMinutes(b)),
                  ))
                _chip(s, slots.contains(s), () {
                  final next =
                      slots.contains(s)
                            ? slots.where((x) => x != s).toList()
                            : [...slots, s]
                        ..sort(
                          (a, b) => _slotMinutes(a).compareTo(_slotMinutes(b)),
                        );
                  _persist({'slots': next});
                  toast(
                    context,
                    next.length > slots.length
                        ? 'Slot added to your application — clients can book $s after Admin approves you.'
                        : 'Availability updated.',
                  );
                }),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            OutlinedButton.icon(
              onPressed: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: const TimeOfDay(hour: 9, minute: 30),
                );
                if (t == null || !mounted) return;
                final label = _slotLabel(t);
                if (slots.contains(label)) {
                  toast(context, '$label is already one of your daily slots.');
                  return;
                }
                final next = [...slots, label]
                  ..sort((a, b) => _slotMinutes(a).compareTo(_slotMinutes(b)));
                _persist({'slots': next});
                toast(
                  context,
                  'Slot added to your application — clients can book $label after Admin approves you.',
                );
              },
              style: _ghostStyle(),
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Add slot', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          const Text(
            'Need another time? Pick it and tap Add slot — keep adding as many daily slots as you need. Tap a slot to remove it.',
            style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted, height: 1.45),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: _dateField(
                  context: context,
                  label: '',
                  value: todayKey(),
                  futureOnly: true,
                  onPick: (v) {
                    if (!blocked.contains(v)) {
                      _persist({
                        'blockedDates': [...blocked, v],
                      });
                    }
                    toast(context, 'Blocked ${fmtDate(v)}.');
                  },
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              const Text(
                'Block date',
                style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (blocked.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceSm),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text:
                        'Blocked: ${blocked.map((d) => fmtDate(d)).join(', ')}  ',
                  ),
                  WidgetSpan(
                    child: GestureDetector(
                      onTap: () {
                        _persist({'blockedDates': <String>[]});
                        toast(context, 'Blocked dates cleared.');
                      },
                      child: const Text(
                        'Clear',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                          color: FFColors.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final status = _approvalStatus(me);
    final rejected = status == 'rejected';
    final suspended = status == 'suspended';
    final title = rejected
        ? 'Application not approved'
        : suspended
        ? 'Trainer account suspended'
        : 'Waiting for Admin approval';
    final body = rejected
        ? 'Admin did not approve your trainer application yet. Update your application below and resubmit it — you go live and your trainer activities unlock only after Admin approves you.'
        : suspended
        ? 'Admin suspended your trainer account, so you are not live in Get a Coach and trainer activities are locked. Contact support for help.'
        : 'Your trainer application is with Admin for review. KYC verification is mandatory before approval — complete KYC & bank details below. You are not live yet: clients cannot see you in Get a Coach, and bookings, plans, chat and earnings unlock only after Admin verifies your KYC and approves you.';
    final modes = _strList(me['modes']);
    final days = _strList(me['workingDays'] ?? me['availabilityDays']);
    final slots = _strList(me['slots']);
    final kyc = _kycStatus(me);
    final experience = asInt(me['experienceYears'] ?? me['experience']);
    final checks = <({String label, bool done, String hint})>[
      (
        label: 'Coach profile',
        done: _s(me['name']).isNotEmpty && _s(me['specialty']).isNotEmpty,
        hint: _s(me['specialty']).isNotEmpty
            ? '${_s(me['specialty'])}${experience > 0 ? ' · $experience yrs experience' : ''}'
            : 'Add your name and specialization',
      ),
      (
        label: 'Qualifications & certifications',
        done:
            _s(me['qualifications']).isNotEmpty ||
            _s(me['certifications']).isNotEmpty,
        hint: _s(
          me['qualifications'],
          _s(me['certifications'], 'Admin checks these before approving'),
        ),
      ),
      (
        label: 'Certification document',
        done:
            _s(me['documentUrl'], _s(me['documentPath'])).isNotEmpty ||
            mapList(me['kycDocs']).any((d) => _s(d['kind']) == 'certificate'),
        hint: _s(me['documentUrl'], _s(me['documentPath'])).isNotEmpty
            ? _s(me['documentName'], 'Document attached')
            : 'Attach it in Edit application',
      ),
      (
        label: 'Profile & cover photos',
        done: ffPhotoOf(me) != null,
        hint: ffPhotoOf(me) != null
            ? 'Users will see you on your coach card'
            : 'Add a photo so users trust your profile',
      ),
      (
        label: 'Coaching modes & area',
        done:
            modes.isNotEmpty &&
            (_s(me['area'], _s(me['serviceArea'])).isNotEmpty ||
                _s(me['city']).isNotEmpty),
        hint:
            [
              modes
                  .map(
                    (m) => m.toLowerCase().contains('online')
                        ? 'Online'
                        : 'Offline',
                  )
                  .join(' + '),
              [
                _s(me['area'], _s(me['serviceArea'])),
                _s(me['city']),
              ].where((x) => x.isNotEmpty).join(', '),
            ].where((x) => x.isNotEmpty).join(' · ').isEmpty
            ? 'Set how and where you coach'
            : [
                modes
                    .map(
                      (m) => m.toLowerCase().contains('online')
                          ? 'Online'
                          : 'Offline',
                    )
                    .join(' + '),
                [
                  _s(me['area'], _s(me['serviceArea'])),
                  _s(me['city']),
                ].where((x) => x.isNotEmpty).join(', '),
              ].where((x) => x.isNotEmpty).join(' · '),
      ),
      (
        label: 'KYC & bank details (mandatory)',
        done: kyc == 'verified',
        hint: kyc == 'verified'
            ? 'KYC verified — Admin can approve your account'
            : kyc == 'pending'
            ? 'Submitted — waiting for Admin verification'
            : kyc == 'rejected'
            ? 'Needs correction — see KYC & bank below'
            : 'Required before Admin can approve you',
      ),
      (
        label: 'Working days & daily slots',
        done: days.isNotEmpty && slots.isNotEmpty,
        hint: slots.isNotEmpty
            ? '${days.length} days · ${slots.length} slots a day'
            : 'Set your schedule below',
      ),
    ];
    const locked = [
      'Live listing in Get a Coach',
      'Clients & enquiries',
      'Bookings & sessions',
      'Workout & diet plans',
      'Chat, voice & video calls',
      'Earnings & payouts',
    ];
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        40 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _s(me['name']).isNotEmpty
                    ? _s(me['name'])
                    : 'Trainer application',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textSection,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            _topActions(store, widget.onChat),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: FFColors.warningBg,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(
              color: FFColors.warning.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: FFColors.warning.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  suspended || rejected
                      ? LucideIcons.triangleAlert
                      : LucideIcons.clock,
                  size: 22,
                  color: FFColors.warningSoft,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                rejected
                    ? 'ADMIN REVIEW · ACTION NEEDED'
                    : suspended
                    ? 'ADMIN ACTION'
                    : 'ADMIN APPROVAL PENDING',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: FFColors.warningSoft,
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                title,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                body,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  color: FFColors.muted,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusPill(status),
                  if (_s(me['appliedAt']).isNotEmpty)
                    Text(
                      'Applied ${fmtDate(_s(me['appliedAt']))}',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.muted,
                      ),
                    ),
                ],
              ),
              if (_s(me['approvalNote'], _s(me['adminNote'])).isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceMd),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'NOTE FROM ADMIN',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: FFColors.muted,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        _s(me['approvalNote'], _s(me['adminNote'])),
                        style: const TextStyle(fontSize: FFDesign.textBody, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy.isNotEmpty ? null : _checkStatus,
                      style: _limeStyle(),
                      icon: const Icon(LucideIcons.refreshCw, size: 15),
                      label: Text(
                        _busy == 'check' ? 'Checking…' : 'Check status',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  if (rejected) ...[
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy.isNotEmpty ? null : _resubmit,
                        style: _ghostStyle(),
                        child: Text(
                          _busy == 'resubmit' ? 'Resubmitting…' : 'Resubmit',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _TSection(
          title: 'Your application',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Admin reviews exactly this — keep it complete',
                style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < checks.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _checkRow(
                        checks[i].label,
                        checks[i].done,
                        checks[i].hint,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _fullWidth(
                FilledButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          _GateEditPage(store: store, onChat: widget.onChat),
                    ),
                  ),
                  style: _limeStyle(),
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text(
                    'Edit application',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _TSection(
          title: 'Profile & cover photos',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Shown on your coach card after Admin approval',
                style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _photos(),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _TSection(
          title: 'Schedule',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Working days and daily slots for your application',
                style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _schedule(),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _TSection(
          title: 'KYC & bank — mandatory',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Admin must verify KYC before approving your account; earnings settle to this bank',
                style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _KycBankPage(store: store, embedded: true),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _TSection(
          title: 'Unlocks after Admin approval',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Trainer activities stay locked until then',
                style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < locked.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.lock,
                              size: FFDesign.iconSm,
                              color: FFColors.muted,
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(
                              child: Text(
                                locked[i],
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w600,
                                  color: FFColors.muted,
                                ),
                              ),
                            ),
                            const Text(
                              'LOCKED',
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                color: FFColors.warningSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _fullWidth(
          OutlinedButton.icon(
            onPressed: () => _supportSheet(context),
            style: _ghostStyle(),
            icon: const Icon(LucideIcons.lifeBuoy, size: 15),
            label: const Text('Contact support', maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _fullWidth(
          OutlinedButton.icon(
            onPressed: store.signOut,
            style: _ghostStyle(),
            icon: const Icon(LucideIcons.logOut, size: 15),
            label: const Text(
              'Log out of Trainer App',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
      ],
    );
  }
}

/// Global trainer states: loading skeleton, load error with retry,
/// offline banner (changes save on device, sync on reconnect).
Widget _trainerLoading() => ListView(
  padding: const EdgeInsets.all(20),
  children: [
    const SizedBox(height: FFDesign.spaceXxl),
    const Text(
      'Loading your trainer app…',
      style: TextStyle(fontSize: FFDesign.textSection, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: FFDesign.spaceMd),
    for (var i = 0; i < 4; i++) ...[
      Container(
        height: 96,
        decoration: BoxDecoration(
          color: FFColors.surface2,
          borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
    ],
  ],
);

Widget _trainerError(FFStore store, BuildContext context) => ListView(
  padding: const EdgeInsets.all(20),
  children: [
    const SizedBox(height: FFDesign.spaceXxl),
    const EmptyState(
      icon: LucideIcons.triangleAlert,
      title: "Couldn't load your trainer app",
      body: 'Your data is safe on this device. Check your connection and try again.',
    ),
    const SizedBox(height: FFDesign.spaceMd),
    _fullWidth(
      FilledButton.icon(
        onPressed: () => store.load(),
        style: _limeStyle(),
        icon: const Icon(LucideIcons.refreshCw, size: 15),
        label: const Text('Retry', maxLines: 1, softWrap: false),
      ),
    ),
    const SizedBox(height: FFDesign.spaceMd),
    _fullWidth(
      OutlinedButton.icon(
        onPressed: () => _supportSheet(context),
        style: _ghostStyle(),
        icon: const Icon(LucideIcons.lifeBuoy, size: 15),
        label: const Text('Contact support', maxLines: 1, softWrap: false),
      ),
    ),
  ],
);

Widget _offlineBanner() => Container(
  margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  decoration: BoxDecoration(
    color: FFColors.warningBg,
    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
    border: Border.all(color: FFColors.warning.withValues(alpha: 0.4)),
  ),
  child: const Row(
    children: [
      Icon(LucideIcons.wifiOff, size: FFDesign.iconSm, color: FFColors.warningSoft),
      SizedBox(width: FFDesign.spaceMd),
      Expanded(
        child: Text(
          "You're offline — changes save on this device and sync when you reconnect.",
          style: TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w600,
            color: FFColors.warningPale,
            height: 1.35,
          ),
        ),
      ),
    ],
  ),
);

class TrainerShell extends StatefulWidget {
  const TrainerShell({
    super.key,
    required this.store,
    this.initialTab = 0,
    this.initialProfileSeg = 'profile',
    this.initialPlansSeg = 'workout',
  });
  final FFStore store;
  final int initialTab; // screenshot harness (debug) only
  final String initialProfileSeg;
  final String initialPlansSeg;
  @override
  State<TrainerShell> createState() => _TrainerShellState();
}

class _TrainerShellState extends State<TrainerShell> {
  late int _tab = widget.initialTab.clamp(0, 4);
  final _tabGen = List<int>.filled(5, 0);
  late String _plansSeg = widget.initialPlansSeg;
  late String _profileSeg = widget.initialProfileSeg;

  void _openChat() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ChatListPage(store: widget.store)),
  );

  void _openClient(Map<String, dynamic> client) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ClientDetailPage(store: widget.store, client: client),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    // Global states + approval gate: loading / load error / offline,
    // and a not-yet-approved trainer sees only the approval gate.
    if (store.db['loading'] == true ||
        store.db['loadError'] == true ||
        store.me == null ||
        !_trainerLive(store)) {
      return Scaffold(
        resizeToAvoidBottomInset: true,
        body: _keyboardDismiss(
          FFBackground(
            child: SafeArea(
              bottom: false,
              child: AnimatedBuilder(
                animation: store,
                builder: (context, _) {
                  if (store.db['loading'] == true) return _trainerLoading();
                  if (store.db['loadError'] == true || store.me == null) {
                    return _trainerError(store, context);
                  }
                  return Column(
                    children: [
                      if (store.db['offline'] == true) _offlineBanner(),
                      Expanded(
                        child: _TrainerApprovalGate(
                          store: store,
                          onChat: _openChat,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: _keyboardDismiss(
        FFBackground(
          child: SafeArea(
            bottom: false,
            child: AnimatedBuilder(
              animation: widget.store,
              builder: (context, _) => Column(
                children: [
                  if (widget.store.db['offline'] == true) _offlineBanner(),
                  Expanded(
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        _TrainerHome(
                          key: ValueKey('trainer-tab-0-${_tabGen[0]}'),
                          store: widget.store,
                          onChat: _openChat,
                          goTab: (i) => setState(() => _tab = i),
                          goPlans: (seg) => setState(() {
                            _plansSeg = seg;
                            _tab = 3;
                          }),
                          goProfile: (seg) => setState(() {
                            _profileSeg = seg;
                            _tab = 4;
                          }),
                          openClient: _openClient,
                        ),
                        _BookingsTab(
                          key: ValueKey('trainer-tab-1-${_tabGen[1]}'),
                          store: widget.store,
                          onChat: _openChat,
                        ),
                        _ClientsTab(
                          key: ValueKey('trainer-tab-2-${_tabGen[2]}'),
                          store: widget.store,
                          onChat: _openChat,
                          openClient: _openClient,
                        ),
                        _PlansHub(
                          key: ValueKey('trainer-tab-3-${_tabGen[3]}'),
                          store: widget.store,
                          onChat: _openChat,
                          seg: _plansSeg,
                          onSeg: (seg) => setState(() => _plansSeg = seg),
                          goClients: () => setState(() => _tab = 2),
                        ),
                        _TrainerProfile(
                          key: ValueKey('trainer-tab-4-${_tabGen[4]}'),
                          store: widget.store,
                          onChat: _openChat,
                          seg: _profileSeg,
                          onSeg: (seg) => setState(() => _profileSeg = seg),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: FFBottomNav(
        index: _tab,
        onSelect: (i) => setState(() {
          // Re-tapping the current tab reloads it from its root;
          // switching tabs preserves scroll/sub-state (IndexedStack).
          _tabGen[i]++; // Mahesh: every nav tap reloads tab root
          _tab = i;
          if (i == 3) _plansSeg = 'workout';
          if (i == 4) _profileSeg = 'profile';
        }),
        items: const [
          (icon: LucideIcons.home, label: 'Home'),
          (icon: LucideIcons.calendarCheck, label: 'Bookings'),
          (icon: LucideIcons.users, label: 'Clients'),
          (icon: LucideIcons.clipboardList, label: 'Plans'),
          (icon: LucideIcons.user, label: 'Profile'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- home

class _TrainerHome extends StatelessWidget {
  const _TrainerHome({
    super.key,
    required this.store,
    required this.onChat,
    required this.goTab,
    required this.goPlans,
    required this.goProfile,
    required this.openClient,
  });
  final FFStore store;
  final VoidCallback onChat;
  final ValueChanged<int> goTab;
  final ValueChanged<String> goPlans;
  final ValueChanged<String> goProfile;
  final ValueChanged<Map<String, dynamic>> openClient;

  @override
  Widget build(BuildContext context) {
    final clients = store.enrolledClients;
    final today = todayKey();
    final bookings = store.trainerList('bookings');
    final pending = bookings.where((b) => _bStatus(b) == 'pending').toList()
      ..sort(
        (a, b) => '${_s(a['date'])}${_bSlot(a)}'.compareTo(
          '${_s(b['date'])}${_bSlot(b)}',
        ),
      );
    final upcoming =
        bookings
            .where(
              (b) =>
                  const {
                    'confirmed',
                    'in_progress',
                    'payment_pending',
                  }.contains(_bStatus(b)) &&
                  _s(b['date']).compareTo(today) >= 0,
            )
            .toList()
          ..sort(
            (a, b) => '${_s(a['date'])}${_bSlot(a)}'.compareTo(
              '${_s(b['date'])}${_bSlot(b)}',
            ),
          );
    final todaySessions = bookings
        .where(
          (b) =>
              _s(b['date']) == today &&
              const {
                'confirmed',
                'in_progress',
                'completed',
                'payment_pending',
              }.contains(_bStatus(b)),
        )
        .toList();
    final doneToday = todaySessions
        .where((b) => _bStatus(b) == 'completed')
        .length;
    final reviews = store.trainerList('reviews');
    final ratingAvg = reviews.isEmpty
        ? 0.0
        : reviews.fold(
                0.0,
                (a, r) => a + asDouble(r['overall'] ?? r['rating']),
              ) /
              reviews.length;
    final rawFirst = store.myName.split(' ').first;
    final firstName = rawFirst.isEmpty
        ? rawFirst
        : '${rawFirst[0].toUpperCase()}${rawFirst.substring(1)}';
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Morning'
        : hour < 17
        ? 'Afternoon'
        : 'Evening';
    final e = _earnings(store);
    final enquiryCount = store
        .chatsFor(trainerSide: true)
        .where((c) => c['kind'] == 'enquiry')
        .length;
    final next = upcoming.firstOrNull;
    final trainedToday = store
        .list('workoutSessions')
        .where((x) => x['date'] == today)
        .map((x) => _s(x['clientPhone']))
        .toSet()
        .length;
    final ftue = _ftueCard(context, store, goProfile);

    String bookingName(Map<String, dynamic> b) => _s(b['userName']).isNotEmpty
        ? _s(b['userName'])
        : _clientName(store, _s(b['clientPhone']));

    return FFPage(
      children: [
        // Prototype TopHeader: avatar40 + "Morning, Name" 20/800 + actions.
        Row(
          children: [
            GestureDetector(
              onTap: () => goProfile('profile'),
              child: FFPersonAvatar(
                store.myName,
                photo: ffPhotoOf(store.me),
                size: 40,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Text(
                '$greeting, $firstName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textTitle,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            _topActions(store, onChat),
          ],
        ),
        if (ftue != null) ...[const SizedBox(height: FFDesign.spaceMd), ftue],
        // 1 · Needs your reply first (prototype order).
        if (pending.isNotEmpty || enquiryCount > 0) ...[
          const SizedBox(height: FFDesign.spaceMd),
          _TSection(
            title: 'Needs your reply',
            child: Column(
              children: [
                for (var i = 0; i < pending.length; i++) ...[
                  if (i > 0) const SizedBox(height: FFDesign.spaceMd),
                  _BookingCard(store: store, booking: pending[i]),
                ],
                if (enquiryCount > 0) ...[
                  if (pending.isNotEmpty) const SizedBox(height: FFDesign.spaceMd),
                  _enquiriesRow(store, onChat),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        // 2 · Today widget: label+arrow, big value, 3px bottom bar, footer.
        GestureDetector(
          onTap: () => goTab(1),
          child: Container(
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            clipBehavior: Clip.antiAlias,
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
                                  'TODAY',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.82,
                                  ),
                                ),
                              ),
                              Icon(LucideIcons.arrowRight, size: 22),
                            ],
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '${todaySessions.length}',
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  letterSpacing: -0.48,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              Text(
                                'session${todaySessions.length == 1 ? '' : 's'}',
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w600,
                                  color: FFColors.muted,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              Expanded(
                                child: Text(
                                  todaySessions.isEmpty
                                      ? 'none booked'
                                      : '$doneToday done',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w600,
                                    fontStyle: FontStyle.italic,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (todaySessions.isNotEmpty && doneToday > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 3,
                          color: FFColors.barTrack,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: doneToday / todaySessions.length,
                            child: Container(color: FFColors.accent),
                          ),
                        ),
                      ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: FFColors.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          next == null
                              ? 'No upcoming sessions'
                              : 'Next: ${bookingName(next)} · ${_s(next['date']) == today ? 'Today' : _fmtShort(_s(next['date']))} · ${_bSlot(next)}',
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w600,
                            height: 1.375,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Text(
                        '${upcoming.length} upcoming',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        // 3 · Your progress: two MiniTiles.
        _TSection(
          title: 'Your progress',
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _miniTile(
                    icon: LucideIcons.users,
                    label: 'Clients',
                    value: '${clients.length}',
                    unit: 'active',
                    pct: clients.isEmpty
                        ? 0
                        : trainedToday / clients.length * 100,
                    line: clients.isEmpty
                        ? 'No clients yet'
                        : '$trainedToday trained today',
                    onTap: () => goTab(2),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: _miniTile(
                    icon: LucideIcons.star,
                    label: 'Rating',
                    value: reviews.isEmpty ? '—' : ratingAvg.toStringAsFixed(1),
                    unit: reviews.isEmpty ? null : '/ 5',
                    pct: reviews.isEmpty ? 0 : ratingAvg / 5 * 100,
                    line: reviews.isEmpty
                        ? 'No reviews yet'
                        : '${reviews.length} review${reviews.length == 1 ? '' : 's'}',
                    onTap: () => goProfile('reviews'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        // 4 · Upcoming sessions compact rows.
        _TSection(
          title: 'Upcoming sessions',
          actionLabel: 'All bookings',
          onAction: () => goTab(1),
          child: upcoming.isEmpty
              ? Row(
                  children: [
                    const Expanded(
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.calendarCheck,
                            size: FFDesign.iconSm,
                            color: FFColors.accent,
                          ),
                          SizedBox(width: FFDesign.spaceSm),
                          Flexible(
                            child: Text(
                              'No upcoming sessions',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () => _scheduleSheet(context, store),
                      style: _limeStyle().copyWith(
                        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        ),
                        textStyle: const WidgetStatePropertyAll(
                          TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                        ),
                      ),
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text(
                        'Schedule',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ],
                )
              : _flatBox(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      for (var i = 0; i < upcoming.take(3).length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => goTab(1),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                FFPersonAvatar(
                                  bookingName(upcoming[i]),
                                  photo: ffPhotoOf(
                                    _clientAccount(
                                      store,
                                      _s(upcoming[i]['clientPhone']),
                                    ),
                                  ),
                                  size: 36,
                                ),
                                const SizedBox(width: FFDesign.spaceMd),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        bookingName(upcoming[i]),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                        ),
                                      ),
                                      const SizedBox(height: FFDesign.spaceXs),
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: _bIsDaily(upcoming[i])
                                                  ? 'Daily workout'
                                                  : 'Purchased 1 session',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                color: _bIsDaily(upcoming[i])
                                                    ? FFColors.accent2
                                                    : FFColors.warningSoft,
                                              ),
                                            ),
                                            TextSpan(
                                              text:
                                                  ' · ${_s(upcoming[i]['date']) == today ? 'Today' : _fmtShort(_s(upcoming[i]['date']))} · ${_bSlot(upcoming[i])} · ${_bMode(upcoming[i]) == 'offline' ? 'Offline' : 'Online'}',
                                            ),
                                          ],
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          height: 1.375,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceMd),
                                StatusPill(_bStatus(upcoming[i])),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        // 5 · My clients compact rows.
        _TSection(
          title: 'My clients',
          actionLabel: 'View all',
          onAction: () => goTab(2),
          child: clients.isEmpty
              ? const EmptyState(
                  icon: LucideIcons.users,
                  title: 'No enrolled clients yet',
                  body: 'Clients appear here after enrolling. Until then, answer them in Chat · Enquiries.',
                )
              : _flatBox(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      for (var i = 0; i < clients.take(4).length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openClient(clients[i]),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                FFPersonAvatar(
                                  '${clients[i]['name']}',
                                  photo: ffPhotoOf(
                                    _clientAccount(
                                      store,
                                      '${clients[i]['phone']}',
                                    ),
                                  ),
                                  size: 36,
                                ),
                                const SizedBox(width: FFDesign.spaceMd),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${clients[i]['name']}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                        ),
                                      ),
                                      const SizedBox(height: FFDesign.spaceXs),
                                      Text(
                                        _s(clients[i]['goal'], 'Fitness goal'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          height: 1.25,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  LucideIcons.chevronRight,
                                  size: 17,
                                  color: FFColors.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        // 6 · Earnings compact row.
        GestureDetector(
          onTap: () => goProfile('earnings'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: FFColors.accentSoft2,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.indianRupee,
                    size: 18,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: 'Earnings · ${inr(e.monthGross)} '),
                            const TextSpan(
                              text: 'this month',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${inr(e.pending)} pending payout',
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
                const Icon(
                  LucideIcons.chevronRight,
                  size: 17,
                  color: FFColors.muted,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Prototype FtueChecklistCard: sparkles tile, DotRow, item rows.
Widget? _ftueCard(
  BuildContext context,
  FFStore store,
  ValueChanged<String> goProfile,
) {
  final me = store.me ?? <String, dynamic>{};
  if (me['ftueDismissed'] == true) return null;
  final items = <({IconData icon, String label, bool done, String seg})>[
    (
      icon: LucideIcons.user,
      label: 'Complete coach profile',
      done:
          _s(me['specialty']).isNotEmpty &&
          (_s(me['area']).isNotEmpty ||
              _s(me['serviceArea']).isNotEmpty ||
              _s(me['languages']).isNotEmpty),
      seg: 'profile',
    ),
    (
      icon: LucideIcons.calendarCheck,
      label: 'Set availability',
      done:
          _strList(me['workingDays'] ?? me['availabilityDays']).isNotEmpty &&
          _strList(me['slots']).isNotEmpty,
      seg: 'availability',
    ),
    (
      icon: LucideIcons.camera,
      label: 'Profile & cover photos',
      done: ffPhotoOf(me) != null,
      seg: 'profile',
    ),
    (
      icon: LucideIcons.trendingUp,
      label: 'Add a transformation',
      done: store.trainerList('transformations').isNotEmpty,
      seg: 'showcase',
    ),
  ];
  final done = items.where((i) => i.done).length;
  if (done == items.length) return null;
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: FFColors.accent,
                borderRadius: BorderRadius.circular(FFDesign.radiusInner),
              ),
              child: const Icon(
                LucideIcons.sparkles,
                size: 19,
                color: FFColors.onAccent,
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
                      fontWeight: FontWeight.w700,
                      height: 1.375,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  _dotRow(items.length, done),
                ],
              ),
            ),
            GestureDetector(
              onTap: () {
                me['ftueDismissed'] = true;
                store.save();
              },
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Icon(LucideIcons.x, size: FFDesign.iconSm, color: FFColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceSm),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => goProfile(items[i].seg),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: items[i].done
                          ? FFColors.accent
                          : FFColors.accentSoft2,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      items[i].done ? LucideIcons.check : items[i].icon,
                      size: 15,
                      color: items[i].done
                          ? FFColors.onAccent
                          : FFColors.accent,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Text(
                      items[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                        color: items[i].done ? FFColors.muted : FFColors.text,
                        decoration: items[i].done
                            ? TextDecoration.lineThrough
                            : null,
                        decorationColor: FFColors.accent.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                  if (!items[i].done)
                    const Icon(
                      LucideIcons.chevronRight,
                      size: FFDesign.iconSm,
                      color: FFColors.muted,
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

class _BookingsTab extends StatefulWidget {
  const _BookingsTab({super.key, required this.store, required this.onChat});
  final FFStore store;
  final VoidCallback onChat;
  @override
  State<_BookingsTab> createState() => _BookingsTabState();
}

class _BookingsTabState extends State<_BookingsTab> {
  String _filter = 'all'; // all | one | daily
  String? _dayFilter;
  bool _showPast = false;
  final _expandedDaily = <String>{};

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = todayKey();
    final all = store.trainerList('bookings').toList();
    bool matches(Map<String, dynamic> b) => switch (_filter) {
      'one' => !_bIsDaily(b),
      'daily' => _bIsDaily(b),
      _ => true,
    };
    final mine = all.where(matches).toList();
    final shown = _dayFilter == null
        ? mine
        : mine.where((b) => _s(b['date']) == _dayFilter).toList();
    int byWhen(Map<String, dynamic> a, Map<String, dynamic> b) =>
        '${_s(a['date'])}${_bSlot(a)}'.compareTo(
          '${_s(b['date'])}${_bSlot(b)}',
        );
    final needsReply = shown.where((b) => _bStatus(b) == 'pending').toList()
      ..sort(byWhen);
    final upcomingGroup =
        shown
            .where(
              (b) =>
                  const {
                    'accepted',
                    'payment_pending',
                    'confirmed',
                    'in_progress',
                  }.contains(_bStatus(b)) &&
                  _s(b['date']).compareTo(today) >= 0,
            )
            .toList()
          ..sort(byWhen);
    final pastGroup =
        shown
            .where(
              (b) =>
                  _bStatus(b) != 'pending' &&
                  !(const {
                        'accepted',
                        'payment_pending',
                        'confirmed',
                        'in_progress',
                      }.contains(_bStatus(b)) &&
                      _s(b['date']).compareTo(today) >= 0),
            )
            .toList()
          ..sort((a, b) => byWhen(b, a));

    final todayRows = all
        .where(
          (b) =>
              _s(b['date']) == today &&
              const {
                'pending',
                'accepted',
                'payment_pending',
                'confirmed',
                'in_progress',
                'completed',
              }.contains(_bStatus(b)),
        )
        .toList();
    final doneToday = todayRows.where((b) => _bStatus(b) == 'completed').length;
    final upcomingAll =
        all
            .where(
              (b) =>
                  const {
                    'accepted',
                    'payment_pending',
                    'confirmed',
                    'in_progress',
                  }.contains(_bStatus(b)) &&
                  _s(b['date']).compareTo(today) >= 0,
            )
            .toList()
          ..sort(byWhen);
    final next = upcomingAll.firstOrNull;
    final replyCount = all.where((b) => _bStatus(b) == 'pending').length;
    String nameOf(Map<String, dynamic> b) => _s(b['userName']).isNotEmpty
        ? _s(b['userName'])
        : _clientName(store, _s(b['clientPhone']));

    // Upcoming daily ranges collapse to next session + "+N more".
    List<Widget> upcomingCards() {
      if (_dayFilter != null) {
        return [
          for (var i = 0; i < upcomingGroup.length; i++) ...[
            if (i > 0) const SizedBox(height: FFDesign.spaceSm),
            _BookingCard(store: store, booking: upcomingGroup[i]),
          ],
        ];
      }
      final groups = <String, List<Map<String, dynamic>>>{};
      final order = <String>[];
      for (final b in upcomingGroup) {
        final key = _bIsDaily(b) && _s(b['rangeStart']).isNotEmpty
            ? 'daily-${_bRangeKey(b)}'
            : 'one-${b['id'] ?? identityHashCode(b)}';
        if (!groups.containsKey(key)) order.add(key);
        groups.putIfAbsent(key, () => []).add(b);
      }
      final out = <Widget>[];
      for (var gi = 0; gi < order.length; gi++) {
        final rows = groups[order[gi]]!;
        final expanded = _expandedDaily.contains(order[gi]);
        if (gi > 0) out.add(const SizedBox(height: FFDesign.spaceSm));
        out.add(_BookingCard(store: store, booking: rows.first));
        if (rows.length > 1) {
          out.add(const SizedBox(height: FFDesign.spaceSm));
          out.add(
            GestureDetector(
              onTap: () => setState(
                () => expanded
                    ? _expandedDaily.remove(order[gi])
                    : _expandedDaily.add(order[gi]),
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: FFColors.surface,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  border: Border.all(color: FFColors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.calendarDays,
                      size: 14,
                      color: FFColors.accent2,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Text(
                      expanded
                          ? 'Show less'
                          : '+${rows.length - 1} more daily sessions',
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent2,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Icon(
                      expanded
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: 14,
                      color: FFColors.accent2,
                    ),
                  ],
                ),
              ),
            ),
          );
          if (expanded) {
            for (final b in rows.skip(1)) {
              out.add(const SizedBox(height: FFDesign.spaceSm));
              out.add(_BookingCard(store: store, booking: b));
            }
          }
        }
      }
      return out;
    }

    List<Widget> groupSection(
      String title,
      List<Map<String, dynamic>> rows, {
      bool past = false,
    }) {
      if (rows.isEmpty) return const [];
      final pastOpen = _showPast || _dayFilter != null;
      return [
        if (past)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _showPast = !_showPast),
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  Text(
                    'PAST · ${rows.length}',
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.04,
                      color: FFColors.muted,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Icon(
                    pastOpen ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 15,
                    color: FFColors.muted,
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '${title.toUpperCase()} · ${rows.length}',
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.04,
                color: FFColors.muted,
              ),
            ),
          ),
        if (!past || pastOpen) ...[
          const SizedBox(height: FFDesign.spaceSm),
          if (title == 'Upcoming')
            ...upcomingCards()
          else
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: FFDesign.spaceSm),
              _BookingCard(store: store, booking: rows[i]),
            ],
        ],
      ];
    }

    return FFPage(
      children: [
        _THead(title: 'Bookings', action: _topActions(store, widget.onChat)),
        const SizedBox(height: FFDesign.spaceMd),
        // Prototype summary card p-4: next row, Today dots, 7-day strip.
        Container(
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
                  if (next != null)
                    FFPersonAvatar(
                      nameOf(next),
                      photo: ffPhotoOf(
                        _clientAccount(store, _s(next['clientPhone'])),
                      ),
                      size: 44,
                    )
                  else
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: FFColors.accentSoft2,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.calendarCheck,
                        size: 19,
                        color: FFColors.accent,
                      ),
                    ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          next == null
                              ? 'BOOKINGS'
                              : _bStatus(next) == 'in_progress'
                              ? 'NOW'
                              : 'NEXT SESSION',
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.32,
                            color: FFColors.muted,
                          ),
                        ),
                        const SizedBox(height: FFDesign.spaceXs),
                        Text(
                          next == null ? 'No upcoming session' : nameOf(next),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textSection,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            letterSpacing: -0.255,
                          ),
                        ),
                        if (next != null) ...[
                          const SizedBox(height: FFDesign.spaceXs),
                          Text(
                            '${_s(next['date']) == today ? 'Today' : _fmtShort(_s(next['date']))} · ${_bSlot(next)} · ${_bMode(next) == 'offline' ? 'Offline' : 'Online'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w600,
                              height: 1.375,
                              color: FFColors.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  GestureDetector(
                    onTap: () => _scheduleSheet(context, store),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: FFColors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.plus,
                        size: FFDesign.iconMd,
                        color: FFColors.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                padding: const EdgeInsets.only(top: 12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: FFColors.border)),
                ),
                child: Row(
                  children: [
                    const Text(
                      'Today',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    if (todayRows.isNotEmpty) ...[
                      Row(
                        children: [
                          for (var i = 0; i < todayRows.length; i++) ...[
                            if (i > 0) const SizedBox(width: FFDesign.spaceSm),
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: _bStatus(todayRows[i]) == 'completed'
                                    ? FFColors.accent
                                    : _bStatus(todayRows[i]) == 'in_progress'
                                    ? FFColors.warningSoft
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                                border:
                                    _bStatus(todayRows[i]) == 'completed' ||
                                        _bStatus(todayRows[i]) == 'in_progress'
                                    ? null
                                    : Border.all(
                                        color: const Color(0xFF3A4A3F),
                                        width: 2,
                                      ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Text(
                        '$doneToday/${todayRows.length} done',
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      ),
                    ] else
                      const Text(
                        'No sessions',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      ),
                    if (replyCount > 0) ...[
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.warning
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.triangleAlert,
                              size: 13,
                              color: FFColors.warningSoft,
                            ),
                            const SizedBox(width: FFDesign.spaceXs),
                            Text(
                              '$replyCount to reply',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                color: FFColors.warningSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Row(
                children: [
                  for (var i = 0; i < 7; i++) ...[
                    if (i > 0) const SizedBox(width: FFDesign.spaceXs),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final iso = _addDays(today, i);
                          final d = parseKey(iso);
                          final count = mine
                              .where(
                                (b) =>
                                    _s(b['date']) == iso &&
                                    const {
                                      'pending',
                                      'accepted',
                                      'payment_pending',
                                      'confirmed',
                                      'in_progress',
                                      'completed',
                                    }.contains(_bStatus(b)),
                              )
                              .length;
                          final selected = _dayFilter == iso;
                          return GestureDetector(
                            onTap: () => setState(
                              () => _dayFilter = selected ? null : iso,
                            ),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    daysShort[d.weekday - 1].toUpperCase(),
                                    style: TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.57,
                                      color: selected
                                          ? FFColors.accent2
                                          : FFColors.muted,
                                    ),
                                  ),
                                  const SizedBox(height: FFDesign.spaceXs),
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? FFColors.accent
                                          : iso == today
                                          ? FFColors.accentSoft2
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '${d.day}',
                                      style: TextStyle(
                                        fontSize: FFDesign.textBody,
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? FFColors.onAccent
                                            : iso == today
                                            ? FFColors.accent2
                                            : FFColors.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: FFDesign.spaceXs),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: count > 0
                                          ? FFColors.accent
                                          : Colors.transparent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        // Prototype bookings seg: 40px, 13/800 (compact variant).
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: FFColors.well,
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              for (final o in const [
                (id: 'all', label: 'All'),
                (id: 'one', label: '1 session'),
                (id: 'daily', label: 'Daily'),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _filter = o.id),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _filter == o.id
                            ? FFColors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        o.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          color: _filter == o.id
                              ? FFColors.onAccent
                              : FFColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (mine.isEmpty)
          EmptyState(
            icon: LucideIcons.sparkles,
            title: 'No bookings here',
            body: 'Booking requests from users will appear here. You can also schedule a session with a client.',
            action: FilledButton(
              onPressed: () => _scheduleSheet(context, store),
              style: _limeStyle(),
              child: const Text('Schedule session'),
            ),
          )
        else if (shown.isEmpty)
          EmptyState(
            icon: LucideIcons.sparkles,
            title: 'Nothing on ${_fmtShort(_dayFilter ?? today)}',
            body: 'No session that day.',
            action: OutlinedButton(
              onPressed: () => setState(() => _dayFilter = null),
              style: _ghostStyle(),
              child: const Text('Show all days'),
            ),
          )
        else ...[
          ...groupSection('Needs your reply', needsReply),
          if (needsReply.isNotEmpty &&
              (upcomingGroup.isNotEmpty || pastGroup.isNotEmpty))
            const SizedBox(height: FFDesign.spaceMd),
          ...groupSection('Upcoming', upcomingGroup),
          if (upcomingGroup.isNotEmpty && pastGroup.isNotEmpty)
            const SizedBox(height: FFDesign.spaceMd),
          ...groupSection('Past', pastGroup, past: true),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- clients

class _ClientsTab extends StatefulWidget {
  const _ClientsTab({
    super.key,
    required this.store,
    required this.onChat,
    required this.openClient,
  });
  final FFStore store;
  final VoidCallback onChat;
  final ValueChanged<Map<String, dynamic>> openClient;
  @override
  State<_ClientsTab> createState() => _ClientsTabState();
}

class _ClientsTabState extends State<_ClientsTab> {
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _mark = 'all'; // all | attention | on_track

  /// Trainer mark lives on the client account (set in Client detail);
  /// fall back to the enrolled-client map for older records.
  String _markOf(Map<String, dynamic> c) {
    final acc = _clientAccount(widget.store, '${c['phone']}');
    final mark = _s(acc?['trainerMark'], _s(c['trainerMark']));
    return mark == 'attention' || mark == 'on_track' ? mark : '';
  }

  /// Prototype automatic status: manual mark wins; otherwise needs
  /// attention when today's workout is not done, there is no diet
  /// plan, or today's diet is incomplete.
  String _statusOf(Map<String, dynamic> c) {
    final mark = _markOf(c);
    if (mark.isNotEmpty) return mark;
    final store = widget.store;
    final phone = '${c['phone']}';
    final today = todayKey();
    final meals = mapList(store.dietPlanFor(phone, today)?['meals']);
    final ticked = meals
        .where((m) => _mealLogFor(store, phone, today, m) != null)
        .length;
    final trained = store.workoutSessionFor(phone, today) != null;
    return (!trained || meals.isEmpty || ticked < meals.length)
        ? 'attention'
        : 'on_track';
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = todayKey();
    final all = store.enrolledClients;
    // Status scans plans/logs per client; compute once per build and
    // reuse for the filter and each visible row.
    final statusCache = <String, String>{};
    String statusOf(Map<String, dynamic> c) =>
        statusCache.putIfAbsent('${c['phone']}', () => _statusOf(c));
    final shown = all
        .where(
          (c) => '${c['name']}'.toLowerCase().contains(_query.toLowerCase()),
        )
        .where((c) => _mark == 'all' || statusOf(c) == _mark)
        .toList();
    final hasEnquiries = store
        .chatsFor(trainerSide: true)
        .any((c) => c['kind'] == 'enquiry');
    // Sliver page: client rows build only near the viewport, however
    // many clients are enrolled. Header keeps FFPage entrance/padding.
    return FFPageSlivers(
      header: [
        _THead(title: 'Clients', action: _topActions(store, widget.onChat)),
        if (hasEnquiries) ...[
          const SizedBox(height: FFDesign.spaceMd),
          _enquiriesRow(store, widget.onChat),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        TextField(
          controller: _search,
          textAlign: TextAlign.left,
          textAlignVertical: TextAlignVertical.center,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
          decoration: InputDecoration(
            hintText: 'Search clients',
            isDense: true,
            constraints: const BoxConstraints(minHeight: 48),
            contentPadding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
            hintStyle: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w500, color: FFColors.muted),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 48,
            ),
            prefixIcon: const Icon(
              LucideIcons.search,
              size: 17,
              color: FFColors.muted,
            ),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(
                      LucideIcons.x,
                      size: FFDesign.iconSm,
                      color: FFColors.muted,
                    ),
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                    }),
                  ),
            filled: true,
            fillColor: FFColors.well,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              borderSide: const BorderSide(color: FFColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              borderSide: const BorderSide(color: FFColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              borderSide: const BorderSide(color: FFColors.accent),
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _tSeg(
          options: const [
            (id: 'all', label: 'All'),
            (id: 'attention', label: 'Attention'),
            (id: 'on_track', label: 'On track'),
          ],
          value: _mark,
          onChange: (v) => setState(() => _mark = v),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            _query.isNotEmpty || _mark != 'all'
                ? '${shown.length} of ${all.length} enrolled clients'
                : '${all.length} enrolled client${all.length == 1 ? '' : 's'}',
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w600,
              color: FFColors.muted,
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
      ],
      slivers: [
        if (shown.isEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 20),
            sliver: SliverToBoxAdapter(
              child: EmptyState(
                icon: LucideIcons.sparkles,
                title: _query.isNotEmpty
                    ? 'No client matches'
                    : _mark == 'attention'
                    ? 'Every enrolled client is on track today.'
                    : _mark == 'on_track'
                    ? 'No client is fully on track yet today.'
                    : 'No enrolled clients yet',
                body: _query.isNotEmpty
                    ? 'Try a different name.'
                    : 'Clients appear here after they enroll in a package.',
                action: _query.isNotEmpty || _mark != 'all'
                    ? OutlinedButton(
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                          _mark = 'all';
                        }),
                        style: _ghostStyle(),
                        child: const Text('Show all clients'),
                      )
                    : null,
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 20),
            // Each row carries its slice of the old flat-box outline
            // (surface, side borders, 20px end radii, divider and
            // 14px horizontal padding) so the box looks unchanged.
            sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => RepaintBoundary(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.vertical(
                      top: i == 0 ? const Radius.circular(FFDesign.cardRadius) : Radius.zero,
                      bottom: i == shown.length - 1
                          ? const Radius.circular(FFDesign.cardRadius)
                          : Radius.zero,
                    ),
                    border: Border(
                      left: const BorderSide(color: FFColors.border),
                      right: const BorderSide(color: FFColors.border),
                      top: i == 0
                          ? const BorderSide(color: FFColors.border)
                          : BorderSide.none,
                      bottom: i == shown.length - 1
                          ? const BorderSide(color: FFColors.border)
                          : BorderSide.none,
                    ),
                  ),
                  child: Column(
                    children: [
                      if (i > 0) const Divider(height: 1),
                      Builder(
                        builder: (context) {
                          final c = shown[i];
                          final phone = '${c['phone']}';
                          final mark = _markOf(c);
                          final meals = mapList(
                            store.dietPlanFor(phone, today)?['meals'],
                          );
                          final ticked = meals
                              .where(
                                (m) =>
                                    _mealLogFor(store, phone, today, m) != null,
                              )
                              .length;
                          final trained =
                              store.workoutSessionFor(phone, today) != null;
                          final hasWorkoutPlan =
                              store.workoutPlanFor(phone, today) != null;
                          final pills = <Widget>[
                            if (mark == 'attention')
                              _iconChip(
                                LucideIcons.triangleAlert,
                                'Needs attention',
                                bg: FFColors.dangerBg,
                                fg: FFColors.danger,
                              )
                            else if (mark == 'on_track')
                              _iconChip(
                                LucideIcons.circleCheck,
                                'On track',
                                bg: FFColors.accentSoft2,
                                fg: FFColors.accent2,
                              ),
                            if (trained)
                              _iconChip(
                                LucideIcons.check,
                                'Workout done',
                                bg: FFColors.accentSoft2,
                                fg: FFColors.accent2,
                              )
                            else if (hasWorkoutPlan)
                              _iconChip(
                                LucideIcons.dumbbell,
                                (store.workoutPlanFor(phone, today)?['origin'] == 'self' || store.workoutPlanFor(phone, today)?['selfPlan'] == true)
                                    ? 'Own workout plan'
                                    : 'Workout pending',
                                bg: const Color(0xFF2A2105),
                                fg: FFColors.warningSoft,
                              )
                            else
                              _iconChip(
                                LucideIcons.dumbbell,
                                'No workout plan',
                                bg: FFColors.surface2,
                                fg: FFColors.muted,
                              ),
                            if (_clientAccount(
                                  store,
                                  phone,
                                )?['healthSharing'] ==
                                true)
                              _iconChip(
                                LucideIcons.heartPulse,
                                'Health shared',
                                bg: FFColors.accentSoft2,
                                fg: FFColors.accent2,
                              ),
                            if (meals.isNotEmpty)
                              _iconChip(
                                LucideIcons.salad,
                                (store.dietPlanFor(phone, today)?['origin'] == 'self' || store.dietPlanFor(phone, today)?['selfPlan'] == true)
                                    ? 'Own diet $ticked/${meals.length}'
                                    : 'Diet $ticked/${meals.length}',
                                bg: ticked >= meals.length
                                    ? FFColors.accentSoft2
                                    : FFColors.surface2,
                                fg: ticked >= meals.length
                                    ? FFColors.accent2
                                    : FFColors.muted,
                              )
                            else
                              _iconChip(
                                LucideIcons.salad,
                                'No diet plan',
                                bg: FFColors.surface2,
                                fg: FFColors.muted,
                              ),
                          ];
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => widget.openClient(c),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  FFPersonAvatar(
                                    '${c['name']}',
                                    photo: ffPhotoOf(
                                      _clientAccount(store, phone),
                                    ),
                                    size: 40,
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${c['name']}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          _s(c['goal'], 'Fitness goal'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: FFDesign.textCaption,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                        const SizedBox(height: FFDesign.spaceSm),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: pills,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                  const Icon(
                                    LucideIcons.chevronRight,
                                    size: 18,
                                    color: FFColors.muted,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Prototype cover header: flat card radius20, cover h-28, avatar h-16
/// -mt-8 ring-4, name/sub bottom-aligned px-4 pb-3, status pill right.
Widget _coverHeader({
  required String? cover,
  required String name,
  required String? photo,
  required Widget title,
  required Widget sub,
  Widget? trailing,
  double contentHeight = 58,
}) => Container(
  decoration: BoxDecoration(
    color: FFColors.surface,
    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
    border: Border.all(color: FFColors.border),
  ),
  clipBehavior: Clip.antiAlias,
  child: Stack(
    clipBehavior: Clip.none,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _coverBox(cover, height: 88),
          SizedBox(
            height: contentHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(78, 0, 14, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, sub],
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: FFDesign.spaceMd),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: trailing,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      Positioned(
        left: 14,
        top: 60,
        child: FFPersonAvatar(name, photo: photo, size: 56, ring: true),
      ),
    ],
  ),
);

// ---------------------------------------------------------------- client detail

class ClientDetailPage extends StatefulWidget {
  const ClientDetailPage({
    super.key,
    required this.store,
    required this.client,
    this.initialTab = '',
    this.debugScroll = 0,
    this.dietOnly = false,
    this.initialDate = '',
  });
  final FFStore store;
  final Map<String, dynamic> client;

  /// overview | diet | workout | health (harness/deep link); empty
  /// auto-routes: diet-only clients open on Diet, others on Overview
  /// (p2MonitorInitialTab), and the workout monitor is hidden for
  /// diet-only clients (p2MonitorTabs).
  final String initialTab;

  /// Opened from Diet plans: diet-only page (no tabs/goal/contact).
  final bool dietOnly;
  final String initialDate;

  /// Debug screenshot harness only: initial scroll offset.
  final double debugScroll;
  @override
  State<ClientDetailPage> createState() => _ClientDetailPageState();
}

class _ClientDetailPageState extends State<ClientDetailPage> {
  late String _tab = _resolveTab(widget.initialTab);

  String _resolveTab(String wanted) {
    final allowed = p2MonitorTabs(widget.store, _phone);
    if (allowed.contains(wanted)) return wanted;
    return p2MonitorInitialTab(widget.store, _phone);
  }

  late String _dietDate = widget.initialDate.length >= 10
      ? widget.initialDate.substring(0, 10)
      : todayKey();
  String _workoutDate = todayKey();
  String _checkinDate = _addDays(todayKey(), 7);
  final _obs = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.debugScroll > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(
            widget.debugScroll
                .clamp(0, _scroll.position.maxScrollExtent)
                .toDouble(),
          );
        }
      });
    }
  }

  String get _phone => '${widget.client['phone']}';
  String get _name => '${widget.client['name']}';

  @override
  void dispose() {
    _obs.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _persistClient(Map<String, dynamic> patch) {
    final acc = _clientAccount(widget.store, _phone);
    if (acc != null) acc.addAll(patch);
    widget.store.save();
  }

  void _openChat() {
    final chat = widget.store.ensureChat(_phone, 'enrolled');
    widget.store.save();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatThreadPage(store: widget.store, chat: chat),
      ),
    );
  }

  void _call(String type) {
    final chat = widget.store.ensureChat(_phone, 'enrolled');
    widget.store.save();
    showFFCallScreen(
      context,
      store: widget.store,
      chat: chat,
      callType: type,
      peerName: _name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: _keyboardDismiss(
        FFBackground(
          child: SafeArea(
            bottom: false,
            child: AnimatedBuilder(
              animation: store,
              builder: (context, _) {
                final acc = _clientAccount(store, _phone);
                final enrollment = _latestEnrollment(store, _phone);
                // Diet-only routing: never render the workout monitor
                // for a diet/nutrition-only client, even if a deep
                // link or a stale tab asked for it.
                final tab = widget.dietOnly ? 'diet' : _resolveTab(_tab);
                final pagePad = MediaQuery.sizeOf(context).width < 360
                    ? 16.0
                    : 20.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        pagePad,
                        12,
                        pagePad,
                        24 + MediaQuery.of(context).padding.bottom,
                      ),
                  children: [
                    // BackHeader: 40 back, title20/800, chat+bell.
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.maybePop(context),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: FFColors.surface,
                              shape: BoxShape.circle,
                              border: Border.all(color: FFColors.border),
                            ),
                            child: Icon(
                              LucideIcons.arrowLeft,
                              size: 18,
                              semanticLabel: widget.dietOnly
                                  ? 'Back to diet plans'
                                  : 'Back to clients',
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Text(
                            widget.dietOnly ? '$_name · Diet' : _name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textTitle,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        if (!widget.dietOnly) ...[
                          const SizedBox(width: FFDesign.spaceMd),
                          _topActions(
                            store,
                            () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ChatListPage(store: store),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _clientIdentityCard(acc, enrollment),
                    if (!widget.dietOnly) ...[
                      const SizedBox(height: FFDesign.spaceMd),
                      _monitorTabs(tab),
                    ],

                    const SizedBox(height: FFDesign.spaceMd),
                    if (tab == 'overview') ..._overview(acc),
                    if (tab == 'diet') ...[
                      _dietMonitor(),
                      const SizedBox(height: FFDesign.spaceXxl),
                      FinalDietComments(
                        store: store,
                        clientPhone: _phone,
                        date: _dietDate,
                      ),
                    ],
                    if (tab == 'workout') _workoutMonitor(),
                    if (tab == 'health') _healthMonitor(acc),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Prototype client identity card (and diet-only variant).
  Widget _clientIdentityCard(
    Map<String, dynamic>? acc,
    Map<String, dynamic>? enrollment,
  ) {
    final store = widget.store;
    final goal = _s(widget.client['goal'], _s(acc?['goal'], 'Fitness goal'));
    final diet = store.dietPlanFor(_phone, todayKey());
    final dietMeals = diet == null ? const [] : mapList(diet['meals']);
    final dietKcal = dietMeals.fold<num>(0, (a, m) => a + asDouble(m['kcal']));
    final expiry = _s(
      enrollment?['endDate'],
      _s(enrollment?['expiresAt'], _s(enrollment?['expiry'])),
    );
    final start = _s(enrollment?['startDate'], _s(enrollment?['start']));
    DateTime? parse(String v) =>
        v.length >= 10 ? DateTime.tryParse(v.substring(0, 10)) : null;
    final expiryDate = parse(expiry);
    final startDate = parse(start);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysLeft = expiryDate == null
        ? 0
        : expiryDate.difference(today).inDays.clamp(0, 10000);
    final cycle = (startDate != null && expiryDate != null)
        ? expiryDate.difference(startDate).inDays.clamp(1, 10000)
        : 30;
    final offline =
        _s(enrollment?['mode']) == 'offline' ||
        _s(enrollment?['service']) == 'offline';
    final mark = _s(acc?['trainerMark'], _s(widget.client['trainerMark']));

    Widget markBtn(String id, String label, IconData icon) {
      final selected = mark == id;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            final next = selected ? '' : id;
            final target = acc ?? widget.client;
            target['trainerMark'] = next;
            store.save();
            toast(
              context,
              next.isEmpty
                  ? 'Mark cleared for $_name — back to automatic status.'
                  : next == 'attention'
                  ? '$_name marked as needs attention'
                  : '$_name marked as on track',
            );
            setState(() {});
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? id == 'attention'
                        ? FFColors.dangerBg
                        : FFColors.accentSoft2
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: selected
                      ? id == 'attention'
                            ? FFColors.dangerSoft
                            : FFColors.accent2
                      : FFColors.muted,
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? id == 'attention'
                                ? FFColors.dangerSoft
                                : FFColors.accent2
                          : FFColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
        gradient: const RadialGradient(
          center: Alignment(-0.7, -1),
          radius: 1.4,
          colors: [Color(0x1A8FE000), FFColors.surface],
          stops: [0, 0.55],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FFPersonAvatar(_name, photo: ffPhotoOf(acc), size: 48),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.dietOnly
                          ? diet == null
                                ? 'No diet plan yet'
                                : _s(diet['title'], 'Diet plan')
                          : goal,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textSection,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                        letterSpacing: -0.26,
                      ),
                    ),
                    if (widget.dietOnly && diet != null) ...[
                      const SizedBox(height: FFDesign.spaceSm),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _iconChip(
                            LucideIcons.salad,
                            '${dietMeals.length} meals',
                          ),
                          _iconChip(
                            LucideIcons.flame,
                            '${dietKcal.round()} kcal/day',
                          ),
                        ],
                      ),
                    ] else if (!widget.dietOnly) ...[
                      const SizedBox(height: FFDesign.spaceXs),
                      Text(
                        enrollment == null
                            ? _s(
                                widget.client['note'],
                                _s(acc?['note'], 'No active package'),
                              )
                            : _s(
                                enrollment['planTitle'],
                                _s(enrollment['package'], 'Package'),
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                          height: 1.38,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              if (widget.dietOnly)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: diet != null
                        ? FFColors.accentSoft2
                        : const Color(0xFF2A2105),
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                  child: Text(
                    diet != null ? 'Active' : 'Waiting',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      color: diet != null
                          ? FFColors.accent2
                          : FFColors.warningSoft,
                    ),
                  ),
                )
              else
                StatusPill(
                  _s(widget.client['status'], _s(acc?['status'], 'active')),
                ),
            ],
          ),
          if (!widget.dietOnly && enrollment != null) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _iconChip(
                  offline ? LucideIcons.mapPin : LucideIcons.messageCircle,
                  offline ? 'Offline' : 'Online',
                ),
                if (_s(enrollment['slot']).isNotEmpty)
                  _iconChip(LucideIcons.clock, _s(enrollment['slot'])),
                if (expiryDate != null)
                  _iconChip(
                    LucideIcons.calendarDays,
                    'Till ${_fmtShort(expiry.substring(0, 10))}',
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                const Icon(
                  LucideIcons.calendarCheck,
                  size: 14,
                  color: FFColors.accent,
                ),
                const SizedBox(width: FFDesign.spaceSm),
                const Text(
                  'Package',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    color: FFColors.muted,
                  ),
                ),
                const Spacer(),
                Text(
                  '${(cycle - daysLeft).clamp(0, cycle)} / $cycle days',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceSm),
            ClipRRect(
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              child: LinearProgressIndicator(
                value: cycle == 0
                    ? 0
                    : ((cycle - daysLeft) / cycle).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: FFColors.barTrack,
                color: FFColors.accent,
              ),
            ),
            const SizedBox(height: FFDesign.spaceXs),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '$daysLeft day${daysLeft == 1 ? '' : 's'} left',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                  color: FFColors.accent2,
                ),
              ),
            ),
          ],
          if (!widget.dietOnly) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                border: Border.all(color: FFColors.border),
              ),
              child: Row(
                children: [
                  markBtn('attention', 'Attention', LucideIcons.triangleAlert),
                  const SizedBox(width: FFDesign.spaceXs),
                  markBtn('on_track', 'On track', LucideIcons.circleCheck),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _openChat,
                    style: _limeStyle().copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 8),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                      ),
                    ),
                    icon: const Icon(LucideIcons.messageCircle, size: 15),
                    label: const Text('Chat', maxLines: 1, softWrap: false),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _call('voice'),
                    style: _ghostStyle().copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 12),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                      ),
                    ),
                    icon: const Icon(LucideIcons.phone, size: 15),
                    label: const Text('Call', maxLines: 1, softWrap: false),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _call('video'),
                    style: _ghostStyle().copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 12),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                      ),
                    ),
                    icon: const Icon(LucideIcons.video, size: 15),
                    label: const Text('Video', maxLines: 1, softWrap: false),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _monitorTabs(String tab) {
    const all = <String, ({String label, IconData icon})>{
      'overview': (label: 'Overview', icon: LucideIcons.activity),
      'diet': (label: 'Diet', icon: LucideIcons.salad),
      'workout': (label: 'Workout', icon: LucideIcons.dumbbell),
      'health': (label: 'Health', icon: LucideIcons.heartPulse),
    };
    final tabs = [
      for (final id in p2MonitorTabs(widget.store, _phone))
        (id: id, label: all[id]!.label, icon: all[id]!.icon),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: FFDesign.spaceXs),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = tabs[i].id),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 8,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tab == tabs[i].id
                        ? FFColors.accent
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tabs[i].icon,
                        size: 14,
                        color: tab == tabs[i].id
                            ? FFColors.onAccent
                            : FFColors.muted,
                      ),
                      const SizedBox(width: FFDesign.spaceXs),
                      Flexible(
                        child: Text(
                          tabs[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                            color: tab == tabs[i].id
                                ? FFColors.onAccent
                                : FFColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  final Set<String> _healthProcessing = {};

  /// Background report flow (local): a report saved with status
  /// processing/pending, or with raw text but no values, is analysed
  /// off the tap path, auto-added (values + insights), and any body
  /// metrics in it are captured to Body/weights. No review step.
  void _processReportsInBackground(List<Map<String, dynamic>> reports) {
    for (final r in reports) {
      final id = _s(r['id'], '${r.hashCode}');
      final status = _s(r['status']).toLowerCase();
      final values = mapList(r['values']);
      final rawText = _s(r['rawText'], _s(r['text']));
      final needsValues =
          status != 'needs_clearer_copy' &&
              (values.isEmpty && rawText.isNotEmpty) ||
          status == 'processing' ||
          status == 'pending' ||
          status == 'analysing' ||
          status == 'analyzing';
      final needsBody = r['bodyCaptured'] != true && values.isNotEmpty;
      if (!needsValues && !needsBody) continue;
      if (!_healthProcessing.add(id)) continue;
      Future<void>(() async {
        // Yield so this never blocks the current frame / tap.
        await Future<void>.delayed(const Duration(milliseconds: 30));
        var changed = false;
        var current = mapList(r['values']);
        if (current.isEmpty && rawText.isNotEmpty) {
          current = p2ParseReportText(rawText);
          if (current.isNotEmpty) {
            r['values'] = current;
            r['insights'] = p2BuildInsights(
              values: current,
              summary: _s(r['summary']),
              doctorQuestions: _strList(r['doctorQuestions']),
              previousValues: const [],
              ai: null,
            );
            changed = true;
          }
        }
        if (r['bodyCaptured'] != true && current.isNotEmpty) {
          changed = _captureBodyFromReport(r, current) || changed;
          r['bodyCaptured'] = true;
          changed = true;
        }
        if ((_s(r['status']).isNotEmpty && _s(r['status']) != 'ready') ||
            (current.isEmpty && rawText.isNotEmpty)) {
          r['status'] = current.isEmpty ? 'needs_clearer_copy' : 'ready';
          r['autoAddedAt'] = DateTime.now().toIso8601String();
          changed = true;
        }
        _healthProcessing.remove(id);
        if (changed && mounted) widget.store.save();
      });
    }
  }

  /// Automatic body-data capture from report values: weight, height,
  /// body fat and waist land on the client account + weights log
  /// (once per report, keyed by report id).
  bool _captureBodyFromReport(
    Map<String, dynamic> report,
    List<Map<String, dynamic>> values,
  ) {
    double? find(List<String> names) {
      for (final v in values) {
        final n = _s(v['name']).toLowerCase();
        if (names.any((x) => n == x || n.startsWith('$x '))) {
          final d = asDouble(v['value'], double.nan);
          if (!d.isNaN && d > 0) return d;
        }
      }
      return null;
    }

    final weight = find(['weight', 'body weight']);
    final height = find(['height']);
    final bodyFat = find(['body fat', 'body fat %', 'fat %']);
    final waist = find(['waist', 'waist circumference']);
    if (weight == null && height == null && bodyFat == null && waist == null) {
      return false;
    }
    final acc = _clientAccount(widget.store, _phone);
    final date = _s(report['date'], todayKey());
    if (acc != null) {
      if (height != null) {
        // Reports print height in cm or m; normalise to cm.
        acc['heightCm'] = height < 3 ? height * 100 : height;
      }
      if (weight != null && date.compareTo(todayKey()) >= 0) {
        acc['weightKg'] = weight;
      }
    }
    if (weight != null) {
      final exists = widget.store
          .list('weights')
          .any((w) => w['reportId'] == report['id']);
      if (!exists) {
        widget.store.addTo('weights', <String, dynamic>{
          'phone': _phone,
          'date': date.length >= 10 ? date.substring(0, 10) : todayKey(),
          'kg': weight,
          'bodyFat': bodyFat,
          'waist': waist,
          'source': 'medicalReport',
          'reportId': report['id'],
        });
      }
    }
    return true;
  }

  Widget _healthMonitor(Map<String, dynamic>? acc) {
    final shared = acc != null && (acc['healthSharing'] == true || (acc['healthShares'] is Map && (acc['healthShares'] as Map)['enabled'] == true));
    final reports =
        widget.store
            .list('medicalReports')
            .where((r) => r['phone'] == _phone)
            .toList()
          ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));
    final weights =
        widget.store.list('weights').where((w) => w['phone'] == _phone).toList()
          ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));
    if (!shared) {
      return FFCard(
        flat: true,
        padding: const EdgeInsets.all(FFDesign.cardPadding),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: FFColors.accentSoft2,
                shape: BoxShape.circle,
              ),
              child: const Icon(LucideIcons.lock, size: FFDesign.iconLg, color: FFColors.accent),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              acc == null ? 'No app login yet' : 'Health data is private',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceXs),
            Text(
              acc == null
                  ? 'Health sharing needs the client to sign in first.'
                  : 'Sharing is off. Only the client can turn it on, inside the app.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted, height: 1.4),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            fsBtn('Request health sharing', () {
              widget.store.addTo('notifications', {
                'id': 'n-${DateTime.now().microsecondsSinceEpoch}',
                'phone': _phone,
                'title': 'Trainer requested health sharing',
                'body': 'You can share or keep private in Health tab.',
                'route': 'health',
                'read': false,
                'createdAt': DateTime.now().toIso8601String(),
              });
              widget.store.save();
              toast(context, 'Request sent');
            }, primary: true),
            const SizedBox(height: FFDesign.spaceMd),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('After sharing', style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Row(
              children: [
                for (final item in ['Summary', 'Health Timeline', 'Body', 'Reports'])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: FFColors.well, borderRadius: BorderRadius.circular(FFDesign.radiusInner)),
                        child: Text(item, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: FFDesign.textCaption, fontWeight: FontWeight.w800, color: FFColors.muted)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    // Analyse/auto-add anything still processing, in the background.
    _processReportsInBackground(reports);

    final latest = reports.isEmpty ? null : reports.first;
    final allValues = [for (final r in reports) ...mapList(r['values'])];
    final normal = allValues.where(p2IsNormal).length;
    final attention = allValues.where(p2IsAttention).length;
    final scored = normal + attention;
    final inRangePct = scored == 0 ? 100.0 : normal / scored * 100;
    final latestWeight = weights.isEmpty
        ? asDouble(acc?['weightKg'], double.nan)
        : asDouble(weights.last['kg'], double.nan);
    final prevWeight = weights.length > 1
        ? asDouble(weights[weights.length - 2]['kg'], double.nan)
        : double.nan;
    final heightCm = asDouble(acc?['heightCm'], double.nan);
    final bmi = (!heightCm.isNaN && !latestWeight.isNaN)
        ? p2Bmi(heightCm, latestWeight)
        : null;
    final meds = widget.store
        .list('medications')
        .where((m) => (m['phone'] == _phone || m['clientPhone'] == _phone) && (m['byTrainer'] == true || _s(m['source']) == 'trainer' || _s(m['addedBy']) == 'trainer'))
        .toList();
    final processing = reports.any(
      (r) => const {
        'processing',
        'pending',
        'analysing',
        'analyzing',
      }.contains(_s(r['status']).toLowerCase()),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FFCard(
          flat: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Eyebrow('Health shared'),
                  const Spacer(),
                  _miniPill(
                    'Read-only',
                    FFColors.accentSoft2,
                    FFColors.accent2,
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${inRangePct.round()}%',
                    style: const TextStyle(
                      fontSize: FFDesign.textTitle,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      scored == 0 ? 'in range' : 'in range · $normal ok · $attention to discuss',
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              FFBar(inRangePct),
              if (latest != null) ...[
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Latest: ${_s(latest['title'], 'Medical report')}${_s(latest['date']).length >= 10 ? ' · ${fmtDate(_s(latest['date']).substring(0, 10))}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                ),
              ],
              if (processing) ...[
                const SizedBox(height: FFDesign.spaceSm),
                const Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: FFColors.accent,
                      ),
                    ),
                    SizedBox(width: FFDesign.spaceSm),
                    Text(
                      'Analysing in background…',
                      style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              const Divider(height: 1),
              const SizedBox(height: FFDesign.spaceMd),
              _numbersRow([
                (value: '${reports.length}', label: 'Reports'),
                (
                  value: latestWeight.isNaN ? '—' : '${_fmt1(latestWeight)} kg',
                  label: prevWeight.isNaN
                      ? 'Weight'
                      : 'Weight ${latestWeight - prevWeight >= 0 ? '+' : ''}${_fmt1(latestWeight - prevWeight)}',
                ),
                (
                  value: bmi == null ? '—' : _fmt1(bmi),
                  label: bmi == null ? 'BMI' : 'BMI · ${p2BmiLabel(bmi)}',
                ),
                (
                  value: heightCm.isNaN ? '—' : '${_fmt1(heightCm)} cm',
                  label: 'Height',
                ),
              ]),
            ],
          ),
        ),
        if (weights.length > 1) ...[
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Weight trend',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _weightBars(weights),
              ],
            ),
          ),
        ],
        if (meds.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Medication',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                for (final m in meds)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${_s(m['name'], 'Medication')}'
                      '${_s(m['dose']).isNotEmpty ? ' · ${_s(m['dose'])}' : ''}'
                      '${_s(m['time']).isNotEmpty ? ' · ${_s(m['time'])}' : ''}'
                      '${_s(m['endDate']).length >= 10 ? ' · till ${fmtDate(_s(m['endDate']).substring(0, 10))}' : ''}',
                      style: const TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textBody,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'Reports',
          style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (reports.isEmpty)
          const EmptyState(
            icon: LucideIcons.clipboardList,
            title: 'No reports shared yet',
            body: 'When the client uploads a report and sharing is on, it appears here automatically.',
          )
        else
          for (final r in reports) ...[
            _reportCard(r),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        const SizedBox(height: FFDesign.spaceXs),
        const Text(
          p2HealthDisclaimer,
          style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption, height: 1.45),
        ),
      ],
    );
  }

  Widget _weightBars(List<Map<String, dynamic>> weights) {
    final recent = weights.length > 8
        ? weights.sublist(weights.length - 8)
        : weights;
    final values = recent
        .map((w) => asDouble(w['kg']))
        .where((v) => v > 0)
        .toList();
    if (values.isEmpty) return const SizedBox.shrink();
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final span = (hi - lo).abs() < 0.1 ? 1.0 : hi - lo;
    return SizedBox(
      height: 72,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final w in recent)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      _fmt1(asDouble(w['kg'])),
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w700,
                        color: FFColors.muted,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceXs),
                    Container(
                      height: 14 + (asDouble(w['kg']) - lo) / span * 36,
                      decoration: BoxDecoration(
                        color: FFColors.accent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _reportCard(Map<String, dynamic> r) {
    final values = mapList(r['values']);
    final status = _s(r['status']).toLowerCase();
    final summary = _s(r['summary']);
    final insights = r['insights'];
    final insightText = insights is Map
        ? _s(insights['summary'], _s(insights['headline']))
        : '';
    return FFCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _s(r['title'], 'Medical report'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      [
                        if (_s(r['date']).length >= 10)
                          fmtDate(_s(r['date']).substring(0, 10)),
                        if (_s(r['lab']).isNotEmpty) _s(r['lab']),
                        if (_s(r['type']).isNotEmpty) _s(r['type']),
                        '${values.length} values',
                      ].join(' · '),
                      style: const TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textCaption,
                      ),
                    ),
                  ],
                ),
              ),
              if (status.isNotEmpty)
                _miniPill(
                  status == 'ready'
                      ? 'Auto-added'
                      : status.replaceAll('_', ' '),
                  FFColors.surface2,
                  FFColors.muted,
                  border: true,
                ),
            ],
          ),
          if (summary.isNotEmpty || insightText.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              summary.isNotEmpty ? summary : insightText,
              style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
            ),
          ],
          if (values.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Values are being read in the background, or the copy was not clear enough to read.',
                style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
              ),
            )
          else
            _DetailsToggle(
              label: 'View ${values.length} values',
              hideLabel: 'Hide values',
              children: [
                for (final cat in p2CategoryOrder(values)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Text(
                      cat,
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
                  for (final v in values.where(
                    (e) => p2ValueCategory(e) == cat,
                  ))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _s(v['name']),
                              style: const TextStyle(fontSize: FFDesign.textBody),
                            ),
                          ),
                          Text(
                            '${_s(v['displayValue'], _s(v['textValue'], _s(v['value'])))}'
                            '${_s(v['unit']).isNotEmpty ? ' ${_s(v['unit'])}' : ''}'
                            '${_s(v['rangeText']).isNotEmpty ? '  (${_s(v['rangeText'])})' : ''}',
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          _miniPill(
                            p2Status(v),
                            p2IsAttention(v)
                                ? FFColors.surface2
                                : FFColors.accentSoft2,
                            p2IsAttention(v)
                                ? FFColors.text
                                : FFColors.accent2,
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  // ---- overview ----

  List<Widget> _overview(Map<String, dynamic>? acc) {
    final store = widget.store;
    final today = todayKey();
    final diet = store.dietPlanFor(_phone, today);
    final meals = mapList(diet?['meals']);
    var ticked = 0;
    var ateKcal = 0;
    var ateProtein = 0.0;
    for (final m in meals) {
      final log = _mealLogFor(store, _phone, today, m);
      if (log != null) {
        ticked++;
        ateKcal += asInt(log['kcal']);
        ateProtein += asDouble(log['protein']);
      }
    }
    final plannedKcal = meals.fold(0, (a, m) => a + asInt(m['kcal']));
    final sessionToday = store.workoutSessionFor(_phone, today);
    final planToday = store.workoutPlanFor(_phone, today);
    final sessions =
        store
            .list('workoutSessions')
            .where((s) => s['clientPhone'] == _phone)
            .toList()
          ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));
    final weekAgo = _addDays(today, -6);
    final sessionsThisWeek = sessions
        .where((s) => _s(s['date']).compareTo(weekAgo) >= 0)
        .length;
    final upcoming =
        store
            .trainerList('bookings')
            .where(
              (b) =>
                  b['clientPhone'] == _phone &&
                  _activeBooking.contains(_bStatus(b)) &&
                  _s(b['date']).compareTo(today) >= 0,
            )
            .toList()
          ..sort(
            (a, b) => '${_s(a['date'])}${_bSlot(a)}'.compareTo(
              '${_s(b['date'])}${_bSlot(b)}',
            ),
          );
    final weights = store
        .list('weights')
        .where((w) => w['phone'] == _phone)
        .toList();
    final latestWeight = weights.isEmpty ? null : weights.last;
    final nextCheckin = _s(acc?['nextCheckin']);
    final observations = mapList(acc?['observations']);

    final plannedProtein = meals.fold(
      0.0,
      (a, m) => a + asDouble(m['protein']),
    );
    final muscles = mapList((sessionToday ?? planToday)?['exercises'])
        .map((x) => _s(x['muscle']))
        .where((m) => m.isNotEmpty)
        .toSet()
        .take(3)
        .toList();
    const hasWorkout = true;

    return [
      // Today, graphical: calorie bar + meal dots, workout + muscle body.
      FFCard(
        flat: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Eyebrow('Nutrition'),
                const Spacer(),
                Text(
                  fmtDate(today),
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _tab = 'diet'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Flexible(
                        child: Text(
                          diet == null ? 'No diet plan' : '$ateKcal',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                      ),
                      if (diet != null) ...[
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              'kcal of $plannedKcal · P ${_fmt1(ateProtein)}/${_fmt1(plannedProtein)}g',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      const SizedBox(width: FFDesign.spaceSm),
                      _mealDots(ticked, meals.length),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  FFBar(plannedKcal <= 0 ? 0 : ateKcal / plannedKcal * 100),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Divider(height: 1),
            const SizedBox(height: FFDesign.spaceMd),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  setState(() => _tab = hasWorkout ? 'workout' : 'health'),
              child: Row(
                children: [
                  _iconCircle(
                    sessionToday != null
                        ? LucideIcons.check
                        : hasWorkout
                        ? LucideIcons.dumbbell
                        : LucideIcons.heartPulse,
                    filled: sessionToday != null,
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          !hasWorkout
                              ? 'Health'
                              : sessionToday != null
                              ? _s(sessionToday['title'], 'Workout done')
                              : planToday != null
                              ? _s(planToday['title'], "Today's workout")
                              : 'No workout plan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          !hasWorkout
                              ? 'Reports & body data'
                              : sessionToday != null
                              ? 'Done today'
                              : planToday != null
                              ? 'Not done yet'
                              : 'Tap to assign',
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasWorkout) _miniPill(sessionToday != null ? 'Done' : 'Pending', sessionToday != null ? FFColors.accentSoft2 : FFColors.well, sessionToday != null ? FFColors.accent2 : FFColors.muted),
                  const SizedBox(width: FFDesign.spaceSm),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: FFDesign.iconSm,
                    color: FFColors.muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      const Text(
        'Progress',
        style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      IntrinsicHeight(
        child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _miniTile(
              icon: LucideIcons.trendingUp,
              label: 'Weight',
              value: latestWeight != null
                  ? _fmt1(asDouble(latestWeight['kg']))
                  : '—',
              unit: latestWeight != null ? 'kg' : null,
              pct: asDouble(acc?['targetWeightKg']) > 0 && latestWeight != null
                  ? math.min(
                      100,
                      math.max(
                        4,
                        asDouble(acc?['targetWeightKg']) /
                            math.max(1, asDouble(latestWeight['kg'])) *
                            100,
                      ),
                    )
                  : 0,
              line: asDouble(acc?['targetWeightKg']) > 0 && latestWeight != null
                  ? 'Target ${_fmt1(asDouble(acc?['targetWeightKg']))} kg'
                  : latestWeight != null
                  ? 'No target set'
                  : 'No weight logged',
              onTap: () => setState(() => _tab = 'health'),
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: _miniTile(
              icon: LucideIcons.dumbbell,
              label: 'Workouts',
              value: '$sessionsThisWeek',
              unit: 'this week',
              pct: math.min(100, sessionsThisWeek / 5 * 100),
              line: upcoming.isNotEmpty
                  ? 'Next ${_fmtShort(_s(upcoming.first['date']))} · ${_bSlot(upcoming.first)}'
                  : 'No session booked',
              onTap: () =>
                  setState(() => _tab = hasWorkout ? 'workout' : 'health'),
            ),
          ),
        ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      // Last 7 days: meal bars, count, day + trained dot (prototype).
      _flatBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'LAST 7 DAYS',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: FFColors.muted,
                    ),
                  ),
                ),
                Container(
                  width: 6,
                  height: 10,
                  decoration: BoxDecoration(
                    color: FFColors.accent,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceXs),
                const Text(
                  'Meals',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: FFColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceXs),
                const Text(
                  'Trained',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 6; i >= 0; i--)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final iso = _addDays(today, -i);
                        final mealsOn = mapList(
                          store.dietPlanFor(_phone, iso)?['meals'],
                        );
                        final t = mealsOn
                            .where(
                              (m) => _mealLogFor(store, _phone, iso, m) != null,
                            )
                            .length;
                        final trained =
                            store.workoutSessionFor(_phone, iso) != null;
                        final pct = mealsOn.isEmpty ? 0.0 : t / mealsOn.length;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() {
                            _dietDate = iso;
                            _tab = 'diet';
                          }),
                          child: Column(
                            children: [
                              Container(
                                height: 56,
                                width: 34,
                                alignment: Alignment.bottomCenter,
                                decoration: BoxDecoration(
                                  color: FFColors.well,
                                  borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                                ),
                                child: Container(
                                  height: math.max(pct * 56, t > 0 ? 8 : 2),
                                  width: 34,
                                  decoration: BoxDecoration(
                                    color: iso == today
                                        ? FFColors.accent
                                        : const Color(0xFF3F6212),
                                    borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                                  ),
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceSm),
                              Text(
                                mealsOn.isEmpty ? '—' : '$t/${mealsOn.length}',
                                style: TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w800,
                                  color: iso == today
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceXs),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    daysShort[parseKey(iso).weekday - 1],
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w700,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceXs),
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: trained
                                          ? FFColors.accent
                                          : const Color(0xFF2C3D31),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      _TSection(
        title: 'Sessions',
        actionLabel: '+ Schedule',
        onAction: () => _scheduleSheet(context, store, clientPhone: _phone),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Builder(
              builder: (context) {
                final daily = upcoming
                    .where(
                      (b) =>
                          _s(
                            b['scheduleStartDate'],
                            _s(b['rangeStart']),
                          ).isNotEmpty &&
                          _s(
                            b['scheduleEndDate'],
                            _s(b['rangeEnd']),
                          ).isNotEmpty,
                    )
                    .toList();
                final autoPending = upcoming.where(
                  (b) =>
                      (b['autoAssigned'] == true ||
                          b['userSelectedSlot'] == true) &&
                      _bStatus(b) == 'pending',
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (daily.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.accentSoft,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          border: Border.all(color: FFColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.calendarCheck,
                              size: 15,
                              color: FFColors.accent,
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: Text(
                                'Daily sessions · ${fmtDate(_s(daily.first['scheduleStartDate'], _s(daily.first['rangeStart'])))} → ${fmtDate(_s(daily.first['scheduleEndDate'], _s(daily.first['rangeEnd'])))} · ${daily.length} upcoming · ${_bSlot(daily.first)} · ${_bMode(daily.first) == 'offline' ? 'at gym' : 'online'}',
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                    ],
                    if (autoPending.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.warningBg,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          border: Border.all(
                            color: FFColors.warning
                                .withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          '1 session ${autoPending.first['userSelectedSlot'] == true ? 'booked by client' : 'auto-assigned'} · ${fmtDate(_s(autoPending.first['date']))} · ${_bSlot(autoPending.first)} — confirm below',
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            color: FFColors.warningPale,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                    ],
                  ],
                );
              },
            ),
            if (upcoming.isEmpty)
              const Text(
                'No upcoming session',
                style: TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                ),
              )
            else ...[
              for (var i = 0; i < upcoming.take(4).length; i++) ...[
                if (i > 0) const SizedBox(height: FFDesign.spaceMd),
                _BookingCard(store: store, booking: upcoming[i]),
              ],
              if (upcoming.length > 4) ...[
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  '+ ${upcoming.length - 4} more upcoming session${upcoming.length - 4 == 1 ? '' : 's'} in Bookings.',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Row(
        children: [
          Expanded(
            child: _dateField(
              context: context,
              label: '',
              value: _checkinDate,
              onPick: (v) => setState(() => _checkinDate = v),
            ),
          ),
          const SizedBox(width: FFDesign.spaceSm),
          OutlinedButton(
            onPressed: () {
              _persistClient({'nextCheckin': _checkinDate});
              _notifyClient(
                store,
                _phone,
                'Progress check-in scheduled',
                '$_name · ${fmtDate(_checkinDate)}',
                kind: 'booking',
              );
              store.save();
              toast(
                context,
                'Check-in scheduled for $_name · ${fmtDate(_checkinDate)}.',
              );
            },
            style: _ghostStyle(),
            child: const Text('Schedule', maxLines: 1, softWrap: false),
          ),
        ],
      ),
      if (nextCheckin.isNotEmpty) ...[
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          'Check-in · ${fmtDate(nextCheckin)}',
          style: const TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w600,
            color: FFColors.muted,
          ),
        ),
      ],
      const SizedBox(height: FFDesign.spaceMd),
      _TSection(
        title: 'Plans',
        child: Builder(
          builder: (context) {
            final workoutPlans = store
                .trainerList('workoutPlans')
                .where(
                  (pl) =>
                      _s(pl['clientPhone']) == _phone && pl['active'] != false,
                )
                .toList();
            final shared =
                acc?['healthShared'] == true ||
                store
                    .list('healthShares')
                    .any(
                      (r) =>
                          _s(r['clientPhone'], _s(r['ownerKey'])) == _phone &&
                          r['enabled'] == true,
                    );
            Widget row(
              IconData icon,
              String title,
              String sub,
              VoidCallback onTap,
            ) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        color: FFColors.accentSoft2,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 17, color: FFColors.accent),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w600,
                              color: FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 17,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            );
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: Column(
                children: [
                  row(
                    LucideIcons.dumbbell,
                    'Workout · ${workoutPlans.isEmpty ? 'No plan yet' : workoutPlans.map((pl) => _s(pl['title'], 'Workout')).join(' · ')}',
                    workoutPlans.isEmpty
                        ? 'Assign in Workout'
                        : '${workoutPlans.length} in rotation',
                    () => setState(
                      () => _tab = hasWorkout ? 'workout' : 'health',
                    ),
                  ),
                  const Divider(height: 1),
                  row(
                    LucideIcons.salad,
                    'Diet · ${diet == null ? 'No plan yet' : _s(diet['title'], 'Diet plan')}',
                    diet == null
                        ? 'Assign in Diet'
                        : '${_s(diet['startDate']).length >= 10 && _s(diet['endDate']).length >= 10 ? '${_fmtShort(_s(diet['startDate']))} → ${_fmtShort(_s(diet['endDate']))} · ' : ''}$ticked/${meals.length} meals today',
                    () => setState(() => _tab = 'diet'),
                  ),
                  const Divider(height: 1),
                  row(
                    LucideIcons.heartPulse,
                    'Health',
                    shared ? 'Shared with you' : 'Private',
                    () => setState(() => _tab = 'health'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      _TSection(
        title: 'Notes',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (observations.isEmpty)
              const Text(
                'No notes yet.',
                style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
              )
            else
              for (final o in observations.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '• ${_s(o['text'])} (${_s(o['at'])})',
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textBody,
                      height: 1.4,
                    ),
                  ),
                ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    controller: _obs,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) =>
                        FocusManager.instance.primaryFocus?.unfocus(),
                    style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
                    decoration: InputDecoration(
                      isDense: true,
                      constraints: const BoxConstraints(minHeight: 48),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      hintText: 'Add a note about $_name…',
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                FilledButton(
                  onPressed: () {
                    if (_obs.text.trim().isEmpty) {
                      toast(context, 'Type an observation first, then save.');
                      return;
                    }
                    _persistClient({
                      'observations': <dynamic>[
                        ...observations,
                        {'text': _obs.text.trim(), 'at': today},
                      ],
                    });
                    _obs.clear();
                    toast(context, 'Observation recorded for $_name.');
                  },
                  style: _limeStyle(),
                  child: const Text('Save', maxLines: 1, softWrap: false),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  // ---- monitor diet ----

  Widget _dietMonitor() {
    final store = widget.store;
    final today = todayKey();
    final date = _dietDate;
    final plan = store.dietPlanFor(_phone, date);
    final meals = mapList(plan?['meals']);
    final logs = _mealLogsOn(store, _phone, date);
    var ticked = 0;
    var asPerPlan = 0;
    var ateDifferent = 0;
    for (final m in meals) {
      final log = _mealLogFor(store, _phone, date, m);
      if (log != null) {
        ticked++;
        if (_ateDifferent(log)) {
          ateDifferent++;
        } else {
          asPerPlan++;
        }
      }
    }
    final missed = math.max(0, meals.length - ticked);
    final adherence = meals.isEmpty
        ? null
        : (ticked / meals.length * 100).round();
    final ateKcal = logs.fold(0, (a, l) => a + asInt(l['kcal']));
    final plannedKcal = meals.fold(0, (a, m) => a + asInt(m['kcal']));

    int? rangePct(int days) {
      if (plan == null || meals.isEmpty) return null;
      final start = _dietPeriod(plan)?.start ?? _s(plan['assignedAt'], today);
      var got = 0;
      var count = 0;
      for (var i = days - 1; i >= 0; i--) {
        final iso = _addDays(today, -i);
        if (iso.compareTo(start) < 0) continue;
        count++;
        final p = store.dietPlanFor(_phone, iso);
        for (final m in mapList(p?['meals'])) {
          if (_mealLogFor(store, _phone, iso, m) != null) got++;
        }
      }
      if (count == 0) return null;
      return (got / (count * meals.length) * 100).round();
    }

    final last7 = rangePct(7);
    final last30 = rangePct(30);
    final allPlans = store
        .trainerList('dietPlans')
        .where((p) => p['clientPhone'] == _phone)
        .toList()
        .reversed
        .toList();
    final matchedKeys = <String>{
      for (final m in meals) ...[_s(m['slot']), _s(m['name'])],
    };
    final alsoAte = logs
        .where((l) => !matchedKeys.contains(_s(l['_mealKey'])))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DateStrip(
          label: 'Monitor diet date',
          selected: date,
          marked: _mealLogDates(store, _phone),
          allowFuture: false,
          compact: true,
          onSelect: (d) => setState(() => _dietDate = d),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (plan != null)
          // Calorie tracker, same graphical shape as the client Diet tab:
          // big kcal, bar, macro bars, meal dots. No adherence ring.
          _flatBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Nutri Score', style: const TextStyle(fontSize: FFDesign.textSection, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    _mealDots(ticked, meals.length),
                    const SizedBox(width: FFDesign.spaceSm),
                    Text(
                      '$ticked/${meals.length}',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$ateKcal',
                      style: const TextStyle(
                        fontSize: FFDesign.textTitle,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          'kcal of $plannedKcal${adherence != null ? ' · $adherence%' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFBar(plannedKcal <= 0 ? 0 : ateKcal / plannedKcal * 100),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    for (final m in [
                      (
                        label: 'Protein',
                        ate: logs.fold(
                          0.0,
                          (a, l) => a + asDouble(l['protein']),
                        ),
                        planned: meals.fold(
                          0.0,
                          (a, x) => a + asDouble(x['protein']),
                        ),
                      ),
                      (
                        label: 'Carbs',
                        ate: logs.fold(0.0, (a, l) => a + asDouble(l['carbs'])),
                        planned: meals.fold(
                          0.0,
                          (a, x) => a + asDouble(x['carbs']),
                        ),
                      ),
                      (
                        label: 'Fat',
                        ate: logs.fold(0.0, (a, l) => a + asDouble(l['fat'])),
                        planned: meals.fold(
                          0.0,
                          (a, x) => a + asDouble(x['fat']),
                        ),
                      ),
                    ]) ...[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_fmt1(m.ate)}/${_fmt1(m.planned)}g',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceSm),
                            FFBar(m.planned <= 0 ? 0 : m.ate / m.planned * 100),
                            const SizedBox(height: FFDesign.spaceSm),
                            Text(
                              m.label,
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                    ],
                  ],
                ),
              ],
            ),
          )
        else
          _flatBox(
            child: const Text(
              'No diet plan yet — assign one below.',
              style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
            ),
          ),
        const SizedBox(height: FFDesign.spaceMd),
        // Meals: planned vs ate, meal photos, micros (MemberFoodLogToday)
        FFCard(
          flat: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Meals',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (plan != null) _dietPeriodLine(plan),
                      ],
                    ),
                  ),
                  Pill(date == today ? 'Today' : fmtDate(date), soft: true),
                ],
              ),
              const SizedBox(height: FFDesign.spaceSm),
              if (logs.isNotEmpty)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showMicros(
                    context,
                    title: 'Day micronutrients',
                    subtitle: '$_name · ${fmtDate(date)}',
                    items: logs,
                  ),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.leaf,
                          size: 13,
                          color: FFColors.accent,
                        ),
                        SizedBox(width: FFDesign.spaceXs),
                        Text(
                          'Day micros',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (meals.isEmpty && logs.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Nothing ticked ${date == today ? 'today' : 'on ${fmtDate(date)}'} yet.',
                    style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                  ),
                ),
              for (var i = 0; i < meals.length; i++)
                _mealMonitorRow(meals[i], date, i),
              if (alsoAte.isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceMd),
                _DetailsToggle(
                  label: 'Also ate · ${alsoAte.length} outside plan',
                  children: [
                    for (final l in alsoAte)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        ),
                        child: Row(
                          children: [
                            if (_logPhoto(l) != null) ...[
                              _mealPhotoThumb(
                                context,
                                _logPhoto(l)!,
                                '${_extraMealLabel(_s(l['_mealKey']))} · ${_logName(l)}',
                                size: 44,
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      _sourceBadge(_logSource(l)),
                                      Text(
                                        _logName(l),
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '${_extraMealLabel(_s(l['_mealKey']))} · ${asInt(l['kcal'])} kcal · P ${_fmt1(asDouble(l['protein']))}g · C ${_fmt1(asDouble(l['carbs']))}g · F ${_fmt1(asDouble(l['fat']))}g',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'Active diet plan',
          style: TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w700,
            height: 24 / 16,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (allPlans.isEmpty)
          const Text(
            'Nothing assigned yet.',
            style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
          )
        else ...[
          _dietPlanMonitorCard(allPlans.first),
          if (allPlans.length > 1) ...[
            const SizedBox(height: FFDesign.spaceSm),
            _DetailsToggle(
              label: 'Older diet plans (${allPlans.length - 1})',
              children: [
                const SizedBox(height: FFDesign.spaceMd),
                for (final p in allPlans.skip(1)) ...[_dietPlanMonitorCard(p)],
              ],
            ),
          ],
        ],
        const SizedBox(height: FFDesign.spaceMd),
        _fullWidth(
          FilledButton(
            onPressed: () => _changeDietPlanSheet(context, store, _phone),
            style: _limeStyle(),
            child: Text(
              plan != null &&
                      plan['origin'] != 'self' &&
                      plan['selfPlan'] != true
                  ? 'Change diet plan from template'
                  : 'Assign diet plan from template',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'History',
          style: TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w800,
            height: 24 / 16,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _dietHistory(meals),
      ],
    );
  }

  /// One organised diet-plan card in the client monitor: title + status,
  /// meta, period, then standard aligned Update / Deactivate / View meals.
  Widget _dietPlanMonitorCard(Map<String, dynamic> p) {
    final store = widget.store;
    final meals = mapList(p['meals']);
    final inactive = p['active'] == false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FFCard(
        flat: true,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _s(p['title'], 'Diet plan'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                _miniPill(
                  inactive ? 'Deactivated' : 'Active',
                  inactive ? FFColors.well : FFColors.accentSoft2,
                  inactive ? FFColors.muted : FFColors.accent2,
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              'Version ${asInt(p['version'], 1)} · ${meals.length} meals · ${meals.fold(0, (a, m) => a + asInt(m['kcal']))} kcal/day${_s(p['modifiedAt']).isNotEmpty ? ' · modified ${fmtDate(_s(p['modifiedAt']))}' : ''}',
              style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceXs),
            _dietPeriodLine(p),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _DietBuilderPage(
                          store: store,
                          clientPhone: _phone,
                          plan: p,
                        ),
                      ),
                    ),
                    style: _limeStyle(),
                    child: const Text('Update', maxLines: 1, softWrap: false),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      p['active'] = inactive;
                      _notifyClient(
                        store,
                        _phone,
                        p['active'] == true
                            ? 'Diet plan reactivated'
                            : 'Diet plan paused',
                        '${_s(p['title'])}${p['active'] == true ? ' — tick your meals in Diet.' : ' — your trainer will assign your next plan.'}',
                      );
                      store.save();
                      toast(
                        context,
                        p['active'] == true
                            ? 'Diet plan reactivated.'
                            : 'Diet plan paused — it stays in history below.',
                      );
                      setState(() {});
                    },
                    style: inactive ? _ghostStyle() : _dangerStyle(),
                    child: Text(
                      inactive ? 'Activate' : 'Deactivate',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _DetailsToggle(
              label: 'View meals',
              hideLabel: 'Hide meals',
              asButton: true,
              children: [
                const SizedBox(height: FFDesign.spaceMd),
                for (var i = 0; i < meals.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _mealHeading(meals[i], i),
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent,
                          ),
                        ),
                        Text(
                          '${_s(meals[i]['name'])} · ${asInt(meals[i]['kcal'])} kcal · P ${_fmt1(asDouble(meals[i]['protein']))}g · C ${_fmt1(asDouble(meals[i]['carbs']))}g · F ${_fmt1(asDouble(meals[i]['fat']))}g${mapList(meals[i]['items']).length > 1 ? ' · ${mapList(meals[i]['items']).length} items' : ''}',
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                _planVersionHistory(context, store, p),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _mealMonitorRow(Map<String, dynamic> meal, String date, int index) {
    final store = widget.store;
    final log = _mealLogFor(store, _phone, date, meal);
    final heading = _mealHeading(meal, index);
    final photo = log == null ? null : _logPhoto(log);
    final subItems = log == null
        ? const <Map<String, dynamic>>[]
        : mapList(log['aiItems'] ?? log['items']);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: log != null ? FFColors.accent : Colors.transparent,
              shape: BoxShape.circle,
              border: log != null ? null : Border.all(color: FFColors.border),
            ),
            child: Icon(
              LucideIcons.check,
              size: 15,
              color: log != null ? FFColors.onAccent : Colors.transparent,
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        heading,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent,
                        ),
                      ),
                    ),
                    if (log != null)
                      _sourceBadge(_logSource(log))
                    else
                      _miniPill(
                        'Not ticked',
                        FFColors.surface2,
                        FFColors.muted,
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  log != null
                      ? '${_logName(log)} · ${asInt(log['kcal'])} kcal'
                      : '${_s(meal['name'])} · ${asInt(meal['kcal'])} kcal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (log != null &&
                    _s(log['plannedName']).isNotEmpty &&
                    _s(log['plannedName']) != _logName(log))
                  Text(
                    'Planned: ${_s(log['plannedName'])} · ${asInt(log['plannedKcal'] ?? meal['kcal'])} kcal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                  ),
                if (log != null) ...[
                  _DetailsToggle(
                    label: 'Details',
                    children: [
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        'Protein ${_fmt1(asDouble(log['protein']))}g · Carbs ${_fmt1(asDouble(log['carbs']))}g · Fat ${_fmt1(asDouble(log['fat']))}g${log['planVersion'] != null ? ' · ticked on plan v${log['planVersion']}' : ''}',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          color: FFColors.muted,
                        ),
                      ),
                      if (subItems.length > 1)
                        for (final it in subItems)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '· ${_fmt1(asDouble(it['qty'], 1))} ${_s(it['unit'], 'serving')} ${_s(it['name'])} · ${asInt(it['kcal'])} kcal · P ${_fmt1(asDouble(it['protein']))}g',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                color: FFColors.muted,
                              ),
                            ),
                          ),
                      if (_s(log['editedAt']).isNotEmpty ||
                          mapList(log['editHistory']).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Edited by client${_s(log['modifiedDate']).isNotEmpty ? ' · ${fmtDate(_s(log['modifiedDate']))}' : ''}${mapList(log['editHistory']).isNotEmpty ? ' · ${mapList(log['editHistory']).length} edit(s) in history' : ''}',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              color: FFColors.text,
                            ),
                          ),
                        ),
                      const SizedBox(height: FFDesign.spaceSm),
                      GestureDetector(
                        onTap: () => _showMicros(
                          context,
                          title: 'Micronutrients',
                          subtitle: '$heading · ${_logName(log)}',
                          items: [log],
                        ),
                        child: const Text(
                          'Micros',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (photo != null) ...[
            const SizedBox(width: FFDesign.spaceMd),
            _mealPhotoThumb(context, photo, '$heading · ${_logName(log!)}'),
          ],
        ],
      ),
    );
  }

  bool _showAllDietHistory = false;

  Widget _dietHistory(List<Map<String, dynamic>> currentMeals) {
    final store = widget.store;
    final today = todayKey();
    final days = List.generate(
      14,
      (i) => _addDays(today, i - 13),
    ).reversed.toList();
    final shown = _showAllDietHistory ? days : days.take(7).toList();
    return Column(
      children: [
        for (final iso in shown)
          Builder(
            builder: (context) {
              final planOn = store.dietPlanFor(_phone, iso);
              final mealsOn = mapList(planOn?['meals']);
              final logs = _mealLogsOn(store, _phone, iso);
              var t = 0;
              var diff = 0;
              for (final m in mealsOn) {
                final log = _mealLogFor(store, _phone, iso, m);
                if (log != null) {
                  t++;
                  if (_ateDifferent(log)) diff++;
                }
              }
              final kcal = logs.fold(0, (a, l) => a + asInt(l['kcal']));
              final pct = mealsOn.isEmpty
                  ? null
                  : (t / mealsOn.length * 100).round();
              final selected = iso == _dietDate;
              return GestureDetector(
                onTap: () {
                  setState(() => _dietDate = iso);
                  showP2DietHistoryDaySheet(context, store, _phone, iso);
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected ? FFColors.accentSoft : FFColors.well,
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(
                      color: selected
                          ? FFColors.accent.withValues(alpha: 0.6)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              iso == today ? 'Today' : fmtDate(iso),
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${logs.isNotEmpty ? '$kcal kcal' : 'Nothing ticked'}${diff > 0 ? ' · $diff different' : ''}',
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
                      _mealDots(t, mealsOn.length),
                      if (pct != null) ...[
                        const SizedBox(width: FFDesign.spaceMd),
                        Text(
                          '$pct%',
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent2,
                          ),
                        ),
                      ],
                      const SizedBox(width: FFDesign.spaceMd),
                      const Icon(
                        LucideIcons.chevronRight,
                        size: FFDesign.iconSm,
                        color: FFColors.muted,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        if (!_showAllDietHistory)
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => setState(() => _showAllDietHistory = true),
              style: _textActionStyle().copyWith(
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(vertical: 8),
                ),
              ),
              child: const Text('Show 7 more days'),
            ),
          ),
      ],
    );
  }

  // ---- monitor workout ----

  String _workoutView = 'day'; // day | progress | plan | history
  String? _openExercise;

  String _editedLabel(Map<String, dynamic>? session) {
    if (session == null) return '';
    final editedAt = _s(session['editedAt']);
    final modified = _s(session['modifiedDate']);
    if (editedAt.isEmpty && modified.isEmpty) return '';
    final d = DateTime.tryParse(editedAt);
    final datePart = modified.isNotEmpty
        ? fmtDate(modified)
        : d != null
        ? fmtDate(dateKey(d))
        : '';
    final timePart = d == null
        ? ''
        : '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'pm' : 'am'}';
    final count = mapList(session['editHistory']).length;
    final base = [datePart, timePart].where((x) => x.isNotEmpty).join(' · ');
    if (base.isEmpty) return 'Edited after finishing';
    return 'Edited $base${count > 1 ? ' ($count edits)' : ''}';
  }

  int? _completion(Map<String, dynamic> session) {
    var total = 0;
    var done = 0;
    for (final e in mapList(session['exercises'])) {
      for (final s in _exSets(e)) {
        total++;
        if (s.done) done++;
      }
    }
    if (total == 0) return null;
    return (done / total * 100).round();
  }

  Widget _pctPill(Map<String, dynamic> session) {
    final pct = _completion(session);
    if (pct == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: pct >= 100 ? FFColors.accentSoft2 : FFColors.accentSoft2,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      ),
      child: Text(
        pct >= 100 ? 'Completed' : '$pct%',
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w800,
          color: pct >= 100 ? FFColors.accent2 : FFColors.accent2,
        ),
      ),
    );
  }

  Widget _workoutMonitor() {
    final store = widget.store;
    final today = todayKey();
    final sessions =
        store
            .list('workoutSessions')
            .where((s) => s['clientPhone'] == _phone)
            .toList()
          ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));
    final todaySession = store.workoutSessionFor(_phone, today);
    final planToday = store.workoutPlanFor(_phone, today);
    final planTomorrow = store.workoutPlanFor(_phone, _addDays(today, 1));
    final primaryPlan = todaySession != null
        ? (planTomorrow ?? planToday)
        : planToday;
    final weekAgo = _addDays(today, -6);
    final thisWeek = sessions
        .where((s) => _s(s['date']).compareTo(weekAgo) >= 0)
        .length;
    final completions = sessions.map(_completion).whereType<int>().toList();
    final avgCompletion = completions.isEmpty
        ? null
        : (completions.reduce((a, b) => a + b) / completions.length).round();
    final allPlans =
        store
            .trainerList('workoutPlans')
            .where((p) => p['clientPhone'] == _phone)
            .toList()
          ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));

    String planStatus(Map<String, dynamic> p) {
      if (p['active'] == false) return 'Deactivated';
      final d = _s(p['date']);
      if (store.workoutSessionFor(_phone, d) != null) return 'Done';
      if (d == today) return 'Today';
      if (d == _addDays(today, 1)) return 'Tomorrow';
      return d.compareTo(today) > 0 ? 'Upcoming' : 'Missed';
    }

    final muscles =
        mapList((todaySession ?? planToday ?? primaryPlan)?['exercises'])
            .map((x) => _s(x['muscle']))
            .where((m) => m.isNotEmpty)
            .toSet()
            .take(3)
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Simple workout card, same shape as the client card.
        FFCard(
          flat: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Eyebrow(todaySession != null ? 'Today' : planToday != null && (planToday['origin'] == 'self' || planToday['selfPlan'] == true) ? "Today · Member's own" : 'Today'),
                        const SizedBox(height: FFDesign.spaceSm),
                        Text(
                          todaySession != null
                              ? _s(todaySession['title'], 'Workout')
                              : planToday != null
                              ? _s(planToday['title'], 'Workout')
                              : 'No plan today',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textSection,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: FFDesign.spaceXs),
                        Text(
                          todaySession != null
                              ? 'Done${_completion(todaySession) != null ? ' · ${_completion(todaySession)}%' : ''}${planTomorrow != null ? ' · next ${_s(planTomorrow['title'])} tomorrow' : ''}'
                              : planToday != null
                              ? 'Not done yet${muscles.isNotEmpty ? ' · ${muscles.join(' · ')}' : ''}'
                              : sessions.isNotEmpty
                              ? 'Last: ${_s(sessions.first['title'])} · ${fmtDate(_s(sessions.first['date']))}'
                              : 'Assign a plan to start',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w600,
                            color: FFColors.muted,
                          ),
                        ),
                        const SizedBox(height: FFDesign.spaceMd),
                        SizedBox(
                          height: FFDesign.buttonHeight,
                          child: FilledButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => _WorkoutBuilderPage(
                                  store: store,
                                  clientPhone: _phone,
                                  plan: primaryPlan,
                                ),
                              ),
                            ),
                            style: _limeStyle(),
                            icon: Icon(
                              primaryPlan != null
                                  ? LucideIcons.pencil
                                  : LucideIcons.plus,
                              size: 15,
                            ),
                            label: Text(
                              primaryPlan != null ? 'Modify plan' : 'Assign plan',
                              maxLines: 1,
                              softWrap: false,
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
              const SizedBox(height: FFDesign.spaceMd),
              const Divider(height: 1),
              const SizedBox(height: FFDesign.spaceMd),
              _numbersRow([
                (value: '$thisWeek', label: 'This week'),
                (
                  value: avgCompletion != null ? '$avgCompletion%' : '—',
                  label: 'Avg done',
                ),
                (value: '${sessions.length}', label: 'Total'),
              ]),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        TSeg(
          options: const [
            (id: 'day', label: 'Day'),
            (id: 'progress', label: 'Progress'),
            (id: 'plan', label: 'Plan'),
            (id: 'history', label: 'History'),
          ],
          value: _workoutView,
          onChange: (v) => setState(() => _workoutView = v),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (_workoutView == 'day') _workoutDay(sessions, primaryPlan),
        if (_workoutView == 'progress') _workoutProgress(sessions),
        if (_workoutView == 'plan') _workoutPlanList(allPlans, planStatus),
        if (_workoutView == 'history') _workoutHistory(sessions),
      ],
    );
  }

  Widget _workoutDay(
    List<Map<String, dynamic>> sessions,
    Map<String, dynamic>? primaryPlan,
  ) {
    final store = widget.store;
    final date = _workoutDate;
    final isToday = date == todayKey();
    final session = store.workoutSessionFor(_phone, date);
    final plan = store.workoutPlanFor(_phone, date);
    final tracker = store
        .list('tracker')
        .where((t) => t['clientPhone'] == _phone && t['date'] == date)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DateStrip(
          label: 'Monitor workout date',
          selected: date,
          marked: sessions.map((s) => _s(s['date'])).toSet(),
          allowFuture: false,
          onSelect: (d) => setState(() => _workoutDate = d),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (session == null)
          FFCard(
            padding: const EdgeInsets.all(14),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  Text(
                    'No workout ${isToday ? 'yet today' : 'on ${fmtDate(date)}'}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    sessions.isNotEmpty
                        ? 'Last recorded: ${_s(sessions.first['title'])} · ${fmtDate(_s(sessions.first['date']))}'
                        : primaryPlan != null
                        ? "Assigned workouts appear in $_name's app ready to record."
                        : 'Assign a workout plan and $_name can start recording.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                  ),
                  if (plan != null) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Assigned: ${_s(plan['title'])}',
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${mapList(plan['exercises']).length} exercises',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              color: FFColors.muted,
                            ),
                          ),
                          for (
                            var i = 0;
                            i < mapList(plan['exercises']).length;
                            i++
                          )
                            Builder(
                              builder: (context) {
                                final e = mapList(plan['exercises'])[i];
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(
                                        color: i == 0
                                            ? Colors.transparent
                                            : FFColors.border,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: const BoxDecoration(
                                          color: FFColors.accentSoft2,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Text(
                                          '${i + 1}',
                                          style: const TextStyle(
                                            fontSize: FFDesign.textCaption,
                                            fontWeight: FontWeight.w800,
                                            color: FFColors.accent2,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: FFDesign.spaceMd),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _s(e['name'], 'Exercise'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: FFDesign.textBody,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              _exerciseSummary(e),
                                              style: const TextStyle(
                                                fontSize: FFDesign.textBody,
                                                color: FFColors.muted,
                                              ),
                                            ),
                                            _DemoPreview(exercise: e),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (sessions.isNotEmpty &&
                      _s(sessions.first['date']) != date) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    _fullWidth(
                      FilledButton(
                        onPressed: () => setState(
                          () => _workoutDate = _s(sessions.first['date']),
                        ),
                        style: _limeStyle(),
                        child: const Text(
                          'View last workout',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                  ],
                  if (primaryPlan == null) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    _fullWidth(
                      FilledButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => _WorkoutBuilderPage(
                              store: store,
                              clientPhone: _phone,
                            ),
                          ),
                        ),
                        style: _limeStyle(),
                        child: const Text(
                          '+ Assign workout plan',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          FFCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s(session['title'], 'Workout'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          Text(
                            '${isToday ? 'Today' : fmtDate(date)} · ${mapList(session['exercises']).length} exercises'
                            '${asInt(session['volumeKg']) > 0 ? ' · ${asInt(session['volumeKg'])} kg volume' : ''}'
                            '${asInt(session['minutes']) > 0 ? ' · ${asInt(session['minutes'])} min' : ''}'
                            '${_editedLabel(session).isNotEmpty ? ' · ${_editedLabel(session)} by client' : ''}',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              color: FFColors.muted,
                              height: 16 / 12,
                            ),
                          ),
                          if (_s(session['note']).isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Note: "${_s(session['note'])}"',
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  color: FFColors.muted,
                                  height: 16 / 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    _pctPill(session),
                  ],
                ),
                if (_completion(session) != null) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  FFBar(_completion(session)!.toDouble()),
                ],
                if (mapList(session['editHistory']).isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  _DetailsToggle(
                    label:
                        'Edited by client · ${mapList(session['editHistory']).length} edit${mapList(session['editHistory']).length == 1 ? '' : 's'}',
                    children: [
                      for (final h in mapList(session['editHistory']))
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            '· ${_s(h['note'], 'Modified by client')}${_s(h['editedAt']).length >= 10 ? ' · ${fmtDate(_s(h['editedAt']).substring(0, 10))}' : ''}',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: FFDesign.spaceSm),
                for (var i = 0; i < mapList(session['exercises']).length; i++)
                  Builder(
                    builder: (context) {
                      final e = mapList(session['exercises'])[i];
                      final sets = _exSets(e);
                      final doneCount = sets.where((s) => s.done).length;
                      final done = sets.isNotEmpty && doneCount == sets.length;
                      final planned = plan == null
                          ? null
                          : mapList(plan['exercises'])
                                .where((p) => _s(p['name']) == _s(e['name']))
                                .firstOrNull;
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: i == 0
                                  ? Colors.transparent
                                  : FFColors.border,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: done
                                        ? FFColors.accentSoft2
                                        : FFColors.accentSoft2,
                                    shape: BoxShape.circle,
                                  ),
                                  child: done
                                      ? const Icon(
                                          LucideIcons.check,
                                          size: 13,
                                          color: FFColors.accent2,
                                        )
                                      : Text(
                                          '${i + 1}',
                                          style: const TextStyle(
                                            fontSize: FFDesign.textCaption,
                                            fontWeight: FontWeight.w800,
                                            color: FFColors.accent2,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                                Expanded(
                                  child: Text(
                                    _s(e['name'], 'Exercise'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (e['addedByUser'] == true)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: FFColors.surface2,
                                      borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                                    ),
                                    child: const Text(
                                      'ADDED BY CLIENT',
                                      style: TextStyle(
                                        fontSize: FFDesign.textCaption,
                                        fontWeight: FontWeight.w800,
                                        color: FFColors.text,
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: FFDesign.spaceSm),
                                Text(
                                  done ? 'Done' : 'Partial',
                                  style: TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w800,
                                    color: done
                                        ? FFColors.accent2
                                        : FFColors.accent2,
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 32, top: 2),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${done ? '' : '$doneCount of ${sets.length} sets done · '}${_setsSummary(sets, _restLabel(e))}',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w600,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                  if (planned != null &&
                                      _exerciseSummary(planned) !=
                                          _setsSummary(sets, _restLabel(e)))
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        'Planned: ${_exerciseSummary(planned)}',
                                        style: const TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                    ),
                                  if (sets.isNotEmpty)
                                    _DetailsToggle(
                                      label: 'Set details',
                                      children: [
                                        const SizedBox(height: FFDesign.spaceSm),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            for (
                                              var si = 0;
                                              si < sets.length;
                                              si++
                                            )
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: sets[si].done
                                                      ? FFColors.accentSoft2
                                                      : FFColors.surface2,
                                                  borderRadius:
                                                      BorderRadius.circular(FFDesign.radiusPill),
                                                ),
                                                child: Text(
                                                  'Set ${si + 1} · ${sets[si].kg > 0 ? '${_fmt1(sets[si].kg)} kg × ' : ''}${_repsLabel(sets[si].reps)}',
                                                  style: TextStyle(
                                                    fontSize: FFDesign.textCaption,
                                                    fontWeight: FontWeight.w700,
                                                    color: sets[si].done
                                                        ? FFColors.accent2
                                                        : FFColors.muted,
                                                    decoration: sets[si].done
                                                        ? null
                                                        : TextDecoration
                                                              .lineThrough,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        for (final t in tracker) ...[
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: FFColors.surface2,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.activity,
                    size: 17,
                    color: FFColors.text,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        children: [
                          Text(
                            _s(t['name'], _s(t['title'], 'Workout')),
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.surface2,
                              borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                            ),
                            child: const Text(
                              'TRACKER · SEPARATE',
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                color: FFColors.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '${isToday ? 'Today' : fmtDate(date)}${asInt(t['minutes']) > 0 ? ' · ${asInt(t['minutes'])} min' : ''} · not the assigned plan',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          color: FFColors.muted,
                        ),
                      ),
                      if (_s(t['note']).isNotEmpty)
                        Text(
                          'Note: "${_s(t['note'])}"',
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            color: FFColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _workoutProgress(List<Map<String, dynamic>> sessions) {
    // Per-exercise progression from recorded actuals.
    final byExercise =
        <
          String,
          List<
            ({
              String date,
              double topWeight,
              String topReps,
              int setsDone,
              int volume,
            })
          >
        >{};
    for (final s in sessions.reversed) {
      for (final e in mapList(s['exercises'])) {
        final sets = _exSets(e).where((x) => x.done).toList();
        if (sets.isEmpty) continue;
        final topWeight = sets.map((x) => x.kg).reduce(math.max);
        final topReps = sets.where((x) => x.kg == topWeight).first.reps;
        final volume = sets.fold(
          0.0,
          (a, x) => a + x.kg * (double.tryParse(x.reps) ?? 0),
        );
        byExercise.putIfAbsent(_s(e['name'], 'Exercise'), () => []).add((
          date: _s(s['date']),
          topWeight: topWeight,
          topReps: topReps,
          setsDone: sets.length,
          volume: volume.round(),
        ));
      }
    }
    final entries = byExercise.entries.toList()
      ..sort((a, b) => b.value.last.date.compareTo(a.value.last.date));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Top weight per exercise — tap for history.',
          style: TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textBody,
            height: 1.3,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (entries.isEmpty)
          FFCard(
            child: Column(
              children: [
                const Text(
                  'No weights recorded yet',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  "When $_name records a workout, each exercise's weight progress shows here.",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                ),
              ],
            ),
          )
        else
          FFCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (var i = 0; i < entries.take(12).length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Builder(
                    builder: (context) {
                      final entry = entries[i];
                      final points = entry.value;
                      final first = points.first;
                      final latest = points.last;
                      final best = points
                          .map((p) => p.topWeight)
                          .reduce(math.max);
                      final delta =
                          ((latest.topWeight - first.topWeight) * 10).round() /
                          10;
                      final bars = points.length > 8
                          ? points.sublist(points.length - 8)
                          : points;
                      final maxBar = math.max(
                        1.0,
                        bars.map((p) => p.topWeight).reduce(math.max),
                      );
                      final open = _openExercise == entry.key;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(
                              () => _openExercise = open ? null : entry.key,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          entry.key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          'Latest ${fmtDate(latest.date)} · ${latest.setsDone} sets',
                                          style: const TextStyle(
                                            fontSize: FFDesign.textCaption,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${_fmt1(latest.topWeight)} kg × ${latest.topReps}',
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        delta > 0
                                            ? '+${_fmt1(delta)} kg'
                                            : delta < 0
                                            ? '${_fmt1(delta)} kg'
                                            : 'Same weight',
                                        style: TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          fontWeight: FontWeight.w800,
                                          color: delta > 0
                                              ? FFColors.accent2
                                              : delta < 0
                                              ? const Color(0xFFFDA4AF)
                                              : FFColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: FFDesign.spaceSm),
                                  Icon(
                                    open
                                        ? LucideIcons.chevronUp
                                        : LucideIcons.chevronDown,
                                    size: FFDesign.iconSm,
                                    color: FFColors.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (open)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Started ${fmtDate(first.date)}: ${_fmt1(first.topWeight)} kg × ${first.topReps} · Best ${_fmt1(best)} kg · ${points.length} session${points.length == 1 ? '' : 's'} · Latest volume ${latest.volume} kg',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                  if (bars.length > 1) ...[
                                    const SizedBox(height: FFDesign.spaceMd),
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        for (final p in bars)
                                          Expanded(
                                            child: Column(
                                              children: [
                                                Container(
                                                  width: 26,
                                                  height: math.max(
                                                    6,
                                                    p.topWeight / maxBar * 44,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: FFColors.accent
                                                        .withValues(alpha: 0.8),
                                                    borderRadius:
                                                        const BorderRadius.vertical(
                                                          top: Radius.circular(FFDesign.radiusSmall),
                                                        ),
                                                  ),
                                                ),
                                                const SizedBox(height: FFDesign.spaceSm),
                                                Text(
                                                  _fmt1(p.topWeight),
                                                  style: const TextStyle(
                                                    fontSize: FFDesign.textCaption,
                                                    fontWeight: FontWeight.w700,
                                                    color: FFColors.muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _workoutPlanList(
    List<Map<String, dynamic>> allPlans,
    String Function(Map<String, dynamic>) planStatus,
  ) {
    final store = widget.store;
    final sorted = allPlans.toList()
      ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'One plan per day, in rotation order.',
          style: TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textBody,
            height: 1.3,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (sorted.isEmpty)
          FFCard(
            child: Column(
              children: [
                const Text(
                  'No workout plan assigned yet',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Create a personalised plan for $_name to get started.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                ),
              ],
            ),
          )
        else
          for (final p in sorted) ...[
            FFCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _s(p['title'], 'Workout'),
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${_s(p['focus']).isNotEmpty ? '${_s(p['focus'])} · ' : ''}${fmtDate(_s(p['date']))} · ${mapList(p['exercises']).length} exercises · v${asInt(p['version'], 1)}${p['active'] == false ? ' · deactivated' : ''}${_s(p['modifiedAt']).isNotEmpty ? ' · modified ${fmtDate(_s(p['modifiedAt']))}' : ''}',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Pill(
                        planStatus(p),
                        filled: planStatus(p) == 'Done',
                        soft: planStatus(p) == 'Today',
                      ),
                    ],
                  ),
                  for (var i = 0; i < mapList(p['exercises']).length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${i + 1}. ',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: FFColors.muted,
                                    fontSize: FFDesign.textBody,
                                  ),
                                ),
                                TextSpan(
                                  text: _s(mapList(p['exercises'])[i]['name']),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: FFDesign.textBody,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      ' — ${_exSets(mapList(p['exercises'])[i]).length} sets${_restLabel(mapList(p['exercises'])[i]).isNotEmpty ? ' · rest ${_restLabel(mapList(p['exercises'])[i])}' : ''}${_demoLabel(mapList(p['exercises'])[i]).isNotEmpty ? ' · ${_demoLabel(mapList(p['exercises'])[i])}' : ''}',
                                  style: const TextStyle(
                                    color: FFColors.muted,
                                    fontSize: FFDesign.textBody,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _setChips(mapList(p['exercises'])[i]),
                                if (_s(
                                  mapList(p['exercises'])[i]['instructions'],
                                ).isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      _s(
                                        mapList(
                                          p['exercises'],
                                        )[i]['instructions'],
                                      ),
                                      style: const TextStyle(
                                        fontSize: FFDesign.textCaption,
                                        color: FFColors.muted,
                                      ),
                                    ),
                                  ),
                                _DemoPreview(
                                  exercise: mapList(p['exercises'])[i],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => _WorkoutBuilderPage(
                                store: store,
                                clientPhone: _phone,
                                plan: p,
                              ),
                            ),
                          ),
                          style: _limeStyle(),
                          icon: const Icon(LucideIcons.pencil, size: 14),
                          label: const Text('Modify'),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      OutlinedButton(
                        onPressed: () {
                          p['active'] = p['active'] == false;
                          _notifyClient(
                            store,
                            _phone,
                            p['active'] == true
                                ? 'Workout plan reactivated'
                                : 'Workout plan paused',
                            '${_s(p['title'])}${p['active'] == true ? ' — it is back in your plan.' : ' — your trainer will assign your next plan.'}',
                          );
                          store.save();
                          toast(
                            context,
                            p['active'] == true ? 'Workout plan reactivated.' : 'Workout plan paused — it stays in history below.',
                          );
                        },
                        style: _ghostStyle(),
                        child: Text(
                          p['active'] == false ? 'Activate' : 'Deactivate',
                        ),
                      ),
                    ],
                  ),
                  _planVersionHistory(context, store, p),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    _WorkoutBuilderPage(store: store, clientPhone: _phone),
              ),
            ),
            style: _limeStyle(),
            child: const Text('+ Assign workout plan'),
          ),
        ),
      ],
    );
  }

  Widget _workoutHistory(List<Map<String, dynamic>> sessions) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tap a day to open it${sessions.length > 30 ? ' · latest 30 of ${sessions.length}' : ''}.',
          style: const TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textBody,
            height: 1.3,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (sessions.isEmpty)
          FFCard(
            child: Column(
              children: [
                const Text(
                  'No workouts recorded yet',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  "$_name's recorded workouts will appear here, date-wise.",
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                ),
              ],
            ),
          )
        else
          FFCard(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                for (var i = 0; i < sessions.take(30).length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Builder(
                    builder: (context) {
                      final s = sessions[i];
                      final pct = _completion(s);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _workoutDate = _s(s['date']);
                          _workoutView = 'day';
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: (pct ?? 0) >= 100
                                      ? FFColors.accentSoft2
                                      : FFColors.well,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  (pct ?? 0) >= 100
                                      ? LucideIcons.check
                                      : LucideIcons.dumbbell,
                                  size: FFDesign.iconSm,
                                  color: (pct ?? 0) >= 100
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _s(s['title'], 'Workout'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: FFDesign.textBody,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${fmtDate(_s(s['date']))} · ${mapList(s['exercises']).length} exercises'
                                      '${asInt(s['volumeKg']) > 0 ? ' · ${asInt(s['volumeKg'])} kg' : ''}'
                                      '${_editedLabel(s).isNotEmpty ? ' · ${_editedLabel(s)} by client' : ''}'
                                      '${_s(s['note']).isNotEmpty ? ' · "${_s(s['note'])}"' : ''}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: FFDesign.textCaption,
                                        color: FFColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _pctPill(s),
                              const SizedBox(width: FFDesign.spaceXs),
                              const Icon(
                                LucideIcons.chevronRight,
                                size: FFDesign.iconSm,
                                color: FFColors.muted,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- plans hub

class _PlansHub extends StatelessWidget {
  const _PlansHub({
    super.key,
    required this.store,
    required this.onChat,
    required this.seg,
    required this.onSeg,
    required this.goClients,
  });
  final FFStore store;
  final VoidCallback onChat;
  final String seg;
  final ValueChanged<String> onSeg;
  final VoidCallback goClients;

  @override
  Widget build(BuildContext context) {
    return FFPage(
      children: [
        _THead(title: 'Plans', action: _topActions(store, onChat)),
        const SizedBox(height: FFDesign.spaceMd),
        _tSeg(
          options: const [
            (id: 'workout', label: 'Workout'),
            (id: 'diet', label: 'Diet'),
          ],
          value: seg,
          onChange: onSeg,
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (seg == 'workout')
          _WorkoutPlansList(store: store)
        else
          _DietPlansList(store: store, goClients: goClients),
      ],
    );
  }
}

/// Prototype TStrip: radius18, py-3, label 10.5 uppercase, value 20/800.
Widget _tStrip(List<({String value, String label, IconData? icon})> items) =>
    Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: i > 0
                    ? const BoxDecoration(
                        border: Border(
                          left: BorderSide(color: FFColors.border),
                        ),
                      )
                    : null,
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (items[i].icon != null) ...[
                          Icon(items[i].icon, size: 12, color: FFColors.accent),
                          const SizedBox(width: FFDesign.spaceXs),
                        ],
                        Flexible(
                          child: Text(
                            items[i].label.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              letterSpacing: 0.315,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Text(
                      items[i].value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textSection,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

Widget _compactHead(String title) => ConstrainedBox(
  constraints: const BoxConstraints(minHeight: FFDesign.headerActionSize),
  child: Align(
    alignment: Alignment.centerLeft,
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: FFDesign.textSection,
        fontWeight: FontWeight.w800,
        height: 1.15,
        letterSpacing: -0.27,
      ),
    ),
  ),
);

Widget _newTemplatePill(VoidCallback onTap) => GestureDetector(
  onTap: onTap,
  child: Container(
    height: FFDesign.minTapTarget,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: Border.all(color: FFColors.border),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.plus, size: FFDesign.iconSm, color: FFColors.accent),
        SizedBox(width: FFDesign.spaceSm),
        Text(
          'New template',
          style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  ),
);

/// Prototype RotationPlanCard: lime glyph tile44/r13, title17/600,
/// subtitle13, muscle body h54, chevron18, card p-3.
Widget _rotationCard({
  required String title,
  required String subtitle,
  required List<String> muscles,
  required VoidCallback onTap,
  bool dimmed = false,
}) => Opacity(
  opacity: dimmed ? 0.55 : 1,
  child: GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: FFColors.accent,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: const Icon(
              LucideIcons.dumbbell,
              size: FFDesign.iconLg,
              color: FFColors.onAccent,
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textSection,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    letterSpacing: -0.255,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w500,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          FinalMuscleBody(muscles: muscles, height: 54),
          const SizedBox(width: FFDesign.spaceMd),
          const Icon(LucideIcons.chevronRight, size: 18, color: FFColors.muted),
        ],
      ),
    ),
  ),
);

/// Assigned-plan button card: client name on top, numbers only at
/// the bottom. Plan title/status live in the modal opened on tap.
Widget _planButtonCard({
  required String client,
  required List<({String value, String label})> numbers,
  required bool inactive,
  required VoidCallback onTap,
}) => Opacity(
  opacity: inactive ? 0.55 : 1,
  child: FFCard(
    flat: true,
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          client,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Divider(height: 1),
        const SizedBox(height: FFDesign.spaceMd),
        _numbersRow(numbers),
      ],
    ),
  ),
);

Widget _planSearchField(
  String hint,
  ValueChanged<String> onChanged,
) => TextField(
  textAlign: TextAlign.left,
  textAlignVertical: TextAlignVertical.center,
  onChanged: onChanged,
  textInputAction: TextInputAction.search,
  onSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
  style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
  decoration: InputDecoration(
    hintText: hint,
    isDense: true,
    constraints: const BoxConstraints(minHeight: 48),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 48),
    prefixIcon: const Icon(LucideIcons.search, size: 17, color: FFColors.muted),
    filled: true,
    fillColor: FFColors.well,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      borderSide: const BorderSide(color: FFColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      borderSide: const BorderSide(color: FFColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      borderSide: const BorderSide(color: FFColors.accent),
    ),
  ),
);

// ---------------------------------------------------------------- templates

/// Trainer-created templates live in store 'myTemplates' (kind workout |
/// diet), owned by this trainer login. Built-in templates stay as they
/// are — customising one saves the trainer's own copy in My templates.
List<Map<String, dynamic>> _myTemplates(FFStore store, String kind) => store
    .list('myTemplates')
    .where(
      (t) =>
          _s(t['kind']) == kind &&
          (_s(t['ownerPhone']).isEmpty || _s(t['ownerPhone']) == store.phone),
    )
    .toList();

class _TplW {
  const _TplW({
    required this.title,
    required this.focus,
    required this.minutes,
    required this.exercises,
    this.record,
  });
  final String title;
  final String focus;
  final int minutes;
  final List<Map<String, dynamic>> exercises;
  final Map<String, dynamic>? record;
  bool get mine => record != null;
}

class _TplD {
  const _TplD({
    required this.title,
    required this.focus,
    required this.meals,
    this.supplements = const [],
    this.record,
  });
  final String title;
  final String focus;
  final List<Map<String, dynamic>> meals;
  final List<Map<String, dynamic>> supplements;
  final Map<String, dynamic>? record;
  bool get mine => record != null;
  int get kcal => meals.fold(0, (a, m) => a + asInt(m['kcal']));
  double get protein => meals.fold(0.0, (a, m) => a + asDouble(m['protein']));
  double get carbs => meals.fold(0.0, (a, m) => a + asDouble(m['carbs']));
  double get fat => meals.fold(0.0, (a, m) => a + asDouble(m['fat']));
  double get fibre => meals.fold(0.0, (a, m) => a + asDouble(m['fibre']));
}

List<_TplW> _allWorkoutTemplates(FFStore store) => [
  for (final r in _myTemplates(store, 'workout'))
    _TplW(
      title: _s(r['title'], _s(r['name'], 'My template')),
      focus: _s(r['focus'], 'My template'),
      minutes: asInt(r['minutes'], 45),
      exercises: mapList(r['exercises']),
      record: r,
    ),
  for (final t in finalWorkoutTemplates)
    _TplW(
      title: t.name,
      focus: t.focus,
      minutes: t.minutes,
      exercises: [for (final e in t.exercises) e.toMap()],
    ),
];

List<_TplD> _allDietTemplates(FFStore store) => [
  for (final r in _myTemplates(store, 'diet'))
    _TplD(
      title: _s(r['title'], _s(r['name'], 'Diet template')),
      focus: _s(r['focus'], 'My template'),
      meals: mapList(r['meals']),
      supplements: mapList(r['supplements']),
      record: r,
    ),
  for (final t in finalDietTemplates)
    _TplD(
      title: t.name,
      focus: '',
      meals: [for (var i = 0; i < t.meals.length; i++) t.meals[i].toMap(i)],
    ),
];

void _deleteTemplate(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> record,
  String title,
  String kindLabel,
) {
  _askConfirm(
    context,
    title: 'Delete this template?',
    body:
        '"$title" will be removed from your templates. Plans already assigned to clients from it stay as they are.',
    confirmLabel: 'Delete template',
    onConfirm: () {
      final list = store.db['myTemplates'];
      if (list is List) list.remove(record);
      store.save();
      toast(context, '$kindLabel template "$title" deleted.');
    },
  );
}

String _uniqueTemplateTitle(FFStore store, String base, String kind) {
  final taken = <String>{
    for (final t
        in kind == 'workout'
            ? _allWorkoutTemplates(store).map((t) => t.title)
            : _allDietTemplates(store).map((t) => t.title))
      t.trim().toLowerCase(),
  };
  var title = '$base (mine)';
  for (var n = 2; taken.contains(title.toLowerCase()); n++) {
    title = '$base (mine $n)';
  }
  return title;
}

/// Assign a workout template to a client (prototype AssignPlanButton):
/// no duplicate plan in the rotation; replaces the client's own plan.
void _assignWorkoutTemplateSheet(BuildContext context, FFStore store, _TplW t) {
  final clients = store.enrolledClients;
  var phone = clients.isEmpty ? '' : '${clients.first['phone']}';
  var error = '';
  showFFSheet(
    context,
    title: 'Assign to client',
    child: StatefulBuilder(
      builder: (context, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${t.title} · ${t.exercises.length} exercises · ${t.minutes} min',
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w700,
              color: FFColors.muted,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          if (clients.isEmpty)
            const EmptyState(
              icon: LucideIcons.users,
              title: 'No clients yet',
              body: 'Clients appear here after enrolling in your package.',
            )
          else ...[
            _select(
              label: 'Assign to',
              value: phone,
              options: [
                for (final c in clients)
                  (value: '${c['phone']}', label: '${c['name']} · enrolled'),
              ],
              onChanged: (v) => setLocal(() {
                phone = v;
                error = '';
              }),
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                error,
                style: const TextStyle(
                  color: FFColors.danger,
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            _fullWidth(
              FilledButton(
                onPressed: () {
                  final name = _clientName(store, phone);
                  final duplicate = store
                      .trainerList('workoutPlans')
                      .any(
                        (pl) =>
                            _s(pl['clientPhone']) == phone &&
                            _s(pl['title']) == t.title &&
                            pl['active'] != false &&
                            pl['origin'] != 'self',
                      );
                  if (duplicate) {
                    setLocal(
                      () => error =
                          '$name already has ${t.title} in their rotation — revise it instead of assigning it again.',
                    );
                    return;
                  }
                  final replacesOwn = store
                      .list('workoutPlans')
                      .any(
                        (pl) =>
                            _s(pl['clientPhone']) == phone &&
                            pl['active'] != false &&
                            (pl['origin'] == 'self' || pl['selfPlan'] == true),
                      );
                  p2ReplaceOwn(store, 'workout', phone);
                  store.addTo('workoutPlans', <String, dynamic>{
                    'id': 'plan-${DateTime.now().microsecondsSinceEpoch}',
                    'clientPhone': phone,
                    'assignedName': name,
                    'trainerPhone': store.phone,
                    'assignedBy': store.myName,
                    'origin': 'trainer',
                    'title': t.title,
                    'focus': t.focus,
                    'minutes': t.minutes,
                    'exercises': t.exercises,
                    'date': todayKey(),
                    'day': _daysFull[DateTime.now().weekday - 1],
                    'active': true,
                    'version': 1,
                    'history': <dynamic>[],
                    'assignedAt': todayKey(),
                    'modifiedAt': todayKey(),
                    'sourceTemplate': t.title,
                  });
                  _notifyClient(
                    store,
                    phone,
                    'New workout plan',
                    '${t.title}${replacesOwn ? ' is ready. First session when you are.' : ''}',
                  );
                  store.save();
                  Navigator.pop(context);
                  toast(
                    context,
                    '${t.title} assigned to $name. It joins their rotation — one workout plan per day.${replacesOwn ? " $name's own workout plan has been automatically replaced." : ''}',
                  );
                },
                style: _limeStyle(),
                child: const Text(
                  'Assign to client',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Workout template detail (prototype PlanWorkoutsSheet for templates):
/// exercises inside, Assign is the one action; my templates can be
/// edited/deleted, built-ins customised into My templates.
void _workoutTemplateDetail(BuildContext context, FFStore store, _TplW t) {
  showFFSheet(
    context,
    title: t.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${t.exercises.length} exercises · ${t.minutes} min',
          style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: FFDesign.spaceXs),
        Text(
          [t.focus, if (t.mine) 'My template'].join(' · '),
          style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: Text(
                'Workouts inside',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            FinalMuscleBody(
              muscles: t.exercises
                  .map((e) => _s(e['muscle']))
                  .where((m) => m.isNotEmpty)
                  .toSet()
                  .toList(),
              height: 72,
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        for (var i = 0; i < t.exercises.length; i++) ...[
          if (i > 0) const SizedBox(height: FFDesign.spaceMd),
          _flatBox(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: FFColors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.onAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Text(
                        _s(t.exercises[i]['name'], 'Exercise'),
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: FFColors.muted,
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  [
                    if (_s(t.exercises[i]['muscle']).isNotEmpty)
                      _s(t.exercises[i]['muscle']),
                    '${mapList(t.exercises[i]['sets']).length} sets',
                    if (mapList(t.exercises[i]['setDetails']).isNotEmpty)
                      '× ${_s(mapList(t.exercises[i]['setDetails']).first['reps'], '10')} reps',
                  ].join(' · '),
                  style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        _fullWidth(
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _assignWorkoutTemplateSheet(context, store, t);
            },
            style: _limeStyle(),
            child: const Text('Assign to client', maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (t.mine)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _WorkoutBuilderPage(
                          store: store,
                          templateMode: true,
                          templateRecord: t.record,
                          template: _WorkoutTemplate(
                            title: t.title,
                            focus: t.focus,
                            minutes: t.minutes,
                            exercises: t.exercises,
                          ),
                        ),
                      ),
                    );
                  },
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.pencil, size: 15),
                  label: const Text(
                    'Edit template',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _deleteTemplate(
                      context,
                      store,
                      t.record!,
                      t.title,
                      'Workout',
                    );
                  },
                  style: _dangerStyle(),
                  icon: const Icon(LucideIcons.trash2, size: 15),
                  label: const Text('Delete', maxLines: 1, softWrap: false),
                ),
              ),
            ],
          )
        else ...[
          _fullWidth(
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _WorkoutBuilderPage(
                      store: store,
                      templateMode: true,
                      template: _WorkoutTemplate(
                        title: _uniqueTemplateTitle(store, t.title, 'workout'),
                        focus: t.focus,
                        minutes: t.minutes,
                        exercises: t.exercises,
                      ),
                    ),
                  ),
                );
              },
              style: _ghostStyle(),
              icon: const Icon(LucideIcons.pencil, size: 15),
              label: const Text(
                'Customise & save as my template',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          const Text(
            'Built-in template stays as it is — customising saves your own copy in My templates.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
          ),
        ],
      ],
    ),
  );
}

Map<String, dynamic>? _currentDietPlan(FFStore store, String phone) {
  Map<String, dynamic>? found;
  for (final d in store.list('dietPlans')) {
    if (_s(d['clientPhone']) == phone &&
        d['active'] != false &&
        d['replaced'] != true) {
      found = d;
    }
  }
  return found;
}

/// Assign / change a diet plan from a template (prototype
/// AssignDietTemplateSheet): client (or preset), start + end date,
/// previous plan stays in history.
void _assignDietTemplateSheet(
  BuildContext context,
  FFStore store,
  _TplD t, {
  String? presetPhone,
}) {
  final clients = store.enrolledClients;
  var phone =
      presetPhone ?? (clients.isEmpty ? '' : '${clients.first['phone']}');
  var startDate = todayKey();
  var endDate = _addDays(todayKey(), 29);
  var error = '';
  showFFSheet(
    context,
    title: 'Assign diet plan',
    child: StatefulBuilder(
      builder: (context, setLocal) {
        final name = _clientName(store, phone);
        final current = phone.isEmpty ? null : _currentDietPlan(store, phone);
        final changing =
            current != null &&
            current['origin'] != 'self' &&
            current['selfPlan'] != true;
        final replacesOwn =
            current != null &&
            (current['origin'] == 'self' || current['selfPlan'] == true);
        final periodDays = endDate.compareTo(startDate) >= 0
            ? _daysBetween(startDate, endDate) + 1
            : 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _flatBox(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: FFColors.accent,
                      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    ),
                    child: const Icon(
                      LucideIcons.salad,
                      size: FFDesign.iconMd,
                      color: FFColors.onAccent,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${t.focus.isNotEmpty ? '${t.focus} · ' : ''}${t.kcal} kcal/day · P ${t.protein.round()}g · ${t.meals.length} meals',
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
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            if (presetPhone != null) ...[
              _fieldLabel('Client'),
              Container(
                constraints: const BoxConstraints(minHeight: 52),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: FFColors.well,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ] else if (clients.isEmpty)
              const EmptyState(
                icon: LucideIcons.users,
                title: 'No clients yet',
                body: 'Clients appear here after enrolling in your package.',
              )
            else
              _select(
                label: 'Assign to client',
                value: phone,
                options: [
                  for (final c in clients)
                    (value: '${c['phone']}', label: '${c['name']} · enrolled'),
                ],
                onChanged: (v) => setLocal(() {
                  phone = v;
                  error = '';
                }),
              ),
            if (changing) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FFColors.warningBg,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(
                    color: FFColors.warning.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  'This changes $name\'s diet plan from "${_s(current['title'], 'current plan')}" to "${t.title}". The previous plan stays in history below.',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                    color: FFColors.warningPale,
                    height: 1.4,
                  ),
                ),
              ),
            ] else if (replacesOwn) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                '$name is following their own diet plan — this trainer plan automatically replaces it.',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                  color: FFColors.muted,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _dateField(
                          context: context,
                          label: 'Start date',
                          value: startDate,
                          onPick: (v) => setLocal(() {
                            startDate = v;
                            error = '';
                            if (endDate.compareTo(v) < 0) {
                              endDate = _addDays(
                                v,
                                periodDays > 0 ? periodDays - 1 : 29,
                              );
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: _dateField(
                          context: context,
                          label: 'End date',
                          value: endDate,
                          onPick: (v) => setLocal(() {
                            endDate = v;
                            error = '';
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      for (final d in [7, 14, 30, 60, 90]) ...[
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setLocal(() {
                              endDate = _addDays(startDate, d - 1);
                              error = '';
                            }),
                            child: Container(
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: periodDays == d
                                    ? FFColors.accentSoft2
                                    : FFColors.surface,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                border: Border.all(
                                  color: periodDays == d
                                      ? FFColors.accent
                                      : FFColors.border,
                                ),
                              ),
                              child: Text(
                                '$d days',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                  color: periodDays == d
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (d != 90) const SizedBox(width: FFDesign.spaceSm),
                      ],
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  if (periodDays > 0)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${fmtDate(startDate)} → ${fmtDate(endDate)}  ',
                            style: const TextStyle(
                              color: FFColors.accent2,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          TextSpan(
                            text:
                                '$periodDays day${periodDays == 1 ? '' : 's'} · meals ticked daily',
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.muted,
                      ),
                    )
                  else
                    const Text(
                      'Pick a start date and an end date on or after it.',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.warningSoft,
                      ),
                    ),
                ],
              ),
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                error,
                style: const TextStyle(
                  color: FFColors.danger,
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            _fullWidth(
              FilledButton(
                onPressed: () {
                  if (phone.isEmpty) {
                    setLocal(() => error = 'Select a client first.');
                    return;
                  }
                  if (endDate.compareTo(startDate) < 0) {
                    setLocal(
                      () => error = 'End date cannot be before the start date — pick an end date on or after the start date.',
                    );
                    return;
                  }
                  final meals =
                      t.meals.map((m) => Map<String, dynamic>.from(m)).toList()
                        ..sort(
                          (a, b) => _s(a['time']).compareTo(_s(b['time'])),
                        );
                  for (var i = 0; i < meals.length; i++) {
                    if (_s(meals[i]['title']).isEmpty) {
                      meals[i]['title'] = _mealTitle(meals[i], i);
                    }
                    meals[i]['slot'] = 'Meal ${i + 1}';
                  }
                  for (final p in store.list('dietPlans')) {
                    if (_s(p['clientPhone']) == phone && p['active'] != false) {
                      _pushPlanHistory(p);
                      p['active'] = false;
                      p['statusLabel'] = 'Replaced by new template plan';
                    }
                  }
                  store.addTo('dietPlans', <String, dynamic>{
                    'id': 'plan-${DateTime.now().microsecondsSinceEpoch}',
                    'clientPhone': phone,
                    'assignedName': name,
                    'trainerPhone': store.phone,
                    'assignedBy': store.myName,
                    'origin': 'trainer',
                    'source': 'trainer',
                    'sourceTemplate': t.title,
                    'title': t.title,
                    'focus': t.focus,
                    'meals': meals,
                    'supplements': t.supplements,
                    'startDate': startDate,
                    'endDate': endDate,
                    'active': true,
                    'version': 1,
                    'history': <dynamic>[],
                    'assignedAt': todayKey(),
                    'modifiedAt': todayKey(),
                  });
                  _notifyClient(
                    store,
                    phone,
                    changing ? 'Diet plan updated' : 'New diet plan',
                    '${t.title} · ${fmtDate(startDate)} → ${fmtDate(endDate)} — tick each meal in Diet.',
                  );
                  store.save();
                  Navigator.pop(context);
                  toast(
                    context,
                    changing
                        ? "$name's diet plan changed to ${t.title} · ${fmtDate(startDate)} → ${fmtDate(endDate)} ($periodDays day${periodDays == 1 ? '' : 's'}). The previous plan stays in history."
                        : '${t.title} assigned to $name · ${fmtDate(startDate)} → ${fmtDate(endDate)} ($periodDays day${periodDays == 1 ? '' : 's'}).${replacesOwn ? " It automatically replaces $name's own diet plan." : ''} They tick each meal in Diet — monitor their status in Assigned.',
                  );
                },
                style: _limeStyle(),
                child: Text(
                  changing ? 'Change diet plan' : 'Assign diet plan',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _fullWidth(
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: _ghostStyle(),
                child: const Text('Cancel', maxLines: 1, softWrap: false),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Change one client's diet plan from the template list (prototype
/// ChangeDietPlanSheet): pick a template, then start + end date.
void _changeDietPlanSheet(BuildContext context, FFStore store, String phone) {
  final name = _clientName(store, phone);
  final current = _currentDietPlan(store, phone);
  final changing =
      current != null &&
      current['origin'] != 'self' &&
      current['selfPlan'] != true;
  var query = '';
  showFFSheet(
    context,
    title: '${changing ? 'Change' : 'Assign'} diet plan · $name',
    child: StatefulBuilder(
      builder: (context, setLocal) {
        final q = query.trim().toLowerCase();
        final templates = _allDietTemplates(store)
            .where(
              (t) =>
                  q.isEmpty ||
                  '${t.title} ${t.focus}'.toLowerCase().contains(q),
            )
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              changing
                  ? 'Current plan: ${_s(current['title'], 'Diet plan')}. Pick a template to change it — you select the start and end date next.'
                  : 'Pick a diet template for $name — you select the start and end date next.',
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                color: FFColors.muted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _planSearchField(
              'Search templates, e.g. fat loss veg',
              (v) => setLocal(() => query = v),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            if (templates.isEmpty)
              const EmptyState(
                icon: LucideIcons.salad,
                title: 'No diet templates found',
                body: 'Try another search, or create your own template in Templates.',
              )
            else
              for (final t in templates) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Navigator.pop(context);
                    _assignDietTemplateSheet(
                      context,
                      store,
                      t,
                      presetPhone: phone,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      border: Border.all(color: FFColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: FFColors.accent,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          ),
                          child: const Icon(
                            LucideIcons.salad,
                            size: FFDesign.iconMd,
                            color: FFColors.onAccent,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${t.mine ? 'My template · ' : ''}${t.kcal} kcal/day · P ${t.protein.round()}g · ${t.meals.length} meals',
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
                        if (changing && _s(current['title']) == t.title) ...[
                          _miniPill(
                            'Current',
                            FFColors.accentSoft2,
                            FFColors.accent2,
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                        ],
                        const Icon(
                          LucideIcons.chevronRight,
                          size: 17,
                          color: FFColors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
              ],
          ],
        );
      },
    ),
  );
}

/// Diet template detail (prototype DietTemplateSheet): daily nutrition
/// card, meal timeline, assign / customise / edit / delete.
void _dietTemplateDetail(BuildContext context, FFStore store, _TplD t) {
  final meals = [...t.meals]
    ..sort((a, b) => _s(a['time']).compareTo(_s(b['time'])));
  showFFSheet(
    context,
    title: t.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FFCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Daily nutrition',
                          style: TextStyle(
                            fontSize: FFDesign.textSection,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          t.focus.isNotEmpty ? t.focus : 'Diet template',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${t.kcal}',
                        style: const TextStyle(
                          fontSize: FFDesign.textTitle,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent2,
                          height: 1,
                        ),
                      ),
                      const Text(
                        'Kcal / day',
                        style: TextStyle(fontSize: FFDesign.textBody, color: FFColors.muted),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                '${meals.length} meals a day · Fibre ${_fmt1(t.fibre)}g · estimates — customise after assigning',
                style: const TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                child: Row(
                  children: [
                    for (final seg in [
                      (t.protein * 4, FFColors.accent),
                      (t.carbs * 4, FFColors.warningSoft),
                      (t.fat * 9, const Color(0xFF7DD3FC)),
                    ])
                      Expanded(
                        flex: seg.$1 <= 0 ? 1 : seg.$1.round(),
                        child: Container(height: 10, color: seg.$2),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final m in [
                    ('Protein', t.protein),
                    ('Carbs', t.carbs),
                    ('Fats', t.fat),
                  ])
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${m.$1}: '),
                          TextSpan(
                            text: '${m.$2.round()}g',
                            style: const TextStyle(
                              color: FFColors.text,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        color: FFColors.muted,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        for (var i = 0; i < meals.length; i++) ...[
          FFCard(
            flat: true,
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _mealTitle(meals[i], i),
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  '${asInt(meals[i]['kcal'])} kcal · P:${_fmt1(asDouble(meals[i]['protein']))}g${_s(meals[i]['time']).isNotEmpty ? ' · ${_mealTimeLabel(_s(meals[i]['time']))}' : ''}',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w600,
                    color: FFColors.muted,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  _s(meals[i]['itemsText'], _s(meals[i]['name'], 'Meal items')),
                  style: const TextStyle(fontSize: FFDesign.textBody, height: 1.45),
                ),
                if (_s(meals[i]['alternative']).isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    'Alt · ${_s(meals[i]['alternative'])}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w700,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        for (final sup in t.supplements) ...[
          _flatBox(
            padding: const EdgeInsets.all(14),
            child: Text(
              '${_s(sup['name'])}${_s(sup['dose']).isNotEmpty ? ' · ${_s(sup['dose'])}' : ''} · By trainer',
              style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        _fullWidth(
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _assignDietTemplateSheet(context, store, t);
            },
            style: _limeStyle(),
            child: const Text('Assign to client', maxLines: 1, softWrap: false),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (t.mine)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _DietBuilderPage(
                          store: store,
                          templateMode: true,
                          templateRecord: t.record,
                          initialTitle: t.title,
                          initialFocus: t.focus,
                          initialMeals: t.meals,
                          initialSupplements: t.supplements,
                        ),
                      ),
                    );
                  },
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text(
                    'Edit template',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _deleteTemplate(context, store, t.record!, t.title, 'Diet');
                  },
                  style: _dangerStyle(),
                  icon: const Icon(LucideIcons.trash2, size: 14),
                  label: const Text('Delete', maxLines: 1, softWrap: false),
                ),
              ),
            ],
          )
        else
          _fullWidth(
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => _DietBuilderPage(
                      store: store,
                      templateMode: true,
                      initialTitle: _uniqueTemplateTitle(
                        store,
                        t.title,
                        'diet',
                      ),
                      initialFocus: t.focus,
                      initialMeals: t.meals,
                      initialSupplements: t.supplements,
                    ),
                  ),
                );
              },
              style: _ghostStyle(),
              icon: const Icon(LucideIcons.pencil, size: 14),
              label: const Text(
                'Save as my template',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          'Assigning sets a diet plan for the dates you select and replaces the client\'s own diet. They tick each meal in Diet; you monitor meals ticked and kcal eaten in Assigned.${t.mine ? ' Editing this template does not change diet plans already assigned.' : ''}',
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            color: FFColors.muted,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

class _WorkoutPlansList extends StatefulWidget {
  const _WorkoutPlansList({required this.store});
  final FFStore store;
  @override
  State<_WorkoutPlansList> createState() => _WorkoutPlansListState();
}

class _WorkoutPlansListState extends State<_WorkoutPlansList> {
  String _query = '';
  String _cat = 'All';

  String _statusOf(Map<String, dynamic> p) {
    final store = widget.store;
    final today = todayKey();
    if (p['active'] == false) return 'Deactivated';
    final d = _s(p['date']);
    if (store.workoutSessionFor(_s(p['clientPhone']), d) != null) {
      return 'Done';
    }
    if (d == today) return 'Today';
    if (d == _addDays(today, 1)) return 'Tomorrow';
    return d.compareTo(today) > 0 ? 'Upcoming' : 'Missed';
  }

  void _openPlan(Map<String, dynamic> p) {
    final store = widget.store;
    final phone = _s(p['clientPhone']);
    final exercises = mapList(p['exercises']);
    final muscles = exercises
        .map((x) => _s(x['muscle']))
        .where((m) => m.isNotEmpty)
        .toSet()
        .take(3)
        .toList();
    showFFSheet(
      context,
      title: _s(p['title'], 'Workout'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_clientName(store, phone)} · ${fmtDate(_s(p['date']))}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ),
              _miniPill(_statusOf(p), FFColors.accentSoft2, FFColors.accent2),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: _numbersRow([
                  (value: '${exercises.length}', label: 'Exercises'),
                  (
                    value: asInt(p['minutes']) > 0
                        ? '${asInt(p['minutes'])}'
                        : '—',
                    label: 'Minutes',
                  ),
                  (value: 'v${asInt(p['version'], 1)}', label: 'Version'),
                ]),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              FinalMuscleBody(muscles: muscles, height: 72),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (var i = 0; i < exercises.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: FFColors.accentSoft2,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _s(exercises[i]['name']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${_exercisePrescription(exercises[i])}${_restLabel(exercises[i]).isNotEmpty ? ' · rest ${_restLabel(exercises[i])}' : ''}',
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
                ],
              ),
            ),
          const SizedBox(height: FFDesign.spaceSm),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _WorkoutBuilderPage(
                          store: store,
                          clientPhone: phone,
                          plan: p,
                        ),
                      ),
                    );
                  },
                  style: _limeStyle(),
                  child: const Text('Revise', maxLines: 1, softWrap: false),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    p['active'] = p['active'] == false;
                    _notifyClient(
                      store,
                      phone,
                      p['active'] == true
                          ? 'Workout plan reactivated'
                          : 'Workout plan paused',
                      '${_s(p['title'])}${p['active'] == true ? ' — it is back in your plan.' : ' — your trainer will assign your next plan.'}',
                    );
                    store.save();
                    Navigator.pop(context);
                    toast(
                      context,
                      p['active'] == true
                          ? 'Plan reactivated.'
                          : 'Plan deactivated.',
                    );
                    setState(() {});
                  },
                  style: p['active'] == false ? _ghostStyle() : _dangerStyle(),
                  child: Text(
                    p['active'] == false ? 'Activate' : 'Deactivate',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = todayKey();
    final plans = store.trainerList('workoutPlans').toList();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final pl in plans) {
      groups.putIfAbsent(_s(pl['clientPhone']), () => []).add(pl);
    }
    final activeCount = plans.where((pl) => pl['active'] != false).length;
    final trainedToday = store
        .list('workoutSessions')
        .where((x) => x['date'] == today)
        .map((x) => _s(x['clientPhone']))
        .toSet()
        .length;
    const cats = [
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
    ];
    final allTemplates = _allWorkoutTemplates(store);
    final templates = allTemplates.where((t) {
      final hay =
          '${t.title} ${t.focus} ${t.exercises.map((e) => _s(e['name'])).join(' ')}'
              .toLowerCase();
      final q = _query.trim().toLowerCase();
      if (q.isNotEmpty && !q.split(RegExp(r'\s+')).every(hay.contains)) {
        return false;
      }
      if (_cat == 'All') return true;
      if (_cat == 'My templates') return t.mine;
      return hay.contains(_cat.toLowerCase());
    }).toList();

    void newTemplate() => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _WorkoutBuilderPage(store: store, templateMode: true),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _compactHead('Workout plans'),
        const SizedBox(height: FFDesign.spaceMd),
        _tStrip([
          (value: '${groups.length}', label: 'Clients with plans', icon: null),
          (value: '$activeCount', label: 'Active plans', icon: null),
          (value: '$trainedToday', label: 'Trained today', icon: null),
        ]),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          'Assigned (${plans.length})',
          style: const TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.24,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (plans.isEmpty)
          const EmptyState(
            icon: LucideIcons.dumbbell,
            title: 'No plans assigned',
            body: 'Assign a template below.',
          )
        else
          for (final entry in groups.entries) ...[
            Builder(
              builder: (context) {
                final clientPlans = entry.value;
                final active = clientPlans
                    .where((pl) => pl['active'] != false)
                    .toList();
                final done = active
                    .where(
                      (pl) =>
                          store.workoutSessionFor(entry.key, _s(pl['date'])) !=
                          null,
                    )
                    .length;
                final name = _clientName(store, entry.key);
                return GestureDetector(
                  onTap: () => showFFSheet(
                    context,
                    title: name,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _dotRow(
                              active.isEmpty ? 1 : active.length,
                              done,
                              size: 22,
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Text(
                              '$done of ${active.length} done this round',
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: FFDesign.spaceMd),
                        for (var i = 0; i < clientPlans.length; i++) ...[
                          if (i > 0) const SizedBox(height: FFDesign.spaceMd),
                          _rotationCard(
                            title: _s(clientPlans[i]['title'], 'Workout'),
                            subtitle:
                                '${mapList(clientPlans[i]['exercises']).length} exercises · ${_statusOf(clientPlans[i])}',
                            muscles: mapList(clientPlans[i]['exercises'])
                                .map((x) => _s(x['muscle']))
                                .where((m) => m.isNotEmpty)
                                .toSet()
                                .take(3)
                                .toList(),
                            dimmed: clientPlans[i]['active'] == false,
                            onTap: () {
                              Navigator.pop(context);
                              _openPlan(clientPlans[i]);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      border: Border.all(color: FFColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                  height: 1.375,
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceSm),
                              _dotRow(
                                active.isEmpty ? 1 : active.length,
                                done,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        const Icon(
                          LucideIcons.chevronRight,
                          size: 18,
                          color: FFColors.muted,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        const SizedBox(height: FFDesign.spaceXs),
        Row(
          children: [
            Expanded(
              child: Text(
                'Templates (${allTemplates.length})',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.24,
                ),
              ),
            ),
            _newTemplatePill(newTemplate),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _planSearchField(
          'Search templates…',
          (v) => setState(() => _query = v),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in cats) ...[
                _chip(c, _cat == c, () => setState(() => _cat = c)),
                const SizedBox(width: FFDesign.spaceSm),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (_query.isNotEmpty || _cat != 'All') ...[
          Text(
            '${templates.length} template${templates.length == 1 ? '' : 's'} found${_cat != 'All' ? ' in $_cat' : ''}${_query.isNotEmpty ? ' for “$_query”' : ''}',
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w600,
              color: FFColors.muted,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        if (templates.isEmpty)
          const EmptyState(
            icon: LucideIcons.dumbbell,
            title: 'No templates found',
            body: 'Try a different search, or create your own template.',
          )
        else
          for (final t in templates) ...[
            _rotationCard(
              title: t.title,
              subtitle: t.mine
                  ? '${t.exercises.length} exercises · My template'
                  : '${t.exercises.length} exercises · ${t.minutes} min',
              muscles: t.exercises
                  .map((e) => _s(e['muscle']))
                  .where((m) => m.isNotEmpty)
                  .toSet()
                  .take(3)
                  .toList(),
              onTap: () => _workoutTemplateDetail(context, store, t),
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
      ],
    );
  }
}

class _DietPlansList extends StatefulWidget {
  const _DietPlansList({required this.store, required this.goClients});
  final FFStore store;
  final VoidCallback goClients;
  @override
  State<_DietPlansList> createState() => _DietPlansListState();
}

class _DietPlansListState extends State<_DietPlansList> {
  String _query = '';
  String _cat = 'All';
  final _openMeals = <String>{};

  void _openPlan(Map<String, dynamic> p) {
    final store = widget.store;
    final phone = _s(p['clientPhone']);
    final meals = mapList(p['meals']);
    final inactive = p['active'] == false;
    showFFSheet(
      context,
      title: _s(p['title'], 'Diet plan'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _s(p['assignedName'], _clientName(store, phone)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w700,
              color: FFColors.muted,
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          _dietPeriodLine(p),
          const SizedBox(height: FFDesign.spaceMd),
          _numbersRow([
            (value: '${meals.length}', label: 'Meals'),
            (
              value: '${meals.fold(0, (a, m) => a + asInt(m['kcal']))}',
              label: 'Kcal / day',
            ),
            (value: 'v${asInt(p['version'], 1)}', label: 'Version'),
          ]),
          const SizedBox(height: FFDesign.spaceMd),
          for (var i = 0; i < meals.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _mealHeading(meals[i], i),
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent,
                          ),
                        ),
                        Text(
                          _s(meals[i]['name']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${asInt(meals[i]['kcal'])} kcal · P ${_fmt1(asDouble(meals[i]['protein']))}g',
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w700,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: FFDesign.spaceSm),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _DietBuilderPage(
                          store: store,
                          clientPhone: phone,
                          plan: p,
                        ),
                      ),
                    );
                  },
                  style: _limeStyle(),
                  child: const Text('Update', maxLines: 1, softWrap: false),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    p['active'] = inactive;
                    _notifyClient(
                      store,
                      phone,
                      p['active'] == true
                          ? 'Diet plan reactivated'
                          : 'Diet plan paused',
                      '${_s(p['title'])}${p['active'] == true ? ' — tick your meals in Diet.' : ' — your trainer will assign your next plan.'}',
                    );
                    store.save();
                    Navigator.pop(context);
                    toast(
                      context,
                      p['active'] == true
                          ? 'Diet plan reactivated.'
                          : 'Diet plan paused.',
                    );
                    setState(() {});
                  },
                  style: inactive ? _ghostStyle() : _dangerStyle(),
                  child: Text(
                    inactive ? 'Activate' : 'Deactivate',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final today = todayKey();
    final plans = store.trainerList('dietPlans').reversed.toList();
    final activePlans = plans.where((d) => d['active'] != false).toList();
    final clients = store.enrolledClients;
    Map<String, dynamic>? currentFor(String phone) {
      for (final d in activePlans) {
        if (_s(d['clientPhone']) == phone) return d;
      }
      return null;
    }

    final waiting = clients
        .where((c) => currentFor('${c['phone']}') == null)
        .length;
    final mealsTickedToday = clients.fold(0, (sum, c) {
      final phone = '${c['phone']}';
      final meals = mapList(store.dietPlanFor(phone, today)?['meals']);
      return sum +
          meals
              .where((m) => _mealLogFor(store, phone, today, m) != null)
              .length;
    });
    const cats = [
      'All',
      'My templates',
      'Fat loss',
      'Muscle gain',
      'High protein',
      'Veg',
      'Non-veg',
      'Balanced',
      'Home food',
    ];
    final allTemplates = _allDietTemplates(store);
    final templates = allTemplates.where((t) {
      if (_cat == 'My templates' && !t.mine) return false;
      if (_cat != 'All' &&
          _cat != 'My templates' &&
          !'${t.title} ${t.focus}'.toLowerCase().contains(_cat.toLowerCase())) {
        return false;
      }
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      final hay =
          '${t.title} ${t.focus} ${t.meals.map((m) => '${_s(m['itemsText'])} ${_s(m['name'])}').join(' ')}'
              .toLowerCase();
      return q.split(RegExp(r'\s+')).every(hay.contains);
    }).toList();

    void newTemplate() => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _DietBuilderPage(store: store, templateMode: true),
      ),
    );

    ButtonStyle compact(ButtonStyle base, {double font = FFDesign.textBody}) =>
        base.copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(0, FFDesign.minTapTarget)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
          textStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: font, fontWeight: FontWeight.w800, height: 1.2),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _compactHead('Diet plans'),
        const SizedBox(height: FFDesign.spaceMd),
        _tStrip([
          (value: '${activePlans.length}', label: 'Active plans', icon: null),
          (value: '$waiting', label: 'Waiting', icon: null),
          (value: '$mealsTickedToday', label: 'Meals ticked today', icon: null),
        ]),
        const SizedBox(height: FFDesign.spaceMd),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                'Assigned',
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.24,
                ),
              ),
            ),
            Flexible(
              child: Text(
                'Tap a client to monitor diet & comment',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (clients.isEmpty)
          const EmptyState(
            icon: LucideIcons.salad,
            title: 'No clients yet',
            body: 'Clients appear here after enrolling — then assign a diet template.',
          )
        else
          for (final c in clients) ...[
            Builder(
              builder: (context) {
                final phone = '${c['phone']}';
                final current = currentFor(phone);
                final assigned = current != null;
                final meals = mapList(current?['meals']);
                final ticked = meals
                    .where((m) => _mealLogFor(store, phone, today, m) != null)
                    .length;
                final plannedKcal = meals.fold(
                  0,
                  (a, m) => a + asInt(m['kcal']),
                );
                void openDiet() => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ClientDetailPage(
                      store: store,
                      client: c,
                      initialTab: 'diet',
                      dietOnly: true,
                    ),
                  ),
                );
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: assigned
                        ? FFColors.surface
                        : FFColors.warningBg,
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(
                      color: assigned
                          ? FFColors.border
                          : FFColors.warning.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: openDiet,
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: assigned
                                    ? FFColors.accent
                                    : FFColors.warning
                                          .withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                assigned
                                    ? LucideIcons.check
                                    : LucideIcons.salad,
                                size: assigned ? 17 : 16,
                                color: assigned
                                    ? FFColors.onAccent
                                    : FFColors.warningSoft,
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${c['name']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w700,
                                      height: 1.375,
                                    ),
                                  ),
                                  Text(
                                    current == null
                                        ? 'No diet plan yet'
                                        : _s(current['title'], 'Diet plan'),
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
                            const SizedBox(width: FFDesign.spaceMd),
                            _miniPill(
                              assigned ? 'Active' : 'Waiting',
                              assigned
                                  ? FFColors.accentSoft2
                                  : const Color(0xFF2A2105),
                              assigned
                                  ? FFColors.accent2
                                  : FFColors.warningSoft,
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            const Icon(
                              LucideIcons.chevronRight,
                              size: 17,
                              color: FFColors.muted,
                            ),
                          ],
                        ),
                      ),
                      if (current != null && meals.isNotEmpty) ...[
                        const SizedBox(height: FFDesign.spaceMd),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$ticked/${meals.length} meals ticked today',
                                style: TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w700,
                                  color: ticked == meals.length
                                      ? FFColors.accent2
                                      : FFColors.text,
                                ),
                              ),
                            ),
                            Text(
                              '$plannedKcal kcal · ${meals.isEmpty ? 0 : (ticked / meals.length * 100).round()}%',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: FFDesign.spaceSm),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          child: Container(
                            height: 8,
                            color: FFColors.barTrack,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: meals.isEmpty
                                  ? 0
                                  : ticked / meals.length,
                              child: Container(color: FFColors.accent),
                            ),
                          ),
                        ),
                        const SizedBox(height: FFDesign.spaceSm),
                        _dietPeriodLine(current),
                      ],
                      if (!assigned) ...[
                        const SizedBox(height: FFDesign.spaceMd),
                        FilledButton(
                          onPressed: () =>
                              _changeDietPlanSheet(context, store, phone),
                          style: compact(_limeStyle(), font: FFDesign.textBody).copyWith(
                            minimumSize: const WidgetStatePropertyAll(
                              Size(0, 44),
                            ),
                          ),
                          child: Text(
                            '+ Assign diet plan to ${c['name']}',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        const SizedBox(height: FFDesign.spaceSm),
        Row(
          children: [
            Expanded(
              child: Text(
                'Templates (${allTemplates.length})',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.24,
                ),
              ),
            ),
            _newTemplatePill(newTemplate),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _planSearchField(
          'Search templates, e.g. fat loss veg',
          (v) => setState(() => _query = v),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in cats) ...[
                _chip(
                  c,
                  _cat == c,
                  () => setState(() => _cat = c),
                  fontSize: FFDesign.textBody,
                  height: 40,
                ),
                const SizedBox(width: FFDesign.spaceSm),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (templates.isEmpty)
          EmptyState(
            icon: LucideIcons.salad,
            title: 'No diet templates found',
            body: _cat == 'My templates'
                ? 'Create your own diet template — it appears here, ready to assign to any client.'
                : 'Try another search or category, or create your own template.',
          )
        else
          for (final t in templates) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: FFColors.surface,
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _dietTemplateDetail(context, store, t),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: FFColors.accent,
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            ),
                            child: const Icon(
                              LucideIcons.salad,
                              size: FFDesign.iconMd,
                              color: FFColors.onAccent,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w700,
                                    height: 1.375,
                                  ),
                                ),
                                Text(
                                  '${t.mine ? 'My template · ' : ''}${t.kcal} kcal/day · P ${t.protein.round()}g · ${t.meals.length} meals',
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
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  FilledButton(
                    onPressed: () =>
                        _assignDietTemplateSheet(context, store, t),
                    style: compact(_limeStyle()),
                    child: const Text('Assign', maxLines: 1, softWrap: false),
                  ),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        const SizedBox(height: FFDesign.spaceSm),
        const Text(
          'Active diet plans',
          style: TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.24,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (activePlans.isEmpty)
          const EmptyState(
            icon: LucideIcons.salad,
            title: 'No active diet plan',
            body: 'Assign a diet template above to start a client\'s diet.',
          )
        else
          for (final d in activePlans) ...[
            Builder(
              builder: (context) {
                final meals = mapList(d['meals']);
                final key = '${d['id'] ?? identityHashCode(d)}';
                final open = _openMeals.contains(key);
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              _s(d['title'], 'Diet plan'),
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                                height: 1.375,
                                letterSpacing: -0.225,
                              ),
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          _miniPill(
                            'Active',
                            FFColors.accentSoft2,
                            FFColors.accent2,
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceXs),
                      Text(
                        'For ${_s(d['assignedName'], _clientName(store, _s(d['clientPhone'])))} · v${asInt(d['version'], 1)} · ${meals.length} meals · ${meals.fold(0, (a, m) => a + asInt(m['kcal']))} kcal/day',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          color: FFColors.muted,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      _dietPeriodLine(d),
                      const SizedBox(height: FFDesign.spaceMd),
                      Container(
                        padding: const EdgeInsets.only(top: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            top: BorderSide(color: FFColors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => _DietBuilderPage(
                                      store: store,
                                      clientPhone: _s(d['clientPhone']),
                                      plan: d,
                                    ),
                                  ),
                                ),
                                style: compact(_limeStyle()),
                                child: const Text(
                                  'Update',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _changeDietPlanSheet(
                                  context,
                                  store,
                                  _s(d['clientPhone']),
                                ),
                                style: compact(_ghostStyle(), font: FFDesign.textCaption),
                                child: const Text(
                                  'Change plan',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  d['active'] = false;
                                  _notifyClient(
                                    store,
                                    _s(d['clientPhone']),
                                    'Diet plan paused',
                                    '${_s(d['title'])} — your trainer will assign your next plan.',
                                  );
                                  store.save();
                                  toast(context, 'Diet plan paused.');
                                  setState(() {});
                                },
                                style: compact(_dangerStyle()),
                                child: const Text(
                                  'Deactivate',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      GestureDetector(
                        onTap: () => setState(
                          () => open
                              ? _openMeals.remove(key)
                              : _openMeals.add(key),
                        ),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 40),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: FFColors.surface,
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            border: Border.all(color: FFColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                open
                                    ? LucideIcons.chevronUp
                                    : LucideIcons.chevronDown,
                                size: 17,
                                color: FFColors.accent,
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              const Text(
                                'View meals',
                                style: TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (open) ...[
                        const SizedBox(height: FFDesign.spaceMd),
                        for (var i = 0; i < meals.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: _mealHeading(meals[i], i),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: FFColors.text,
                                          ),
                                        ),
                                        TextSpan(
                                          text:
                                              '${_s(meals[i]['time']).isNotEmpty ? ' · ${_s(meals[i]['time'])}' : ''} — ${_s(meals[i]['name'])}',
                                        ),
                                      ],
                                    ),
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                                Text(
                                  '${asInt(meals[i]['kcal'])} kcal · P ${_fmt1(asDouble(meals[i]['protein']))}g',
                                  style: const TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w700,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
      ],
    );
  }
}

// ---------------------------------------------------------------- workout builder

class _WorkoutTemplate {
  const _WorkoutTemplate({
    required this.title,
    this.focus = 'Personalised plan',
    this.minutes = 45,
    this.exercises = const [],
  });
  final String title;
  final String focus;
  final int minutes;
  final List<Map<String, dynamic>> exercises;
}

class _ExDraft {
  _ExDraft({
    String name = '',
    String rest = '60s',
    String instructions = '',
    this.demoType = '',
    String demoUrl = '',
    List<({String kg, String reps})>? sets,
  }) : name = TextEditingController(text: name),
       rest = TextEditingController(text: rest),
       instructions = TextEditingController(text: instructions),
       demoUrl = TextEditingController(text: demoUrl),
       sets =
           (sets ??
                   const [
                     (kg: '', reps: '10'),
                     (kg: '', reps: '10'),
                     (kg: '', reps: '10'),
                   ])
               .map(
                 (s) => (
                   kg: TextEditingController(text: s.kg),
                   reps: TextEditingController(text: s.reps),
                 ),
               )
               .toList();

  final TextEditingController name;
  final TextEditingController rest;
  final TextEditingController instructions;
  final TextEditingController demoUrl;
  String demoType;
  final List<({TextEditingController kg, TextEditingController reps})> sets;

  void dispose() {
    name.dispose();
    rest.dispose();
    instructions.dispose();
    demoUrl.dispose();
    for (final s in sets) {
      s.kg.dispose();
      s.reps.dispose();
    }
  }
}

class _WorkoutBuilderPage extends StatefulWidget {
  const _WorkoutBuilderPage({
    required this.store,
    this.clientPhone,
    this.plan,
    this.template,
    this.templateMode = false,
    this.templateRecord,
  });
  final FFStore store;
  final String? clientPhone;
  final Map<String, dynamic>? plan;
  final _WorkoutTemplate? template;

  /// Prototype template mode: build a reusable template (not assigned
  /// to anyone yet), saved to My templates.
  final bool templateMode;
  final Map<String, dynamic>? templateRecord;
  @override
  State<_WorkoutBuilderPage> createState() => _WorkoutBuilderPageState();
}

class _WorkoutBuilderPageState extends State<_WorkoutBuilderPage> {
  late final TextEditingController _title;
  late final TextEditingController _focus;
  late final TextEditingController _minutes;
  late String _phone;
  late String _date;
  late String _day;
  late final List<_ExDraft> _exs;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    final clients = widget.store.enrolledClients;
    _title = TextEditingController(
      text: _s(plan?['title'], widget.template?.title ?? ''),
    );
    _phone = _s(
      plan?['clientPhone'],
      widget.clientPhone ??
          (clients.isEmpty ? '' : '${clients.first['phone']}'),
    );
    _date = _s(plan?['date'], todayKey());
    _focus = TextEditingController(
      text: _s(plan?['focus'], widget.template?.focus ?? ''),
    );
    _minutes = TextEditingController(
      text: '${asInt(plan?['minutes'], widget.template?.minutes ?? 45)}',
    );
    _day = _daysFull.contains(_s(plan?['day']))
        ? _s(plan?['day'])
        : _daysFull[DateTime.now().weekday - 1];
    final source = plan != null
        ? mapList(plan['exercises'])
        : widget.template?.exercises ?? const <Map<String, dynamic>>[];
    _exs = source.isEmpty
        ? [_ExDraft()]
        : source.map((e) {
            final sets = _exSets(e);
            return _ExDraft(
              name: _s(e['name']),
              rest: _restLabel(e).isEmpty ? '60s' : _restLabel(e),
              instructions: _s(e['instructions']),
              demoType: _demoOf(e)?.type ?? '',
              demoUrl: _demoOf(e)?.url ?? '',
              sets: sets
                  .map((s) => (kg: s.kg > 0 ? _fmt1(s.kg) : '', reps: s.reps))
                  .toList(),
            );
          }).toList();
  }

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    _minutes.dispose();
    for (final e in _exs) {
      e.dispose();
    }
    super.dispose();
  }

  Future<void> _uploadDemo(int i) async {
    final ex = _exs[i];
    final picker = ImagePicker();
    final picked = ex.demoType == 'video'
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    final maxBytes = ex.demoType == 'video'
        ? 25 * 1024 * 1024
        : 5 * 1024 * 1024;
    if (await File(picked.path).length() > maxBytes) {
      setState(
        () => _error = ex.demoType == 'video'
            ? 'Video is too large — max 25 MB. Pick a shorter clip.'
            : 'File is too large — max 5 MB.',
      );
      return;
    }
    setState(() => ex.demoUrl.text = picked.path);
  }

  void _save() {
    final store = widget.store;
    if (!widget.templateMode && _phone.isEmpty) {
      setState(() => _error = 'No enrolled client to assign to yet.');
      return;
    }
    final named = _exs.where((x) => x.name.text.trim().isNotEmpty).toList();
    for (final x in named) {
      for (var si = 0; si < x.sets.length; si++) {
        final s = x.sets[si];
        if (s.reps.text.trim().isEmpty) {
          setState(
            () => _error =
                '"${x.name.text.trim()}" set ${si + 1}: mention how many reps for this set.',
          );
          return;
        }
        final kg = s.kg.text.trim();
        if (kg.isNotEmpty && !RegExp(r'^\d+(\.\d+)?$').hasMatch(kg)) {
          setState(
            () => _error =
                '"${x.name.text.trim()}" set ${si + 1}: weight must be a number in kg (e.g. 60), or leave it blank for bodyweight.',
          );
          return;
        }
      }
    }
    if (_title.text.trim().isEmpty || named.isEmpty) {
      setState(
        () => _error = widget.templateMode
            ? 'Add a template name and at least one exercise.'
            : 'Add a plan title and at least one exercise.',
      );
      return;
    }
    if (widget.templateMode) {
      final duplicate = _allWorkoutTemplates(store).any(
        (t) =>
            t.title.trim().toLowerCase() == _title.text.trim().toLowerCase() &&
            !identical(t.record, widget.templateRecord),
      );
      if (duplicate) {
        setState(
          () => _error =
              'A "${_title.text.trim()}" template already exists — give yours a different name, or edit that template instead.',
        );
        return;
      }
    }
    final exercises = named.map((x) {
      final demoUrl = x.demoUrl.text.trim();
      final demo = demoUrl.isEmpty
          ? null
          : _demoOf({'demoType': x.demoType, 'demoUrl': demoUrl});
      return <String, dynamic>{
        'name': x.name.text.trim(),
        'rest': _restSeconds({'rest': x.rest.text.trim()}),
        'instructions': x.instructions.text.trim(),
        'demo': demo?.url ?? '',
        'demoType': demo?.type ?? '',
        'demoUrl': demo?.url ?? '',
        'sets': x.sets
            .map(
              (s) => <String, dynamic>{
                'kg': double.tryParse(s.kg.text.trim()) ?? 0.0,
                'reps':
                    int.tryParse(
                      RegExp(r'\d+').firstMatch(s.reps.text)?.group(0) ?? '',
                    ) ??
                    10,
                'done': false,
              },
            )
            .toList(),
        'setDetails': x.sets
            .map(
              (s) => <String, dynamic>{
                'weight': s.kg.text.trim(),
                'reps': s.reps.text.trim(),
              },
            )
            .toList(),
      };
    }).toList();
    for (final e in exercises) {
      if (e['demoType'] == 'youtube' && _youtubeId(_s(e['demoUrl'])) == null) {
        setState(
          () => _error =
              '"${e['name']}": paste a valid YouTube link (youtube.com/watch, youtu.be or Shorts), or upload a video/GIF instead.',
        );
        return;
      }
      final url = _s(e['demoUrl']);
      if (url.isNotEmpty &&
          !url.startsWith('http') &&
          !url.startsWith('/') &&
          !url.startsWith('assets/exercises/media/') &&
          !File(url).existsSync()) {
        setState(
          () => _error =
              '"${e['name']}": the preview link must start with https:// — or upload the video/GIF instead.',
        );
        return;
      }
    }

    if (widget.templateMode) {
      final record = <String, dynamic>{
        'id':
            widget.templateRecord?['id'] ??
            'tpl-${DateTime.now().microsecondsSinceEpoch}',
        'kind': 'workout',
        'ownerPhone': store.phone,
        'title': _title.text.trim(),
        'name': _title.text.trim(),
        'focus': _focus.text.trim().isEmpty
            ? 'My template'
            : _focus.text.trim(),
        'minutes': int.tryParse(_minutes.text.trim()) ?? 45,
        'exercises': exercises,
        'byRole': 'trainer',
        'byName': store.myName,
        'createdAt': widget.templateRecord?['createdAt'] ?? todayKey(),
        'modifiedAt': todayKey(),
      };
      if (widget.templateRecord != null) {
        widget.templateRecord!.addAll(record);
      } else {
        store.addTo('myTemplates', record);
      }
      store.save();
      toast(
        context,
        widget.templateRecord != null
            ? 'Template "${_title.text.trim()}" updated — plans already assigned from it stay as they are.'
            : 'Template "${_title.text.trim()}" saved in My templates — assign it to any client from Templates.',
      );
      Navigator.pop(context);
      return;
    }
    final name = _clientName(store, _phone);
    final plan = widget.plan;
    // One assigned workout per day: a different plan already on that date
    // is replaced (history kept), never stacked.
    final sameDay = store.workoutPlanFor(_phone, _date);
    if (plan != null) {
      if (sameDay != null && !identical(sameDay, plan)) {
        _pushPlanHistory(sameDay);
        sameDay['active'] = false;
      }
      _pushPlanHistory(plan);
      plan['title'] = _title.text.trim();
      plan['focus'] = _focus.text.trim();
      plan['minutes'] = int.tryParse(_minutes.text.trim()) ?? 45;
      plan['day'] = _day;
      plan['exercises'] = exercises;
      plan['clientPhone'] = _phone;
      plan['assignedName'] = name;
      plan['assignedBy'] = store.myName;
      plan['date'] = _date;
      plan['active'] = true;
      _notifyClient(
        store,
        _phone,
        'Workout plan updated',
        '${_title.text.trim()} · ${fmtDate(_date)}',
      );
      store.save();
      toast(
        context,
        'Plan revised to version ${asInt(plan['version'], 1)} and assigned to $name. Previous version is kept in the plan history inside the client.',
      );
    } else if (sameDay != null) {
      _pushPlanHistory(sameDay);
      sameDay['title'] = _title.text.trim();
      sameDay['exercises'] = exercises;
      sameDay['assignedName'] = name;
      sameDay['assignedBy'] = store.myName;
      sameDay['active'] = true;
      _notifyClient(
        store,
        _phone,
        'New workout plan',
        '${_title.text.trim()} · ${fmtDate(_date)}',
      );
      store.save();
      toast(
        context,
        'Plan "${_title.text.trim()}" assigned to $name for ${fmtDate(_date)} — it replaces that day\'s earlier plan (kept in history). One workout plan per day.',
      );
    } else {
      p2ReplaceOwn(store, 'workout', _phone);
      store.addTo('workoutPlans', <String, dynamic>{
        'clientPhone': _phone,
        'assignedName': name,
        'date': _date,
        'title': _title.text.trim(),
        'focus': _focus.text.trim().isEmpty
            ? 'Personalised plan'
            : _focus.text.trim(),
        'minutes': int.tryParse(_minutes.text.trim()) ?? 45,
        'day': _day,
        'exercises': exercises,
        'assignedBy': store.myName,
        'active': true,
        'version': 1,
        'history': <dynamic>[],
        'origin': 'trainer',
        'assignedAt': todayKey(),
        'modifiedAt': todayKey(),
      });
      _notifyClient(
        store,
        _phone,
        'New workout plan',
        '${_title.text.trim()} · ${fmtDate(_date)}',
      );
      store.save();
      toast(
        context,
        'Plan "${_title.text.trim()}" assigned to $name for ${fmtDate(_date)} — one workout plan per day.',
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final clients = store.enrolledClients;
    final plan = widget.plan;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: _keyboardDismiss(
        FFBackground(
          child: SafeArea(
            bottom: false,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _builderHeader(
                  context,
                  widget.templateMode
                      ? widget.templateRecord != null
                            ? 'Edit template'
                            : 'Create template'
                      : plan != null
                      ? 'Revise plan (v${asInt(plan['version'], 1) + 1})'
                      : 'Create workout plan',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (!widget.templateMode && clients.isEmpty)
                  const EmptyState(
                    icon: LucideIcons.users,
                    title: 'Your first client is coming',
                    body: 'Plans can be assigned after a client enrolls in a package.',
                  )
                else ...[
                  if (widget.templateMode) ...[
                    const Text(
                      'Build a reusable template once, then assign it to any client from Templates — same sets, weights and previews every time.',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        color: FFColors.muted,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                  ],
                  FFField(
                    controller: _title,
                    label: widget.templateMode ? 'Template name' : 'Plan title',
                    hint: widget.templateMode
                        ? 'e.g. Chest Pump — Week 1'
                        : 'e.g. Upper Body — Week 1',
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  if (widget.templateMode)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: FFField(
                            controller: _focus,
                            label: 'Focus',
                            hint: 'e.g. Chest · Triceps',
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: FFField(
                            controller: _minutes,
                            label: 'Minutes',
                            hint: '45',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _select(
                            label: 'Assign to',
                            value: _phone,
                            options: [
                              for (final c in clients)
                                (
                                  value: '${c['phone']}',
                                  label: '${c['name']} · enrolled',
                                ),
                            ],
                            onChanged: (v) => setState(() => _phone = v),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: _select(
                            label: 'Day',
                            value: _day,
                            options: [
                              for (final d in _daysFull) (value: d, label: d),
                            ],
                            onChanged: (v) => setState(() => _day = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: FFField(
                            controller: _focus,
                            label: 'Focus',
                            hint: 'e.g. Chest · Triceps',
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: FFField(
                            controller: _minutes,
                            label: 'Minutes',
                            hint: '45',
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _dateField(
                      context: context,
                      label: 'Workout date',
                      value: _date,
                      onPick: (v) => setState(() => _date = v),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    const Text(
                      'One assigned workout for this date — the client records only this workout that day.',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        color: FFColors.muted,
                        height: 16 / 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  for (var i = 0; i < _exs.length; i++) ...[
                    _exerciseCard(i),
                    const SizedBox(height: FFDesign.spaceMd),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => setState(() => _exs.add(_ExDraft())),
                      style: _ghostStyle(),
                      child: const Text('+ Add exercise'),
                    ),
                  ),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.dangerBg,
                        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        border: Border.all(color: FFColors.dangerBorder),
                      ),
                      child: Text(
                        _error,
                        style: const TextStyle(
                          color: FFColors.dangerSoft,
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _save,
                      style: _limeStyle(),
                      child: Text(
                        widget.templateMode
                            ? widget.templateRecord != null
                                  ? 'Save template'
                                  : 'Create template'
                            : plan != null
                            ? 'Save revision'
                            : 'Save & assign plan',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _exerciseCard(int i) {
    final x = _exs[i];
    return FFCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Exercise ${i + 1}',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_exs.length > 1)
                GestureDetector(
                  onTap: () => setState(() {
                    _exs[i].dispose();
                    _exs.removeAt(i);
                  }),
                  child: const Icon(
                    LucideIcons.trash2,
                    size: 15,
                    color: FFColors.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          TextField(
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.center,
            controller: x.name,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
            decoration: _inputDeco('Exercise name'),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      LucideIcons.dumbbell,
                      size: 14,
                      color: FFColors.accent,
                    ),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Sets — add each set with its weight & reps',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.muted,
                          height: 16 / 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                const Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(
                        'Set',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w700,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Weight (kg)',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w700,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Reps',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w700,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 36),
                  ],
                ),
                for (var si = 0; si < x.sets.length; si++)
                  Padding(
                    padding: EdgeInsets.only(top: si == 0 ? 6 : 8),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: FFColors.accentSoft2,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${si + 1}',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w800,
                              color: FFColors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: TextField(
                            controller: x.sets[si].kg,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: TextInputAction.next,
                            textAlign: TextAlign.center,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              color: FFColors.text,
                            ),
                            decoration: _inputDeco('e.g. 60'),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: TextField(
                            controller: x.sets[si].reps,
                            textInputAction: TextInputAction.next,
                            textAlign: TextAlign.center,
                            textAlignVertical: TextAlignVertical.center,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              color: FFColors.text,
                            ),
                            decoration: _inputDeco('e.g. 12'),
                          ),
                        ),
                        SizedBox(
                          width: 36,
                          child: GestureDetector(
                            onTap: x.sets.length <= 1
                                ? null
                                : () => setState(() {
                                    x.sets[si].kg.dispose();
                                    x.sets[si].reps.dispose();
                                    x.sets.removeAt(si);
                                  }),
                            child: Icon(
                              LucideIcons.trash2,
                              size: 15,
                              color: x.sets.length <= 1
                                  ? FFColors.placeholder
                                  : FFColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => setState(() {
                        final last = x.sets.isEmpty
                            ? (kg: '', reps: '10')
                            : (
                                kg: x.sets.last.kg.text,
                                reps: x.sets.last.reps.text,
                              );
                        x.sets.add((
                          kg: TextEditingController(text: last.kg),
                          reps: TextEditingController(text: last.reps),
                        ));
                      }),
                      child: const Text(
                        '+ Add set',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Text(
                      '${x.sets.length} set${x.sets.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                const Text(
                  'Weight blank = bodyweight or not fixed. Reps can be 12, 8-10, 12 / leg or 45s.',
                  style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFField(
            controller: x.rest,
            label: 'Rest between sets',
            hint: 'e.g. 60s',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          TextField(
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.center,
            controller: x.instructions,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
            decoration: _inputDeco('Instructions (form cues)'),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(LucideIcons.video, size: 14, color: FFColors.accent),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Workout preview — video / GIF / YouTube',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.muted,
                          height: 16 / 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 112,
                      child: _select(
                        label: 'Preview type',
                        value:
                            x.demoType.isEmpty ||
                                x.demoType == 'bundled_animation'
                            ? 'none'
                            : x.demoType,
                        options: const [
                          (value: 'none', label: 'No preview'),
                          (value: 'youtube', label: 'YouTube'),
                          (value: 'video', label: 'Upload video'),
                          (value: 'gif', label: 'GIF'),
                          (value: 'image', label: 'Preview image'),
                        ],
                        onChanged: (v) =>
                            setState(() => x.demoType = v == 'none' ? '' : v),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _fieldLabel('Preview link'),
                          TextField(
                            textAlign: TextAlign.left,
                            textAlignVertical: TextAlignVertical.center,
                            controller: x.demoUrl,
                            enabled: x.demoType.isNotEmpty,
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              color: FFColors.text,
                            ),
                            decoration: _inputDeco(switch (x.demoType) {
                              'youtube' => 'Paste YouTube link…',
                              'video' => 'Paste video link or upload below…',
                              'gif' => 'Paste GIF link or upload below…',
                              'image' => 'Paste image link or upload below…',
                              'bundled_animation' =>
                                'Bundled exercise animation',
                              _ => 'Choose a preview type first',
                            }),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (const {'video', 'gif', 'image'}.contains(x.demoType)) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _uploadDemo(i),
                        style: _ghostStyle(),
                        icon: Icon(
                          x.demoType == 'video'
                              ? LucideIcons.video
                              : LucideIcons.imagePlus,
                          size: 15,
                          color: FFColors.accent,
                        ),
                        label: Text(
                          'Upload ${x.demoType == 'video'
                              ? 'video'
                              : x.demoType == 'gif'
                              ? 'GIF'
                              : 'preview image'}',
                        ),
                      ),
                      Text(
                        x.demoType == 'video'
                            ? 'Short clip, MP4/WebM/MOV, max 25 MB — loops for the user'
                            : 'Max 5 MB · stored on this device in the test build',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ),
                ],
                if (x.demoType == 'youtube')
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Plays embedded inside FitFreaker — the user never leaves the app.',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
                if (_demoOf({
                      'demoType': x.demoType,
                      'demoUrl': x.demoUrl.text.trim(),
                    }) !=
                    null) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  const Text(
                    'Preview — exactly what the user sees',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      color: FFColors.muted,
                      height: 16 / 12,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Builder(
                    builder: (context) {
                      final ex = <String, dynamic>{
                        'name': x.name.text.trim(),
                        'demoType': x.demoType,
                        'demoUrl': x.demoUrl.text.trim(),
                      };
                      final d = _demoOf(ex)!;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FinalExerciseAnimationCard(
                            exercise: ex,
                            attached:
                                d.type == 'youtube' ||
                                    d.type == 'bundled_animation'
                                ? null
                                : d.type == 'video'
                                ? _DemoVideo(url: d.url, name: x.name.text)
                                : ffStoredImage(
                                    d.url,
                                    width: double.infinity,
                                    height: 240,
                                  ),
                          ),
                          if (d.type == 'youtube' &&
                              _youtubeId(d.url) != null) ...[
                            const SizedBox(height: FFDesign.spaceMd),
                            FinalEmbeddedYouTube(videoId: _youtubeId(d.url)!),
                          ],
                        ],
                      );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextButton(
                      onPressed: () => setState(() {
                        x.demoType = '';
                        x.demoUrl.clear();
                      }),
                      style: _textActionStyle(color: FFColors.danger)
                          .copyWith(
                            textStyle: const WidgetStatePropertyAll(
                              TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                height: 16 / 12,
                              ),
                            ),
                          ),
                      child: const Text('Remove preview'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- food catalogue + AI estimate

/// Indian food catalogue (prototype FOODS). Values are estimates per serving.
typedef _Food = ({
  String name,
  String category,
  String serving,
  int kcal,
  double protein,
  double carbs,
  double fat,
  String alternative,
});

const _foods = <_Food>[
  (
    name: 'Idli + Sambar',
    category: 'South Indian',
    serving: '3 idli + 1 bowl sambar',
    kcal: 330,
    protein: 11,
    carbs: 58,
    fat: 5,
    alternative: 'Masala Dosa',
  ),
  (
    name: 'Masala Dosa',
    category: 'South Indian',
    serving: '1 dosa + chutney + sambar',
    kcal: 420,
    protein: 9,
    carbs: 62,
    fat: 14,
    alternative: 'Idli + Sambar',
  ),
  (
    name: 'Poha',
    category: 'Traditional',
    serving: '1 plate (150 g)',
    kcal: 300,
    protein: 7,
    carbs: 52,
    fat: 7,
    alternative: 'Upma',
  ),
  (
    name: 'Upma',
    category: 'Traditional',
    serving: '1 bowl (180 g)',
    kcal: 320,
    protein: 8,
    carbs: 50,
    fat: 9,
    alternative: 'Poha',
  ),
  (
    name: 'Oats with Milk',
    category: 'Vegetarian',
    serving: '40 g oats + 200 ml milk',
    kcal: 290,
    protein: 12,
    carbs: 42,
    fat: 8,
    alternative: 'Curd Rice',
  ),
  (
    name: 'Roti + Dal + Sabzi',
    category: 'North Indian',
    serving: '2 roti + 1 bowl dal + sabzi',
    kcal: 520,
    protein: 19,
    carbs: 78,
    fat: 14,
    alternative: 'Rice + Dal + Sabzi',
  ),
  (
    name: 'Rice + Dal + Sabzi',
    category: 'North Indian',
    serving: '1.5 cup rice + dal + sabzi',
    kcal: 560,
    protein: 18,
    carbs: 92,
    fat: 12,
    alternative: 'Roti + Dal + Sabzi',
  ),
  (
    name: 'Rajma + Rice + Curd',
    category: 'North Indian',
    serving: '1 bowl rajma + 1.5 cup rice',
    kcal: 600,
    protein: 22,
    carbs: 95,
    fat: 13,
    alternative: 'Roti + Dal + Sabzi',
  ),
  (
    name: 'Paneer Bhurji + Roti',
    category: 'High-protein',
    serving: '100 g paneer + 2 roti',
    kcal: 540,
    protein: 30,
    carbs: 42,
    fat: 26,
    alternative: 'Tofu Stir-fry + Rice',
  ),
  (
    name: 'Tofu Stir-fry + Rice',
    category: 'Vegan',
    serving: '120 g tofu + 1 cup rice',
    kcal: 470,
    protein: 24,
    carbs: 55,
    fat: 16,
    alternative: 'Sprouts Salad',
  ),
  (
    name: 'Egg Omelette + Toast',
    category: 'High-protein',
    serving: '3 eggs + 2 toast',
    kcal: 410,
    protein: 24,
    carbs: 30,
    fat: 20,
    alternative: 'Paneer Bhurji + Roti',
  ),
  (
    name: 'Grilled Chicken + Rice',
    category: 'Non-vegetarian',
    serving: '150 g chicken + 1 cup rice',
    kcal: 580,
    protein: 48,
    carbs: 58,
    fat: 14,
    alternative: 'Chicken Curry + Roti',
  ),
  (
    name: 'Chicken Curry + Roti',
    category: 'Non-vegetarian',
    serving: '150 g chicken + 2 roti',
    kcal: 600,
    protein: 44,
    carbs: 50,
    fat: 22,
    alternative: 'Grilled Chicken + Rice',
  ),
  (
    name: 'Sprouts Salad',
    category: 'Vegan',
    serving: '1 bowl (150 g)',
    kcal: 210,
    protein: 13,
    carbs: 30,
    fat: 4,
    alternative: 'Roasted Chana + Buttermilk',
  ),
  (
    name: 'Curd Rice',
    category: 'South Indian',
    serving: '1 bowl (250 g)',
    kcal: 380,
    protein: 10,
    carbs: 60,
    fat: 10,
    alternative: 'Rice + Dal + Sabzi',
  ),
  (
    name: 'Roasted Chana + Buttermilk',
    category: 'Snacks',
    serving: '50 g chana + 200 ml buttermilk',
    kcal: 240,
    protein: 12,
    carbs: 32,
    fat: 6,
    alternative: 'Sprouts Salad',
  ),
  (
    name: 'Whey Protein Shake',
    category: 'High-protein',
    serving: '1 scoop + water',
    kcal: 120,
    protein: 24,
    carbs: 3,
    fat: 2,
    alternative: 'Egg Omelette + Toast',
  ),
  (
    name: 'Dal + Quinoa + Veg',
    category: 'Vegetarian',
    serving: '1 bowl dal + 1 cup quinoa',
    kcal: 510,
    protein: 24,
    carbs: 68,
    fat: 13,
    alternative: 'Roti + Dal + Sabzi',
  ),
];

bool _foodVeg(_Food f) =>
    f.category != 'Non-vegetarian' &&
    !RegExp(r'egg|chicken|fish|mutton', caseSensitive: false).hasMatch(f.name);

const _microSections = <({String title, List<(String, String, String)> rows})>[
  (
    title: 'Carbs',
    rows: [
      ('Total Sugar', 'totalSugar', 'g'),
      ('Added Sugar', 'addedSugar', 'g'),
      ('Dietary Fiber', 'fibre', 'g'),
    ],
  ),
  (
    title: 'Fat',
    rows: [
      ('Saturated fat', 'saturatedFat', 'g'),
      ('Unsaturated fat', 'unsaturatedFat', 'g'),
      ('Trans fat', 'transFat', 'g'),
    ],
  ),
  (
    title: 'Vitamins',
    rows: [
      ('Vitamin A', 'vitaminA_mcg', 'µg'),
      ('Vitamin B7 (Biotin)', 'vitaminB7_mcg', 'µg'),
      ('Vitamin C', 'vitaminC_mg', 'mg'),
      ('Vitamin D', 'vitaminD_mcg', 'µg'),
      ('Vitamin B12', 'vitaminB12_mcg', 'µg'),
      ('Folate', 'folate_mcg', 'µg'),
    ],
  ),
  (
    title: 'Minerals',
    rows: [
      ('Calcium', 'calcium_mg', 'mg'),
      ('Iron', 'iron_mg', 'mg'),
      ('Magnesium', 'magnesium_mg', 'mg'),
      ('Potassium', 'potassium_mg', 'mg'),
      ('Zinc', 'zinc_mg', 'mg'),
      ('Sodium', 'sodium_mg', 'mg'),
    ],
  ),
];

Map<String, double> _sumMicros(List<Map<String, dynamic>> items) {
  final out = <String, double>{};
  for (final it in items) {
    final micros = it['micros'];
    if (micros is Map) {
      micros.forEach((k, v) {
        out['$k'] = (out['$k'] ?? 0) + asDouble(v);
      });
    }
    // Flat fibre on the item itself counts too.
    if (asDouble(it['fibre']) > 0 &&
        (micros is! Map || micros['fibre'] == null)) {
      out['fibre'] = (out['fibre'] ?? 0) + asDouble(it['fibre']);
    }
  }
  return out;
}

void _showMicros(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<Map<String, dynamic>> items,
}) {
  final micros = _sumMicros(items);
  showFFSheet(
    context,
    title: title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          subtitle,
          style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          children: [
            for (final (label, key) in const [
              ('Protein', 'protein'),
              ('Carbs', 'carbs'),
              ('Fats', 'fat'),
            ]) ...[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Text(
                    '$label: ${_fmt1(items.fold(0.0, (a, i) => a + asDouble(i[key])))} g',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (key != 'fat') const SizedBox(width: FFDesign.spaceSm),
            ],
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (micros.isEmpty)
          const Text(
            'Nothing here yet — build a meal with the advanced builder and its micronutrients will appear here.',
            style: TextStyle(color: FFColors.muted),
          )
        else
          for (final section in _microSections) ...[
            Text(
              section.title.toUpperCase(),
              style: const TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.88,
                color: FFColors.accent2,
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            for (final row in section.rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.$1,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    Text(
                      '${_fmt1(micros[row.$2] ?? 0)} ${row.$3}',
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        const Text(
          'Micronutrient values are AI estimates for the planned quantity — actual values vary by recipe, brand and cooking method.',
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            color: FFColors.muted,
            height: 16 / 12,
          ),
        ),
      ],
    ),
  );
}

/// Micronutrient profile per ~300 kcal, scaled by the item's calories.
/// On-device AI estimate — labelled as an estimate wherever shown.
Map<String, double> _microsFor(String profile, double kcal, double fat) {
  const profiles = <String, Map<String, double>>{
    'dairy': {
      'calcium_mg': 320,
      'vitaminB12_mcg': 1.1,
      'vitaminD_mcg': 1.2,
      'potassium_mg': 380,
      'sodium_mg': 140,
      'totalSugar': 12,
    },
    'egg': {
      'vitaminD_mcg': 2.2,
      'vitaminB12_mcg': 1.6,
      'vitaminA_mcg': 160,
      'vitaminB7_mcg': 15,
      'iron_mg': 1.8,
      'zinc_mg': 1.3,
      'sodium_mg': 140,
    },
    'chicken': {
      'vitaminB12_mcg': 0.6,
      'zinc_mg': 2.4,
      'iron_mg': 1.2,
      'potassium_mg': 420,
      'magnesium_mg': 40,
      'sodium_mg': 110,
    },
    'fish': {
      'vitaminD_mcg': 6,
      'vitaminB12_mcg': 3.2,
      'calcium_mg': 90,
      'potassium_mg': 460,
      'zinc_mg': 1.1,
      'sodium_mg': 120,
    },
    'paneer': {
      'calcium_mg': 420,
      'vitaminB12_mcg': 0.9,
      'vitaminD_mcg': 0.8,
      'zinc_mg': 1.4,
      'sodium_mg': 160,
    },
    'legume': {
      'iron_mg': 3.4,
      'folate_mcg': 180,
      'magnesium_mg': 80,
      'potassium_mg': 520,
      'zinc_mg': 1.6,
      'calcium_mg': 70,
      'sodium_mg': 220,
    },
    'grain': {
      'iron_mg': 1.6,
      'magnesium_mg': 60,
      'folate_mcg': 60,
      'zinc_mg': 1.2,
      'potassium_mg': 220,
      'sodium_mg': 180,
    },
    'rice': {
      'magnesium_mg': 35,
      'potassium_mg': 120,
      'folate_mcg': 25,
      'sodium_mg': 60,
    },
    'veg': {
      'vitaminC_mg': 38,
      'vitaminA_mcg': 220,
      'folate_mcg': 90,
      'potassium_mg': 480,
      'iron_mg': 1.4,
      'calcium_mg': 80,
      'sodium_mg': 160,
    },
    'greens': {
      'vitaminC_mg': 45,
      'vitaminA_mcg': 420,
      'folate_mcg': 160,
      'iron_mg': 2.8,
      'calcium_mg': 180,
      'potassium_mg': 560,
      'magnesium_mg': 70,
    },
    'fruit': {
      'vitaminC_mg': 52,
      'potassium_mg': 440,
      'folate_mcg': 45,
      'vitaminA_mcg': 90,
      'totalSugar': 18,
    },
    'nuts': {
      'magnesium_mg': 110,
      'zinc_mg': 2.2,
      'iron_mg': 1.8,
      'potassium_mg': 380,
      'calcium_mg': 90,
      'vitaminB7_mcg': 12,
    },
    'whey': {
      'calcium_mg': 180,
      'vitaminB12_mcg': 0.8,
      'potassium_mg': 220,
      'sodium_mg': 120,
    },
    'sugar': {'totalSugar': 24, 'addedSugar': 24},
    'generic': {
      'iron_mg': 1.2,
      'calcium_mg': 60,
      'potassium_mg': 260,
      'magnesium_mg': 35,
      'vitaminC_mg': 8,
      'sodium_mg': 240,
    },
  };
  final base = profiles[profile] ?? profiles['generic']!;
  final scale = kcal / 300;
  final out = <String, double>{
    for (final e in base.entries) e.key: (e.value * scale * 10).round() / 10,
    'saturatedFat': (fat * 0.35 * 10).round() / 10,
    'unsaturatedFat': (fat * 0.6 * 10).round() / 10,
    'transFat': 0,
  };
  return out;
}

typedef _AiFood = ({
  List<String> keys,
  String name,
  String unit,
  double kcal,
  double protein,
  double carbs,
  double fat,
  double fibre,
  bool veg,
  String profile,
  double per100, // kcal per 100 g/ml when weighed, 0 = serving only
});

/// On-device AI food knowledge: common Indian items, per stated serving.
/// Free text is parsed for quantity/unit, matched here, and scaled.
const _aiFoods = <_AiFood>[
  (
    keys: ['grilled chicken', 'chicken breast'],
    name: 'Grilled Chicken',
    unit: 'serving (150 g)',
    kcal: 250,
    protein: 46,
    carbs: 0,
    fat: 6,
    fibre: 0,
    veg: false,
    profile: 'chicken',
    per100: 165,
  ),
  (
    keys: ['chicken curry'],
    name: 'Chicken Curry',
    unit: 'bowl',
    kcal: 320,
    protein: 32,
    carbs: 10,
    fat: 17,
    fibre: 2,
    veg: false,
    profile: 'chicken',
    per100: 180,
  ),
  (
    keys: ['chicken'],
    name: 'Chicken',
    unit: 'serving (150 g)',
    kcal: 280,
    protein: 38,
    carbs: 2,
    fat: 12,
    fibre: 0,
    veg: false,
    profile: 'chicken',
    per100: 190,
  ),
  (
    keys: ['egg white'],
    name: 'Egg Whites',
    unit: 'piece',
    kcal: 17,
    protein: 3.6,
    carbs: 0.2,
    fat: 0.1,
    fibre: 0,
    veg: false,
    profile: 'egg',
    per100: 52,
  ),
  (
    keys: ['boiled egg', 'egg'],
    name: 'Egg',
    unit: 'piece',
    kcal: 78,
    protein: 6.3,
    carbs: 0.6,
    fat: 5.3,
    fibre: 0,
    veg: false,
    profile: 'egg',
    per100: 155,
  ),
  (
    keys: ['omelette', 'omlette'],
    name: 'Egg Omelette',
    unit: 'serving (3 eggs)',
    kcal: 260,
    protein: 19,
    carbs: 2,
    fat: 20,
    fibre: 0,
    veg: false,
    profile: 'egg',
    per100: 190,
  ),
  (
    keys: ['paneer'],
    name: 'Paneer',
    unit: 'serving (100 g)',
    kcal: 265,
    protein: 18,
    carbs: 4,
    fat: 20,
    fibre: 0,
    veg: true,
    profile: 'paneer',
    per100: 265,
  ),
  (
    keys: ['tofu'],
    name: 'Tofu',
    unit: 'serving (120 g)',
    kcal: 145,
    protein: 15,
    carbs: 4,
    fat: 8,
    fibre: 2,
    veg: true,
    profile: 'legume',
    per100: 120,
  ),
  (
    keys: ['whey', 'protein shake', 'protein powder'],
    name: 'Whey Protein Shake',
    unit: 'scoop',
    kcal: 120,
    protein: 24,
    carbs: 3,
    fat: 2,
    fibre: 0,
    veg: true,
    profile: 'whey',
    per100: 400,
  ),
  (
    keys: ['fish', 'salmon', 'tuna', 'pomfret', 'rohu'],
    name: 'Fish',
    unit: 'serving (150 g)',
    kcal: 230,
    protein: 34,
    carbs: 0,
    fat: 10,
    fibre: 0,
    veg: false,
    profile: 'fish',
    per100: 155,
  ),
  (
    keys: ['mutton', 'lamb'],
    name: 'Mutton Curry',
    unit: 'bowl',
    kcal: 380,
    protein: 28,
    carbs: 8,
    fat: 26,
    fibre: 2,
    veg: false,
    profile: 'chicken',
    per100: 250,
  ),
  (
    keys: ['prawn', 'shrimp'],
    name: 'Prawns',
    unit: 'serving (150 g)',
    kcal: 150,
    protein: 30,
    carbs: 2,
    fat: 2,
    fibre: 0,
    veg: false,
    profile: 'fish',
    per100: 100,
  ),
  (
    keys: ['idli'],
    name: 'Idli',
    unit: 'piece',
    kcal: 58,
    protein: 2,
    carbs: 12,
    fat: 0.4,
    fibre: 1,
    veg: true,
    profile: 'rice',
    per100: 145,
  ),
  (
    keys: ['masala dosa'],
    name: 'Masala Dosa',
    unit: 'piece',
    kcal: 420,
    protein: 9,
    carbs: 62,
    fat: 14,
    fibre: 4,
    veg: true,
    profile: 'grain',
    per100: 210,
  ),
  (
    keys: ['dosa'],
    name: 'Dosa',
    unit: 'piece',
    kcal: 240,
    protein: 5,
    carbs: 38,
    fat: 7,
    fibre: 2,
    veg: true,
    profile: 'grain',
    per100: 200,
  ),
  (
    keys: ['sambar'],
    name: 'Sambar',
    unit: 'bowl',
    kcal: 140,
    protein: 6,
    carbs: 20,
    fat: 4,
    fibre: 5,
    veg: true,
    profile: 'legume',
    per100: 70,
  ),
  (
    keys: ['poha'],
    name: 'Poha',
    unit: 'plate',
    kcal: 300,
    protein: 7,
    carbs: 52,
    fat: 7,
    fibre: 3,
    veg: true,
    profile: 'grain',
    per100: 200,
  ),
  (
    keys: ['upma'],
    name: 'Upma',
    unit: 'bowl',
    kcal: 320,
    protein: 8,
    carbs: 50,
    fat: 9,
    fibre: 4,
    veg: true,
    profile: 'grain',
    per100: 178,
  ),
  (
    keys: ['oats', 'oatmeal'],
    name: 'Oats with Milk',
    unit: 'bowl',
    kcal: 290,
    protein: 12,
    carbs: 42,
    fat: 8,
    fibre: 6,
    veg: true,
    profile: 'grain',
    per100: 120,
  ),
  (
    keys: ['roti', 'chapati', 'phulka'],
    name: 'Roti',
    unit: 'piece',
    kcal: 105,
    protein: 3.5,
    carbs: 19,
    fat: 1.5,
    fibre: 3,
    veg: true,
    profile: 'grain',
    per100: 300,
  ),
  (
    keys: ['paratha'],
    name: 'Paratha',
    unit: 'piece',
    kcal: 260,
    protein: 6,
    carbs: 36,
    fat: 10,
    fibre: 4,
    veg: true,
    profile: 'grain',
    per100: 320,
  ),
  (
    keys: ['naan'],
    name: 'Naan',
    unit: 'piece',
    kcal: 290,
    protein: 8,
    carbs: 48,
    fat: 7,
    fibre: 2,
    veg: true,
    profile: 'grain',
    per100: 310,
  ),
  (
    keys: ['bread', 'toast'],
    name: 'Bread',
    unit: 'slice',
    kcal: 80,
    protein: 3,
    carbs: 14,
    fat: 1.2,
    fibre: 1.5,
    veg: true,
    profile: 'grain',
    per100: 265,
  ),
  (
    keys: ['brown rice'],
    name: 'Brown Rice',
    unit: 'cup',
    kcal: 215,
    protein: 5,
    carbs: 45,
    fat: 1.8,
    fibre: 3.5,
    veg: true,
    profile: 'rice',
    per100: 112,
  ),
  (
    keys: ['rice', 'biryani'],
    name: 'Rice',
    unit: 'cup',
    kcal: 205,
    protein: 4.3,
    carbs: 45,
    fat: 0.4,
    fibre: 0.6,
    veg: true,
    profile: 'rice',
    per100: 130,
  ),
  (
    keys: ['quinoa'],
    name: 'Quinoa',
    unit: 'cup',
    kcal: 222,
    protein: 8,
    carbs: 39,
    fat: 3.6,
    fibre: 5,
    veg: true,
    profile: 'grain',
    per100: 120,
  ),
  (
    keys: ['dal', 'daal', 'lentil'],
    name: 'Dal',
    unit: 'bowl',
    kcal: 190,
    protein: 11,
    carbs: 28,
    fat: 4,
    fibre: 8,
    veg: true,
    profile: 'legume',
    per100: 105,
  ),
  (
    keys: ['rajma'],
    name: 'Rajma',
    unit: 'bowl',
    kcal: 230,
    protein: 13,
    carbs: 36,
    fat: 4,
    fibre: 10,
    veg: true,
    profile: 'legume',
    per100: 128,
  ),
  (
    keys: ['chole', 'chana masala', 'chickpea'],
    name: 'Chole',
    unit: 'bowl',
    kcal: 260,
    protein: 12,
    carbs: 38,
    fat: 7,
    fibre: 11,
    veg: true,
    profile: 'legume',
    per100: 150,
  ),
  (
    keys: ['roasted chana', 'chana'],
    name: 'Roasted Chana',
    unit: 'serving (50 g)',
    kcal: 190,
    protein: 10,
    carbs: 28,
    fat: 3,
    fibre: 8,
    veg: true,
    profile: 'legume',
    per100: 380,
  ),
  (
    keys: ['sprouts', 'moong'],
    name: 'Sprouts Salad',
    unit: 'bowl',
    kcal: 210,
    protein: 13,
    carbs: 30,
    fat: 4,
    fibre: 8,
    veg: true,
    profile: 'legume',
    per100: 140,
  ),
  (
    keys: ['sabzi', 'vegetable curry', 'veg curry', 'bhindi', 'aloo gobi'],
    name: 'Sabzi',
    unit: 'bowl',
    kcal: 150,
    protein: 4,
    carbs: 18,
    fat: 7,
    fibre: 5,
    veg: true,
    profile: 'veg',
    per100: 95,
  ),
  (
    keys: ['palak', 'spinach', 'saag'],
    name: 'Palak / Greens',
    unit: 'bowl',
    kcal: 110,
    protein: 6,
    carbs: 10,
    fat: 5,
    fibre: 5,
    veg: true,
    profile: 'greens',
    per100: 75,
  ),
  (
    keys: ['salad'],
    name: 'Salad',
    unit: 'bowl',
    kcal: 90,
    protein: 3,
    carbs: 14,
    fat: 2.5,
    fibre: 4,
    veg: true,
    profile: 'veg',
    per100: 60,
  ),
  (
    keys: ['curd rice'],
    name: 'Curd Rice',
    unit: 'bowl',
    kcal: 380,
    protein: 10,
    carbs: 60,
    fat: 10,
    fibre: 2,
    veg: true,
    profile: 'dairy',
    per100: 152,
  ),
  (
    keys: ['curd', 'yogurt', 'yoghurt', 'dahi'],
    name: 'Curd',
    unit: 'bowl (200 g)',
    kcal: 125,
    protein: 7,
    carbs: 9,
    fat: 6,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 62,
  ),
  (
    keys: ['greek yogurt'],
    name: 'Greek Yogurt',
    unit: 'cup (170 g)',
    kcal: 100,
    protein: 17,
    carbs: 6,
    fat: 0.7,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 59,
  ),
  (
    keys: ['buttermilk', 'chaas'],
    name: 'Buttermilk',
    unit: 'glass (200 ml)',
    kcal: 60,
    protein: 3.5,
    carbs: 6,
    fat: 2,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 30,
  ),
  (
    keys: ['milk'],
    name: 'Milk',
    unit: 'glass (200 ml)',
    kcal: 130,
    protein: 6.6,
    carbs: 10,
    fat: 6.5,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 65,
  ),
  (
    keys: ['cheese'],
    name: 'Cheese',
    unit: 'slice',
    kcal: 85,
    protein: 5,
    carbs: 1,
    fat: 7,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 400,
  ),
  (
    keys: ['peanut butter'],
    name: 'Peanut Butter',
    unit: 'tbsp',
    kcal: 95,
    protein: 4,
    carbs: 3.5,
    fat: 8,
    fibre: 1,
    veg: true,
    profile: 'nuts',
    per100: 590,
  ),
  (
    keys: ['almond', 'walnut', 'cashew', 'nuts', 'peanut'],
    name: 'Nuts',
    unit: 'serving (30 g)',
    kcal: 180,
    protein: 6,
    carbs: 6,
    fat: 16,
    fibre: 3,
    veg: true,
    profile: 'nuts',
    per100: 600,
  ),
  (
    keys: ['banana'],
    name: 'Banana',
    unit: 'piece',
    kcal: 105,
    protein: 1.3,
    carbs: 27,
    fat: 0.4,
    fibre: 3,
    veg: true,
    profile: 'fruit',
    per100: 89,
  ),
  (
    keys: ['apple'],
    name: 'Apple',
    unit: 'piece',
    kcal: 95,
    protein: 0.5,
    carbs: 25,
    fat: 0.3,
    fibre: 4.4,
    veg: true,
    profile: 'fruit',
    per100: 52,
  ),
  (
    keys: ['apple juice', 'juice'],
    name: 'Fruit Juice',
    unit: 'glass (200 ml)',
    kcal: 95,
    protein: 0.5,
    carbs: 23,
    fat: 0.3,
    fibre: 0.5,
    veg: true,
    profile: 'fruit',
    per100: 47,
  ),
  (
    keys: ['orange', 'mango', 'papaya', 'fruit'],
    name: 'Fruit',
    unit: 'serving',
    kcal: 90,
    protein: 1.2,
    carbs: 22,
    fat: 0.4,
    fibre: 3.5,
    veg: true,
    profile: 'fruit',
    per100: 60,
  ),
  (
    keys: ['sugar'],
    name: 'Sugar',
    unit: 'tsp',
    kcal: 16,
    protein: 0,
    carbs: 4.2,
    fat: 0,
    fibre: 0,
    veg: true,
    profile: 'sugar',
    per100: 400,
  ),
  (
    keys: ['honey'],
    name: 'Honey',
    unit: 'tsp',
    kcal: 21,
    protein: 0,
    carbs: 5.7,
    fat: 0,
    fibre: 0,
    veg: true,
    profile: 'sugar',
    per100: 304,
  ),
  (
    keys: ['ghee', 'butter', 'oil'],
    name: 'Ghee / Oil',
    unit: 'tsp',
    kcal: 45,
    protein: 0,
    carbs: 0,
    fat: 5,
    fibre: 0,
    veg: true,
    profile: 'generic',
    per100: 900,
  ),
  (
    keys: ['tea', 'chai'],
    name: 'Tea',
    unit: 'cup',
    kcal: 45,
    protein: 1.5,
    carbs: 7,
    fat: 1.2,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 30,
  ),
  (
    keys: ['coffee'],
    name: 'Coffee',
    unit: 'cup',
    kcal: 35,
    protein: 1.2,
    carbs: 5,
    fat: 1,
    fibre: 0,
    veg: true,
    profile: 'dairy',
    per100: 25,
  ),
  (
    keys: ['samosa'],
    name: 'Samosa',
    unit: 'piece',
    kcal: 260,
    protein: 4,
    carbs: 32,
    fat: 13,
    fibre: 3,
    veg: true,
    profile: 'generic',
    per100: 310,
  ),
  (
    keys: ['vada', 'pakora', 'bhaji'],
    name: 'Vada / Pakora',
    unit: 'piece',
    kcal: 150,
    protein: 4,
    carbs: 16,
    fat: 8,
    fibre: 3,
    veg: true,
    profile: 'legume',
    per100: 300,
  ),
  (
    keys: ['khichdi'],
    name: 'Khichdi',
    unit: 'bowl',
    kcal: 340,
    protein: 11,
    carbs: 58,
    fat: 7,
    fibre: 7,
    veg: true,
    profile: 'legume',
    per100: 135,
  ),
  (
    keys: ['pasta', 'noodles', 'maggi'],
    name: 'Pasta / Noodles',
    unit: 'plate',
    kcal: 420,
    protein: 12,
    carbs: 68,
    fat: 11,
    fibre: 5,
    veg: true,
    profile: 'grain',
    per100: 190,
  ),
  (
    keys: ['pizza'],
    name: 'Pizza',
    unit: 'slice',
    kcal: 285,
    protein: 12,
    carbs: 36,
    fat: 10,
    fibre: 2.5,
    veg: true,
    profile: 'generic',
    per100: 270,
  ),
  (
    keys: ['burger'],
    name: 'Burger',
    unit: 'piece',
    kcal: 520,
    protein: 24,
    carbs: 46,
    fat: 25,
    fibre: 4,
    veg: false,
    profile: 'generic',
    per100: 260,
  ),
  (
    keys: ['sandwich'],
    name: 'Sandwich',
    unit: 'piece',
    kcal: 320,
    protein: 12,
    carbs: 38,
    fat: 12,
    fibre: 4,
    veg: true,
    profile: 'grain',
    per100: 210,
  ),
  (
    keys: ['soup'],
    name: 'Soup',
    unit: 'bowl',
    kcal: 140,
    protein: 6,
    carbs: 20,
    fat: 4,
    fibre: 4,
    veg: true,
    profile: 'veg',
    per100: 55,
  ),
  (
    keys: ['avocado'],
    name: 'Avocado',
    unit: 'piece',
    kcal: 240,
    protein: 3,
    carbs: 13,
    fat: 22,
    fibre: 10,
    veg: true,
    profile: 'fruit',
    per100: 160,
  ),
  (
    keys: ['sweet potato'],
    name: 'Sweet Potato',
    unit: 'serving (150 g)',
    kcal: 135,
    protein: 2.5,
    carbs: 31,
    fat: 0.2,
    fibre: 4.5,
    veg: true,
    profile: 'veg',
    per100: 90,
  ),
  (
    keys: ['potato', 'aloo'],
    name: 'Potato',
    unit: 'serving (150 g)',
    kcal: 120,
    protein: 3,
    carbs: 27,
    fat: 0.2,
    fibre: 3.3,
    veg: true,
    profile: 'veg',
    per100: 80,
  ),
];

/// Parse free text ("100g chicken, 2 slices bread, 1 bowl rice") into
/// estimated items with quantity, kcal, P/C/F, fibre and micronutrients.
/// On-device AI estimate — the trainer can edit quantity or remove items.
List<Map<String, dynamic>> _aiEstimateItems(
  String text, {
  String source = 'ai_text',
}) => ai_nutrition.estimateMealText(text, source: source).items;

Map<String, dynamic> _catalogueItem(_Food food, double servings) =>
    <String, dynamic>{
      'name': food.name,
      'qty': servings,
      'unit': 'serving',
      'kcal': (food.kcal * servings).round(),
      'protein': (food.protein * servings * 10).round() / 10,
      'carbs': (food.carbs * servings * 10).round() / 10,
      'fat': (food.fat * servings * 10).round() / 10,
      'fibre': 0.0,
      'micros': _microsFor(
        food.category == 'Non-vegetarian'
            ? 'chicken'
            : food.category == 'High-protein'
            ? 'paneer'
            : 'generic',
        food.kcal * servings,
        food.fat * servings,
      ),
      'veg': _foodVeg(food),
      'equivalentNote': '1 serving = ${food.serving}',
      'source': 'catalogue',
    };

void _addFavourite(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> item,
) {
  final exists = store
      .list('favourites')
      .where((f) => f['ownerPhone'] == null || f['ownerPhone'] == store.phone)
      .any(
        (f) => _s(f['name']).toLowerCase() == _s(item['name']).toLowerCase(),
      );
  if (exists) {
    toast(context, '${_s(item['name'])} is already in your favourites.');
    return;
  }
  store.addTo('favourites', <String, dynamic>{
    ...item,
    'source': 'favourite',
    'ownerPhone': store.phone,
    'savedAt': todayKey(),
  });
  store.save();
  toast(
    context,
    '${_s(item['name'])} added to favourites — reuse it in any customer plan from Add food items → Favourites.',
  );
}

void _saveRecipeSheet(
  BuildContext context,
  FFStore store,
  String slot,
  List<Map<String, dynamic>> items,
) {
  final name = TextEditingController(text: '$slot recipe');
  showFFSheet(
    context,
    title: 'Save ${slot.toLowerCase()} as recipe',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${items.length} items · ${items.fold(0, (a, i) => a + asInt(i['kcal']))} kcal · ${items.map((i) => _s(i['name'])).join(', ')}',
          style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        FFField(
          controller: name,
          label: 'Recipe name',
          hint: 'e.g. High-protein breakfast',
        ),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) {
                toast(context, 'Add a recipe name.');
                return;
              }
              store.addTo('recipes', <String, dynamic>{
                'name': name.text.trim(),
                'slot': slot,
                'items': items,
                'ownerPhone': store.phone,
                'savedAt': todayKey(),
              });
              store.save();
              Navigator.pop(context);
              toast(
                context,
                'Recipe "${name.text.trim()}" saved — reuse it for any customer from Add food items.',
              );
            },
            style: _limeStyle(),
            child: Text('Save recipe · ${items.length} items'),
          ),
        ),
      ],
    ),
  );
}

/// Advanced meal builder (prototype MealBuilderSheet): free-text AI,
/// Catalogue, camera AI, Favourites, Recipes.
void _mealBuilderSheet(
  BuildContext context, {
  required FFStore store,
  required String slot,
  required void Function(
    List<Map<String, dynamic>> items,
    String source,
    String message,
  )
  onAdd,
}) {
  var tab = 'write';
  var error = '';
  final text = TextEditingController();
  final photoText = TextEditingController();
  String? photoPath;
  final query = TextEditingController();
  var category = 'All';
  _Food? selected;
  var servings = 1.0;

  showFFSheet(
    context,
    title: 'Build $slot — add food items',
    child: StatefulBuilder(
      builder: (context, setLocal) {
        void addAndClose(
          List<Map<String, dynamic>> items,
          String source,
          String msg,
        ) {
          onAdd(items, source, msg);
          Navigator.pop(context);
          toast(context, msg);
        }

        Widget writeTab() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                TextField(
                  textAlign: TextAlign.left,
                  textAlignVertical: TextAlignVertical.center,
                  controller: text,
                  maxLines: 6,
                  autofocus: true,
                  maxLength: 200,
                  onChanged: (_) => setLocal(() {}),
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    color: FFColors.text,
                    height: 1.5,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Eg:\n100g chicken\n100ml apple juice\n2 slices bread\n2 pieces paneer\n1 tsp/tbsp sugar\n1 bowl/katori rice',
                    counterText: '',
                    contentPadding: EdgeInsets.all(14),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: Text(
                    '${text.text.length}/200',
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              "Use comma or press 'return' to add multiple items. AI calculates quantity, calories, protein, carbs, fat and micronutrients.",
              style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: text.text.trim().isEmpty
                        ? null
                        : () {
                            final items = _aiEstimateItems(text.text);
                            if (items.isEmpty) {
                              setLocal(
                                () => error = "AI couldn't read those items. Check the text and try again, or use Food list / camera.",
                              );
                              return;
                            }
                            final totalKcal = items.fold(
                              0,
                              (a, i) => a + asInt(i['kcal']),
                            );
                            final totalProtein = items.fold(
                              0.0,
                              (a, i) => a + asDouble(i['protein']),
                            );
                            addAndClose(
                              items,
                              'ai_text',
                              '${items.length} item${items.length == 1 ? '' : 's'} added to $slot · $totalKcal kcal · P ${_fmt1(totalProtein)}g (AI estimate)',
                            );
                          },
                    style: _limeStyle(),
                    child: const Text('Add to plan'),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setLocal(() => tab = 'catalogue'),
                    style: _ghostStyle(),
                    child: const Text('Catalogue'),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                GestureDetector(
                  onTap: () => setLocal(() => tab = 'photo'),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: FFColors.border),
                    ),
                    child: const Icon(
                      LucideIcons.camera,
                      size: 19,
                      color: FFColors.accent,
                      semanticLabel: 'Build with camera AI',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setLocal(() => tab = 'favourites'),
                    style: _ghostStyle(),
                    icon: const Icon(
                      LucideIcons.heart,
                      size: 15,
                      color: Color(0xFFFDA4AF),
                    ),
                    label: Text(
                      'Favourites${store.list('favourites').isNotEmpty ? ' (${store.list('favourites').length})' : ''}',
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setLocal(() => tab = 'recipes'),
                    style: _ghostStyle(),
                    icon: const Icon(
                      LucideIcons.salad,
                      size: 15,
                      color: FFColors.accent2,
                    ),
                    label: Text(
                      'Recipes${store.list('recipes').isNotEmpty ? ' (${store.list('recipes').length})' : ''}',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              "Building the client's ${slot.toLowerCase()} for their diet plan. AI estimates quantity, calories, protein, carbs, fat and micronutrients per item — you can edit quantity or remove any item in the plan before saving.",
              style: const TextStyle(
                fontSize: FFDesign.textCaption,
                color: FFColors.muted,
                height: 16 / 12,
              ),
            ),
          ],
        );

        Widget catalogueTab() {
          final categories = <String>[
            'All',
            ...{for (final f in _foods) f.category},
          ];
          final catalogue = _foods
              .where(
                (f) =>
                    (category == 'All' || f.category == category) &&
                    f.name.toLowerCase().contains(query.text.toLowerCase()),
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Catalogue — add to $slot plan meal',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: query,
                onChanged: (_) => setLocal(() {}),
                style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
                decoration: const InputDecoration(
                  hintText: 'Search idli, paneer, chicken…',
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 17,
                    color: FFColors.muted,
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final c in categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _chip(
                          c,
                          category == c,
                          () => setLocal(() => category = c),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              if (catalogue.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No foods match — write it in free text instead and AI will build it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: catalogue.length,
                    itemBuilder: (context, i) {
                      final food = catalogue[i];
                      return GestureDetector(
                        onTap: () => setLocal(() => selected = food),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: selected?.name == food.name
                                ? FFColors.accentSoft
                                : FFColors.surface,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            border: Border.all(
                              color: selected?.name == food.name
                                  ? FFColors.accent
                                  : FFColors.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                food.name,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${food.serving} · ${food.kcal} kcal · P ${_fmt1(food.protein)}g · C ${_fmt1(food.carbs)}g · F ${_fmt1(food.fat)}g (estimate)',
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  color: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (selected != null) ...[
                const SizedBox(height: FFDesign.spaceMd),
                FFCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Servings',
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => setLocal(
                              () => servings = math.max(0.5, servings - 0.5),
                            ),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: FFColors.border),
                              ),
                              child: const Icon(LucideIcons.minus, size: FFDesign.iconSm),
                            ),
                          ),
                          SizedBox(
                            width: 48,
                            child: Text(
                              '${_fmt1(servings)}×',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => setLocal(
                              () => servings = math.min(5, servings + 0.5),
                            ),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: FFColors.border),
                              ),
                              child: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Text(
                            '${(selected!.kcal * servings).round()} kcal',
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      FilledButton(
                        onPressed: () => addAndClose(
                          [_catalogueItem(selected!, servings)],
                          'catalogue',
                          '${selected!.name} added to $slot — ${(selected!.kcal * servings).round()} kcal.',
                        ),
                        style: _limeStyle(),
                        child: Text(
                          'Add to $slot plan · ${(selected!.kcal * servings).round()} kcal',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        }

        Widget photoTab() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Camera AI — build $slot from a plate photo',
              style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'Capture a photo with the camera or upload one from the gallery. The photo shows here right away, then AI identifies each item with quantity, calories, protein, carbs, fat and micronutrients for the plan.',
              style: TextStyle(
                color: FFColors.muted,
                fontSize: FFDesign.textBody,
                height: 16 / 12,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            if (photoPath != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                child: ffStoredImage(
                  photoPath!,
                  width: double.infinity,
                  height: 220,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(
                        source: ImageSource.camera,
                        maxWidth: 1600,
                        imageQuality: 82,
                      );
                      if (picked != null) {
                        setLocal(() => photoPath = picked.path);
                      }
                    },
                    style: _ghostStyle(),
                    icon: const Icon(LucideIcons.camera, size: FFDesign.iconSm),
                    label: const Text('Take photo'),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await ImagePicker().pickImage(
                        source: ImageSource.gallery,
                        maxWidth: 1600,
                        imageQuality: 82,
                      );
                      if (picked != null) {
                        setLocal(() => photoPath = picked.path);
                      }
                    },
                    style: _ghostStyle(),
                    icon: const Icon(LucideIcons.image, size: FFDesign.iconSm),
                    label: const Text('Upload photo'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'On-device AI estimate: list what is on the plate and AI builds the items. Photo recognition connects with the release build — values are estimates you can edit before saving.',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                color: FFColors.muted,
                height: 16 / 12,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: photoText,
              maxLines: 3,
              onChanged: (_) => setLocal(() {}),
              style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.text),
              decoration: const InputDecoration(
                hintText: 'e.g. 2 roti, 1 bowl dal, 100g paneer',
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FilledButton(
              onPressed: photoText.text.trim().isEmpty
                  ? null
                  : () {
                      final items = _aiEstimateItems(
                        photoText.text,
                        source: 'ai_photo',
                      );
                      addAndClose(
                        items,
                        'ai_photo',
                        '$slot built from photo — ${items.length} items · ${items.fold(0, (a, i) => a + asInt(i['kcal']))} kcal added to the plan (AI estimate).',
                      );
                    },
              style: _limeStyle(),
              child: Text('Add to $slot plan'),
            ),
          ],
        );

        Widget favouritesTab() {
          final favourites = store
              .list('favourites')
              .where(
                (x) =>
                    x['ownerPhone'] == null || x['ownerPhone'] == store.phone,
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'My favourites',
                style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              if (favourites.isEmpty)
                const Text(
                  'No favourites yet. Add an item to a plan meal, tap … on it and choose "Add to favourites" — it will appear here to reuse in any customer\'s plan.',
                  style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                )
              else
                for (final f in favourites) ...[
                  FFCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _s(f['name']),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${_fmt1(asDouble(f['qty'], 1))} ${_s(f['unit'], 'serving')} · ${asInt(f['kcal'])} kcal · P ${_fmt1(asDouble(f['protein']))}g · C ${_fmt1(asDouble(f['carbs']))}g · F ${_fmt1(asDouble(f['fat']))}g',
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  color: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: () => addAndClose(
                            [Map<String, dynamic>.from(f)],
                            'favourite',
                            '${_s(f['name'])} added to $slot.',
                          ),
                          style: _limeStyle(),
                          child: const Text('Add'),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        GestureDetector(
                          onTap: () {
                            store.db['favourites'] = store
                                .list('favourites')
                                .where((x) => !identical(x, f))
                                .toList();
                            store.save();
                            setLocal(() {});
                            toast(
                              context,
                              'Favourite ${_s(f['name'])} deleted.',
                            );
                          },
                          child: const Icon(
                            LucideIcons.trash2,
                            size: 18,
                            color: FFColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                ],
            ],
          );
        }

        Widget recipesTab() {
          final recipes = store
              .list('recipes')
              .where(
                (x) =>
                    x['ownerPhone'] == null || x['ownerPhone'] == store.phone,
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'My recipes',
                style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              if (recipes.isEmpty)
                const Text(
                  'No recipes yet. Build a meal in a plan and tap "Save as recipe" under it — the full meal will appear here to reuse for any customer.',
                  style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                )
              else
                for (final r in recipes) ...[
                  Builder(
                    builder: (context) {
                      final items = mapList(r['items']);
                      final kcal = items.fold(
                        0,
                        (a, i) => a + asInt(i['kcal']),
                      );
                      return FFCard(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _s(r['name']),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${items.length} items · $kcal kcal · ${items.map((i) => _s(i['name'])).join(', ')}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: () => addAndClose(
                                items
                                    .map((i) => Map<String, dynamic>.from(i))
                                    .toList(),
                                'recipe',
                                'Recipe "${_s(r['name'])}" added to $slot — ${items.length} items · $kcal kcal.',
                              ),
                              style: _limeStyle(),
                              child: const Text('Add'),
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            GestureDetector(
                              onTap: () {
                                store.db['recipes'] = store
                                    .list('recipes')
                                    .where((x) => !identical(x, r))
                                    .toList();
                                store.save();
                                setLocal(() {});
                                toast(
                                  context,
                                  'Recipe "${_s(r['name'])}" deleted.',
                                );
                              },
                              child: const Icon(
                                LucideIcons.trash2,
                                size: 18,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                ],
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tab != 'write') ...[
              GestureDetector(
                onTap: () => setLocal(() => tab = 'write'),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.arrowLeft,
                      size: FFDesign.iconSm,
                      color: FFColors.accent,
                    ),
                    SizedBox(width: FFDesign.spaceXs),
                    Text(
                      'Write instead',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            if (error.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: FFColors.dangerBg,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.dangerBorder),
                ),
                child: Text(
                  error,
                  style: const TextStyle(
                    color: FFColors.dangerSoft,
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            if (tab == 'write') writeTab(),
            if (tab == 'catalogue') catalogueTab(),
            if (tab == 'photo') photoTab(),
            if (tab == 'favourites') favouritesTab(),
            if (tab == 'recipes') recipesTab(),
          ],
        );
      },
    ),
  );
}

/// Plan item … menu: edit quantity/unit (macros rescale), micronutrients,
/// favourite, save meal as recipe, remove from plan.
void _itemActionsSheet(
  BuildContext context, {
  required FFStore store,
  required Map<String, dynamic> item,
  required void Function(Map<String, dynamic> updated) onUpdate,
  required VoidCallback onDelete,
  required VoidCallback onSaveRecipe,
}) {
  final oldQty = asDouble(item['qty'], 1);
  final qty = TextEditingController(text: _fmt1(oldQty));
  final unit = TextEditingController(text: _s(item['unit'], 'serving'));
  showFFSheet(
    context,
    title: _s(item['name'], 'Food item'),
    child: StatefulBuilder(
      builder: (context, setLocal) {
        final newQty = double.tryParse(qty.text) ?? oldQty;
        final ratio = oldQty == 0 ? 1.0 : newQty / oldQty;
        Map<String, dynamic> scaled() {
          final micros = item['micros'];
          return <String, dynamic>{
            ...item,
            'qty': newQty,
            'unit': unit.text.trim().isEmpty ? 'serving' : unit.text.trim(),
            'kcal': (asDouble(item['kcal']) * ratio).round(),
            'protein': (asDouble(item['protein']) * ratio * 10).round() / 10,
            'carbs': (asDouble(item['carbs']) * ratio * 10).round() / 10,
            'fat': (asDouble(item['fat']) * ratio * 10).round() / 10,
            'fibre': (asDouble(item['fibre']) * ratio * 10).round() / 10,
            if (micros is Map)
              'micros': <String, dynamic>{
                for (final e in micros.entries)
                  '${e.key}': (asDouble(e.value) * ratio * 10).round() / 10,
              },
          };
        }

        Widget action(
          IconData icon,
          String label,
          VoidCallback onTap, {
          Color? color,
        }) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 19, color: color ?? FFColors.accent),
                const SizedBox(width: FFDesign.spaceMd),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    color: color ?? FFColors.text,
                  ),
                ),
              ],
            ),
          ),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_fmt1(oldQty)} ${_s(item['unit'], 'serving')} · ${asInt(item['kcal'])} kcal · P ${_fmt1(asDouble(item['protein']))}g · C ${_fmt1(asDouble(item['carbs']))}g · F ${_fmt1(asDouble(item['fat']))}g (estimates)',
              style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(
                    controller: qty,
                    label: 'Quantity',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: _select(
                    label: 'Unit',
                    value:
                        const [
                          'g',
                          'ml',
                          'piece',
                          'slice',
                          'bowl',
                          'katori',
                          'cup',
                          'tsp',
                          'tbsp',
                          'serving',
                        ].contains(unit.text.trim())
                        ? unit.text.trim()
                        : 'serving',
                    options: const [
                      (value: 'g', label: 'g'),
                      (value: 'ml', label: 'ml'),
                      (value: 'piece', label: 'piece'),
                      (value: 'slice', label: 'slice'),
                      (value: 'bowl', label: 'bowl'),
                      (value: 'katori', label: 'katori'),
                      (value: 'cup', label: 'cup'),
                      (value: 'tsp', label: 'tsp'),
                      (value: 'tbsp', label: 'tbsp'),
                      (value: 'serving', label: 'serving'),
                    ],
                    onChanged: (v) => setLocal(() => unit.text = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'Calories, macros and micronutrients rescale with the quantity.',
              style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FilledButton(
              onPressed: () {
                if (newQty <= 0) {
                  toast(context, 'Enter a quantity above 0.');
                  return;
                }
                onUpdate(scaled());
                Navigator.pop(context);
                toast(
                  context,
                  '${_s(item['name'])} updated to ${_fmt1(newQty)} ${unit.text.trim().isEmpty ? 'serving' : unit.text.trim()}.',
                );
              },
              style: _limeStyle(),
              child: Text(
                'Save quantity · ${(asDouble(item['kcal']) * ratio).round()} kcal',
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            action(
              LucideIcons.leaf,
              'Micronutrients — vitamins & minerals',
              () {
                Navigator.pop(context);
                _showMicros(
                  context,
                  title: 'Micronutrients',
                  subtitle: _s(item['name']),
                  items: [scaled()],
                );
              },
            ),
            action(LucideIcons.heart, 'Add to favourites', () {
              _addFavourite(context, store, scaled());
              Navigator.pop(context);
            }),
            action(LucideIcons.salad, 'Save this meal as recipe', () {
              Navigator.pop(context);
              onSaveRecipe();
            }),
            action(LucideIcons.trash2, 'Remove from plan meal', () {
              onDelete();
              Navigator.pop(context);
              toast(context, '${_s(item['name'])} removed from the plan meal.');
            }, color: FFColors.danger),
          ],
        );
      },
    ),
  );
}

// ---------------------------------------------------------------- diet builder

class _MealDraft {
  _MealDraft({
    this.slot = 'Meal 1',
    String title = '',
    String time = '08:00',
    String alternative = '',
    List<Map<String, dynamic>>? items,
  }) : title = TextEditingController(text: title),
       time = TextEditingController(text: time),
       alternative = TextEditingController(text: alternative),
       items = items ?? <Map<String, dynamic>>[];

  String slot;

  /// Renameable meal title (Breakfast/Lunch/Snacks/Dinner or own words);
  /// the slot stays Meal 1, Meal 2… in time order.
  final TextEditingController title;
  final TextEditingController time;
  final TextEditingController alternative;
  List<Map<String, dynamic>> items;

  double total(String key) => items.fold(0.0, (a, i) => a + asDouble(i[key]));

  Map<String, dynamic> toMeal() => <String, dynamic>{
    'slot': slot,
    'title': title.text.trim(),
    'time': time.text.trim(),
    'name': items.map((i) => _s(i['name'])).join(' + '),
    'items': items,
    'itemsText': items
        .map(
          (i) =>
              '${_fmt1(asDouble(i['qty'], 1))} ${_s(i['unit'], 'serving')} ${_s(i['name'])}',
        )
        .join(', '),
    'qty': 1,
    'unit': 'serving',
    'kcal': total('kcal').round(),
    'protein': (total('protein') * 10).round() / 10,
    'carbs': (total('carbs') * 10).round() / 10,
    'fat': (total('fat') * 10).round() / 10,
    'fibre': (total('fibre') * 10).round() / 10,
    'micros': _sumMicros(items),
    'alternative': alternative.text.trim(),
  };

  void dispose() {
    title.dispose();
    time.dispose();
    alternative.dispose();
  }
}

List<Map<String, dynamic>> _legacyMealItems(Map<String, dynamic> meal) {
  final items = mapList(meal['items']);
  if (items.isNotEmpty) return items;
  if (_s(meal['name']).isEmpty && _s(meal['itemsText']).isEmpty) {
    return <Map<String, dynamic>>[];
  }
  return [
    <String, dynamic>{
      'name': _s(meal['name'], _s(meal['itemsText'], 'Meal')),
      'qty': asDouble(meal['qty'], 1),
      'unit': _s(meal['unit'], 'serving'),
      'kcal': asInt(meal['kcal']),
      'protein': asDouble(meal['protein']),
      'carbs': asDouble(meal['carbs']),
      'fat': asDouble(meal['fat']),
      'fibre': asDouble(meal['fibre']),
      'micros': meal['micros'] ?? <String, dynamic>{},
      'source': '',
    },
  ];
}

class _DietBuilderPage extends StatefulWidget {
  const _DietBuilderPage({
    required this.store,
    this.clientPhone,
    this.plan,
    this.templateMode = false,
    this.templateRecord,
    this.initialTitle = '',
    this.initialFocus = '',
    this.initialMeals,
    this.initialSupplements,
  });
  final FFStore store;
  final String? clientPhone;
  final Map<String, dynamic>? plan;

  /// Prototype template mode: reusable diet template, no client/dates —
  /// those are set when assigning from Templates.
  final bool templateMode;
  final Map<String, dynamic>? templateRecord;
  final String initialTitle;
  final String initialFocus;
  final List<Map<String, dynamic>>? initialMeals;
  final List<Map<String, dynamic>>? initialSupplements;
  @override
  State<_DietBuilderPage> createState() => _DietBuilderPageState();
}

class _DietBuilderPageState extends State<_DietBuilderPage> {
  late final TextEditingController _title;
  late final TextEditingController _focus;
  late String _phone;
  late String _startDate;
  late String _endDate;
  late final List<_MealDraft> _meals;
  late List<Map<String, dynamic>> _supplements;
  final _suppName = TextEditingController();
  String _error = '';

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    final clients = widget.store.enrolledClients;
    _title = TextEditingController(
      text: _s(plan?['title'], widget.initialTitle),
    );
    _focus = TextEditingController(
      text: _s(plan?['focus'], widget.initialFocus),
    );
    _phone = _s(
      plan?['clientPhone'],
      widget.clientPhone ??
          (clients.isEmpty ? '' : '${clients.first['phone']}'),
    );
    _startDate = _s(plan?['startDate']).length >= 10
        ? _s(plan?['startDate']).substring(0, 10)
        : todayKey();
    _endDate = _s(plan?['endDate']).length >= 10
        ? _s(plan?['endDate']).substring(0, 10)
        : _addDays(todayKey(), 29);
    final source = plan != null
        ? mapList(plan['meals'])
        : widget.initialMeals ??
              <Map<String, dynamic>>[
                {
                  'slot': 'Meal 1',
                  'title': 'Breakfast',
                  'time': '08:00',
                  'name': 'Idli + Sambar',
                  'kcal': 330,
                  'protein': 11,
                  'carbs': 58,
                  'fat': 5,
                  'alternative': 'Masala Dosa',
                },
                {
                  'slot': 'Meal 2',
                  'title': 'Lunch',
                  'time': '13:00',
                  'name': 'Roti + Dal + Sabzi',
                  'kcal': 520,
                  'protein': 19,
                  'carbs': 78,
                  'fat': 14,
                  'alternative': 'Rice + Dal + Sabzi',
                },
                {
                  'slot': 'Meal 3',
                  'title': 'Snacks',
                  'time': '17:00',
                  'name': 'Sprouts Salad',
                  'kcal': 210,
                  'protein': 13,
                  'carbs': 30,
                  'fat': 4,
                  'alternative': 'Roasted Chana + Buttermilk',
                },
                {
                  'slot': 'Meal 4',
                  'title': 'Dinner',
                  'time': '20:00',
                  'name': 'Grilled Chicken + Rice',
                  'kcal': 580,
                  'protein': 48,
                  'carbs': 58,
                  'fat': 14,
                  'alternative': 'Paneer Bhurji + Roti',
                },
              ];
    _supplements = (widget.initialSupplements ?? mapList(plan?['supplements']))
        .map((e) {
          final m = {...e};
          if (_s(m['startDate']).length < 10) m['startDate'] = _startDate;
          if (_s(m['endDate']).length < 10) m['endDate'] = _endDate;
          return m;
        })
        .toList();
    if (_supplements.isEmpty && !widget.templateMode) {
      _supplements = [
        {
          'id': 'supp-zinc',
          'name': 'Zinc',
          'dose': '1 tablet',
          'when': 'After food',
          'times': ['21:00'],
          'active': true,
          'startDate': _startDate,
          'endDate': _endDate,
        },
        {
          'id': 'supp-magnesium',
          'name': 'Magnesium',
          'dose': '1 tablet',
          'when': 'After food',
          'times': ['22:00'],
          'active': true,
          'startDate': _startDate,
          'endDate': _endDate,
        },
      ];
    }
    _meals = source
        .map(
          (m) => _MealDraft(
            slot: _mealSlots.contains(_s(m['slot'])) ? _s(m['slot']) : 'Meal 1',
            title: _s(m['title']),
            time: _s(m['time'], '08:00'),
            alternative: _s(m['alternative']),
            items: _legacyMealItems(m),
          ),
        )
        .toList();
  }

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    _suppName.dispose();
    for (final m in _meals) {
      m.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _newSupplement(String name) => <String, dynamic>{
    'id': 'supp-${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}',
    'name': name,
    'dose': '1 tablet',
    'when': 'After food',
    'times': ['21:00'],
    'active': true,
    'startDate': _startDate,
    'endDate': _endDate,
  };

  void _addCustomSupplement() {
    final name = _suppName.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Add a medication / supplement name first.');
      return;
    }
    if (_supplements.any(
      (e) => _s(e['name']).toLowerCase() == name.toLowerCase(),
    )) {
      setState(() => _error = '$name is already added below.');
      return;
    }
    setState(() {
      _error = '';
      _supplements.add(_newSupplement(name));
      _suppName.clear();
    });
  }

  int get _periodDays => _endDate.compareTo(_startDate) >= 0
      ? _daysBetween(_startDate, _endDate) + 1
      : 0;

  void _save() {
    final store = widget.store;
    if (!widget.templateMode && _phone.isEmpty) {
      setState(() => _error = 'No enrolled client to assign to yet.');
      return;
    }
    if (_title.text.trim().isEmpty) {
      setState(
        () => _error = widget.templateMode
            ? 'Add a diet template title.'
            : 'Add a diet plan title.',
      );
      return;
    }
    if (widget.templateMode &&
        _allDietTemplates(store).any(
          (t) =>
              t.title.trim().toLowerCase() ==
                  _title.text.trim().toLowerCase() &&
              !identical(t.record, widget.templateRecord),
        )) {
      setState(
        () => _error =
            '"${_title.text.trim()}" already exists in Templates — give your template a different title.',
      );
      return;
    }
    if (!widget.templateMode && _endDate.compareTo(_startDate) < 0) {
      setState(
        () => _error = 'End date cannot be before the start date — pick an end date on or after the start date.',
      );
      return;
    }
    for (final supp in _supplements) {
      if (_s(supp['startDate']).length < 10) supp['startDate'] = _startDate;
      if (_s(supp['endDate']).length < 10) supp['endDate'] = _endDate;
      if (_s(supp['endDate']).compareTo(_s(supp['startDate'])) < 0) {
        setState(
          () => _error =
              '${_s(supp['name'], 'Supplement')} end date cannot be before its start date.',
        );
        return;
      }
    }
    final empty = _meals.where((m) => m.items.isEmpty).firstOrNull;
    if (empty != null) {
      setState(
        () => _error =
            '${empty.title.text.trim().isEmpty ? empty.slot : empty.title.text.trim()} has no food items — tap "Add food items" and build the meal, or remove that meal.',
      );
      return;
    }
    final mealsSorted = _meals.map((m) => m.toMeal()).toList()
      ..sort((a, b) => _s(a['time']).compareTo(_s(b['time'])));
    for (var i = 0; i < mealsSorted.length; i++) {
      mealsSorted[i]['slot'] = 'Meal ${i + 1}';
      if (_s(mealsSorted[i]['title']).isEmpty) {
        mealsSorted[i]['title'] = 'Meal ${i + 1}';
      }
    }
    if (widget.templateMode) {
      final record = <String, dynamic>{
        'id':
            widget.templateRecord?['id'] ??
            'tpl-${DateTime.now().microsecondsSinceEpoch}',
        'kind': 'diet',
        'ownerPhone': store.phone,
        'title': _title.text.trim(),
        'name': _title.text.trim(),
        'focus': _focus.text.trim(),
        'meals': mealsSorted,
        'supplements': _supplements,
        'byRole': 'trainer',
        'byName': store.myName,
        'createdAt': widget.templateRecord?['createdAt'] ?? todayKey(),
        'modifiedAt': todayKey(),
      };
      if (widget.templateRecord != null) {
        widget.templateRecord!.addAll(record);
      } else {
        store.addTo('myTemplates', record);
      }
      store.save();
      toast(
        context,
        widget.templateRecord != null
            ? 'Diet template "${_title.text.trim()}" updated — diet plans already assigned from it stay as they are.'
            : 'Diet template "${_title.text.trim()}" saved in Templates — assign it to a client from there, then monitor their diet status in Assigned.',
      );
      Navigator.pop(context);
      return;
    }
    final name = _clientName(store, _phone);
    final period =
        '${fmtDate(_startDate)} → ${fmtDate(_endDate)} ($_periodDays day${_periodDays == 1 ? '' : 's'})';
    final meals = mealsSorted;
    p2ReplaceOwn(store, 'diet', _phone);
    final plan = widget.plan;
    if (plan != null) {
      _pushPlanHistory(plan);
      plan['title'] = _title.text.trim();
      plan['focus'] = _focus.text.trim();
      plan['meals'] = meals;
      plan['startDate'] = _startDate;
      plan['endDate'] = _endDate;
      plan['clientPhone'] = _phone;
      plan['assignedName'] = name;
      plan['assignedBy'] = store.myName;
      plan['supplements'] = _supplements;
      plan['active'] = true;
      _notifyClient(
        store,
        _phone,
        'Diet plan updated',
        '${_title.text.trim()} · $period',
      );
      store.save();
      toast(
        context,
        'Diet plan updated to version ${asInt(plan['version'], 1)} · $period — $name sees the new meals to tick. Previous version is kept in the plan history inside the client.',
      );
    } else {
      store.addTo('dietPlans', <String, dynamic>{
        'clientPhone': _phone,
        'assignedName': name,
        'assignedBy': store.myName,
        'title': _title.text.trim(),
        'focus': _focus.text.trim(),
        'meals': meals,
        'startDate': _startDate,
        'endDate': _endDate,
        'active': true,
        'version': 1,
        'history': <dynamic>[],
        'supplements': _supplements,
        'origin': 'trainer',
        'assignedAt': todayKey(),
        'modifiedAt': todayKey(),
      });
      _notifyClient(
        store,
        _phone,
        'New diet plan',
        '${_title.text.trim()} · $period',
      );
      store.save();
      toast(
        context,
        'Diet plan "${_title.text.trim()}" assigned to $name · $period — they tick each meal, you monitor what they ate.',
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final clients = store.enrolledClients;
    final plan = widget.plan;
    final dayKcal = _meals.fold(0.0, (a, m) => a + m.total('kcal'));
    final dayProtein = _meals.fold(0.0, (a, m) => a + m.total('protein'));
    final dayCarbs = _meals.fold(0.0, (a, m) => a + m.total('carbs'));
    final dayFat = _meals.fold(0.0, (a, m) => a + m.total('fat'));
    final dayFibre = _meals.fold(0.0, (a, m) => a + m.total('fibre'));
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: _keyboardDismiss(
        FFBackground(
          child: SafeArea(
            bottom: false,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _builderHeader(
                  context,
                  widget.templateMode
                      ? widget.templateRecord != null
                            ? 'Edit diet template'
                            : 'Create diet template'
                      : plan != null
                      ? 'Update diet plan (v${asInt(plan['version'], 1) + 1})'
                      : 'Create diet plan',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (!widget.templateMode && clients.isEmpty)
                  const EmptyState(
                    icon: LucideIcons.users,
                    title: 'Your first client is coming',
                    body: 'Diet plans can be assigned after a client enrolls in a package.',
                  )
                else ...[
                  Eyebrow(
                    widget.templateMode
                        ? '1 · Template details'
                        : '1 · Plan details',
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Text(
                    widget.templateMode
                        ? 'Title and focus — shown in Templates search. Build a reusable template once, then assign it to any client from Templates with their start and end date.'
                        : 'Build each meal with the advanced builder — type items in free text and AI calculates quantity, calories, protein, carbs, fat and micronutrients, or use Food list / camera / your favourites & recipes. The client only ticks what they ate; you monitor it here.',
                    style: TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textBody,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  FFField(
                    controller: _title,
                    label: widget.templateMode
                        ? 'Template title'
                        : 'Plan title',
                    hint: 'e.g. High-protein Indian plan',
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  if (widget.templateMode)
                    FFField(
                      controller: _focus,
                      label: 'Template focus',
                      hint: 'e.g. Fat loss · Veg · High protein',
                    )
                  else
                    _select(
                      label: 'Assign to client',
                      value: _phone,
                      options: [
                        for (final c in clients)
                          (
                            value: '${c['phone']}',
                            label: '${c['name']} · enrolled',
                          ),
                      ],
                      onChanged: (v) => setState(() => _phone = v),
                    ),
                  if (!widget.templateMode) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: FFColors.well,
                        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _dateField(
                                  context: context,
                                  label: 'Start date',
                                  value: _startDate,
                                  onPick: (v) => setState(() {
                                    final days = _periodDays;
                                    _startDate = v;
                                    if (_endDate.compareTo(v) < 0) {
                                      _endDate = _addDays(
                                        v,
                                        math.max(0, days - 1),
                                      );
                                    }
                                  }),
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              Expanded(
                                child: _dateField(
                                  context: context,
                                  label: 'End date',
                                  value: _endDate,
                                  onPick: (v) => setState(() => _endDate = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final d in const [7, 14, 30, 60, 90])
                                _chip(
                                  '$d days',
                                  _periodDays == d,
                                  () => setState(
                                    () =>
                                        _endDate = _addDays(_startDate, d - 1),
                                  ),
                                  fontSize: FFDesign.textCaption,
                                  height: 28,
                                ),
                            ],
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          if (_periodDays > 0)
                            Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(
                                    text: 'Plan period: ',
                                    style: TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w600,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                  TextSpan(
                                    text:
                                        '${fmtDate(_startDate)} → ${fmtDate(_endDate)}',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w700,
                                      color: FFColors.accent2,
                                    ),
                                  ),
                                  TextSpan(
                                    text:
                                        ' · $_periodDays day${_periodDays == 1 ? '' : 's'}. The member ticks these meals every day in this period.',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w600,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            const Text(
                              'Pick a start date and an end date on or after it.',
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w600,
                                color: FFColors.text,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  const Eyebrow('2 · Meals'),
                  const SizedBox(height: FFDesign.spaceSm),
                  const Text(
                    'Tap a meal title to change it (e.g. Dinner). Tap Add food on a meal — type items, use the food list, camera, favourites or recipes.',
                    style: TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textBody,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  for (var i = 0; i < _meals.length; i++) ...[
                    _mealCard(i),
                    const SizedBox(height: FFDesign.spaceMd),
                  ],
                  _fullWidth(
                    OutlinedButton(
                      onPressed: () => setState(
                        () => _meals.add(
                          _MealDraft(
                            slot: 'Meal ${_meals.length + 1}',
                            title: 'Meal ${_meals.length + 1}',
                            time: '17:00',
                          ),
                        ),
                      ),
                      style: _ghostStyle(),
                      child: const Text(
                        '+ Add meal',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  const Eyebrow('3 · Medication & supplements'),
                  const SizedBox(height: FFDesign.spaceMd),
                  const Text(
                    'Tap to add. Set a start date and end date for each one — reminders run only inside that period.',
                    style: TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textBody,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in const [
                        'Zinc',
                        'Magnesium',
                        'Vitamin D',
                        'Omega-3',
                        'Multivitamin',
                        'Creatine',
                      ])
                        _chip(
                          s,
                          _supplements.any((e) => e['name'] == s),
                          () {
                            setState(() {
                              if (_supplements.any((e) => e['name'] == s)) {
                                _supplements.removeWhere((e) => e['name'] == s);
                              } else {
                                _supplements.add(_newSupplement(s));
                              }
                            });
                          },
                          fontSize: FFDesign.textBody,
                          height: 36,
                        ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  FFField(
                    controller: _suppName,
                    label: 'Medication / supplement name',
                    hint: 'e.g. Vitamin B12',
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  _fullWidth(
                    OutlinedButton.icon(
                      onPressed: _addCustomSupplement,
                      style: _ghostStyle(),
                      icon: const Icon(
                        LucideIcons.plus,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      label: const Text(
                        'Add medication / supplement',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  if (_supplements.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'No medication or supplements added.',
                        style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                      ),
                    )
                  else
                    for (var i = 0; i < _supplements.length; i++) ...[
                      const SizedBox(height: FFDesign.spaceMd),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          border: Border.all(color: FFColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _s(_supplements[i]['name']),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        '${_s(_supplements[i]['dose'], '1 tablet')} · ${_s(_supplements[i]['when'], 'After food')}${(_supplements[i]['times'] as List?)?.isNotEmpty == true ? ' · ${(_supplements[i]['times'] as List).join(', ')}' : ''}',
                                        style: const TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      setState(() => _supplements.removeAt(i)),
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 17,
                                    color: FFColors.muted,
                                  ),
                                  tooltip:
                                      'Remove ${_s(_supplements[i]['name'])}',
                                ),
                              ],
                            ),
                            const SizedBox(height: FFDesign.spaceMd),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _dateField(
                                    context: context,
                                    label: 'Start date',
                                    value: _s(
                                      _supplements[i]['startDate'],
                                      _startDate,
                                    ),
                                    onPick: (v) => setState(() {
                                      _supplements[i]['startDate'] = v;
                                      if (_s(_supplements[i]['endDate'])
                                              .compareTo(v) <
                                          0) {
                                        _supplements[i]['endDate'] = v;
                                      }
                                    }),
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                                Expanded(
                                  child: _dateField(
                                    context: context,
                                    label: 'End date',
                                    value: _s(
                                      _supplements[i]['endDate'],
                                      _endDate,
                                    ),
                                    onPick: (v) => setState(
                                      () => _supplements[i]['endDate'] = v,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_s(
                                  _supplements[i]['endDate'],
                                ).compareTo(_s(_supplements[i]['startDate'])) <
                                0)
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text(
                                  'End date is before start date — pick an end date on or after the start date.',
                                  style: TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w700,
                                    color: FFColors.text,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  const SizedBox(height: FFDesign.spaceMd),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(
                              text: 'Daily total: ',
                              style: TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                              ),
                            ),
                            TextSpan(
                              text: '${dayKcal.round()} kcal',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: FFDesign.textBody,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' · protein ${_fmt1(dayProtein)}g · carbs ${_fmt1(dayCarbs)}g · fat ${_fmt1(dayFat)}g · fibre ${_fmt1(dayFibre)}g (estimates)',
                              style: const TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showMicros(
                          context,
                          title: 'Day micronutrients',
                          subtitle: _title.text.trim().isEmpty
                              ? 'Diet plan'
                              : _title.text.trim(),
                          items: [for (final m in _meals) ...m.items],
                        ),
                        style: _ghostStyle(),
                        icon: const Icon(
                          LucideIcons.leaf,
                          size: 14,
                          color: FFColors.accent,
                        ),
                        label: const Text(
                          'Nutrition',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ],
                  ),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.dangerBg,
                        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        border: Border.all(color: FFColors.dangerBorder),
                      ),
                      child: Text(
                        _error,
                        style: const TextStyle(
                          color: FFColors.dangerSoft,
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: FFDesign.spaceMd),
                  _fullWidth(
                    FilledButton(
                      onPressed: _save,
                      style: _limeStyle(),
                      child: Text(
                        widget.templateMode
                            ? widget.templateRecord != null
                                  ? 'Save template changes'
                                  : 'Save template'
                            : plan != null
                            ? 'Save new version'
                            : 'Save & assign diet plan',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mealCard(int i) {
    final meal = _meals[i];
    return FFCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${meal.title.text.trim().isEmpty ? 'Meal ${i + 1}' : meal.title.text.trim()}${_mealTimeLabel(meal.time.text).isEmpty ? '' : ' · ${_mealTimeLabel(meal.time.text)}'}',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_meals.length > 1)
                GestureDetector(
                  onTap: () => setState(() {
                    _meals[i].dispose();
                    _meals.removeAt(i);
                  }),
                  child: const Icon(
                    LucideIcons.trash2,
                    size: 15,
                    color: FFColors.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFField(
            controller: meal.title,
            label: 'Meal title',
            hint: 'e.g. Breakfast',
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _select(
                  label: 'Slot',
                  value: meal.slot,
                  options: [for (final s in _mealSlots) (value: s, label: s)],
                  onChanged: (v) => setState(() => meal.slot = v),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: FFField(
                  controller: meal.time,
                  label: 'Time',
                  hint: '08:00',
                  keyboardType: TextInputType.datetime,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          if (meal.items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: const Text(
                'No food items yet — build this meal below.',
                style: TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textBody,
                  height: 1.3,
                ),
              ),
            )
          else
            for (var j = 0; j < meal.items.length; j++) _itemCard(i, j),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            FilledButton.icon(
              onPressed: () => _mealBuilderSheet(
                context,
                store: widget.store,
                slot: meal.slot,
                onAdd: (items, source, msg) => setState(() {
                  meal.items = [
                    ...meal.items,
                    for (final it in items)
                      <String, dynamic>{...it, 'source': source},
                  ];
                }),
              ),
              style: _limeStyle(),
              icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
              label: const Text('Add food items', maxLines: 1, softWrap: false),
            ),
          ),
          if (meal.items.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _showMicros(
                      context,
                      title: '${meal.slot} micronutrients',
                      subtitle: meal.items
                          .map((it) => _s(it['name']))
                          .join(' + '),
                      items: meal.items,
                    ),
                    style: _ghostStyle(),
                    icon: const Icon(
                      LucideIcons.leaf,
                      size: 14,
                      color: FFColors.accent,
                    ),
                    label: const Text(
                      'Meal micros',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _saveRecipeSheet(
                      context,
                      widget.store,
                      meal.slot,
                      meal.items,
                    ),
                    style: _ghostStyle(),
                    icon: const Icon(
                      LucideIcons.salad,
                      size: 14,
                      color: FFColors.accent2,
                    ),
                    label: const Text(
                      'Save as recipe',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            '${meal.slot} total: ${meal.total('kcal').round()} kcal · P ${_fmt1(meal.total('protein'))}g · C ${_fmt1(meal.total('carbs'))}g · F ${_fmt1(meal.total('fat'))}g · fibre ${_fmt1(meal.total('fibre'))}g (estimates)',
            style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFField(
            controller: meal.alternative,
            label: 'Alternative / substitution',
          ),
        ],
      ),
    );
  }

  Widget _itemCard(int mealIdx, int itemIdx) {
    final meal = _meals[mealIdx];
    final it = meal.items[itemIdx];
    final veg = it['veg'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(color: FFColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                        border: Border.all(
                          color: veg == false
                              ? const Color(0xFFEF4444)
                              : veg == true
                              ? const Color(0xFF22C55E)
                              : FFColors.muted,
                          width: 2,
                        ),
                      ),
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: veg == false
                              ? const Color(0xFFEF4444)
                              : veg == true
                              ? const Color(0xFF22C55E)
                              : FFColors.muted,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        _s(it['name'], 'Food'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _showMicros(
                        context,
                        title: 'Micronutrients',
                        subtitle: _s(it['name']),
                        items: [it],
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          border: Border.all(
                            color: FFColors.accent.withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.leaf,
                              size: 11,
                              color: FFColors.accent,
                            ),
                            SizedBox(width: FFDesign.spaceXs),
                            Text(
                              'Micros',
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
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        _fmt1(asDouble(it['qty'], 1)),
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.surface2,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: Text(
                          _s(it['unit'], 'serving'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w600,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Flexible(
                      child: Text(
                        '${asInt(it['kcal'])} Kcal',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_s(it['equivalentNote']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _s(it['equivalentNote']),
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontStyle: FontStyle.italic,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: FFColors.surface2.withValues(alpha: 0.7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'P:${_fmt1(asDouble(it['protein']))} g · C:${_fmt1(asDouble(it['carbs']))} g · F:${_fmt1(asDouble(it['fat']))} g',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                      color: FFColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                _sourceBadge(_s(it['source'])),
                const Spacer(),
                GestureDetector(
                  onTap: () => _itemActionsSheet(
                    context,
                    store: widget.store,
                    item: it,
                    onUpdate: (updated) =>
                        setState(() => meal.items[itemIdx] = updated),
                    onDelete: () =>
                        setState(() => meal.items.removeAt(itemIdx)),
                    onSaveRecipe: () => _saveRecipeSheet(
                      context,
                      widget.store,
                      meal.slot,
                      meal.items,
                    ),
                  ),
                  child: const SizedBox(
                    width: 40,
                    height: 36,
                    child: Icon(
                      LucideIcons.ellipsis,
                      size: 18,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- KYC / bank / settlement

/// Normalised KYC status: not_submitted | pending | verified | rejected.
/// Older records used 'submitted' for pending.
String _kycStatus(Map<String, dynamic> me) {
  final raw = _s(me['kycStatus'], 'not_submitted').toLowerCase();
  return switch (raw) {
    'submitted' || 'pending' || 'under_review' || 'in_review' => 'pending',
    'verified' || 'approved' => 'verified',
    'rejected' => 'rejected',
    _ => 'not_submitted',
  };
}

String _kycLabel(String status) => switch (status) {
  'pending' => 'In review',
  'verified' => 'KYC verified',
  'rejected' => 'Action needed',
  _ => 'Not completed',
};

/// Settlement ledger entries (local payouts) for this trainer, newest first.
List<Map<String, dynamic>> _settlements(FFStore store) =>
    store
        .trainerList('payments')
        .where((p) => p['kindNote'] == 'payout')
        .toList()
      ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));

/// KYC + bank details (prototype KycBankSection). Mandatory for Admin
/// approval and auto settlement; private — clients never see this.
/// Documents upload as PDF or photo; numbers are masked in summaries
/// and never stored in full on this device. Admin verifies from the
/// Admin portal — there is no verify/reject/settle action in Trainer.
class _KycBankPage extends StatefulWidget {
  const _KycBankPage({required this.store, this.embedded = false});
  final FFStore store;

  /// Inside the approval gate / profile section (no page scaffold,
  /// no settlement ledger — that lives in Earnings).
  final bool embedded;
  @override
  State<_KycBankPage> createState() => _KycBankPageState();
}

class _KycBankPageState extends State<_KycBankPage> {
  final _legalName = TextEditingController();
  final _pan = TextEditingController();
  final _idNumber = TextEditingController();
  final _holder = TextEditingController();
  final _account = TextEditingController();
  final _confirm = TextEditingController();
  final _ifsc = TextEditingController();
  final _bankName = TextEditingController();
  final _upi = TextEditingController();
  String _idType = 'Aadhaar';
  String _accountType = 'savings';
  String _error = '';
  String _busy = '';
  bool _editing = true;
  // kind -> doc map {kind, idType, name, path, sizeBytes, base64, status}
  final Map<String, Map<String, dynamic>> _docs = {};

  Map<String, dynamic> get _me => widget.store.me ?? <String, dynamic>{};

  static const _idTypes = [
    'Aadhaar',
    'Passport',
    'Driving licence',
    'Voter ID',
  ];

  @override
  void initState() {
    super.initState();
    final me = _me;
    _legalName.text = _s(me['kycLegalName'], _s(me['name']));
    _pan.text = _s(me['kycPanMasked']);
    _idType = _s(me['kycIdType'], 'Aadhaar');
    if (!_idTypes.contains(_idType)) _idType = 'Aadhaar';
    _idNumber.text = _s(me['kycIdMasked']);
    _holder.text = _s(me['bankHolder']);
    _ifsc.text = _s(me['bankIfsc']);
    _bankName.text = _s(me['bankName']);
    _accountType = _s(me['bankAccountType'], 'savings');
    _upi.text = _s(me['upiId']);
    for (final d in mapList(me['kycDocs'])) {
      _docs[_s(d['kind'])] = Map<String, dynamic>.from(d);
    }
    if (_docs['pan'] == null && _s(me['kycPanFile']).isNotEmpty) {
      _docs['pan'] = {'kind': 'pan', 'name': _s(me['kycPanFile'])};
    }
    if (_docs['id'] == null && _s(me['kycIdFile']).isNotEmpty) {
      _docs['id'] = {
        'kind': 'id',
        'idType': _idType,
        'name': _s(me['kycIdFile']),
      };
    }
    final status = _kycStatus(me);
    _editing = status == 'not_submitted' || status == 'rejected';
  }

  @override
  void dispose() {
    for (final c in [
      _legalName,
      _pan,
      _idNumber,
      _holder,
      _account,
      _confirm,
      _ifsc,
      _bankName,
      _upi,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _mask(String v) => v.length <= 4
      ? v
      : '${'•' * math.min(8, v.length - 4)}${v.substring(v.length - 4)}';

  bool _isMasked(String v) => v.contains('•');

  /// Prototype kycMissingClient, adapted for masked-on-device values:
  /// an unchanged masked value counts as present and valid.
  List<String> _missing() {
    final missing = <String>[];
    final pan = _pan.text.trim().toUpperCase().replaceAll(' ', '');
    final idNum = _idNumber.text.trim().toUpperCase().replaceAll(
      RegExp(r'[\s-]'),
      '',
    );
    final account = _account.text.trim().replaceAll(RegExp(r'[\s-]'), '');
    final confirm = _confirm.text.trim().replaceAll(RegExp(r'[\s-]'), '');
    final ifsc = _ifsc.text.trim().toUpperCase().replaceAll(' ', '');
    if (_legalName.text.trim().length < 3) {
      missing.add('legal name (as on PAN)');
    }
    if (!_isMasked(pan) && !RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(pan)) {
      missing.add('valid PAN number');
    }
    if (_docs['pan'] == null) missing.add('PAN document');
    final idOk = _isMasked(idNum)
        ? idNum.isNotEmpty
        : _idType == 'Aadhaar'
        ? RegExp(r'^[0-9]{12}$').hasMatch(idNum)
        : _idType == 'Passport'
        ? RegExp(r'^[A-Z][0-9]{7}$').hasMatch(idNum)
        : idNum.length >= 8;
    if (!idOk) missing.add('valid $_idType number');
    if (_docs['id'] == null) missing.add('identity document');
    if (_holder.text.trim().length < 3) {
      missing.add('bank account holder name');
    }
    final hasSavedAccount = _s(_me['bankMasked']).isNotEmpty;
    if (account.isEmpty && !hasSavedAccount) {
      missing.add('valid bank account number (9–18 digits)');
    } else if (account.isNotEmpty &&
        !RegExp(r'^[0-9]{9,18}$').hasMatch(account)) {
      missing.add('valid bank account number (9–18 digits)');
    }
    if (account.isNotEmpty && account != confirm) {
      missing.add('account numbers must match');
    }
    if (!RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(ifsc)) {
      missing.add('valid IFSC code');
    }
    if (_upi.text.trim().isNotEmpty &&
        !RegExp(r'^[\w.-]+@[\w.-]+$').hasMatch(_upi.text.trim())) {
      missing.add('valid UPI ID (or leave it blank)');
    }
    return missing;
  }

  Future<void> _pickFile(String kind) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    final file = result?.files.single;
    if (file == null || !mounted) return;
    final isPdf = file.extension?.toLowerCase() == 'pdf';
    if (file.size > (isPdf ? 8000000 : 5000000)) {
      setState(
        () => _error = isPdf
            ? 'PDF is too large (max 8 MB).'
            : 'Photo is too large (max 5 MB).',
      );
      return;
    }
    final bytes = file.bytes;
    setState(() {
      _error = '';
      _docs[kind] = {
        'kind': kind,
        if (kind == 'id') 'idType': _idType,
        'name': file.name,
        'path': file.path ?? '',
        'sizeBytes': file.size,
        'base64': (bytes != null && bytes.length <= 600000)
            ? base64Encode(bytes)
            : '',
        'status': 'pending',
        'pickedAt': DateTime.now().toIso8601String(),
      };
    });
    toast(
      context,
      'Document attached — save or submit below to send it for verification.',
    );
  }

  Future<void> _pickPhoto(String kind, ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null || !mounted) return;
    var size = 0;
    var b64 = '';
    try {
      final bytes = await File(picked.path).readAsBytes();
      size = bytes.length;
      if (bytes.length <= 600000) b64 = base64Encode(bytes);
    } catch (_) {}
    if (!mounted) return;
    if (size > 5000000) {
      setState(() => _error = 'Photo is too large (max 5 MB).');
      return;
    }
    setState(() {
      _error = '';
      _docs[kind] = {
        'kind': kind,
        if (kind == 'id') 'idType': _idType,
        'name': picked.name,
        'path': picked.path,
        'sizeBytes': size,
        'base64': b64,
        'status': 'pending',
        'pickedAt': DateTime.now().toIso8601String(),
      };
    });
    toast(
      context,
      'Document attached — save or submit below to send it for verification.',
    );
  }

  void _viewDoc(String kind, String title) {
    final doc = _docs[kind];
    if (doc == null) return;
    final b64 = _s(doc['base64']);
    final path = _s(doc['path']);
    final isPdf = _s(doc['name']).toLowerCase().endsWith('.pdf');
    showFFSheet(
      context,
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _s(doc['name'], 'Document'),
            style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          if (!isPdf && b64.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              child: Image.memory(
                base64Decode(b64),
                width: double.infinity,
                cacheWidth: 1080,
                fit: BoxFit.contain,
              ),
            )
          else if (!isPdf && path.isNotEmpty && File(path).existsSync())
            ClipRRect(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              child: Image.file(
                File(path),
                width: double.infinity,
                cacheWidth: 1080,
                fit: BoxFit.contain,
              ),
            )
          else
            Text(
              isPdf
                  ? 'PDF document attached. Admin opens it from the Admin portal for verification.'
                  : 'Document attached on this device. Admin opens it from the Admin portal for verification.',
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                color: FFColors.muted,
                height: 1.45,
              ),
            ),
        ],
      ),
    );
  }

  void _save({required bool submit}) {
    if (submit) {
      final missing = _missing();
      if (missing.isNotEmpty) {
        setState(
          () => _error =
              'KYC is mandatory — add ${missing.join(', ')} before submitting for verification.',
        );
        return;
      }
    }
    setState(() {
      _busy = submit ? 'submit' : 'save';
      _error = '';
    });
    final me = widget.store.me;
    if (me == null) return;
    final pan = _pan.text.trim().toUpperCase().replaceAll(' ', '');
    final idNum = _idNumber.text.trim().toUpperCase().replaceAll(
      RegExp(r'[\s-]'),
      '',
    );
    final account = _account.text.trim().replaceAll(RegExp(r'[\s-]'), '');
    final docs = _docs.values
        .map(
          (d) => {
            ...d,
            'status': submit ? 'pending' : _s(d['status'], 'draft'),
          },
        )
        .toList();
    me['kycStatus'] = submit ? 'pending' : 'incomplete';
    me['kycLegalName'] = _legalName.text.trim();
    if (!_isMasked(pan) && pan.isNotEmpty) me['kycPanMasked'] = _mask(pan);
    me['kycIdType'] = _idType;
    if (!_isMasked(idNum) && idNum.isNotEmpty) {
      me['kycIdMasked'] = _mask(idNum);
    }
    me['kycDocs'] = docs;
    me['kycPanFile'] = _s(_docs['pan']?['name']);
    me['kycIdFile'] = _s(_docs['id']?['name']);
    me['bankHolder'] = _holder.text.trim();
    if (account.isNotEmpty) me['bankMasked'] = _mask(account);
    me['bankIfsc'] = _ifsc.text.trim().toUpperCase().replaceAll(' ', '');
    me['bankName'] = _bankName.text.trim();
    me['bankAccountType'] = _accountType;
    me['upiId'] = _upi.text.trim();
    if (submit) {
      me['kycSubmittedAt'] = DateTime.now().toIso8601String();
      me.remove('kycReviewNote');
      // Admin queue record (Admin portal reads the same shape).
      final queue = widget.store.list('kycReviews');
      final open = queue.where(
        (q) =>
            q['trainerPhone'] == widget.store.phone && q['status'] == 'pending',
      );
      final entry = <String, dynamic>{
        'id': open.isEmpty
            ? 'kyc-${DateTime.now().microsecondsSinceEpoch}'
            : open.first['id'],
        'trainerPhone': widget.store.phone,
        'trainerName': widget.store.myName,
        'legalName': me['kycLegalName'],
        'status': 'pending',
        'submittedAt': me['kycSubmittedAt'],
        'documents': [
          for (final d in docs)
            {'kind': d['kind'], 'name': d['name'], 'status': 'pending'},
        ],
        'bankMasked': me['bankMasked'],
        'bankIfsc': me['bankIfsc'],
      };
      if (open.isEmpty) {
        widget.store.addTo('kycReviews', entry);
      } else {
        open.first.addAll(entry);
      }
    }
    widget.store.save();
    setState(() {
      _busy = '';
      _editing = false;
    });
    toast(
      context,
      submit
          ? 'KYC submitted — Admin will verify it. KYC verification is mandatory before your account can be approved and settlements can be paid.'
          : 'KYC & bank details saved. Submit for verification when everything is complete.',
    );
  }

  Widget _docField(String kind, String label) {
    final doc = _docs[kind];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 150,
          child: Text(
            label,
            style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w600),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => _pickFile(kind),
          style: _ghostStyle(),
          icon: const Icon(LucideIcons.fileUp, size: 15),
          label: Text(
            doc == null ? 'Upload PDF / photo' : 'Replace',
            maxLines: 1,
            softWrap: false,
          ),
        ),
        OutlinedButton.icon(
          onPressed: () => _pickPhoto(kind, ImageSource.camera),
          style: _ghostStyle(),
          icon: const Icon(LucideIcons.camera, size: 15),
          label: const Text('Camera', maxLines: 1, softWrap: false),
        ),
        if (doc != null)
          OutlinedButton.icon(
            onPressed: () => _viewDoc(kind, label),
            style: _ghostStyle(),
            icon: const Icon(LucideIcons.eye, size: 15),
            label: Text(
              _s(doc['name'], 'View document').length > 24
                  ? _s(doc['name']).substring(0, 24)
                  : _s(doc['name'], 'View document'),
              maxLines: 1,
              softWrap: false,
            ),
          ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    final me = _me;
    final status = _kycStatus(me);
    final checks = <({String label, bool done, String hint})>[
      (
        label: 'PAN card',
        done:
            _docs['pan'] != null &&
            (_isMasked(_pan.text) ||
                RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$')
                    .hasMatch(_pan.text.trim().toUpperCase())),
        hint: _s(me['kycPanMasked']).isNotEmpty
            ? _s(me['kycPanMasked'])
            : 'Number + document',
      ),
      (
        label: 'Identity document',
        done: _docs['id'] != null && _idNumber.text.trim().isNotEmpty,
        hint: _s(me['kycIdMasked']).isNotEmpty
            ? '$_idType ${_s(me['kycIdMasked'])}'
            : 'Aadhaar / Passport / Licence / Voter ID',
      ),
      (
        label: 'Bank account',
        done: _s(me['bankMasked']).isNotEmpty && _s(me['bankIfsc']).isNotEmpty,
        hint: _s(me['bankMasked']).isNotEmpty
            ? '${_s(me['bankMasked'])} · ${_s(me['bankIfsc'])}'
            : 'For auto settlement',
      ),
      (
        label: 'Admin verification',
        done: status == 'verified',
        hint: status == 'verified'
            ? 'Verified — settlement ready'
            : status == 'pending'
            ? 'Submitted — waiting for Admin'
            : status == 'rejected'
            ? 'Needs correction'
            : 'Mandatory for approval',
      ),
    ];
    final doneCount = checks.where((c) => c.done).length;
    final statusLabel = status == 'verified'
        ? 'KYC verified'
        : status == 'pending'
        ? 'In review'
        : status == 'rejected'
        ? 'Action needed'
        : 'Not completed';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FFCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: FFColors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.shieldCheck,
                      size: FFDesign.iconMd,
                      color: FFColors.accent,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'KYC & bank',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Mandatory for approval & auto settlement. Private — clients never see this.',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            color: FFColors.muted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  _miniPill(
                    statusLabel,
                    status == 'verified'
                        ? FFColors.accentSoft2
                        : status == 'rejected'
                        ? FFColors.dangerBg
                        : FFColors.warning.withValues(alpha: 0.15),
                    status == 'verified'
                        ? FFColors.accent2
                        : status == 'rejected'
                        ? FFColors.danger
                        : FFColors.warningSoft,
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                child: Container(
                  height: 6,
                  color: FFColors.barTrack,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: doneCount / checks.length,
                    child: Container(color: FFColors.accent),
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              for (var i = 0; i < checks.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _checkRow(checks[i].label, checks[i].done, checks[i].hint),
              ],
              if (status == 'rejected' &&
                  _s(me['kycReviewNote']).isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceMd),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.dangerBg.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(color: FFColors.dangerBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'NOTE FROM ADMIN',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: FFColors.danger,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceXs),
                      Text(
                        _s(me['kycReviewNote']),
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          color: FFColors.dangerSoft,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (status == 'verified') ...[
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    const Icon(
                      LucideIcons.wallet,
                      size: 15,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Auto settlement pays to ${_s(me['bankMasked'])} · ${_s(me['bankIfsc'])}${_s(me['bankName']).isNotEmpty ? ' · ${_s(me['bankName'])}' : ''}',
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (!_editing) ...[
                const SizedBox(height: FFDesign.spaceMd),
                _fullWidth(
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _editing = true),
                    style: _ghostStyle(),
                    icon: const Icon(LucideIcons.pencil, size: 14),
                    label: Text(
                      status == 'verified'
                          ? 'Update KYC / bank'
                          : 'Edit KYC & bank',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ],
              if (_editing && status == 'verified') ...[
                const SizedBox(height: FFDesign.spaceMd),
                const Text(
                  'Changing verified details sends KYC back to Admin for re-verification, and auto settlement pauses until it is verified again.',
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                    color: FFColors.warningSoft,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_editing) ...[
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Identity (KYC)',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _legalName,
                  label: 'Legal name (as on PAN)',
                  hint: 'Full legal name',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _pan,
                  label: 'PAN number',
                  hint: 'ABCDE1234F',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _docField('pan', 'PAN document'),
                const SizedBox(height: FFDesign.spaceMd),
                _select(
                  label: 'Identity document',
                  value: _idType,
                  options: [for (final t in _idTypes) (value: t, label: t)],
                  onChanged: (v) => setState(() => _idType = v),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _idNumber,
                  label: '$_idType number',
                  hint: _idType == 'Aadhaar'
                      ? '12-digit Aadhaar number'
                      : 'Document number',
                  keyboardType: _idType == 'Aadhaar'
                      ? TextInputType.number
                      : TextInputType.text,
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _docField('id', '$_idType document'),
                const SizedBox(height: FFDesign.spaceMd),
                const Divider(height: 1),
                const SizedBox(height: FFDesign.spaceMd),
                const Text(
                  'Bank account — auto settlement',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _holder,
                  label: 'Account holder name',
                  hint: 'Name exactly as in bank records',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _account,
                  label: _s(me['bankMasked']).isNotEmpty
                      ? 'Account number (saved ${_s(me['bankMasked'])})'
                      : 'Account number',
                  hint: '9–18 digits',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _confirm,
                  label: 'Confirm account number',
                  hint: 'Type it again',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _ifsc,
                  label: 'IFSC code',
                  hint: 'HDFC0001234',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _select(
                  label: 'Account type',
                  value: _accountType,
                  options: const [
                    (value: 'savings', label: 'Savings'),
                    (value: 'current', label: 'Current'),
                  ],
                  onChanged: (v) => setState(() => _accountType = v),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _bankName,
                  label: 'Bank name (optional)',
                  hint: 'e.g. HDFC Bank',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFField(
                  controller: _upi,
                  label: 'UPI ID (optional)',
                  hint: 'name@okbank',
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _docField(
                  'bankProof',
                  'Cancelled cheque / passbook (optional)',
                ),
                if (_error.isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: FFColors.dangerBg.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                      border: Border.all(color: FFColors.dangerBorder),
                    ),
                    child: Text(
                      _error,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w600,
                        color: FFColors.danger,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: FFDesign.spaceMd),
                _fullWidth(
                  FilledButton.icon(
                    onPressed: _busy.isNotEmpty
                        ? null
                        : () => _save(submit: true),
                    style: _limeStyle(),
                    icon: const Icon(LucideIcons.shieldCheck, size: FFDesign.iconSm),
                    label: Text(
                      _busy == 'submit'
                          ? 'Submitting…'
                          : 'Submit KYC for verification',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _fullWidth(
                  OutlinedButton(
                    onPressed: _busy.isNotEmpty
                        ? null
                        : () => _save(submit: false),
                    style: _ghostStyle(),
                    child: Text(
                      _busy == 'save' ? 'Saving…' : 'Save draft',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.lock, size: 14, color: FFColors.accent),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Your documents and bank details are private — only you and Admin (for verification) can see them. Earnings settle automatically to this account once KYC is verified.',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          color: FFColors.muted,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) => _content(context),
      );
    }
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: widget.store,
            builder: (context, _) => ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.maybePop(context),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: FFColors.surface2,
                          shape: BoxShape.circle,
                          border: Border.all(color: FFColors.border),
                        ),
                        child: const Icon(
                          LucideIcons.arrowLeft,
                          size: 18,
                          color: FFColors.muted,
                          semanticLabel: 'Back',
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    const Expanded(
                      child: Text(
                        'KYC & bank',
                        style: TextStyle(
                          fontSize: FFDesign.textTitle,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _content(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- share profile

/// Branded share poster: renders a real PNG from the poster widget
/// (RepaintBoundary, 1080x1350) and offers it through the platform
/// share sheet. No share plugin is bundled in this build, so the sheet
/// is attempted over a method channel and falls back to a local sheet
/// with the saved PNG + caption copy.
class _ShareProfilePage extends StatefulWidget {
  const _ShareProfilePage({required this.store});
  final FFStore store;
  @override
  State<_ShareProfilePage> createState() => _ShareProfilePageState();
}

class _ShareProfilePageState extends State<_ShareProfilePage> {
  final _posterKey = GlobalKey();
  bool _busy = false;

  Map<String, dynamic> get _me => widget.store.me ?? <String, dynamic>{};

  String get _caption {
    final me = _me;
    final name = _s(me['name'], widget.store.myName);
    final rating = _trainerRating(widget.store);
    final reviews = widget.store.trainerList('reviews').length;
    final experience = asInt(me['experienceYears'] ?? me['experience']);
    final modes = _strList(me['modes'])
        .map((m) => m.toLowerCase().contains('online') ? 'Online' : 'Offline')
        .join(' + ');
    final place = [
      _s(me['area'], _s(me['serviceArea'])),
      _s(me['city']),
    ].where((x) => x.isNotEmpty).join(', ');
    final price = asInt(me['sessionPrice']);
    return [
      'Train with $name on FitFreaker',
      [
        _s(me['specialty'], 'Fitness Coach'),
        if (experience > 0) '$experience yrs experience',
        if (rating != null) '${_fmt1(rating)}★ ($reviews reviews)',
        if (modes.isNotEmpty) modes,
        if (place.isNotEmpty) place,
      ].join(' · '),
      price > 0
          ? 'Sessions from ${inr(price)} — workout plans, diet plans and 1-to-1 coaching in one app.'
          : 'Workout plans, diet plans and 1-to-1 coaching in one app.',
      'Download FitFreaker and start today: https://www.fitfreaker.com/?utm_source=trainer_share&utm_medium=poster&utm_campaign=trainer_profile',
      '#FitFreaker #FitnessCoach #PersonalTrainer #Workout #DietPlan #FitnessIndia',
    ].join('\n');
  }

  String get _fileName =>
      'fitfreaker-${_s(_me['name'], widget.store.myName).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}.png';

  Future<File?> _capturePng() async {
    final boundary =
        _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    // Poster is laid out at 360x450 logical; 3x gives 1080x1350.
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    final file = File('${Directory.systemTemp.path}/$_fileName');
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _capturePng();
      if (file == null) {
        if (mounted) toast(context, 'Could not create the poster PNG.');
        return;
      }
      final me = widget.store.me;
      if (me != null) {
        me['lastSharePosterPath'] = file.path;
        me['lastSharePosterAt'] = DateTime.now().toIso8601String();
        widget.store.save();
      }
      var shared = false;
      try {
        // Native share sheet when the host app registers this channel.
        shared =
            await const MethodChannel('fitfreaker/share').invokeMethod<bool>(
              'shareFile',
              {'path': file.path, 'text': _caption},
            ) ??
            false;
      } on MissingPluginException {
        shared = false;
      } on PlatformException {
        shared = false;
      }
      if (!mounted) return;
      if (!shared) _fallbackSheet(file);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _capturePng();
      if (file == null) {
        if (mounted) {
          toast(
            context,
            "The poster couldn't be created on this device — copy the caption below instead.",
          );
        }
        return;
      }
      final me = widget.store.me;
      if (me != null) {
        me['lastSharePosterPath'] = file.path;
        me['lastSharePosterAt'] = DateTime.now().toIso8601String();
        widget.store.save();
      }
      if (mounted) {
        toast(
          context,
          'Poster downloaded — post it on Instagram, WhatsApp Status or Facebook with the caption below.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _whatsApp() async {
    final url = 'https://wa.me/?text=${Uri.encodeComponent(_caption)}';
    if (!await _openExternalLink(url)) {
      await Clipboard.setData(ClipboardData(text: _caption));
      if (mounted) {
        toast(
          context,
          'Caption copied — paste it in WhatsApp with your poster.',
        );
      }
    }
  }

  void _fallbackSheet(File file) {
    showFFSheet(
      context,
      title: 'Share poster',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            child: Image.file(file, width: double.infinity, fit: BoxFit.cover),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            _caption,
            style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            'PNG saved on this device: ${file.path}',
            style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _caption));
                if (mounted) {
                  Navigator.pop(context);
                  toast(context, 'Caption copied — paste it with your poster.');
                }
              },
              style: _limeStyle(),
              icon: const Icon(LucideIcons.copy, size: 15),
              label: const Text('Copy caption'),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _download,
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.download, size: 15),
                  label: const Text('Download', maxLines: 1, softWrap: false),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _whatsApp,
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.messageCircle, size: 15),
                  label: const Text('WhatsApp', maxLines: 1, softWrap: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          const Text(
            'Instagram: download the poster, post it, then paste the caption.',
            style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption, height: 1.45),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final name = _s(me['name'], widget.store.myName);
    final rating = _trainerRating(widget.store);
    final reviews = widget.store.trainerList('reviews').length;
    final experience = asInt(me['experienceYears'] ?? me['experience']);
    final transformations = asInt(me['transformations']);
    final modes = me['modes'] is List
        ? (me['modes'] as List).map((e) => '$e').toList()
        : <String>[];
    final chips = <String>[
      if (modes.any((m) => m.toLowerCase().contains('online'))) 'Online',
      if (modes.any((m) => m.toLowerCase().contains('offline')))
        'Offline at your gym',
      if (modes.isEmpty) ...['Online', 'Offline at your gym'],
      'Workout + Diet',
    ];
    return Scaffold(
      backgroundColor: FFColors.bg,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.maybePop(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        shape: BoxShape.circle,
                        border: Border.all(color: FFColors.border),
                      ),
                      child: const Icon(
                        LucideIcons.arrowLeft,
                        size: 18,
                        color: FFColors.muted,
                        semanticLabel: 'Back',
                      ),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  const Expanded(
                    child: Text(
                      'Share profile',
                      style: TextStyle(
                        fontSize: FFDesign.textTitle,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              const Text(
                'Your branded FitFreaker poster for Instagram, WhatsApp Status and Facebook — made from your coach profile.',
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  color: FFColors.muted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RepaintBoundary(
                    key: _posterKey,
                    child: Container(
                      width: 360,
                      height: 450,
                      padding: const EdgeInsets.all(24),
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
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: 312,
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                                child: Image.asset(
                                  'assets/brand/logo.jpg',
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              const Text(
                                'FitFreaker',
                                style: TextStyle(
                                  fontSize: FFDesign.textSection,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: FFDesign.spaceXxl),
                          FFPersonAvatar(
                            name,
                            photo: ffPhotoOf(me),
                            size: 72,
                            ring: true,
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          Text(
                            _s(
                              me['specialty'],
                              _s(
                                me['headline'],
                                'Personal Trainer · Workout + Nutrition',
                              ),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w600,
                              color: FFColors.accent2,
                            ),
                          ),
                          if (experience > 0 ||
                              transformations > 0 ||
                              rating != null) ...[
                            const SizedBox(height: FFDesign.spaceMd),
                            Text(
                              [
                                if (experience > 0)
                                  '$experience yrs experience',
                                if (transformations > 0)
                                  '$transformations transformations',
                                if (rating != null)
                                  '${_fmt1(rating)} rating ($reviews reviews)',
                              ].join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                          const SizedBox(height: FFDesign.spaceMd),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final c in chips)
                                fsChip(c, on: c == 'Online'),
                            ],
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.surface,
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              border: Border.all(color: FFColors.border),
                            ),
                            child: Row(
                              children: [
                                for (final st in [
                                  (
                                    experience > 0 ? '$experience yrs' : '—',
                                    'Experience',
                                  ),
                                  (
                                    transformations > 0
                                        ? '$transformations'
                                        : '—',
                                    'Results',
                                  ),
                                  (
                                    rating != null ? _fmt1(rating) : '—',
                                    'Rating',
                                  ),
                                ])
                                  Expanded(
                                    child: Column(
                                      children: [
                                        Text(
                                          st.$1,
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          st.$2,
                                          style: const TextStyle(
                                            fontSize: FFDesign.textCaption,
                                            fontWeight: FontWeight.w700,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: FFColors.accent,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                            child: const Text(
                              'Train with me on FitFreaker',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                                color: FFColors.onAccent,
                              ),
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          const Text(
                            'Free on iOS & Android · fitfreaker.com',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              color: FFColors.muted,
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
              const SizedBox(height: FFDesign.spaceMd),
              _fullWidth(
                FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  style: _limeStyle(),
                  icon: const Icon(LucideIcons.share2, size: FFDesign.iconSm),
                  label: Text(
                    _busy ? 'Opening share…' : 'Share poster',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _download,
                      style: _ghostStyle(),
                      icon: const Icon(LucideIcons.download, size: 15),
                      label: const Text(
                        'Download',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _whatsApp,
                      style: _ghostStyle(),
                      icon: const Icon(LucideIcons.messageCircle, size: 15),
                      label: const Text(
                        'WhatsApp',
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'CAPTION',
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _caption),
                            );
                            if (context.mounted) {
                              toast(
                                context,
                                'Caption copied — paste it with your poster on Instagram or WhatsApp.',
                              );
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.accentSoft,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.copy,
                                  size: 14,
                                  color: FFColors.accent2,
                                ),
                                SizedBox(width: FFDesign.spaceSm),
                                Text(
                                  'Copy',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: FFColors.accent2,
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
                      _caption,
                      style: const TextStyle(fontSize: FFDesign.textBody, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              const Text(
                'Instagram: download the poster, post it, then paste the caption. Your photo, rating and price update automatically whenever your profile changes.',
                style: TextStyle(
                  fontSize: FFDesign.textCaption,
                  color: FFColors.muted,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- profile

double? _trainerRating(FFStore store) {
  final reviews = store.trainerList('reviews');
  if (reviews.isEmpty) return null;
  final total = reviews.fold(
    0.0,
    (a, r) => a + asDouble(r['overall'] ?? r['rating']),
  );
  return total / reviews.length;
}

class _TrainerProfile extends StatefulWidget {
  const _TrainerProfile({
    super.key,
    required this.store,
    required this.onChat,
    required this.seg,
    required this.onSeg,
  });
  final FFStore store;
  final VoidCallback onChat;
  final String seg;
  final ValueChanged<String> onSeg;

  @override
  State<_TrainerProfile> createState() => _TrainerProfileState();
}

class _TrainerProfileState extends State<_TrainerProfile> {
  FFStore get store => widget.store;
  VoidCallback get onChat => widget.onChat;
  String get seg => widget.seg;
  ValueChanged<String> get onSeg => widget.onSeg;

  final _scroll = ScrollController();
  final _segKey = GlobalKey();

  // Schedule / Showcase / Earnings content sits below the menu card;
  // opening one (tap or harness deep-link) scrolls it into view
  // instead of leaving it below the fold.
  void _scrollToSeg() {
    if (!const {
      'availability',
      'showcase',
      'reviews',
      'earnings',
      'kyc',
    }.contains(seg)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _segKey.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.02,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _scrollToSeg();
  }

  @override
  void didUpdateWidget(_TrainerProfile old) {
    super.didUpdateWidget(old);
    if (old.seg != seg) _scrollToSeg();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _me => store.me ?? <String, dynamic>{};

  void _persist(Map<String, dynamic> patch) {
    final account = store.account(store.phone ?? '', 'trainer');
    if (account != null) account.addAll(patch);
    store.save();
  }

  Future<void> _pickPhoto(
    BuildContext context,
    String key,
    ImageSource source,
    String success,
  ) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null || !context.mounted) return;
    final cropped = await showFFPhotoCrop(
      context,
      path: picked.path,
      aspect: key == 'coverPath' ? 3 : 1,
      title: key == 'coverPath' ? 'Crop cover photo' : 'Crop profile photo',
    );
    if (cropped == null || !context.mounted) return;
    final patch = <String, dynamic>{key: cropped};
    if (key == 'photoPath') patch['photoUrl'] = cropped;
    if (key == 'coverPath') patch['coverUrl'] = cropped;
    _persist(patch);
    toast(context, success);
  }

  @override
  Widget build(BuildContext context) {
    final me = _me;
    final name = _s(me['name'], store.myName);
    final experience = asInt(me['experienceYears'] ?? me['experience']);
    final transformations = asInt(me['transformations']);
    final rating = _trainerRating(store);
    final reviews = store.trainerList('reviews');
    final status = _s(me['status'], 'active');
    final showcaseCount = store.trainerList('transformations').length;
    final workingDays = _strList(me['workingDays'] ?? me['availabilityDays']);
    final slots = _trainerSlots(store);
    final phone = store.phone ?? '';
    final phoneFmt = phone.length == 10
        ? '${phone.substring(0, 5)} ${phone.substring(5)}'
        : phone;

    Widget sectionTitle(String title) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.04,
          color: FFColors.muted,
        ),
      ),
    );

    // Prototype menuRow/actionRow: min-h52, px-4 py-2, icon36, label15/600,
    // trailing 13, chevron17 (rotates when open).
    Widget menuRow({
      required IconData icon,
      required String label,
      Widget? trailing,
      required VoidCallback onTap,
      bool open = false,
      bool danger = false,
    }) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: open
                    ? FFColors.accent
                    : danger
                    ? FFColors.surface2
                    : FFColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: FFDesign.iconSm,
                color: open
                    ? FFColors.onAccent
                    : danger
                    ? FFColors.text
                    : FFColors.accent,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (trailing != null) ...[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: trailing,
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
            ],
            Icon(
              open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
              size: 17,
              color: FFColors.muted,
            ),
          ],
        ),
      ),
    );

    Widget trailingText(String text, {Color? color, bool bold = false}) => Text(
      text,
      maxLines: 1,
      style: TextStyle(
        fontSize: FFDesign.textBody,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: color ?? FFColors.muted,
      ),
    );

    Widget menuCard(List<Widget> rows) => Container(
      decoration: BoxDecoration(
        color: FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        border: Border.all(color: FFColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            rows[i],
          ],
        ],
      ),
    );

    void toggle(String id) => onSeg(seg == id ? '' : id);

    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        124 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _THead(title: 'Profile', action: _topActions(store, onChat)),
        const SizedBox(height: FFDesign.spaceMd),
        // Identity card: cover h-24, avatar72 -mt-9 ring4, name18/800,
        // specialty + app/phone lines, photos editor below divider.
        Container(
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _coverBox(ffCoverOf(me), height: 96),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        FFPersonAvatar(
                          name,
                          photo: ffPhotoOf(me),
                          size: 72,
                          ring: true,
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          height: 1.25,
                                          letterSpacing: -0.27,
                                        ),
                                      ),
                                    ),
                                    if (status == 'approved') ...[
                                      const SizedBox(width: FFDesign.spaceSm),
                                      const Icon(
                                        LucideIcons.shieldCheck,
                                        size: FFDesign.iconSm,
                                        color: FFColors.accent,
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: FFDesign.spaceXs),
                                Text(
                                  _s(me['specialty']).isNotEmpty
                                      ? _s(me['specialty'])
                                      : _s(me['bio'], 'Trainer'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    color: FFColors.muted,
                                  ),
                                ),
                                Text(
                                  'Trainer App · +91 $phoneFmt',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (status != 'approved') ...[
                          const SizedBox(width: FFDesign.spaceSm),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: StatusPill(status),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    const Divider(height: 1),
                    const SizedBox(height: FFDesign.spaceMd),
                    _photoEditor(context),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        sectionTitle('Coach profile'),
        const SizedBox(height: FFDesign.spaceSm),
        menuCard([
          menuRow(
            icon: LucideIcons.user,
            label: 'Details',
            open: seg == 'profile',
            trailing: experience > 0 ? trailingText('$experience yrs') : null,
            onTap: () => toggle('profile'),
          ),
          menuRow(
            icon: LucideIcons.calendarDays,
            label: 'Schedule',
            open: seg == 'availability',
            trailing: trailingText(
              '${workingDays.isEmpty ? 6 : workingDays.length} days · ${slots.length} slots',
            ),
            onTap: () => toggle('availability'),
          ),
          menuRow(
            icon: LucideIcons.trophy,
            label: 'Showcase',
            open: seg == 'showcase',
            trailing: trailingText(
              showcaseCount == 1
                  ? '1 transformation'
                  : '$showcaseCount transformations',
            ),
            onTap: () => toggle('showcase'),
          ),
          menuRow(
            icon: LucideIcons.star,
            label: 'Reviews',
            open: seg == 'reviews',
            trailing: rating == null
                ? trailingText('No reviews')
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      trailingText(_fmt1(rating)),
                      const SizedBox(width: FFDesign.spaceXs),
                      const Icon(
                        LucideIcons.star,
                        size: 12,
                        color: FFColors.accent,
                      ),
                      trailingText(' · ${reviews.length}'),
                    ],
                  ),
            onTap: () => toggle('reviews'),
          ),
          menuRow(
            icon: LucideIcons.shieldCheck,
            label: 'KYC & bank',
            open: seg == 'kyc',
            trailing: _kycStatus(me) == 'verified'
                ? trailingText('Verified', color: FFColors.accent2, bold: true)
                : _kycStatus(me) == 'pending'
                ? trailingText(
                    'In review',
                    color: FFColors.warningSoft,
                    bold: true,
                  )
                : trailingText(
                    'Mandatory',
                    color: FFColors.warningSoft,
                    bold: true,
                  ),
            onTap: () => toggle('kyc'),
          ),
          menuRow(
            icon: LucideIcons.wallet,
            label: 'Earnings',
            open: seg == 'earnings',
            trailing: trailingText(inr(_earnings(store).monthGross)),
            onTap: () => toggle('earnings'),
          ),
        ]),
        SizedBox(key: _segKey),
        if (seg == 'profile') ...[
          const SizedBox(height: FFDesign.spaceMd),
          _tStrip([
            (
              value: experience > 0 ? '$experience yrs' : '—',
              label: 'Experience',
              icon: LucideIcons.clock,
            ),
            (
              value: transformations > 0
                  ? '$transformations'
                  : '$showcaseCount',
              label: 'Results',
              icon: LucideIcons.trendingUp,
            ),
            (
              value: rating == null ? '—' : _fmt1(rating),
              label: reviews.isEmpty ? 'Rating' : '${reviews.length} reviews',
              icon: LucideIcons.star,
            ),
          ]),
          const SizedBox(height: FFDesign.spaceMd),
          _details(context),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            FilledButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _ShareProfilePage(store: store),
                ),
              ),
              style: _limeStyle(),
              icon: const Icon(LucideIcons.share2, size: 15),
              label: const Text('Share profile', maxLines: 1, softWrap: false),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fullWidth(
            OutlinedButton.icon(
              onPressed: () => _editProfileSheet(context),
              style: _ghostStyle(),
              icon: const Icon(LucideIcons.pencil, size: 14),
              label: const Text('Edit profile', maxLines: 1, softWrap: false),
            ),
          ),
        ],
        if (seg == 'availability') ...[
          const SizedBox(height: FFDesign.spaceMd),
          _availability(context),
        ],
        if (seg == 'showcase' || seg == 'reviews') ...[
          const SizedBox(height: FFDesign.spaceMd),
          _showcase(context, reviewsOnly: seg == 'reviews'),
        ],
        if (seg == 'kyc') ...[
          const SizedBox(height: FFDesign.spaceMd),
          _KycBankPage(store: store, embedded: true),
        ],
        if (seg == 'earnings') ...[
          const SizedBox(height: FFDesign.spaceMd),
          _earningsTab(context),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        sectionTitle('Help'),
        const SizedBox(height: FFDesign.spaceSm),
        menuCard([
          menuRow(
            icon: LucideIcons.lifeBuoy,
            label: 'Contact support',
            onTap: () => _supportSheet(context),
          ),
          menuRow(
            icon: LucideIcons.sparkles,
            label: 'Setup guide',
            onTap: () {
              _persist({'ftueDismissed': false});
              toast(context, 'Setup checklist is back on Home.');
            },
          ),
        ]),
        const SizedBox(height: FFDesign.spaceMd),
        sectionTitle('Account'),
        const SizedBox(height: FFDesign.spaceSm),
        menuCard([
          menuRow(
            icon: LucideIcons.logOut,
            label: 'Log out of Trainer App',
            danger: true,
            onTap: store.signOut,
          ),
        ]),
      ],
    );
  }

  Widget _photoEditor(BuildContext context) {
    final me = _me;
    final hasPhoto = ffPhotoOf(me) != null;
    final hasCover = ffCoverOf(me) != null;
    Widget action(String label, VoidCallback onTap) => OutlinedButton(
      onPressed: onTap,
      style: _ghostStyle(),
      child: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            FFPersonAvatar(
              _s(me['name'], store.myName),
              photo: ffPhotoOf(me),
              size: 48,
              ring: true,
            ),
            const SizedBox(width: FFDesign.spaceMd),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profile & cover photo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  Text(
                    'Users see these on your coach card, profile, Get a Coach list, chat and calls.',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      color: FFColors.muted,
                      height: 16 / 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            action(
              hasPhoto ? 'Change profile photo' : 'Add profile photo',
              () => _pickPhoto(
                context,
                'photoPath',
                ImageSource.gallery,
                'Profile photo updated.',
              ),
            ),
            action(
              'Camera',
              () => _pickPhoto(
                context,
                'photoPath',
                ImageSource.camera,
                'Profile photo updated.',
              ),
            ),
            if (hasPhoto)
              action('Remove photo', () {
                _persist({'photoPath': '', 'photoUrl': ''});
                toast(context, 'Profile photo removed.');
              }),
            action(
              hasCover ? 'Change cover photo' : 'Add cover photo',
              () => _pickPhoto(
                context,
                'coverPath',
                ImageSource.gallery,
                'Cover photo updated.',
              ),
            ),
            if (hasCover)
              action('Remove cover', () {
                _persist({'coverPath': '', 'coverUrl': ''});
                toast(context, 'Cover photo removed.');
              }),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'Photos are cropped on this device and stored here. Cloud sync arrives with the release build.',
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            color: FFColors.muted,
            height: 16 / 12,
          ),
        ),
      ],
    );
  }

  Widget _details(BuildContext context) {
    final me = _me;
    final modes = (me['modes'] is List)
        ? (me['modes'] as List).map((e) => '$e').join(' · ')
        : _s(me['modes']);
    final area = _s(me['serviceArea'], _s(me['area']));
    final radius = asInt(me['radiusKm']);
    final rows = <(String, String)>[
      ('Training modes', modes.isEmpty ? 'Not set' : modes),
      (
        'Service area',
        [
              if (area.isNotEmpty) area,
              if (_s(me['city']).isNotEmpty) _s(me['city']),
            ].join(', ') +
            (radius > 0 ? ' · ${radius} km radius' : ''),
      ),
      if (asInt(me['sessionPrice']) > 0)
        ('Session price', '${inr(asInt(me['sessionPrice']))} / session'),
      if (asInt(me['travelFee']) > 0)
        ('Travel fee', inr(asInt(me['travelFee']))),
      if (asInt(me['consultationFee'] ?? me['consultFee']) > 0)
        ('Consultation', inr(asInt(me['consultationFee'] ?? me['consultFee']))),
      if (_s(me['qualifications']).isNotEmpty)
        ('Qualifications', _s(me['qualifications'])),
      if (_s(me['certifications']).isNotEmpty)
        ('Certifications', _s(me['certifications'])),
      if (_s(me['languages']).isNotEmpty) ('Languages', _s(me['languages'])),
      if (_s(me['bio']).isNotEmpty) ('About', _s(me['bio'])),
    ];
    return FFCard(
      flat: true,
      padding: const EdgeInsets.all(14),
      radius: FFDesign.cardRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _photoEditor(context),
          const SizedBox(height: FFDesign.spaceMd),
          const Divider(height: 1, color: FFColors.border),
          const SizedBox(height: FFDesign.spaceMd),
          for (var i = 0; i < rows.length; i++) ...[
            if (i == 0) ...[
              Text(
                'Coaching',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  color: FFColors.accent2,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ] else
              const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 112,
                  child: Text(
                    rows[i].$1,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      color: FFColors.muted,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Text(
                    rows[i].$2,
                    style: const TextStyle(fontSize: FFDesign.textBody, height: 20 / 14),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () {
                _persist({'ftueDismissed': false});
                toast(context, 'First-time setup guide is back on Home.');
              },
              style: _ghostStyle(),
              child: const Text('Replay setup guide'),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _editProfileSheet(context),
              style: _limeStyle(),
              icon: const Icon(LucideIcons.pencil, size: 14),
              label: const Text('Edit profile'),
            ),
          ),
        ],
      ),
    );
  }

  void _editProfileSheet(BuildContext context) {
    final me = Map<String, dynamic>.from(_me);
    final name = TextEditingController(text: _s(me['name'], store.myName));
    final bio = TextEditingController(text: _s(me['bio']));
    final specialty = TextEditingController(text: _s(me['specialty']));
    final otherSpec = TextEditingController(
      text: _s(me['otherSpecializations']),
    );
    final qualifications = TextEditingController(
      text: _s(me['qualifications']),
    );
    final certifications = TextEditingController(
      text: _s(me['certifications']),
    );
    final experience = TextEditingController(
      text: '${asInt(me['experienceYears'] ?? me['experience'])}',
    );
    final transformations = TextEditingController(
      text: '${asInt(me['transformations'])}',
    );
    final languages = TextEditingController(text: _s(me['languages']));
    final area = TextEditingController(
      text: _s(me['serviceArea'], _s(me['area'])),
    );
    final city = TextEditingController(text: _s(me['city']));
    final radius = TextEditingController(text: '${asInt(me['radiusKm'])}');
    final sessionPrice = TextEditingController(
      text: '${asInt(me['sessionPrice'])}',
    );
    final travelFee = TextEditingController(text: '${asInt(me['travelFee'])}');
    final consultFee = TextEditingController(
      text: '${asInt(me['consultationFee'] ?? me['consultFee'])}',
    );
    final duration = TextEditingController(
      text: '${asInt(me['sessionDurationMin'], 60)}',
    );
    final tags = TextEditingController(
      text: me['tags'] is List
          ? (me['tags'] as List).join(', ')
          : _s(me['tags']),
    );
    final categories = TextEditingController(
      text: me['categories'] is List
          ? (me['categories'] as List).join(', ')
          : _s(me['categories']),
    );
    final baseLat = TextEditingController(text: _s(me['baseLat']));
    final baseLng = TextEditingController(text: _s(me['baseLng']));
    var gender = _s(me['gender'], 'Male');
    var tier = _s(me['tier'], 'Standard');
    final existingModes = (me['modes'] is List)
        ? (me['modes'] as List).map((e) => '$e').toList()
        : <String>[];
    var mode = existingModes.length >= 2
        ? 'both'
        : existingModes.any((m) => m.toLowerCase().contains('offline'))
        ? 'offline'
        : 'online';

    var certName = _s(me['documentName']);
    var certPath = _s(me['documentUrl'], _s(me['documentPath']));
    showFFSheet(
      context,
      title: _trainerLive(store)
          ? 'Edit professional profile'
          : 'Edit trainer application',
      child: StatefulBuilder(
        builder: (context, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FFField(controller: name, label: 'Name'),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _select(
                    label: 'Gender',
                    value: const ['Male', 'Female', 'Other'].contains(gender)
                        ? gender
                        : 'Male',
                    options: const [
                      (value: 'Male', label: 'Male'),
                      (value: 'Female', label: 'Female'),
                      (value: 'Other', label: 'Other'),
                    ],
                    onChanged: (v) => setLocal(() => gender = v),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: _select(
                    label: 'Coach tier',
                    value:
                        const [
                          'FitFreaker Coach',
                          'Standard',
                          'Advance',
                          'Advance+',
                          'Premium',
                          'Elite',
                        ].contains(tier)
                        ? tier
                        : 'Standard',
                    options: const [
                      (value: 'FitFreaker Coach', label: 'FitFreaker Coach'),
                      (value: 'Standard', label: 'Standard'),
                      (value: 'Advance', label: 'Advance'),
                      (value: 'Advance+', label: 'Advance+'),
                      (value: 'Premium', label: 'Premium'),
                      (value: 'Elite', label: 'Elite'),
                    ],
                    onChanged: (v) => setLocal(() => tier = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: tags,
              label: 'Known for (comma separated)',
              hint: 'Weight loss, Accountability, Personalised plans',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: categories,
              label:
                  'Categories you coach (same categories shown in Get a Coach)',
              hint: Catalogue.categories.join(', '),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: bio,
              label: 'Biography',
              hint: 'Tell members about your coaching style',
              maxLines: 4,
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: specialty,
              label: 'Specialization',
              hint: 'e.g. Fat loss & muscle building',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: otherSpec,
              label: 'Other specializations',
              hint: 'e.g. Strength, Rehab, Sports conditioning',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(controller: qualifications, label: 'Qualifications'),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(controller: certifications, label: 'Certifications'),
            const SizedBox(height: FFDesign.spaceMd),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                border: Border.all(color: FFColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Certification document',
                    style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: FFDesign.spaceXs),
                  Text(
                    certName.isEmpty
                        ? 'Attach your coaching certificate (PDF or photo). Only the FitFreaker Admin team can see it — clients never do.'
                        : certName,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      color: FFColors.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await _pickDocumentFile(context);
                      if (picked == null) return;
                      setLocal(() {
                        certName = picked.$1;
                        certPath = picked.$2;
                      });
                    },
                    style: _ghostStyle(),
                    icon: const Icon(LucideIcons.paperclip, size: 15),
                    label: Text(
                      certName.isEmpty ? 'Attach document' : 'Replace document',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(
                    controller: experience,
                    label: 'Experience (years)',
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: transformations,
                    label: 'Total transformations done',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: languages,
              label: 'Languages',
              hint: 'e.g. English, Malayalam, Hindi',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: area,
              label: 'Service area',
              hint: 'e.g. Electronic City',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(
                    controller: baseLat,
                    label: 'Base latitude',
                    hint: '12.8456',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: baseLng,
                    label: 'Base longitude',
                    hint: '77.6603',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'Base coordinates + radius decide which gyms you cover for offline bookings. Gender, tier, tags and health plans power the Get a Coach filters users see.',
              style: TextStyle(fontSize: FFDesign.textCaption, color: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(controller: city, label: 'City'),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: radius,
                    label: 'Service radius (km)',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _select(
              label: 'Service modes',
              value: mode,
              options: const [
                (value: 'online', label: 'Online only'),
                (value: 'offline', label: 'Offline only'),
                (value: 'both', label: 'Online + Offline'),
              ],
              onChanged: (v) => setLocal(() => mode = v),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(
                    controller: sessionPrice,
                    label: 'Session price ₹',
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: travelFee,
                    label: 'Travel fee ₹',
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
                  child: FFField(
                    controller: consultFee,
                    label: 'Consultation fee ₹',
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: duration,
                    label: 'Session duration (min)',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    toast(context, 'Add your name.');
                    return;
                  }
                  _persist({
                    'name': name.text.trim(),
                    'bio': bio.text.trim(),
                    'specialty': specialty.text.trim(),
                    'otherSpecializations': otherSpec.text.trim(),
                    'qualifications': qualifications.text.trim(),
                    'certifications': certifications.text.trim(),
                    'experienceYears': int.tryParse(experience.text) ?? 0,
                    'experience': int.tryParse(experience.text) ?? 0,
                    'transformations': int.tryParse(transformations.text) ?? 0,
                    'languages': languages.text.trim(),
                    'serviceArea': area.text.trim(),
                    'area': area.text.trim(),
                    'city': city.text.trim(),
                    'radiusKm': int.tryParse(radius.text) ?? 0,
                    'modes': switch (mode) {
                      'offline' => ['Offline Training'],
                      'both' => ['Online Training', 'Offline Training'],
                      _ => ['Online Training'],
                    },
                    'sessionPrice': int.tryParse(sessionPrice.text) ?? 0,
                    'travelFee': int.tryParse(travelFee.text) ?? 0,
                    'consultationFee': int.tryParse(consultFee.text) ?? 0,
                    'consultFee': int.tryParse(consultFee.text) ?? 0,
                    'sessionDurationMin': int.tryParse(duration.text) ?? 60,
                    'gender': gender,
                    'tier': tier,
                    'tags': tags.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList(),
                    'categories': categories.text
                        .split(',')
                        .map((e) => e.trim())
                        .where((e) => e.isNotEmpty)
                        .toList(),
                    'baseLat': double.tryParse(baseLat.text.trim()),
                    'baseLng': double.tryParse(baseLng.text.trim()),
                    'documentName': certName,
                    'documentUrl': certPath,
                    'documentPath': certPath,
                  });
                  Navigator.pop(context);
                  toast(
                    context,
                    _trainerLive(store)
                        ? 'Professional profile updated — users see the new details in discovery.'
                        : 'Application updated — Admin sees the new details when reviewing.',
                  );
                },
                style: _limeStyle(),
                child: Text(
                  _trainerLive(store) ? 'Save profile' : 'Save application',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _availability(BuildContext context) {
    final me = _me;
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final rawDays = me['availabilityDays'] ?? me['workingDays'];
    final days = (rawDays is List && rawDays.isNotEmpty)
        ? rawDays.map((e) => '$e').toList()
        : <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final slots = _trainerSlots(store);
    final blocked = (me['blockedDates'] is List)
        ? (me['blockedDates'] as List).map((e) => '$e').toList()
        : <String>[];
    final duration = asInt(me['sessionDurationMin'], 60);
    return FFCard(
      flat: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Working days, slots & blocked dates. Tap to change — saves instantly.',
            style: TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textBody,
              height: 1.3,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          const Text(
            'Working days',
            style: TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w700,
              color: FFColors.muted,
              height: 16 / 12,
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in dayNames)
                _chip(
                  d,
                  days.contains(d),
                  () {
                    final next = days.contains(d)
                        ? days.where((x) => x != d).toList()
                        : [...days, d];
                    _persist({'availabilityDays': next, 'workingDays': next});
                    toast(context, 'Working days updated.');
                  },
                  fontSize: FFDesign.textBody,
                  height: 36,
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'Daily slots · $duration min sessions',
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w700,
              color: FFColors.muted,
              height: 16 / 12,
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in _slots)
                _chip(
                  s,
                  slots.contains(s),
                  () {
                    final next = slots.contains(s)
                        ? slots.where((x) => x != s).toList()
                        : [...slots, s];
                    _persist({'slots': next});
                    toast(context, 'Daily slots updated.');
                  },
                  fontSize: FFDesign.textBody,
                  height: 36,
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Phase2AddSlot(
            store: store,
            slots: slots,
            onChanged: (next) => _persist({'slots': next}),
          ),
          if (slots.where((s) => !_slots.contains(s)).isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in slots.where((s) => !_slots.contains(s)))
                  _chip(
                    '$s ×',
                    true,
                    () {
                      _persist({'slots': slots.where((x) => x != s).toList()});
                    },
                    fontSize: FFDesign.textBody,
                    height: 36,
                  ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          const Text(
            'Blocked dates',
            style: TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w700,
              color: FFColors.muted,
              height: 16 / 12,
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _dateField(
                  context: context,
                  label: '',
                  value: _addDays(todayKey(), 1),
                  futureOnly: true,
                  onPick: (v) {
                    if (blocked.contains(v)) {
                      toast(context, '${fmtDate(v)} is already blocked.');
                      return;
                    }
                    _persist({
                      'blockedDates': [...blocked, v]..sort(),
                    });
                    toast(
                      context,
                      '${fmtDate(v)} blocked — clients cannot book that day.',
                    );
                  },
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              OutlinedButton(
                onPressed: blocked.isEmpty
                    ? null
                    : () {
                        _persist({'blockedDates': <String>[]});
                        toast(context, 'Blocked dates cleared.');
                      },
                style: _ghostStyle(),
                child: const Text('Clear'),
              ),
            ],
          ),
          if (blocked.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in blocked)
                  GestureDetector(
                    onTap: () {
                      _persist({
                        'blockedDates': blocked.where((x) => x != d).toList(),
                      });
                      toast(context, '${fmtDate(d)} unblocked.');
                    },
                    child: Pill('${fmtDate(d)} · tap to unblock'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _showcase(BuildContext context, {required bool reviewsOnly}) {
    final stored = store.trainerList('transformations');
    final reviews = store.trainerList('reviews')
      ..sort((a, b) {
        final fa = a['featured'] == true ? 0 : 1;
        final fb = b['featured'] == true ? 0 : 1;
        if (fa != fb) return fa - fb;
        return _s(b['date'], _s(b['at'])).compareTo(_s(a['date'], _s(a['at'])));
      });
    final rating = _trainerRating(store);
    final showcased = stored
        .where((t) => t['showcase'] == true || t['published'] == true)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!reviewsOnly) ...[
          const Text(
            'Users see this on your profile before enrolling. Add before/after photos and the real result — only with the client\'s consent.',
            style: TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textBody,
              height: 1.3,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          TStrip([
            (
              label: 'Transformations',
              value: '${stored.length + Catalogue.transformations.length}',
            ),
            (label: 'Showcased', value: '$showcased'),
            (
              label: rating != null ? 'Rating' : 'No reviews yet',
              value: rating != null ? _fmt1(rating) : '—',
            ),
          ]),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Transformations (${stored.length + Catalogue.transformations.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                    height: 24 / 16,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              FilledButton(
                onPressed: () => _transformationSheet(context),
                style: _limeStyle(),
                child: const Text('+ Add', maxLines: 1, softWrap: false),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (final t in Catalogue.transformations) ...[
            _transformationCard(
              name: t['name'] ?? 'Client',
              detail: t['detail'] ?? '',
              note: 'FitFreaker catalogue',
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          for (final t in stored) ...[
            _transformationCard(
              name: _s(t['clientName'], _s(t['name'], 'Client')),
              detail: [
                if (_s(t['goal']).isNotEmpty) _s(t['goal']),
                if (_s(t['duration']).isNotEmpty) _s(t['duration']),
                if (_s(t['result']).isNotEmpty) _s(t['result']),
              ].join(' · '),
              note: _s(t['story']),
              photo: _s(t['afterPhotoPath']).isNotEmpty
                  ? _s(t['afterPhotoPath'])
                  : _s(t['beforePhotoPath']),
              published: t['published'] == true || t['showcase'] == true,
              onEdit: () => _transformationSheet(context, existing: t),
              onToggle: () {
                final next = !(t['published'] == true);
                t['published'] = next;
                t['showcase'] = next;
                store.save();
                toast(
                  context,
                  next
                      ? 'Transformation published to your profile.'
                      : 'Transformation hidden from your profile.',
                );
              },
              onDelete: () => showDialog<void>(
                context: context,
                builder: (dctx) => AlertDialog(
                  title: const Text('Confirm delete'),
                  content: const Text(
                    'Delete this transformation from your showcase?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dctx),
                      child: const Text('Keep'),
                    ),
                    TextButton(
                      onPressed: () {
                        store.db['transformations'] = store
                            .list('transformations')
                            .where((x) => !identical(x, t))
                            .toList();
                        store.save();
                        Navigator.pop(dctx);
                        toast(context, 'Transformation deleted.');
                      },
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        ],
        if (reviewsOnly) ...[
          const Text(
            'What verified clients say about your coaching. Feature the best reviews and reply to every client.',
            style: TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textBody,
              height: 1.3,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'Reviews (${reviews.length})',
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w800,
              height: 24 / 16,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          if (reviews.isNotEmpty) ...[
            _reviewsSummary(reviews, rating),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          if (reviews.isEmpty)
            const Text(
              'No reviews yet. Enrolled clients can review you after sessions — reviews appear here and on your coach profile.',
              style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
            )
          else
            for (final r in reviews) ...[
              FFCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        FFPersonAvatar(_s(r['clientName'], 'Client'), size: 36),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _s(r['clientName'], 'Client'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w700,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              if (r['featured'] == true) ...[
                                const SizedBox(width: FFDesign.spaceSm),
                                const Pill('Featured', filled: true),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: FFColors.accent,
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.star,
                                size: 11,
                                color: FFColors.onAccent,
                              ),
                              const SizedBox(width: FFDesign.spaceXs),
                              Text(
                                _fmt1(asDouble(r['overall'] ?? r['rating'])),
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w800,
                                  color: FFColors.onAccent,
                                  height: 16 / 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        [
                          if (_s(r['bookingId']).isNotEmpty ||
                              r['verified'] == true)
                            'Verified client',
                          if (_s(r['date'], _s(r['at'])).length >= 10)
                            fmtDate(
                              _s(r['date'], _s(r['at'])).substring(0, 10),
                            ),
                          if (r['editedAt'] != null) 'Edited',
                        ].join(' · '),
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                        ),
                      ),
                    ),
                    if (_s(r['text']).isNotEmpty) ...[
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        _s(r['text']),
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textBody,
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (_s(r['reply']).isNotEmpty) ...[
                      const SizedBox(height: FFDesign.spaceMd),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        ),
                        child: Text(
                          'Your reply: ${_s(r['reply'])}',
                          style: const TextStyle(fontSize: FFDesign.textBody, height: 20 / 14),
                        ),
                      ),
                    ],
                    const SizedBox(height: FFDesign.spaceMd),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(LucideIcons.star, size: 14),
                          onPressed: () {
                            r['featured'] = !(r['featured'] == true);
                            store.save();
                            toast(
                              context,
                              r['featured'] == true
                                  ? 'Review featured.'
                                  : 'Review unfeatured.',
                            );
                          },
                          style: _ghostStyle(),
                          label: Text(
                            r['featured'] == true ? 'Unfeature' : 'Feature',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => _reviewReplySheet(context, r),
                          style: _ghostStyle(),
                          child: Text(
                            _s(r['reply']).isEmpty ? 'Reply' : 'Edit reply',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
        ],
      ],
    );
  }

  /// Graphical rating summary: average, stars, 5-to-1 distribution
  /// bars, featured/replied counts — all from the real review records.
  Widget _reviewsSummary(List<Map<String, dynamic>> reviews, double? rating) {
    int bucket(int star) => reviews.where((r) {
      final v = asDouble(r['overall'] ?? r['rating']);
      return v.round().clamp(1, 5) == star;
    }).length;
    final featured = reviews.where((r) => r['featured'] == true).length;
    final replied = reviews.where((r) => _s(r['reply']).isNotEmpty).length;
    return FFCard(
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Text(
                rating == null ? '—' : _fmt1(rating),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 1; i <= 5; i++)
                    Icon(
                      LucideIcons.star,
                      size: 15,
                      color: rating != null && i <= rating.round()
                          ? FFColors.accent
                          : FFColors.barTrack,
                    ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceXs),
              Text(
                '${reviews.length} review${reviews.length == 1 ? '' : 's'}',
                style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption),
              ),
            ],
          ),
          const SizedBox(width: FFDesign.spaceLg),
          Expanded(
            child: Column(
              children: [
                for (var star = 5; star >= 1; star--)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Text(
                          '$star',
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.muted,
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceXs),
                        const Icon(
                          LucideIcons.star,
                          size: 11,
                          color: FFColors.muted,
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            child: LinearProgressIndicator(
                              value: reviews.isEmpty
                                  ? 0
                                  : bucket(star) / reviews.length,
                              minHeight: 8,
                              backgroundColor: FFColors.barTrack,
                              color: FFColors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        SizedBox(
                          width: 24,
                          child: Text(
                            '${bucket(star)}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w700,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: FFDesign.spaceSm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '$featured featured · $replied replied',
                    style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _transformationCard({
    required String name,
    required String detail,
    String note = '',
    String photo = '',
    bool published = true,
    VoidCallback? onEdit,
    VoidCallback? onToggle,
    VoidCallback? onDelete,
  }) {
    return FFCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (photo.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(FFDesign.cardRadius),
              ),
              child: ffStoredImage(photo, height: 148),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                              height: 24 / 16,
                            ),
                          ),
                          if (detail.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final part in detail.split(' · '))
                                    if (part.trim().isNotEmpty)
                                      _miniPill(
                                        part.trim(),
                                        FFColors.accentSoft2,
                                        FFColors.accent2,
                                      ),
                                ],
                              ),
                            ),
                          if (note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                note,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  color: FFColors.muted,
                                  height: 1.3,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Pill(
                      published ? 'Published' : 'Hidden',
                      filled: published,
                      soft: !published,
                    ),
                  ],
                ),
                if (onEdit != null) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: onEdit,
                        style: _ghostStyle(),
                        icon: const Icon(LucideIcons.pencil, size: 14),
                        label: const Text('Edit'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onToggle,
                        style: _ghostStyle(),
                        icon: Icon(
                          published ? LucideIcons.eyeOff : LucideIcons.eye,
                          size: 14,
                        ),
                        label: Text(published ? 'Hide' : 'Publish'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onDelete,
                        style: _dangerStyle(),
                        icon: const Icon(LucideIcons.trash2, size: 14),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _transformationSheet(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) {
    final name = TextEditingController(
      text: _s(existing?['clientName'], _s(existing?['name'])),
    );
    final goal = TextEditingController(text: _s(existing?['goal']));
    final duration = TextEditingController(text: _s(existing?['duration']));
    final result = TextEditingController(text: _s(existing?['result']));
    final story = TextEditingController(text: _s(existing?['story']));
    var before = _s(existing?['beforePhotoPath']);
    var after = _s(existing?['afterPhotoPath']);
    var consent = existing?['consent'] == true;
    var published =
        existing == null ||
        existing['published'] == true ||
        existing['showcase'] == true;
    showFFSheet(
      context,
      title: existing == null ? 'Add transformation' : 'Edit transformation',
      child: StatefulBuilder(
        builder: (context, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FFField(
              controller: name,
              label: 'Client name',
              hint: 'e.g. Abishek',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: goal,
              label: 'Goal / type',
              hint: 'Natural transformation',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: FFField(
                    controller: duration,
                    label: 'Duration',
                    hint: 'e.g. 3 months',
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FFField(
                    controller: result,
                    label: 'Result',
                    hint: 'e.g. Lost 8 kg',
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: story,
              label: 'Story',
              hint: 'How you coached them — workout, diet, consistency…',
              maxLines: 3,
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 1600,
                      imageQuality: 82,
                    );
                    if (picked != null) setLocal(() => before = picked.path);
                  },
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.image, size: FFDesign.iconSm),
                  label: Text(
                    before.isEmpty ? 'Before photo' : 'Change before',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.gallery,
                      maxWidth: 1600,
                      imageQuality: 82,
                    );
                    if (picked != null) setLocal(() => after = picked.path);
                  },
                  style: _ghostStyle(),
                  icon: const Icon(LucideIcons.image, size: FFDesign.iconSm),
                  label: Text(after.isEmpty ? 'After photo' : 'Change after'),
                ),
              ],
            ),
            if (before.isNotEmpty || after.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  if (before.isNotEmpty)
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                        child: ffStoredImage(before, height: 120),
                      ),
                    ),
                  if (before.isNotEmpty && after.isNotEmpty)
                    const SizedBox(width: FFDesign.spaceSm),
                  if (after.isNotEmpty)
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                        child: ffStoredImage(after, height: 120),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: consent,
              onChanged: (v) => setLocal(() => consent = v ?? false),
              title: const Text(
                'Client gave consent to publish this',
                style: TextStyle(fontSize: FFDesign.textBody),
              ),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: published,
              onChanged: (v) => setLocal(() => published = v),
              title: const Text(
                'Publish on profile',
                style: TextStyle(fontSize: FFDesign.textBody),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    toast(context, 'Add the client name.');
                    return;
                  }
                  if (!consent) {
                    toast(
                      context,
                      'Confirm the client gave consent before publishing.',
                    );
                    return;
                  }
                  final data = <String, dynamic>{
                    'clientName': name.text.trim(),
                    'name': name.text.trim(),
                    'goal': goal.text.trim(),
                    'duration': duration.text.trim(),
                    'result': result.text.trim(),
                    'story': story.text.trim(),
                    'beforePhotoPath': before,
                    'afterPhotoPath': after,
                    'consent': consent,
                    'published': published,
                    'showcase': published,
                    'trainerPhone': store.phone,
                    'at': todayKey(),
                  };
                  if (existing != null) {
                    existing.addAll(data);
                  } else {
                    store.addTo('transformations', data);
                  }
                  store.save();
                  Navigator.pop(context);
                  toast(
                    context,
                    published
                        ? 'Transformation published to your profile.'
                        : 'Transformation saved hidden.',
                  );
                },
                style: _limeStyle(),
                child: const Text('Save transformation'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _reviewReplySheet(BuildContext context, Map<String, dynamic> review) {
    final reply = TextEditingController(text: _s(review['reply']));
    showFFSheet(
      context,
      title: 'Reply to review',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _s(review['text'], 'Review'),
            style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          FFField(controller: reply, label: 'Your reply', maxLines: 3),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                review['reply'] = reply.text.trim();
                store.save();
                Navigator.pop(context);
                toast(context, 'Reply saved.');
              },
              style: _limeStyle(),
              child: const Text('Save reply'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _earningsTab(BuildContext context) {
    final e = _earnings(store);
    final pct = e.commissionPct;
    final rows = <(String, String)>[
      ('Gross (enrollments + completed paid)', inr(e.gross)),
      ('Platform commission', '$pct% · ${inr(e.commission)}'),
      ('Already paid out', inr(e.paidOut)),
      ('Pending payout', inr(e.pending)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TStrip([
          (label: 'This month', value: inr(e.monthGross)),
          (label: 'Net earnings', value: inr(e.net)),
          (label: 'Pending payout', value: inr(e.pending)),
        ]),
        const SizedBox(height: FFDesign.spaceMd),
        FFCard(
          flat: true,
          padding: const EdgeInsets.all(14),
          radius: FFDesign.cardRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        rows[i].$1,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          color: FFColors.muted,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Text(
                      rows[i].$2,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              for (final bar in [
                ('Gross', e.gross, e.gross, FFColors.accent),
                ('Commission $pct%', e.commission, e.gross, const Color(0xFFFFD166)),
                ('Paid out', e.paidOut, e.net, const Color(0xFF7DD3FC)),
                ('Pending payout', e.pending, e.net, const Color(0xFFC084FC)),
              ]) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        bar.$1,
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    Text(
                      inr(bar.$2),
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                ClipRRect(
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  child: LinearProgressIndicator(
                    value: bar.$3 <= 0
                        ? 0
                        : (bar.$2 / bar.$3).clamp(0, 1).toDouble(),
                    minHeight: 6,
                    backgroundColor: FFColors.barTrack,
                    color: bar.$4,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
              ],
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _settlementCard(context, e.pending),
      ],
    );
  }

  /// Settlement is gated on verified KYC; ledger shows local payouts.
  Widget _settlementCard(BuildContext context, int pending) {
    final me = _me;
    final verified = _kycStatus(me) == 'verified';
    final ledger = _settlements(store);
    return FFCard(
      flat: true,
      padding: const EdgeInsets.all(14),
      radius: FFDesign.cardRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: FFColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  verified ? LucideIcons.wallet : LucideIcons.lock,
                  color: FFColors.accent,
                  size: 17,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Text(
                  'Auto settlement',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            verified
                ? (_s(me['bankMasked']).isNotEmpty
                      ? 'Auto settlement to ${_s(me['bankMasked'])} · ${_s(me['bankIfsc'])}'
                      : 'Add bank details in KYC & bank for auto settlement.')
                : 'KYC verification is mandatory for settlement — complete KYC & bank and Admin will verify it.',
            style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
          ),
          if (!verified) ...[
            const SizedBox(height: FFDesign.spaceMd),
            _fullWidth(
              FilledButton.icon(
                onPressed: () => onSeg('kyc'),
                style: _limeStyle(),
                icon: const Icon(LucideIcons.shieldCheck, size: 15),
                label: const Text(
                  'Complete KYC & bank',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ],
          if (ledger.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            const Divider(height: 1),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'Settlement ledger',
              style: TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w800,
                color: FFColors.muted,
              ),
            ),
            for (final entry in ledger)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${fmtDate(_s(entry['date'], todayKey()))} · ${_s(entry['ref'])}'
                        '${_s(entry['bankMasked']).isNotEmpty ? ' · ${_s(entry['bankMasked'])}' : ''}',
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textBody,
                        ),
                      ),
                    ),
                    Text(
                      inr(asInt(entry['amount'])),
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Public wrappers so deep links / the debug screenshot harness can open
/// the builders directly (same pages the Plans tab pushes).
class TrainerWorkoutBuilderPage extends StatelessWidget {
  const TrainerWorkoutBuilderPage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) => _WorkoutBuilderPage(store: store);
}

class TrainerDietBuilderPage extends StatelessWidget {
  const TrainerDietBuilderPage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) => _DietBuilderPage(store: store);
}
