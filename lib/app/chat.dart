import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import '../data/store.dart';
import '../features/notifications/push_service.dart';
import 'coach.dart' show CoachDetailPage;
import 'common.dart';
import 'final_sync.dart' show FFPressDim;

/// Chat & Calls — exact prototype parity (fitfreaker-new-app ChatList /
/// ChatView / CallScreen / IncomingCall). Enquiries (unenrolled) and
/// Enrolled chats are completely separate, both sides, and never mixed;
/// enquiry history sits under Enrolled once the client enrolls (and is
/// read-only there). Voice/video unlock only in the enrolled chat.
/// TEST dummy trainers/chats are always labelled TEST. Live media,
/// push and cross-device presence/signalling connect with the backend;
/// this build keeps the same screens, call log, ringtone vibration
/// patterns and local presence, honestly labelled test build.

// ---------------------------------------------------------------- helpers

String ffStripEmoji(String t) => t
    .replaceAll(
      RegExp(
        r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]',
        unicode: true,
      ),
      '',
    )
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

bool ffMsgFromTrainer(Map<String, dynamic> m) =>
    m['from'] == 'trainer' || m['fromRole'] == 'trainer';

String ffMsgText(Map<String, dynamic> m) => ffStripEmoji('${m['text'] ?? ''}');

String ffMsgTime(Map<String, dynamic> m) {
  final raw = '${m['ts'] ?? m['at'] ?? ''}';
  final d = DateTime.tryParse(raw);
  if (d == null) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final min = d.minute.toString().padLeft(2, '0');
  return '$h:$min ${d.hour >= 12 ? 'pm' : 'am'}';
}

/// Notifications live generically in db['notifications'] so the bell sheet
/// (trainer home / chat) and the other app read the same list.
void ffAddNotification(
  FFStore store, {
  required String toRole,
  String? toClientPhone,
  required String title,
  required String body,
  String kind = 'chat',
  Map<String, dynamic> data = const {},
}) {
  // ALL notifications are push notifications: every event records
  // history AND pushes (foreground banner+tone now; FCM/APNs device
  // push from backend once config lands — docs/PUSH_NOTIFICATIONS.md).
  final category = ffPushCategory(kind, title);
  final payload = <String, dynamic>{'kind': category, ...data};
  store.addTo('notifications', <String, dynamic>{
    'toRole': toRole,
    'toClientPhone': toClientPhone,
    'title': title,
    'body': body,
    'kind': category,
    'category': category,
    'route':
        payload['route'] ?? ffPushRoute(category, trainer: toRole == 'trainer'),
    'data': payload,
    'push': true,
    'at': DateTime.now().toIso8601String(),
    'read': false,
  });
  final mine =
      toRole == (store.isTrainer ? 'trainer' : 'user') &&
      (toClientPhone == null ||
          toClientPhone.isEmpty ||
          toClientPhone == store.phone);
  if (mine) {
    PushService.instance.deliver(title: title, body: body, data: payload);
  }
}

List<Map<String, dynamic>> ffMyNotifications(FFStore store) {
  return store
      .list('notifications')
      .where((n) {
        if (store.isTrainer) return n['toRole'] == 'trainer';
        return n['toRole'] == 'user' &&
            (n['toClientPhone'] == null || n['toClientPhone'] == store.phone);
      })
      .toList()
      .reversed
      .toList();
}

int ffUnreadNotifications(FFStore store) =>
    ffMyNotifications(store).where((n) => n['read'] != true).length;

/// Notifications sheet (prototype NotificationsSheet): shared exact
/// list from common.dart; tapping a row marks read and opens its route.
void showFFNotificationsSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'Notifications',
    child: AnimatedBuilder(
      animation: store,
      builder: (context, _) => FFNotificationsList(
        store: store,
        items: ffMyNotifications(store),
        onOpen: (n) => PushService.instance.onRoute?.call(
          '${n['route'] ?? ffPushRoute(ffNotifCategoryOf(n), trainer: store.isTrainer)}',
          (n['data'] as Map? ?? const {}).cast<String, dynamic>(),
        ),
      ),
    ),
  );
}

/// PersonAvatar: photo when stored (local path, http url or data uri),
/// else accent-soft2 circle with first letter — same as prototype.
class FFPersonAvatar extends StatelessWidget {
  const FFPersonAvatar(
    this.name, {
    super.key,
    this.photo,
    this.size = 48,
    this.ring = false,
  });
  final String name;
  final String? photo;
  final double size;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final p = photo?.trim() ?? '';
    // Decode at 3x the display size, not the stored photo's full
    // resolution: avatars are 28-64px on screen.
    final decode = (size * 3).round();
    Widget inner;
    if (p.startsWith('http')) {
      inner = Image.network(
        p,
        width: size,
        height: size,
        cacheWidth: decode,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Avatar(name, size: size),
      );
    } else if (p.startsWith('data:image')) {
      try {
        inner = Image.memory(
          base64Decode(p.split(',').last),
          width: size,
          height: size,
          cacheWidth: decode,
          fit: BoxFit.cover,
        );
      } catch (_) {
        inner = Avatar(name, size: size);
      }
    } else if (p.isNotEmpty && File(p).existsSync()) {
      inner = Image.file(
        File(p),
        width: size,
        height: size,
        cacheWidth: decode,
        fit: BoxFit.cover,
      );
    } else {
      inner = Avatar(name, size: size);
    }
    if (!ring) {
      return SizedBox(
        width: size,
        height: size,
        child: ClipOval(child: inner),
      );
    }
    // Prototype ring-4 sits outside the avatar box.
    return Container(
      width: size + 8,
      height: size + 8,
      padding: const EdgeInsets.all(4),
      decoration: const BoxDecoration(
        color: FFColors.surface,
        shape: BoxShape.circle,
      ),
      child: ClipOval(child: inner),
    );
  }
}

/// Stored photo for a person map (account / client), any of the keys the
/// user and trainer sides write.
String? ffPhotoOf(Map<String, dynamic>? m) {
  if (m == null) return null;
  for (final k in const ['photoPath', 'photoUrl', 'photo', 'imagePath']) {
    final v = m[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return null;
}

String? ffCoverOf(Map<String, dynamic>? m) {
  if (m == null) return null;
  for (final k in const ['coverPath', 'coverUrl', 'cover']) {
    final v = m[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return null;
}

Widget ffStoredImage(
  String src, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
}) {
  final p = src.trim();
  // Cap the decoded bitmap at 3x the display box (width when finite,
  // else height for full-width covers) instead of decoding stored
  // photos at full camera resolution for a thumbnail-sized slot.
  final cacheWidth = (width != null && width.isFinite)
      ? (width * 3).round()
      : null;
  final cacheHeight = cacheWidth == null && height != null && height.isFinite
      ? (height * 3).round()
      : null;
  if (p.startsWith('http')) {
    return Image.network(
      p,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fit: fit,
      errorBuilder: (_, __, ___) => Container(
        width: width,
        height: height,
        color: FFColors.surface2,
        child: const Icon(LucideIcons.image, color: FFColors.muted),
      ),
    );
  }
  if (p.startsWith('data:image')) {
    try {
      return Image.memory(
        base64Decode(p.split(',').last),
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        fit: fit,
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
  if (p.isNotEmpty && File(p).existsSync()) {
    return Image.file(
      File(p),
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fit: fit,
    );
  }
  return const SizedBox.shrink();
}

/// ENQUIRY · UNENROLLED (amber) / ENQUIRY HISTORY / ENROLLED badge.
class FFChatBadge extends StatelessWidget {
  const FFChatBadge({
    super.key,
    required this.kind,
    required this.enrolled,
    this.compact = false,
  });
  final String kind;
  final bool enrolled;
  // Thread header: short label so the peer name is not squeezed out
  // (subtitle already says "not enrolled yet" / "now enrolled").
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final enquiryOpen = kind == 'enquiry' && !enrolled;
    final label = kind == 'enquiry'
        ? (compact
              ? 'ENQUIRY'
              : enrolled
              ? 'ENQUIRY HISTORY'
              : 'ENQUIRY · UNENROLLED')
        : 'ENROLLED';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: enquiryOpen ? FFColors.warning : FFColors.accentSoft,
        borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.25,
          height: 14 / 10,
          color: enquiryOpen ? Colors.black : FFColors.accent2,
        ),
      ),
    );
  }
}

String ffPeerName(FFStore store, Map<String, dynamic> chat) {
  if (!store.isTrainer) {
    return '${chat['trainerName'] ?? Catalogue.trainerName}';
  }
  final client = store.account('${chat['clientPhone'] ?? ''}', 'user');
  final name = client?['name'] as String?;
  return (name != null && name.trim().isNotEmpty) ? name : 'Client';
}

String? ffPeerPhoto(FFStore store, Map<String, dynamic> chat) {
  if (store.isTrainer) {
    return ffPhotoOf(store.account('${chat['clientPhone'] ?? ''}', 'user'));
  }
  final direct = chat['trainerPhotoPath'] ?? chat['trainerPhotoUrl'];
  if (direct is String && direct.isNotEmpty) return direct;
  for (final a in store.list('accounts')) {
    if (a['role'] == 'trainer') return ffPhotoOf(a);
  }
  return null;
}

int ffChatUnread(FFStore store, Map<String, dynamic> chat) {
  return mapList(chat['messages'])
      .where((m) => ffMsgFromTrainer(m) != store.isTrainer && m['read'] != true)
      .length;
}

int ffTotalChatUnread(FFStore store) => store
    .chatsFor(trainerSide: store.isTrainer)
    .fold(0, (a, c) => a + ffChatUnread(store, c));

/// TEST dummy thread (seeded, or with a TEST trainer).
bool ffChatIsTest(Map<String, dynamic> chat) =>
    chat['dummySeed'] == true ||
    chat['isTestDummy'] == true ||
    '${chat['trainerName'] ?? ''}'.startsWith('TEST ');

Widget ffTestBadge() => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  decoration: BoxDecoration(
    color: FFColors.warning,
    borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
  ),
  child: const Text(
    'TEST',
    style: TextStyle(
      fontSize: FFDesign.textCaption,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.4,
      height: 14 / 10,
      color: Colors.black,
    ),
  ),
);

/// The signed-in trainer's catalogue id (TEST trainer by phone, else
/// the real coach), for scoping trainer-side chats/calls/enrollments.
String ffMyTrainerId(FFStore store) {
  for (final t in store.dummyTrainers) {
    if ('${t['phone'] ?? ''}' == (store.phone ?? '')) return '${t['id']}';
  }
  return 'yedhu-murali';
}

bool _isMyTrainerRecord(FFStore store, Map<String, dynamic> r) {
  if (!store.isTrainer) return true;
  final tid = '${r['trainerId'] ?? ''}';
  if (tid.isNotEmpty) return tid == ffMyTrainerId(store);
  final name = '${r['trainerName'] ?? ''}';
  return name.isEmpty || name == store.myName;
}

/// Active enrollment for THIS chat's client+trainer pair — enrolling
/// with one trainer never marks another trainer's enquiry as history,
/// and cancelled/expired packages do not count.
bool ffChatEnrolled(FFStore store, Map<String, dynamic> chat) {
  final clientPhone = '${chat['clientPhone'] ?? ''}';
  final trainerId = '${chat['trainerId'] ?? ''}';
  final trainerName = '${chat['trainerName'] ?? ''}';
  final today = DateTime.now().toIso8601String().substring(0, 10);
  return store.enrollmentsForClient(clientPhone).any((e) {
    if (!_isMyTrainerRecord(store, e)) return false;
    if ('${e['status'] ?? 'active'}' != 'active') return false;
    if ('${e['expiry'] ?? '9999-12-31'}'.compareTo(today) < 0) return false;
    final eId = '${e['trainerId'] ?? ''}';
    if (trainerId.isNotEmpty && eId.isNotEmpty) return eId == trainerId;
    final eName = '${e['trainerName'] ?? ''}';
    if (trainerName.isNotEmpty && eName.isNotEmpty) return eName == trainerName;
    return trainerName.isEmpty || trainerName == Catalogue.trainerName;
  });
}

// ------------------------------------------------------------- presence
// Local presence (prototype presenceOf/isOnline/typing/last-seen):
// written to db['presence'] on this device; cross-device presence
// arrives with the backend. Online < 60s, typing while typingUntil.

Map<String, dynamic> _presenceMap(FFStore store) {
  final v = store.db['presence'];
  if (v is Map) return v.cast<String, dynamic>();
  final m = <String, dynamic>{};
  store.db['presence'] = m;
  return m;
}

String _myPresenceKey(FFStore store) =>
    store.isTrainer ? 'trainer:${store.myName}' : 'user:${store.phone ?? ''}';

void ffTouchPresence(
  FFStore store, {
  String? typingThreadId,
  bool typing = false,
}) {
  final map = _presenceMap(store);
  final key = _myPresenceKey(store);
  final now = DateTime.now();
  // Throttle: typing keystrokes must not save/rebuild on every letter.
  final prev = map[key];
  if (prev is Map) {
    final prevSeen = DateTime.tryParse('${prev['lastSeen'] ?? ''}');
    final typingChanged =
        (prev['typingThread'] ?? '') != (typing ? (typingThreadId ?? '') : '');
    if (!typingChanged &&
        prevSeen != null &&
        now.difference(prevSeen).inSeconds < 10) {
      return;
    }
  }
  map[key] = <String, dynamic>{
    'role': store.isTrainer ? 'trainer' : 'user',
    'phone': store.phone ?? '',
    'name': store.myName,
    'lastSeen': now.toIso8601String(),
    if (typing && typingThreadId != null) 'typingThread': typingThreadId,
    if (typing)
      'typingUntil': now.add(const Duration(seconds: 4)).toIso8601String(),
  };
  store.save();
}

Map<String, dynamic>? _peerPresence(FFStore store, Map<String, dynamic> chat) {
  final map = _presenceMap(store);
  if (store.isTrainer) {
    final v = map['user:${chat['clientPhone'] ?? ''}'];
    return v is Map ? v.cast<String, dynamic>() : null;
  }
  final v = map['trainer:${chat['trainerName'] ?? Catalogue.trainerName}'];
  return v is Map ? v.cast<String, dynamic>() : null;
}

bool ffPeerOnline(FFStore store, Map<String, dynamic> chat) {
  final seen = DateTime.tryParse(
    '${_peerPresence(store, chat)?['lastSeen'] ?? ''}',
  );
  return seen != null && DateTime.now().difference(seen).inSeconds < 60;
}

bool ffPeerTyping(FFStore store, Map<String, dynamic> chat) {
  final p = _peerPresence(store, chat);
  if (p == null || '${p['typingThread'] ?? ''}' != '${chat['id'] ?? ''}') {
    return false;
  }
  final until = DateTime.tryParse('${p['typingUntil'] ?? ''}');
  return until != null && until.isAfter(DateTime.now());
}

String? ffLastSeenLabel(FFStore store, Map<String, dynamic> chat) {
  final seen = DateTime.tryParse(
    '${_peerPresence(store, chat)?['lastSeen'] ?? ''}',
  );
  if (seen == null) return null;
  final now = DateTime.now();
  final h = seen.hour % 12 == 0 ? 12 : seen.hour % 12;
  final time =
      '$h:${seen.minute.toString().padLeft(2, '0')} ${seen.hour >= 12 ? 'pm' : 'am'}';
  if (seen.year == now.year && seen.month == now.month && seen.day == now.day) {
    return 'Last seen today $time';
  }
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return 'Last seen ${seen.day} ${months[seen.month - 1]} $time';
}

// ------------------------------------------------------------- ringtones
// Prototype TONE_PATTERNS: every alert type has its own tone. Native
// audio synthesis needs a plugin/backend build, so this build plays
// the same vibration pattern per type (+ system alert sound) and
// labels it honestly; on/off + volume are saved per login.

const ffToneInfo = <(String, String, String)>[
  ('voiceCall', 'Voice call ringtone', 'Loops until you answer or decline'),
  ('videoCall', 'Video call ringtone', 'Loops until you answer or decline'),
  ('chat', 'Chat message', 'Enrolled trainer / client messages'),
  ('enquiry', 'New enquiry', 'Unenrolled enquiry messages'),
  ('plans', 'Workout & diet plans', 'Plan assigned or updated'),
  ('bookings', 'Bookings & sessions', 'Booking and session updates'),
  ('payments', 'Payments & receipts', 'Payment, refund and enrollment'),
  ('reminders', 'Reminders', 'Session and workout reminders'),
  ('expiry', 'Package expiry', 'Expiring or expired package'),
  ('callEnded', 'Call ended / declined', 'Missed, declined and ended calls'),
  ('general', 'General notifications', 'Every other FitFreaker update'),
];

const _toneVibrateMs = <String, List<int>>{
  'voiceCall': [180, 90, 180, 90, 340],
  'videoCall': [120, 70, 120, 70, 120, 70, 320],
  'ringbackVoice': [],
  'ringbackVideo': [],
  'chat': [60],
  'enquiry': [70, 60, 150],
  'plans': [80, 50, 80],
  'bookings': [90, 60, 90],
  'payments': [50, 40, 120],
  'reminders': [60, 80, 60, 80, 60],
  'expiry': [140, 70, 140],
  'callEnded': [70],
  'general': [50],
};

const _toneCycleMs = <String, int>{
  'voiceCall': 2600,
  'videoCall': 2400,
  'ringbackVoice': 3000,
  'ringbackVideo': 3000,
};

Map<String, dynamic> ffRingtonePrefs(FFStore store) {
  final all = store.db['ringtonePrefs'];
  final map = all is Map ? all.cast<String, dynamic>() : <String, dynamic>{};
  store.db['ringtonePrefs'] = map;
  final key =
      '${store.isTrainer ? 'trainer' : 'user'}:${store.phone ?? 'device'}';
  final v = map[key];
  if (v is Map) return v.cast<String, dynamic>();
  final prefs = <String, dynamic>{'enabled': true, 'volume': 0.85};
  map[key] = prefs;
  return prefs;
}

bool ffRingtonesEnabled(FFStore store) =>
    ffRingtonePrefs(store)['enabled'] != false;

/// One cycle of a tone pattern (vibration; system sound when enabled
/// or forced for settings previews).
void ffPlayTone(FFStore store, String kind, {bool force = false}) {
  final pattern = _toneVibrateMs[kind] ?? const [50];
  var delay = 0;
  for (var i = 0; i < pattern.length; i += 2) {
    final at = delay;
    Timer(Duration(milliseconds: at), () => HapticFeedback.vibrate());
    delay += pattern[i] + (i + 1 < pattern.length ? pattern[i + 1] : 0);
  }
  if (ffRingtonesEnabled(store) || force) {
    SystemSound.play(SystemSoundType.alert);
  }
}

/// Looping ringtone/ringback until stopped (answer/decline/connect).
Timer ffStartLoopingTone(FFStore store, String kind) {
  ffPlayTone(store, kind);
  return Timer.periodic(
    Duration(milliseconds: _toneCycleMs[kind] ?? 2600),
    (_) => ffPlayTone(store, kind),
  );
}

// ---------------------------------------------------------------- call

/// Enrolled-only voice/video. Prototype CallScreen phases: ringing
/// (ringback tone, other login sees the incoming call) -> connected
/// (timer) / declined / ended. Honest label: live native media
/// connects with the release build; this build shows the same call
/// screen, signalling record and call log.
Future<void> showFFCallScreen(
  BuildContext context, {
  required FFStore store,
  required Map<String, dynamic> chat,
  required String callType, // voice | video
  required String peerName,
  bool incoming = false,
  Map<String, dynamic>? callLog,
}) {
  return Navigator.push<void>(
    context,
    ffPageRoute(
      (_) => _CallPage(
        store: store,
        chat: chat,
        callType: callType,
        peerName: peerName,
        incoming: incoming,
        callLog: callLog,
      ),
    ),
  );
}

/// Incoming call waiting for this login (prototype: ringing record
/// under 120s, not started by me), or null.
Map<String, dynamic>? ffIncomingCall(FFStore store) {
  final myRole = store.isTrainer ? 'trainer' : 'user';
  for (final c in store.list('callLogs').reversed) {
    if (c['status'] != 'ringing') continue;
    if ('${c['toRole'] ?? ''}' != myRole) continue;
    if ('${c['fromRole'] ?? ''}' == myRole &&
        '${c['fromPhone'] ?? ''}' == (store.phone ?? '')) {
      continue;
    }
    if (myRole == 'user' &&
        '${c['clientPhone'] ?? ''}'.isNotEmpty &&
        '${c['clientPhone']}' != (store.phone ?? '')) {
      continue;
    }
    if (myRole == 'trainer' && !_isMyTrainerRecord(store, c)) continue;
    final started = DateTime.tryParse('${c['startedAt'] ?? c['at'] ?? ''}');
    if (started == null ||
        DateTime.now().difference(started).inSeconds >= 120) {
      continue;
    }
    return c;
  }
  return null;
}

/// Full-screen incoming call (prototype IncomingCall): looping
/// ringtone for this call type until answered or declined.
Future<void> showFFIncomingCall(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> call,
) {
  return Navigator.push<void>(
    context,
    ffPageRoute((_) => _IncomingCallPage(store: store, call: call)),
  );
}

class _IncomingCallPage extends StatefulWidget {
  const _IncomingCallPage({required this.store, required this.call});
  final FFStore store;
  final Map<String, dynamic> call;
  @override
  State<_IncomingCallPage> createState() => _IncomingCallPageState();
}

class _IncomingCallPageState extends State<_IncomingCallPage>
    with SingleTickerProviderStateMixin {
  Timer? _ring;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  bool get _video => widget.call['callType'] == 'video';
  String get _fromName => '${widget.call['fromName'] ?? 'FitFreaker'}';

  @override
  void initState() {
    super.initState();
    _ring = ffStartLoopingTone(
      widget.store,
      _video ? 'videoCall' : 'voiceCall',
    );
  }

  @override
  void dispose() {
    _ring?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Map<String, dynamic> _chat() {
    final store = widget.store;
    final clientPhone = '${widget.call['clientPhone'] ?? store.phone ?? ''}';
    for (final c in store.list('chats')) {
      if (c['clientPhone'] == clientPhone && c['kind'] == 'enrolled') return c;
    }
    final c = <String, dynamic>{
      'id': 'enrolled-$clientPhone',
      'kind': 'enrolled',
      'clientPhone': clientPhone,
      'trainerId': widget.call['trainerId'],
      'trainerName': store.isTrainer ? store.myName : _fromName,
      'messages': <dynamic>[],
    };
    store.addTo('chats', c);
    return c;
  }

  void _accept() {
    _ring?.cancel();
    widget.call['status'] = 'connected';
    widget.call['connectedAt'] = DateTime.now().toIso8601String();
    widget.store.save();
    Navigator.pushReplacement(
      context,
      ffPageRoute(
        (_) => _CallPage(
          store: widget.store,
          chat: _chat(),
          callType: _video ? 'video' : 'voice',
          peerName: _fromName,
          incoming: true,
          callLog: widget.call,
        ),
      ),
    );
  }

  void _decline() {
    _ring?.cancel();
    widget.call['status'] = 'declined';
    widget.call['endedAt'] = DateTime.now().toIso8601String();
    ffAddNotification(
      widget.store,
      toRole: '${widget.call['fromRole'] ?? 'user'}',
      toClientPhone: '${widget.call['clientPhone'] ?? ''}',
      title: 'Call declined',
      body: '${_video ? 'Video' : 'Voice'} call was declined.',
      kind: 'calls',
    );
    widget.store.save();
    ffPlayTone(widget.store, 'callEnded');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: FFColors.bg.withValues(alpha: 0.97),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: Tween<double>(begin: 1, end: 1.06).animate(_pulse),
                  child: FFPersonAvatar(
                    _fromName,
                    photo: '${widget.call['fromPhotoUrl'] ?? ''}'.isEmpty
                        ? null
                        : '${widget.call['fromPhotoUrl']}',
                    size: 96,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceXxl),
                Text(
                  _fromName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Incoming ${_video ? 'video' : 'voice'} call · FitFreaker',
                  style: const TextStyle(
                    color: FFColors.muted,
                    fontSize: FFDesign.textBody,
                    height: 1.375,
                  ),
                ),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _bigBtn(
                      LucideIcons.phoneOff,
                      'Decline',
                      const Color(0xFFDC2626),
                      FFColors.text,
                      _decline,
                    ),
                    const SizedBox(width: 32),
                    _bigBtn(
                      _video ? LucideIcons.video : LucideIcons.phone,
                      'Accept',
                      FFColors.accent,
                      FFColors.onAccent,
                      _accept,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bigBtn(
    IconData icon,
    String label,
    Color bg,
    Color fg,
    VoidCallback onTap,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: 26, color: fg, semanticLabel: '$label call'),
        ),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        label,
        style: const TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w700,
          color: FFColors.muted,
          height: 16 / 12,
        ),
      ),
    ],
  );
}

class _CallPage extends StatefulWidget {
  const _CallPage({
    required this.store,
    required this.chat,
    required this.callType,
    required this.peerName,
    this.incoming = false,
    this.callLog,
  });
  final FFStore store;
  final Map<String, dynamic> chat;
  final String callType;
  final String peerName;
  final bool incoming;
  final Map<String, dynamic>? callLog;
  @override
  State<_CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<_CallPage>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  Timer? _ringback;
  Timer? _connectTimer;
  int _seconds = 0;
  bool _muted = false;
  bool _speaker = true;
  late bool _cameraOff = widget.callType != 'video';
  bool _ended = false;
  late String _phase = widget.incoming ? 'connected' : 'ringing';
  Map<String, dynamic>? _log;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  bool get _video => widget.callType == 'video';

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    if (widget.incoming && widget.callLog != null) {
      _log = widget.callLog;
      _log!['status'] = 'connected';
      _log!['connectedAt'] = DateTime.now().toIso8601String();
    } else {
      // Signalling record: the other login sees the incoming call.
      _log = <String, dynamic>{
        'id': 'call-${DateTime.now().millisecondsSinceEpoch}',
        'clientPhone': widget.chat['clientPhone'],
        'trainerId': widget.chat['trainerId'],
        'trainerName': widget.chat['trainerName'],
        'kind': widget.callType,
        'callType': widget.callType,
        'fromRole': store.isTrainer ? 'trainer' : 'user',
        'fromPhone': store.phone ?? '',
        'fromName': store.myName,
        'toRole': store.isTrainer ? 'user' : 'trainer',
        'peerName': widget.peerName,
        'status': 'ringing',
        'startedAt': DateTime.now().toIso8601String(),
        'at': DateTime.now().toIso8601String(),
        'demo': true,
        'testMode': true,
      };
      store.addTo('callLogs', _log!);
      ffAddNotification(
        store,
        toRole: store.isTrainer ? 'user' : 'trainer',
        toClientPhone: '${widget.chat['clientPhone'] ?? ''}',
        title: 'Incoming ${_video ? 'video' : 'voice'} call',
        body: '${store.myName} is calling you on FitFreaker.',
        kind: 'calls',
      );
      _ringback = ffStartLoopingTone(
        store,
        _video ? 'ringbackVideo' : 'ringbackVoice',
      );
      // Prototype: auto-connects after 5s if the peer has not answered
      // or declined through the signalling record.
      _connectTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && _phase == 'ringing') _connect();
      });
    }
    store.save();
    store.addListener(_onStoreChanged);
    if (_phase == 'connected') _startClock();
  }

  void _onStoreChanged() {
    if (!mounted || widget.incoming || _ended) return;
    final status = '${_log?['status'] ?? ''}';
    if (status == 'declined' && _phase != 'declined') {
      _ringback?.cancel();
      _connectTimer?.cancel();
      setState(() => _phase = 'declined');
      ffPlayTone(widget.store, 'callEnded');
    } else if (status == 'connected' && _phase == 'ringing') {
      _connect();
    }
  }

  void _connect() {
    _ringback?.cancel();
    _connectTimer?.cancel();
    if (_log != null && _log!['status'] == 'ringing') {
      _log!['status'] = 'connected';
      _log!['connectedAt'] = DateTime.now().toIso8601String();
      widget.store.save();
    }
    setState(() => _phase = 'connected');
    _startClock();
  }

  void _startClock() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    _timer?.cancel();
    _ringback?.cancel();
    _connectTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  String get _clock =>
      '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}';

  void _end({bool cancelled = false, bool switchToVideo = false}) {
    if (_ended) return;
    _ended = true;
    _timer?.cancel();
    _ringback?.cancel();
    _connectTimer?.cancel();
    final store = widget.store;
    final duration = _phase == 'connected' ? _seconds : 0;
    final label = _video ? 'Video call' : 'Voice call';
    if (_log != null) {
      _log!['status'] = cancelled ? 'cancelled' : 'completed';
      _log!['durationSec'] = duration;
      _log!['endedAt'] = DateTime.now().toIso8601String();
    }
    final messages = widget.chat['messages'];
    final entry = <String, dynamic>{
      'from': store.isTrainer ? 'trainer' : 'client',
      'fromRole': store.isTrainer ? 'trainer' : 'user',
      'fromName': store.myName,
      'system': true,
      'text':
          '$label ${duration > 0
              ? '· $_clock'
              : cancelled
              ? '· cancelled'
              : '· ended'}',
      'ts': DateTime.now().toIso8601String(),
      'at': DateTime.now().toIso8601String(),
      'read': false,
    };
    if (messages is List) {
      messages.add(entry);
    } else {
      widget.chat['messages'] = <dynamic>[entry];
    }
    ffAddNotification(
      store,
      toRole: store.isTrainer ? 'user' : 'trainer',
      toClientPhone: '${widget.chat['clientPhone'] ?? ''}',
      title: '$label ended',
      body: duration > 0 ? '${store.myName} · $_clock' : store.myName,
      kind: 'calls',
    );
    store.save();
    ffPlayTone(store, 'callEnded');
    final nav = Navigator.of(context);
    final endedMessage = duration > 0
        ? 'Call ended · $_clock with ${widget.peerName}.'
        : 'Call ended.';
    nav.pop();
    if (nav.context.mounted) toast(nav.context, endedMessage);
    if (switchToVideo) {
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        if (nav.mounted) {
          nav.push(
            ffPageRoute(
              (_) => _CallPage(
                store: store,
                chat: widget.chat,
                callType: 'video',
                peerName: widget.peerName,
              ),
            ),
          );
        }
      });
    }
  }

  Widget _roundBtn(
    IconData icon,
    String label,
    Color bg,
    Color fg,
    VoidCallback onTap, {
    double size = 56,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: 22, color: fg, semanticLabel: label),
        ),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        label,
        maxLines: 1,
        style: const TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w700,
          color: FFColors.muted,
          height: 1.375,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final amber = FFColors.warning;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/brand/gym.jpg',
              fit: BoxFit.cover,
              color: Colors.black.withValues(alpha: 0.7),
              colorBlendMode: BlendMode.darken,
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              child: Column(
                children: [
                  const Spacer(),
                  ScaleTransition(
                    scale: _phase == 'ringing'
                        ? Tween<double>(begin: 1, end: 1.06).animate(_pulse)
                        : const AlwaysStoppedAnimation(1),
                    child: FFPersonAvatar(
                      widget.peerName,
                      photo: ffPeerPhoto(widget.store, widget.chat),
                      size: 96,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Text(
                    widget.peerName,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textTitle,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    _phase == 'ringing'
                        ? 'Calling… ${_video ? 'video' : 'voice'} call ringing on their FitFreaker app'
                        : _phase == 'declined'
                        ? 'Call declined'
                        : 'Connected · $_clock',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xD9FFFFFF),
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w600,
                      height: 1.375,
                    ),
                  ),
                  if (_phase == 'connected') ...[
                    const SizedBox(height: FFDesign.spaceSm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: Text(
                        'Demo media preview in this prototype — live trainer audio/video connects in the native app. The call is logged in your chat.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xB3FFFFFF),
                          fontSize: FFDesign.textCaption,
                          height: 1.375,
                        ),
                      ),
                    ),
                  ],
                  if (_video && _cameraOff && _phase != 'declined') ...[
                    const SizedBox(height: FFDesign.spaceSm),
                    const Text(
                      'Your camera is off',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD9E4DC),
                      ),
                    ),
                  ],
                  if (_muted) ...[
                    const SizedBox(height: FFDesign.spaceSm),
                    Text(
                      'You are muted',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w700,
                        color: amber,
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (_phase == 'declined')
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, FFDesign.buttonHeight),
                        ),
                        child: const Text(
                          'Close',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _roundBtn(
                          _muted ? LucideIcons.micOff : LucideIcons.mic,
                          _muted ? 'Unmute' : 'Mute',
                          _muted ? amber : FFColors.surface2,
                          _muted ? Colors.black : FFColors.text,
                          () => setState(() => _muted = !_muted),
                        ),
                        const SizedBox(width: FFDesign.spaceXxl),
                        if (_video) ...[
                          _roundBtn(
                            _cameraOff
                                ? LucideIcons.videoOff
                                : LucideIcons.video,
                            'Camera',
                            _cameraOff ? amber : FFColors.surface2,
                            _cameraOff ? Colors.black : FFColors.text,
                            () => setState(() => _cameraOff = !_cameraOff),
                          ),
                          const SizedBox(width: FFDesign.spaceXxl),
                        ],
                        _roundBtn(
                          LucideIcons.phoneOff,
                          'End',
                          const Color(0xFFDC2626),
                          FFColors.text,
                          () => _end(cancelled: _phase == 'ringing'),
                          size: 64,
                        ),
                        const SizedBox(width: FFDesign.spaceXxl),
                        _roundBtn(
                          _speaker ? LucideIcons.volume2 : LucideIcons.volumeX,
                          'Speaker',
                          _speaker ? FFColors.accent : FFColors.surface2,
                          _speaker ? FFColors.onAccent : FFColors.text,
                          () => setState(() => _speaker = !_speaker),
                        ),
                        if (!_video) ...[
                          const SizedBox(width: FFDesign.spaceXxl),
                          _roundBtn(
                            LucideIcons.video,
                            'Video',
                            FFColors.surface2,
                            FFColors.text,
                            () => _end(switchToVideo: true),
                          ),
                        ],
                      ],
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

// ---------------------------------------------------------------- list

class ChatListPage extends StatefulWidget {
  const ChatListPage({super.key, required this.store});
  final FFStore store;
  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage> {
  String? _tab; // enquiries | enrolled (prototype default below)
  final _search = TextEditingController();
  String? _incomingShownId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ffTouchPresence(widget.store);
      _checkIncoming();
    });
  }

  void _checkIncoming() {
    if (!mounted) return;
    final incoming = ffIncomingCall(widget.store);
    if (incoming == null) return;
    final id = '${incoming['id'] ?? incoming['startedAt']}';
    if (_incomingShownId == id) return;
    _incomingShownId = id;
    showFFIncomingCall(
      context,
      widget.store,
      incoming,
    ).then((_) => _checkIncoming());
  }

  /// Prototype chatGroups: Enquiries = enquiry threads not yet
  /// enrolled; Enrolled = enrolled threads + enquiry history.
  List<Map<String, dynamic>> _chats(String tab) {
    final store = widget.store;
    final all = store
        .chatsFor(trainerSide: store.isTrainer)
        .where((c) => _isMyTrainerRecord(store, c))
        .toList();
    final List<Map<String, dynamic>> out;
    if (tab == 'enquiries') {
      out = all
          .where((c) => c['kind'] == 'enquiry' && !ffChatEnrolled(store, c))
          .toList();
    } else {
      out = all
          .where(
            (c) =>
                c['kind'] == 'enrolled' ||
                (c['kind'] == 'enquiry' && ffChatEnrolled(store, c)),
          )
          .toList();
      // Every active enrollment has an enrolled chat row, even before
      // the first message (created for real on tap) — per trainer.
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final enrollments = store
          .list('enrollments')
          .where(
            (e) =>
                '${e['status'] ?? 'active'}' == 'active' &&
                '${e['expiry'] ?? '9999-12-31'}'.compareTo(today) >= 0 &&
                _isMyTrainerRecord(store, e) &&
                (store.isTrainer || e['clientPhone'] == store.phone),
          );
      for (final e in enrollments) {
        final clientPhone = '${e['clientPhone'] ?? ''}';
        final trainerId = '${e['trainerId'] ?? ''}';
        final trainerName = '${e['trainerName'] ?? Catalogue.trainerName}';
        final have = out.any(
          (c) =>
              c['kind'] == 'enrolled' &&
              '${c['clientPhone']}' == clientPhone &&
              ((trainerId.isNotEmpty &&
                      '${c['trainerId'] ?? ''}' == trainerId) ||
                  '${c['trainerName'] ?? ''}' == trainerName),
        );
        if (!have && clientPhone.isNotEmpty) {
          out.add(<String, dynamic>{
            'id': 'enrolled-$clientPhone-$trainerId',
            'kind': 'enrolled',
            'clientPhone': clientPhone,
            'trainerId': trainerId.isEmpty ? null : trainerId,
            'trainerName': trainerName,
            if (e['isTestDummy'] == true || trainerName.startsWith('TEST '))
              'isTestDummy': true,
            'messages': <dynamic>[],
            'synthetic': true,
          });
        }
      }
    }
    // Most recent conversation first; empty threads keep their place last.
    String lastTs(Map<String, dynamic> c) {
      final msgs = mapList(c['messages']);
      return msgs.isEmpty ? '' : '${msgs.last['ts'] ?? msgs.last['at'] ?? ''}';
    }

    out.sort((a, b) => lastTs(b).compareTo(lastTs(a)));
    return out;
  }

  Map<String, dynamic> _realChat(Map<String, dynamic> chat) {
    final store = widget.store;
    if (chat['synthetic'] != true) return chat;
    for (final c in store.list('chats')) {
      if (c['clientPhone'] == chat['clientPhone'] &&
          c['kind'] == 'enrolled' &&
          '${c['trainerName'] ?? ''}' == '${chat['trainerName'] ?? ''}') {
        return c;
      }
    }
    final real = Map<String, dynamic>.from(chat)..remove('synthetic');
    store.addTo('chats', real);
    store.save();
    return real;
  }

  void _open(Map<String, dynamic> chat) {
    final store = widget.store;
    final real = _realChat(chat);
    Navigator.push(
      context,
      ffPageRoute((_) => ChatThreadPage(store: store, chat: real)),
    ).then((_) => _checkIncoming());
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final isUser = !store.isTrainer;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: store,
            builder: (context, _) {
              final enquiries = _chats('enquiries');
              final enrolled = _chats('enrolled');
              int unreadIn(List<Map<String, dynamic>> l) =>
                  l.fold(0, (a, c) => a + ffChatUnread(store, c));
              _tab ??= (enrolled.isNotEmpty && unreadIn(enquiries) == 0)
                  ? 'enrolled'
                  : 'enquiries';
              final tab = _tab!;
              final q = _search.text.trim().toLowerCase();
              bool matches(Map<String, dynamic> c) {
                if (q.isEmpty) return true;
                final msgs = mapList(c['messages']);
                final last = msgs.isEmpty ? '' : '${msgs.last['text'] ?? ''}';
                return ffPeerName(store, c).toLowerCase().contains(q) ||
                    last.toLowerCase().contains(q);
              }

              final list = (tab == 'enquiries' ? enquiries : enrolled)
                  .where(matches)
                  .toList();
              final Widget listSliver = (list.isEmpty && q.isNotEmpty)
                  ? SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverToBoxAdapter(
                        child: EmptyState(
                          icon: LucideIcons.sparkles,
                          title: 'No chats match',
                          body:
                              'Nothing matches “${_search.text.trim()}” in this section.',
                          action: OutlinedButton(
                            onPressed: () => setState(_search.clear),
                            child: const Text(
                              'Clear search',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ),
                    )
                  : (list.isEmpty)
                  ? tab == 'enquiries'
                        ? SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverToBoxAdapter(
                              child: EmptyState(
                                icon: LucideIcons.sparkles,
                                title: 'No enquiries yet',
                                body: isUser
                                    ? 'Open Get a Coach and tap Chat · Ask doubts on any trainer.'
                                    : 'New enquiries appear here. Reply fast to convert them.',
                                action: isUser
                                    ? FilledButton(
                                        onPressed: () =>
                                            Navigator.maybePop(context),
                                        child: const Text(
                                          'Chat with a trainer',
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          )
                        : SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: SliverToBoxAdapter(
                              child: EmptyState(
                                icon: LucideIcons.sparkles,
                                title: isUser
                                    ? 'No trainer yet'
                                    : 'No enrolled clients yet',
                                body: isUser
                                    ? 'Chat · call · video unlock after enrolling'
                                    : 'Enrolled clients appear here',
                                action: isUser
                                    ? FilledButton(
                                        onPressed: () =>
                                            Navigator.maybePop(context),
                                        child: const Text(
                                          'Get a Coach',
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          )
                  : SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      // Rows build only near the viewport; each row
                      // carries its slice of the old FFCard outline
                      // (surface, side borders, 20px end radii,
                      // divider between rows) so the card looks
                      // exactly as before.
                      sliver: SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) => RepaintBoundary(
                          child: Container(
                            decoration: BoxDecoration(
                              color: FFColors.surface,
                              borderRadius: BorderRadius.vertical(
                                top: i == 0
                                    ? const Radius.circular(FFDesign.cardRadius)
                                    : Radius.zero,
                                bottom: i == list.length - 1
                                    ? const Radius.circular(FFDesign.cardRadius)
                                    : Radius.zero,
                              ),
                              border: Border(
                                left: const BorderSide(color: FFColors.border),
                                right: const BorderSide(color: FFColors.border),
                                top: i == 0
                                    ? const BorderSide(color: FFColors.border)
                                    : BorderSide.none,
                                bottom: i == list.length - 1
                                    ? const BorderSide(color: FFColors.border)
                                    : BorderSide.none,
                              ),
                            ),
                            child: Column(
                              children: [
                                if (i > 0)
                                  const Divider(
                                    height: 1,
                                    color: FFColors.border,
                                  ),
                                _row(list[i]),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
              return CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                cacheExtent: 600,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: FFDesign.headerActionSize,
                            child: Row(
                              children: [
                                if (Navigator.canPop(context)) ...[
                                  GestureDetector(
                                    onTap: () => Navigator.maybePop(context),
                                    child: Container(
                                      width: FFDesign.headerActionSize,
                                      height: FFDesign.headerActionSize,
                                      decoration: BoxDecoration(
                                        color: FFColors.surface,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: FFColors.border,
                                        ),
                                      ),
                                      child: const Icon(
                                        LucideIcons.arrowLeft,
                                        size: 18,
                                        semanticLabel: 'Back',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                ],
                                const Expanded(
                                  child: Text(
                                    'Messages',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: FFDesign.headerTitleSize,
                                      fontWeight: FontWeight.w800,
                                      height: 1.15,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                TopActions(
                                  store: store,
                                  onChat: () {},
                                  chat: false,
                                  notifBadge: ffUnreadNotifications(store),
                                ),
                              ],
                            ),
                          ),
                          if (enquiries.length + enrolled.length > 1) ...[
                            const SizedBox(height: FFDesign.spaceMd),
                            TextField(
                              controller: _search,
                              textAlign: TextAlign.left,
                              textAlignVertical: TextAlignVertical.center,
                              textInputAction: TextInputAction.search,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w500,
                                color: FFColors.text,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search chats',
                                filled: true,
                                fillColor: FFColors.well,
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 44,
                                  vertical: 8,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                  borderSide: const BorderSide(
                                    color: FFColors.border,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                  borderSide: const BorderSide(
                                    color: FFColors.border,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                  borderSide: const BorderSide(
                                    color: FFColors.border,
                                  ),
                                ),
                                prefixIcon: const Icon(
                                  LucideIcons.search,
                                  size: 17,
                                  color: FFColors.muted,
                                ),
                                suffixIcon: q.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: () =>
                                            setState(_search.clear),
                                        icon: const Icon(
                                          LucideIcons.x,
                                          size: 16,
                                          color: FFColors.muted,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                          const SizedBox(height: FFDesign.spaceMd),
                          _segmented(
                            tab: tab,
                            enquiries: enquiries,
                            enrolled: enrolled,
                            unreadEnquiries: unreadIn(enquiries),
                            unreadEnrolled: unreadIn(enrolled),
                            isUser: isUser,
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                        ],
                      ),
                    ),
                  ),
                  listSliver,
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 24 + MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _segmented({
    required String tab,
    required List<Map<String, dynamic>> enquiries,
    required List<Map<String, dynamic>> enrolled,
    required int unreadEnquiries,
    required int unreadEnrolled,
    required bool isUser,
  }) {
    Widget seg(String id, String label, int count, int unread) {
      final active = tab == id;
      return Expanded(
        child: FFPressDim(
          onTap: () => setState(() => _tab = id),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? FFColors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: label),
                        TextSpan(
                          text: ' $count',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w600,
                            color: (active ? FFColors.onAccent : FFColors.muted)
                                .withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      color: active ? FFColors.onAccent : FFColors.muted,
                    ),
                  ),
                ),
                if (unread > 0) ...[
                  const SizedBox(width: FFDesign.spaceSm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: active ? Colors.black : FFColors.accent,
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    ),
                    child: Text(
                      '$unread',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        height: 14 / 10,
                        color: active ? FFColors.accent : FFColors.onAccent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        children: [
          seg('enquiries', 'Enquiries', enquiries.length, unreadEnquiries),
          const SizedBox(width: FFDesign.spaceXs),
          seg(
            'enrolled',
            isUser ? 'My trainer' : 'Enrolled',
            enrolled.length,
            unreadEnrolled,
          ),
        ],
      ),
    );
  }

  Widget _row(Map<String, dynamic> c) {
    final store = widget.store;
    final kind = '${c['kind'] ?? 'enquiry'}';
    final enrolledClient = ffChatEnrolled(store, c);
    final online = ffPeerOnline(store, c);
    final typing = ffPeerTyping(store, c);
    final name = ffPeerName(store, c);
    final msgs = mapList(c['messages']);
    final last = msgs.isEmpty ? null : msgs.last;
    final unread = ffChatUnread(store, c);
    final canCall = kind == 'enrolled';
    final sub = kind == 'enrolled'
        ? 'Enrolled · chat, call & video open'
        : enrolledClient
        ? 'Enquiry history · now enrolled'
        : 'Enquiry · not enrolled yet';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _open(c),
              child: Row(
                children: [
                  Stack(
                    children: [
                      FFPersonAvatar(
                        name,
                        photo: ffPeerPhoto(store, c),
                        size: 48,
                      ),
                      if (online)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: FFColors.accent,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: FFColors.surface,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                                height: 1.35,
                              ),
                            ),
                            if (ffChatIsTest(c)) ffTestBadge(),
                            FFChatBadge(kind: kind, enrolled: enrolledClient),
                          ],
                        ),
                        Text(
                          typing
                              ? 'typing…'
                              : last == null
                              ? (online ? 'Online now' : sub)
                              : (ffMsgText(last).isNotEmpty
                                    ? ffMsgText(last)
                                    : 'Photo'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: typing ? FFColors.accent2 : FFColors.muted,
                            fontSize: FFDesign.textBody,
                            fontWeight: typing
                                ? FontWeight.w700
                                : FontWeight.w400,
                            height: 20 / 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (unread > 0) ...[
                    const SizedBox(width: FFDesign.spaceMd),
                    Container(
                      constraints: const BoxConstraints(minWidth: 24),
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: FFColors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$unread',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          height: 16 / 12,
                          color: FFColors.onAccent,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: FFDesign.spaceSm),
          if (canCall) ...[
            _callBtn(
              LucideIcons.phone,
              'Voice call $name',
              () => _call(c, 'voice', name),
            ),
            const SizedBox(width: FFDesign.spaceSm),
            _callBtn(
              LucideIcons.video,
              'Video call $name',
              () => _call(c, 'video', name),
            ),
          ] else
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.lock, size: 12, color: FFColors.accent),
                SizedBox(width: FFDesign.spaceXs),
                Text(
                  'Call after enroll',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                    height: 14 / 11,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _callBtn(IconData icon, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(shape: BoxShape.circle),
          child: Icon(
            icon,
            size: 18,
            color: FFColors.accent,
            semanticLabel: label,
          ),
        ),
      );

  void _call(Map<String, dynamic> c, String type, String name) {
    final store = widget.store;
    final real = _realChat(c);
    showFFCallScreen(
      context,
      store: store,
      chat: real,
      callType: type,
      peerName: name,
    );
  }
}

// ---------------------------------------------------------------- thread

class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({super.key, required this.store, required this.chat});
  final FFStore store;
  final Map<String, dynamic> chat;
  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  int _seenCount = -1;

  static const _doubtChips = <(String, String)>[
    (
      'Plans & price',
      'Hi! I want to know about your training plans and price.',
    ),
    ('Diet plan included?', 'Will you give me a diet plan also?'),
    (
      'Online or at my gym?',
      'Online training or at my gym — which is better for me?',
    ),
    ('Results in 30 days?', 'What results can I expect in 30 days?'),
    (
      'Which mode suits me?',
      'Should I take Online Training or Offline Training at my gym?',
    ),
  ];
  static const _trainerReplyChips = <(String, String)>[
    (
      'Ask their goal',
      'Hi! Happy to clear your doubts. What is your goal — weight loss, muscle gain or general fitness?',
    ),
    (
      'Plans & monitoring',
      'I will assign your personalised workout plan and diet plan meal by meal — they automatically replace your own plans — and monitor what you eat and train.',
    ),
    (
      'Reviews & enroll',
      'You can check my reviews and transformations on my profile, then enroll — Online Training needs no slot booking, or I can visit your gym for Offline Training.',
    ),
  ];

  bool get _isEnquiry => widget.chat['kind'] == 'enquiry';
  bool get _enrolledClient => ffChatEnrolled(widget.store, widget.chat);
  bool get _readOnlyHistory => _isEnquiry && _enrolledClient;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) _scrollToEnd();
    });
    // A message still marked pending from an earlier session never
    // confirmed delivery: surface it as failed with Retry / Discard
    // (prototype optimistic outbox) instead of Sending… forever.
    var stale = false;
    for (final m in mapList(widget.chat['messages'])) {
      if (m['pending'] == true && m['failed'] != true) {
        m['pending'] = false;
        m['failed'] = true;
        stale = true;
      }
    }
    if (stale) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.store.save());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ffTouchPresence(widget.store);
      _markRead();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Read receipts are live: peer messages in an open chat are read.
  void _markRead() {
    var changed = false;
    for (final m in mapList(widget.chat['messages'])) {
      if (ffMsgFromTrainer(m) != widget.store.isTrainer && m['read'] != true) {
        m['read'] = true;
        changed = true;
      }
    }
    if (changed) widget.store.save();
  }

  void _scrollToEnd() {
    // The builder list estimates its extent until the last bubbles
    // are laid out, so jump, then jump again next frame once the
    // true extent is known. Same end position as before.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    });
  }

  void _send([String? preset, String? imagePath]) {
    final body = (preset ?? _text.text).trim();
    if (body.isEmpty && imagePath == null) return;
    final store = widget.store;
    final now = DateTime.now();
    final entry = <String, dynamic>{
      'from': store.isTrainer ? 'trainer' : 'client',
      'fromRole': store.isTrainer ? 'trainer' : 'user',
      'fromName': store.myName,
      'text': body,
      'ts': now.toIso8601String(),
      'at': now.toIso8601String(),
      'read': false,
      // Optimistic outbox (prototype): Sending… until saved, then the
      // saved record replaces it; failures stay with Retry / Discard.
      'clientId':
          '${now.millisecondsSinceEpoch}-${body.hashCode}-${imagePath ?? ''}',
      'pending': true,
      'failed': false,
      if (imagePath != null) 'imagePath': imagePath,
    };
    final messages = widget.chat['messages'];
    if (messages is List) {
      messages.add(entry);
    } else {
      widget.chat['messages'] = <dynamic>[entry];
    }
    _text.clear();
    ffTouchPresence(store, typingThreadId: '${widget.chat['id'] ?? ''}');
    _scrollToEnd();
    _deliver(entry);
  }

  /// Deliver one outbox entry. Notification fires only on success, as
  /// in prototype; a save/attachment failure keeps the bubble as
  /// "Couldn't send" with Retry / Discard.
  void _deliver(Map<String, dynamic> entry) {
    final store = widget.store;
    entry['pending'] = true;
    entry['failed'] = false;
    try {
      final image = '${entry['imagePath'] ?? ''}';
      if (image.isNotEmpty && !File(image).existsSync()) {
        throw StateError('attachment missing');
      }
      store.save();
    } catch (_) {
      entry['pending'] = false;
      entry['failed'] = true;
      store.save();
      return;
    }
    Timer(const Duration(milliseconds: 350), () {
      // Discarded (or already delivered) while sending: do nothing.
      final messages = widget.chat['messages'];
      if (messages is! List || !messages.contains(entry)) return;
      if (entry['pending'] != true) return;
      entry['pending'] = false;
      entry['failed'] = false;
      final body = '${entry['text'] ?? ''}';
      ffAddNotification(
        store,
        toRole: store.isTrainer ? 'user' : 'trainer',
        toClientPhone: '${widget.chat['clientPhone'] ?? ''}',
        title: _isEnquiry && !_enrolledClient
            ? 'New enquiry message'
            : 'New message',
        body: body.isNotEmpty
            ? (body.length > 80 ? body.substring(0, 80) : body)
            : 'Photo',
      );
      store.save();
      _scrollToEnd();
    });
  }

  void _retryMessage(Map<String, dynamic> entry) {
    entry['failed'] = false;
    _deliver(entry);
    widget.store.save();
  }

  void _discardMessage(Map<String, dynamic> entry) {
    final messages = widget.chat['messages'];
    if (messages is List) {
      // Entries reaching here come from mapList(), whose cast views are
      // not identical to the stored maps, so List.remove(entry) misses.
      final clientId = entry['clientId'];
      messages.removeWhere(
        (e) =>
            identical(e, entry) ||
            (e is Map && clientId != null && e['clientId'] == clientId),
      );
    }
    if (mounted) setState(() {});
    widget.store.save();
  }

  Future<void> _attach() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (picked != null && mounted) _send('', picked.path);
    } catch (_) {
      if (mounted) {
        toast(
          context,
          'That photo did not attach. Try again.',
          kind: FFToastKind.error,
        );
      }
    }
  }

  void _report(String name) {
    widget.store.addTo('tickets', <String, dynamic>{
      'subject': 'Chat report — $name',
      'category': 'Safety',
      'body':
          'Conversation ${widget.chat['id'] ?? widget.chat['kind']} reported/blocked by ${widget.store.isTrainer ? 'Trainer' : 'User'}',
      'who': widget.store.myName,
      'clientPhone': '${widget.chat['clientPhone'] ?? ''}',
      'trainerName': '${widget.chat['trainerName'] ?? ''}',
      'status': 'open',
      'priority': 'high',
      'assignee': 'Support',
      'replies': <dynamic>[],
      'internalNotes': <dynamic>[],
      'at': DateTime.now().toIso8601String(),
    });
    widget.store.save();
    toast(context, 'Thanks — Support will review this chat.');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final name = ffPeerName(store, widget.chat);
    final typing = ffPeerTyping(store, widget.chat);
    final online = ffPeerOnline(store, widget.chat);
    final lastSeen = ffLastSeenLabel(store, widget.chat);
    // Prototype shortStatus, exactly.
    final sub = typing
        ? 'typing…'
        : online
        ? 'Online now'
        : lastSeen ??
              (_isEnquiry
                  ? (_enrolledClient
                        ? 'Enquiry history'
                        : 'Enquiry · not enrolled yet')
                  : store.isTrainer
                  ? 'Enrolled client'
                  : 'Your trainer');
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: store,
            builder: (context, _) {
              final messages = mapList(widget.chat['messages']);
              if (messages.length != _seenCount) {
                _seenCount = messages.length;
                // Empty thread (new enquiry): stay at top so the banner
                // title is not clipped under the header.
                if (messages.isNotEmpty) _scrollToEnd();
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _markRead(),
                );
              }
              return Column(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 20, 10),
                    decoration: BoxDecoration(
                      color: FFColors.bg.withValues(alpha: 0.95),
                      border: Border(
                        bottom: BorderSide(
                          color: FFColors.border.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.maybePop(context),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.arrowLeft,
                              size: 20,
                              semanticLabel: 'Back to chats',
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Stack(
                          children: [
                            FFPersonAvatar(
                              name,
                              photo: ffPeerPhoto(store, widget.chat),
                              size: 40,
                            ),
                            if (online)
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: FFColors.accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: FFColors.bg,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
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
                                  letterSpacing: -0.4,
                                ),
                              ),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: typing || online
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: typing || online
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  height: 1.375,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isEnquiry) ...[
                          const SizedBox(width: FFDesign.spaceMd),
                          _headBtn(
                            LucideIcons.phone,
                            'Voice call $name',
                            19,
                            () => showFFCallScreen(
                              context,
                              store: store,
                              chat: widget.chat,
                              callType: 'voice',
                              peerName: name,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          _headBtn(
                            LucideIcons.video,
                            'Video call $name',
                            20,
                            () => showFFCallScreen(
                              context,
                              store: store,
                              chat: widget.chat,
                              callType: 'video',
                              peerName: name,
                            ),
                          ),
                        ],
                        const SizedBox(width: FFDesign.spaceMd),
                        PopupMenuButton<String>(
                          tooltip: 'Conversation options',
                          color: FFColors.surface2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            side: const BorderSide(color: FFColors.border),
                          ),
                          offset: const Offset(0, 44),
                          padding: EdgeInsets.zero,
                          onSelected: (_) => _report(name),
                          itemBuilder: (_) => [
                            PopupMenuItem<String>(
                              value: 'report',
                              height: 44,
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.shieldCheck,
                                    size: 16,
                                    color: FFColors.danger,
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                  const Text(
                                    'Report / block',
                                    style: TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w600,
                                      color: FFColors.danger,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.ellipsis,
                              size: 20,
                              color: FFColors.muted,
                              semanticLabel: 'Conversation options',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      // Builder form: only bubbles near the viewport
                      // are built, however long the thread gets.
                      // Banner, empty state and typing row keep
                      // their exact positions as list items.
                      child: Builder(
                        builder: (context) {
                          final banner = _banner(name);
                          final bodyCount = messages.isEmpty
                              ? 1
                              : messages.length;
                          return ListView.builder(
                            controller: _scroll,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            cacheExtent: 600,
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                            itemCount:
                                banner.length + bodyCount + (typing ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index < banner.length) {
                                return banner[index];
                              }
                              final i = index - banner.length;
                              if (i < bodyCount) {
                                if (messages.isEmpty) {
                                  return Padding(
                                    padding: EdgeInsets.only(
                                      top:
                                          (_readOnlyHistory ||
                                              (_isEnquiry && !_enrolledClient))
                                          ? 0
                                          : 20,
                                    ),
                                    child: EmptyState(
                                      icon: LucideIcons.sparkles,
                                      title: _isEnquiry
                                          ? 'Start with your doubt'
                                          : 'No messages yet',
                                      body: _isEnquiry && !store.isTrainer
                                          ? 'Ask about price, diet plan, workout, slots or results — the trainer replies here.'
                                          : 'Start the conversation below.',
                                    ),
                                  );
                                }
                                return RepaintBoundary(
                                  child: _bubble(
                                    messages[i],
                                    isFirst: i == 0,
                                    prev: i > 0 ? messages[i - 1] : null,
                                    next: i + 1 < messages.length
                                        ? messages[i + 1]
                                        : null,
                                    peerName: name,
                                  ),
                                );
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    FFPersonAvatar(name, size: 28),
                                    const SizedBox(width: FFDesign.spaceSm),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      decoration: const BoxDecoration(
                                        color: FFColors.surface2,
                                        borderRadius: BorderRadius.only(
                                          topLeft: Radius.circular(FFDesign.cardRadius),
                                          topRight: Radius.circular(FFDesign.cardRadius),
                                          bottomLeft: Radius.circular(FFDesign.radiusSmall),
                                          bottomRight: Radius.circular(FFDesign.cardRadius),
                                        ),
                                      ),
                                      child: const _TypingDots(),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                  if (!_readOnlyHistory &&
                      _isEnquiry &&
                      !_enrolledClient &&
                      !store.isTrainer &&
                      messages.isEmpty)
                    _chips(_doubtChips),
                  if (!_readOnlyHistory &&
                      _isEnquiry &&
                      !_enrolledClient &&
                      store.isTrainer)
                    _chips(_trainerReplyChips),
                  if (_readOnlyHistory)
                    Container(
                      margin: EdgeInsets.fromLTRB(
                        20,
                        0,
                        20,
                        12 +
                            (MediaQuery.viewInsetsOf(context).bottom > 0
                                ? 0
                                : MediaQuery.paddingOf(context).bottom),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: const Text(
                        'Enquiry history is read-only — message in the enrolled chat.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                          height: 1.375,
                        ),
                      ),
                    )
                  else
                    _composer(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _headBtn(
    IconData icon,
    String label,
    double iconSize,
    VoidCallback onTap,
  ) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 40,
      height: 40,
      decoration: const BoxDecoration(shape: BoxShape.circle),
      child: Icon(
        icon,
        size: iconSize,
        color: FFColors.accent,
        semanticLabel: label,
      ),
    ),
  );

  Map<String, dynamic> _enrolledChatFor(FFStore store) {
    for (final c in store.list('chats')) {
      if (c['clientPhone'] == widget.chat['clientPhone'] &&
          c['kind'] == 'enrolled' &&
          '${c['trainerName'] ?? ''}' ==
              '${widget.chat['trainerName'] ?? ''}') {
        return c;
      }
    }
    final c = <String, dynamic>{
      'id':
          'enrolled-${widget.chat['clientPhone']}-${widget.chat['trainerId'] ?? ''}',
      'kind': 'enrolled',
      'clientPhone': widget.chat['clientPhone'],
      'trainerId': widget.chat['trainerId'],
      'trainerName': widget.chat['trainerName'],
      if (ffChatIsTest(widget.chat)) 'isTestDummy': true,
      'messages': <dynamic>[],
    };
    store.addTo('chats', c);
    return c;
  }

  /// Thread banners, exactly as prototype: amber enquiry banner with
  /// Reviews / Enroll (user) or plain enquiry note (trainer), and the
  /// lime Now-enrolled history banner with Open enrolled chat.
  List<Widget> _banner(String name) {
    final store = widget.store;
    const bannerText = TextStyle(
      color: FFColors.muted,
      fontSize: FFDesign.textBody,
      height: 1.375,
    );
    Widget pillButton(
      String label,
      String semantics,
      VoidCallback onTap, {
      bool primary = false,
    }) => GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? FFColors.accent : FFColors.surface,
          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
          border: primary ? null : Border.all(color: FFColors.border),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          semanticsLabel: semantics,
          style: TextStyle(
            fontSize: FFDesign.textBody,
            fontWeight: primary ? FontWeight.w800 : FontWeight.w700,
            color: primary ? FFColors.onAccent : FFColors.text,
            height: 1.25,
          ),
        ),
      ),
    );
    if (_readOnlyHistory) {
      return [
        Container(
          margin: const EdgeInsets.only(top: 16, bottom: 20),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: FFColors.accentSoft,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.accent.withValues(alpha: 0.3)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 200),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.circleCheck,
                      size: 16,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Flexible(
                      child: RichText(
                        text: const TextSpan(
                          style: bannerText,
                          children: [
                            TextSpan(
                              text: 'Now enrolled.',
                              style: TextStyle(
                                color: FFColors.text,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: ' This is your enquiry history.'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              pillButton('Open enrolled chat', 'Open enrolled chat', () {
                final enrolled = _enrolledChatFor(store);
                store.save();
                Navigator.pushReplacement(
                  context,
                  ffPageRoute(
                    (_) => ChatThreadPage(store: store, chat: enrolled),
                  ),
                );
              }, primary: true),
            ],
          ),
        ),
      ];
    }
    if (_isEnquiry && !_enrolledClient) {
      final userSide = !store.isTrainer;
      final decoration = BoxDecoration(
        color: FFColors.warning.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(
          color: FFColors.warning.withValues(alpha: 0.3),
        ),
      );
      if (!userSide) {
        return [
          Container(
            margin: const EdgeInsets.only(top: 16, bottom: 20),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: decoration,
            child: RichText(
              text: const TextSpan(
                style: bannerText,
                children: [
                  TextSpan(
                    text: 'Enquiry — not enrolled yet.',
                    style: TextStyle(
                      color: FFColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text: ' After they enroll, they move to Enrolled with call and video.',
                  ),
                ],
              ),
            ),
          ),
        ];
      }
      void openCoach() => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CoachDetailPage(
            store: store,
            coachId: '${widget.chat['trainerId'] ?? 'yedhu-murali'}',
          ),
        ),
      );
      return [
        Container(
          margin: const EdgeInsets.only(top: 16, bottom: 20),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: decoration,
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 200),
                child: RichText(
                  text: const TextSpan(
                    style: bannerText,
                    children: [
                      TextSpan(
                        text: 'Enquiry chat.',
                        style: TextStyle(
                          color: FFColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: ' Ask your doubts free — call & video unlock after enrolling.',
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  pillButton(
                    'Reviews',
                    'Reviews and transformations',
                    openCoach,
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  pillButton(
                    'Enroll',
                    'Enroll with $name',
                    openCoach,
                    primary: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ];
    }
    return const [];
  }

  DateTime? _msgDate(Map<String, dynamic> m) =>
      DateTime.tryParse('${m['ts'] ?? m['at'] ?? ''}');

  String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    final year = day.year == today.year ? '' : ' ${day.year}';
    return '${daysShort[day.weekday - 1]} ${day.day} ${monthsShort[day.month - 1]}$year';
  }

  bool _grouped(Map<String, dynamic>? other, Map<String, dynamic> m) {
    if (other == null || other['system'] == true) return false;
    if (ffMsgFromTrainer(other) != ffMsgFromTrainer(m)) return false;
    final a = _msgDate(other);
    final b = _msgDate(m);
    if (a == null || b == null) return false;
    return dateKey(a) == dateKey(b) && b.difference(a).inMinutes.abs() < 5;
  }

  /// Professional bubble (prototype): grouped runs (5 min, same
  /// sender/day), date separators, peer avatar on last of a run,
  /// time + read ticks inline.
  Widget _bubble(
    Map<String, dynamic> m, {
    bool isFirst = false,
    Map<String, dynamic>? prev,
    Map<String, dynamic>? next,
    String peerName = '',
  }) {
    final hasBanner = _readOnlyHistory || (_isEnquiry && !_enrolledClient);
    final date = _msgDate(m);
    final prevDate = prev == null ? null : _msgDate(prev);
    final showDay =
        date != null &&
        (prevDate == null || dateKey(prevDate) != dateKey(date));
    final daySep = showDay
        ? Padding(
            padding: EdgeInsets.only(
              top: isFirst ? (hasBanner ? 0 : 20) : 8,
              bottom: 12,
            ),
            child: Center(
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
                  _dayLabel(date),
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();
    if (m['system'] == true) {
      return Column(
        children: [
          daySep,
          Padding(
            padding: EdgeInsets.only(
              top: isFirst && !showDay ? (hasBanner ? 0 : 20) : 6,
              bottom: 6,
            ),
            child: Center(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.88,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: FFColors.surface2.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                ),
                child: Text(
                  ffMsgText(m),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w500,
                    height: 1.4,
                    color: FFColors.muted,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final mine = ffMsgFromTrainer(m) == widget.store.isTrainer;
    final image = '${m['imagePath'] ?? m['imageUrl'] ?? ''}';
    final groupedPrev = _grouped(prev, m);
    final groupedNext = _grouped(next, m);
    final pending = mine && m['pending'] == true;
    final failed = mine && m['failed'] == true;
    return Column(
      children: [
        daySep,
        Padding(
          padding: EdgeInsets.only(
            top: groupedPrev
                ? 2
                : isFirst && !showDay
                ? (hasBanner ? 0 : 20)
                : 12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              if (!mine) ...[
                if (groupedNext)
                  const SizedBox(width: 28)
                else
                  FFPersonAvatar(peerName, size: 28),
                const SizedBox(width: FFDesign.spaceSm),
              ],
              Flexible(
                child: Opacity(
                  opacity: failed
                      ? 0.75
                      : pending
                      ? 0.85
                      : 1,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: (MediaQuery.sizeOf(context).width - 40) * 0.8,
                    ),
                    padding: image.isNotEmpty && ffMsgText(m).isEmpty
                        ? const EdgeInsets.all(6)
                        : const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                    decoration: BoxDecoration(
                      color: mine ? FFColors.accent : FFColors.surface2,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(FFDesign.cardRadius),
                        topRight: const Radius.circular(FFDesign.cardRadius),
                        bottomLeft: Radius.circular(
                          !mine && !groupedNext
                              ? FFDesign.radiusSmall
                              : FFDesign.cardRadius,
                        ),
                        bottomRight: Radius.circular(
                          mine && !groupedNext
                              ? FFDesign.radiusSmall
                              : FFDesign.cardRadius,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (image.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: ffMsgText(m).isEmpty ? 0 : 8,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              child: ffStoredImage(
                                image,
                                width:
                                    ((MediaQuery.sizeOf(context).width - 40) *
                                                0.8 -
                                            28)
                                        .clamp(160.0, 280.0),
                                height: 224,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ffMsgText(m).isNotEmpty)
                              Flexible(
                                child: Text(
                                  ffMsgText(m),
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w500,
                                    height: 1.625,
                                    color: mine
                                        ? FFColors.onAccent
                                        : FFColors.text,
                                  ),
                                ),
                              ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    failed
                                        ? "Couldn't send"
                                        : pending
                                        ? 'Sending…'
                                        : ffMsgTime(m),
                                    style: TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w500,
                                      height: 1,
                                      color: mine
                                          ? Colors.black.withValues(alpha: 0.6)
                                          : FFColors.muted,
                                    ),
                                  ),
                                  if (mine && !pending && !failed) ...[
                                    const SizedBox(width: FFDesign.spaceXs),
                                    Icon(
                                      m['read'] == true
                                          ? LucideIcons.checkCheck
                                          : LucideIcons.check,
                                      size: 14,
                                      color: Colors.black.withValues(
                                        alpha: m['read'] == true ? 0.7 : 0.5,
                                      ),
                                      semanticLabel: m['read'] == true
                                          ? 'Read'
                                          : 'Sent',
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (failed)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GestureDetector(
                                  onTap: () => _retryMessage(m),
                                  child: Container(
                                    height: 32,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.black,
                                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                    ),
                                    child: const Text(
                                      'Retry',
                                      maxLines: 1,
                                      softWrap: false,
                                      semanticsLabel: 'Retry sending message',
                                      style: TextStyle(
                                        fontSize: FFDesign.textCaption,
                                        fontWeight: FontWeight.w800,
                                        color: FFColors.accent,
                                        height: 1.25,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                                GestureDetector(
                                  onTap: () => _discardMessage(m),
                                  child: Container(
                                    height: 32,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.15,
                                      ),
                                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                    ),
                                    child: const Text(
                                      'Discard',
                                      maxLines: 1,
                                      softWrap: false,
                                      semanticsLabel: 'Discard failed message',
                                      style: TextStyle(
                                        fontSize: FFDesign.textCaption,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.black,
                                        height: 1.25,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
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
      ],
    );
  }

  Widget _chips(List<(String, String)> chips) => SizedBox(
    height: 52,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      itemCount: chips.length,
      separatorBuilder: (_, _) => const SizedBox(width: FFDesign.spaceSm),
      itemBuilder: (context, i) => FFPressDim(
        onTap: () => _send(chips[i].$2),
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            border: Border.all(color: FFColors.border),
          ),
          child: Text(
            chips[i].$1,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    ),
  );

  Widget _composer() {
    final isUser = !widget.store.isTrainer;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Sticky composer pill (prototype): attach + field + send in one
    // rounded-[26px] surface bar, always above the bottom nav.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        4 + (keyboardOpen ? 0 : MediaQuery.paddingOf(context).bottom),
      ),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: FFColors.surface,
          borderRadius: BorderRadius.circular(FFDesign.sheetRadius),
          border: Border.all(color: FFColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 32,
              offset: Offset(0, 16),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            GestureDetector(
              onTap: _attach,
              child: Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(shape: BoxShape.circle),
                child: const Icon(
                  LucideIcons.imagePlus,
                  size: 20,
                  color: FFColors.muted,
                  semanticLabel: 'Attach image',
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceSm),
            Expanded(
              child: TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: _text,
                focusNode: _focus,
                textInputAction: TextInputAction.send,
                textCapitalization: TextCapitalization.sentences,
                autocorrect: true,
                minLines: 1,
                maxLines: 5,
                onChanged: (v) => ffTouchPresence(
                  widget.store,
                  typingThreadId: '${widget.chat['id'] ?? ''}',
                  typing: v.trim().isNotEmpty,
                ),
                onSubmitted: (_) => _send(),
                onTap: _scrollToEnd,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w500,
                  color: FFColors.text,
                  height: 1.625,
                ),
                decoration: InputDecoration(
                  hintText: _isEnquiry && isUser
                      ? 'Ask your doubt…'
                      : 'Message…',
                  hintStyle: const TextStyle(
                    color: FFColors.muted,
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w500,
                  ),
                  filled: false,
                  isDense: true,
                  constraints: const BoxConstraints(minHeight: 40),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceSm),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _text,
              builder: (context, value, _) {
                final enabled = value.text.trim().isNotEmpty;
                return GestureDetector(
                  onTap: enabled ? () => _send() : null,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: enabled ? FFColors.accent : FFColors.surface2,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.send,
                      size: 17,
                      color: enabled ? FFColors.onAccent : FFColors.muted,
                      semanticLabel: 'Send message',
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Animated typing dots (prototype TypingDots).
class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ffReduceMotion(context)) {
      _c.stop();
      _c.value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Prototype ff-typing-dot: 7px accent dots, 1s bounce
    // (translateY -4, opacity .45 -> 1), staggered per dot.
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
              child: Builder(
                builder: (context) {
                  final phase = (_c.value - i * 0.15) % 1.0;
                  final lift = phase < 0.3
                      ? phase / 0.3
                      : phase < 0.6
                      ? 1 - (phase - 0.3) / 0.3
                      : 0.0;
                  return Transform.translate(
                    offset: Offset(0, -4 * lift),
                    child: Opacity(
                      opacity: 0.45 + 0.55 * lift,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: FFColors.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Public wrapper for deep links / debug harness (same call screen).
class FFCallPage extends StatelessWidget {
  const FFCallPage({
    super.key,
    required this.store,
    required this.chat,
    required this.callType,
    required this.peerName,
  });
  final FFStore store;
  final Map<String, dynamic> chat;
  final String callType;
  final String peerName;
  @override
  Widget build(BuildContext context) => _CallPage(
    store: store,
    chat: chat,
    callType: callType,
    peerName: peerName,
  );
}
