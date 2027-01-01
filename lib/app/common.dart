import 'dart:io';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/store.dart';

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String todayKey() => dateKey(DateTime.now());
DateTime parseKey(String key) {
  // Accept both date keys (2027-01-01) and full ISO timestamps
  // (2027-01-01T11:34:37.500737, e.g. appliedAt / savedAt).
  final p = key.trim().substring(0, key.trim().length.clamp(0, 10)).split('-');
  return DateTime(
    int.tryParse(p.isNotEmpty ? p[0] : '') ?? 1970,
    int.tryParse(p.length > 1 ? p[1] : '') ?? 1,
    int.tryParse(p.length > 2 ? p[2] : '') ?? 1,
  );
}

const monthsShort = [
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
const monthsLong = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const daysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
String fmtDate(String key) {
  final trimmed = key.trim();
  if (trimmed.length < 10) return key;
  final d = parseKey(trimmed);
  return '${daysShort[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]}';
}

/// Indian grouping: 1,20,000
String inr(num v) {
  final s = v.round().toString();
  if (s.length <= 3) return '₹$s';
  final tail = s.substring(s.length - 3);
  var head = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (head.length > 2) {
    parts.insert(0, head.substring(head.length - 2));
    head = head.substring(0, head.length - 2);
  }
  if (head.isNotEmpty) parts.insert(0, head);
  return '₹${parts.join(',')},$tail';
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? fallback;
}

List<Map<String, dynamic>> mapList(dynamic v) {
  if (v is List) {
    return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }
  return <Map<String, dynamic>>[];
}

/// Prototype motion curve: cubic-bezier(0.22, 1, 0.36, 1) (theme.css).
const ffMotionCurve = Cubic(0.22, 1, 0.36, 1);

bool ffReduceMotion(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Prototype entrance (ff-page / ff-rise-in / ff-sheet-in / ff-toast-in):
/// fade + rise over [duration] after [delay]; instant when the platform
/// asks for reduced motion. Transform/opacity only.
class FFEntrance extends StatefulWidget {
  const FFEntrance({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 280),
    this.delay = Duration.zero,
    this.rise = 8,
    this.fromOpacity = 0,
    this.fromScale = 1,
  });
  final Widget child;
  final Duration duration;
  final Duration delay;
  final double rise;
  final double fromOpacity;
  final double fromScale;
  @override
  State<FFEntrance> createState() => _FFEntranceState();
}

class _FFEntranceState extends State<FFEntrance>
    with AutomaticKeepAliveClientMixin {
  bool _done = false;

  // Once a block has entered, keep it alive in lazy lists so
  // scrolling away and back neither replays the entrance nor drops
  // the block's own state. Blocks never scrolled to stay unbuilt.
  @override
  bool get wantKeepAlive => _done;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_done && ffReduceMotion(context)) {
      _done = true;
      updateKeepAlive();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (ffReduceMotion(context)) return widget.child;
    final total = widget.delay + widget.duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Curves.linear,
      onEnd: () {
        if (!_done && mounted) {
          _done = true;
          updateKeepAlive();
        }
      },
      builder: (context, t, child) {
        final elapsed = total.inMicroseconds * t;
        final raw = widget.duration.inMicroseconds == 0
            ? 1.0
            : ((elapsed - widget.delay.inMicroseconds) /
                      widget.duration.inMicroseconds)
                  .clamp(0.0, 1.0);
        final e = ffMotionCurve.transform(raw.toDouble());
        return Opacity(
          opacity: widget.fromOpacity + (1 - widget.fromOpacity) * e,
          child: Transform.translate(
            offset: Offset(0, widget.rise * (1 - e)),
            child: Transform.scale(
              scale: widget.fromScale + (1 - widget.fromScale) * e,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Prototype page route: ff-page-in 240ms fade + 10px rise (chat and
/// other in-app page pushes; fixed overlays keep their own entrance).
PageRoute<T> ffPageRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 240),
  reverseTransitionDuration: const Duration(milliseconds: 240),
  pageBuilder: (context, animation, secondary) => builder(context),
  transitionsBuilder: (context, animation, secondary, child) {
    if (ffReduceMotion(context)) return child;
    final e = ffMotionCurve.transform(animation.value.clamp(0.0, 1.0));
    return Opacity(
      opacity: e,
      child: Transform.translate(offset: Offset(0, 10 * (1 - e)), child: child),
    );
  },
);

/// Prototype Card: flat ff-card, rounded-[20px], border, p-3.5.
class FFCard extends StatefulWidget {
  const FFCard({
    super.key,
    required this.child,
    this.onTap,
    this.highlight = false,
    this.flat = false,
    this.padding = const EdgeInsets.all(FFDesign.cardPadding),
    this.radius = FFDesign.cardRadius,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool highlight;
  final bool flat; // trainer ff-flat: plain surface, no gradient
  final EdgeInsets padding;
  final double radius;
  @override
  State<FFCard> createState() => _FFCardState();
}

class _FFCardState extends State<FFCard> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) {
    final highlight = widget.highlight;
    final radius = widget.radius;
    final card = Container(
      width: double.infinity,
      padding: widget.padding,
      decoration: BoxDecoration(
        color: highlight ? FFColors.accentSoft : FFColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: highlight
              ? FFColors.accent.withValues(alpha: 0.35)
              : FFColors.border,
        ),
      ),
      child: widget.child,
    );
    if (widget.onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        borderRadius: BorderRadius.circular(radius),
        splashColor: Colors.transparent,
        highlightColor: FFColors.text.withValues(alpha: 0.04),
        child: AnimatedScale(
          scale: _pressed ? 0.99 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: card,
        ),
      ),
    );
  }
}

/// ff-eyebrow: textCaption, w800, ls .14em, uppercase, accent2.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: FFDesign.textCaption,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.32,
      height: 1.3,
      color: FFColors.muted,
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.filled = false, this.soft = false});
  final String text;
  final bool filled;
  final bool soft;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: filled
          ? FFColors.accent
          : soft
          ? FFColors.accentSoft2
          : FFColors.surface2,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: null,
    ),
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        fontSize: FFDesign.textCaption,
        height: 1.3,
        fontWeight: FontWeight.w800,
        color: filled
            ? FFColors.onAccent
            : soft
            ? FFColors.accent2
            : FFColors.muted,
      ),
    ),
  );
}

/// StatusPill from prototype.
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key});
  final String status;
  @override
  Widget build(BuildContext context) {
    const good = {
      'confirmed',
      'completed',
      'approved',
      'active',
      'paid',
      'resolved',
    };
    const bad = {
      'rejected',
      'cancelled',
      'no_show',
      'refunded',
      'suspended',
      'disputed',
    };
    final isGood = good.contains(status);
    final isBad = bad.contains(status);
    final fg = isGood
        ? FFColors.accent2
        : isBad
        ? FFColors.danger
        : const Color(0xFFFEF08A);
    final bg = isGood
        ? FFColors.accentSoft2
        : isBad
        ? FFColors.dangerBg
        : const Color(0xFF2A2A12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: FFDesign.spaceSm),
          Text(
            const {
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
                  'active': 'Active',
                  'approved': 'Approved',
                  'paid': 'Paid',
                  'resolved': 'Resolved',
                  'suspended': 'Suspended',
                }[status] ??
                status.replaceAll('_', ' '),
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
}

/// Prototype Bar: h-2.5, track #223028, accent->accent2 gradient.
class FFBar extends StatelessWidget {
  const FFBar(this.pct, {super.key});
  final double pct;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    child: Container(
      height: 10,
      color: FFColors.barTrack,
      alignment: Alignment.centerLeft,
      // Prototype Bar eases to its value (700ms) instead of jumping.
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (pct / 100).clamp(0, 1).toDouble()),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOut,
        builder: (context, value, _) => FractionallySizedBox(
          widthFactor: value,
          child: Container(color: FFColors.accent),
        ),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: FFDesign.textBody,
              height: 1.3,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
            ),
          ),
        ),
        if (action != null) action!,
      ],
    ),
  );
}

/// Prototype Empty: Card px-4 py-4 text-center, 44px accent-soft2
/// circle + Sparkles 20 (ff-empty-icon breathe), title 15px extrabold,
/// sub mt-1.5 max-42ch 13.5px dim line-clamp-2, action mt-3.
class EmptyState extends StatefulWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  @override
  State<EmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<EmptyState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ffReduceMotion(context)) {
      _breathe.stop();
      _breathe.value = 0;
    } else if (!_breathe.isAnimating) {
      _breathe.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breathe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FFCard(
    padding: const EdgeInsets.all(FFDesign.cardPadding),
    child: Column(
      children: [
        ScaleTransition(
          scale: Tween<double>(
            begin: 1,
            end: 1.06,
          ).animate(CurvedAnimation(parent: _breathe, curve: Curves.easeInOut)),
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: FFColors.accentSoft2,
              shape: BoxShape.circle,
            ),
            child: Icon(widget.icon, size: FFDesign.iconMd, color: FFColors.accent),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: FFDesign.textBody,
            height: 1.25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.375,
          ),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 42 * 7.5),
          child: Text(
            widget.body,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textBody,
              height: 1.375,
            ),
          ),
        ),
        if (widget.action != null) ...[
          const SizedBox(height: FFDesign.spaceMd),
          widget.action!,
        ],
      ],
    ),
  );
}

/// PersonAvatar fallback: accent-soft2 circle, first letter, accent, w900.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 48});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: FFColors.accentSoft2,
        shape: BoxShape.circle,
      ),
      child: Text(
        letter,
        style: TextStyle(
          color: FFColors.accent,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.38,
        ),
      ),
    );
  }
}

/// CoverPhoto fallback: gym image 55% + black gradient.
class CoverPhoto extends StatelessWidget {
  const CoverPhoto({super.key, this.height = 128});
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Container(color: FFColors.well),
        Opacity(
          opacity: 0.55,
          child: Image.asset('assets/brand/gym.jpg', fit: BoxFit.cover),
        ),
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

/// Header actions (prototype 2026-12-31): chat + notifications only,
/// at most two headerActionSize (40) circles, iconMd, lime unread badge.
/// from the Home avatar (trainer: Profile tab) — no third header icon.
class TopActions extends StatelessWidget {
  const TopActions({
    super.key,
    required this.store,
    required this.onChat,
    this.onAccount,
    this.chatBadge = 0,
    this.notifBadge = 0,
    this.chat = true,
  });
  final FFStore store;
  final VoidCallback onChat;
  // Kept for call-site compatibility; account is not a header action.
  final VoidCallback? onAccount;
  final int chatBadge;
  final int notifBadge;
  final bool chat;

  Widget _btn(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
    int badge,
  ) => Stack(
    clipBehavior: Clip.none,
    children: [
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: FFDesign.headerActionSize,
          height: FFDesign.headerActionSize,
          decoration: BoxDecoration(
            color: FFColors.surface,
            shape: BoxShape.circle,
            border: Border.all(color: FFColors.border),
          ),
          child: Icon(
            icon,
            size: FFDesign.iconMd,
            color: FFColors.text,
            semanticLabel: label,
          ),
        ),
      ),
      if (badge > 0)
        Positioned(
          right: -4,
          top: -4,
          child: FFEntrance(
            duration: const Duration(milliseconds: 260),
            rise: 0,
            fromScale: 0.8,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18),
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: FFColors.accent,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$badge',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  color: FFColors.onAccent,
                ),
              ),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (chat) ...[
        _btn(
          context,
          LucideIcons.messageCircle,
          chatBadge > 0 ? 'Chat, $chatBadge unread' : 'Chat',
          onChat,
          chatBadge,
        ),
        const SizedBox(width: FFDesign.spaceSm),
      ],
      _btn(
        context,
        LucideIcons.bell,
        notifBadge > 0 ? 'Notifications, $notifBadge unread' : 'Notifications',
        () => showNotificationsSheet(context, store),
        notifBadge,
      ),
    ],
  );
}

/// Signed-in header (prototype TopHeader): title only on the left
/// (20px w800, one line), at most two actions on the right. No
/// subtitle, eyebrow, pills or branding in the header itself.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    required this.store,
    required this.onChat,
    this.onAccount,
    this.eyebrow,
  });
  final String title;
  // Kept for call-site compatibility; not rendered in the header.
  final String? subtitle;
  final String? eyebrow;
  final FFStore store;
  final VoidCallback onChat;
  final VoidCallback? onAccount;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: FFDesign.headerActionSize,
    child: Row(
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
        const SizedBox(width: FFDesign.spaceMd),
        TopActions(store: store, onChat: onChat, onAccount: onAccount),
      ],
    ),
  );
}

/// Prototype NOTIF_CATEGORY_LABEL (singular) + notifCategoryOf.
const ffNotifCategoryLabel = <String, String>{
  'plans': 'Plans',
  'bookings': 'Booking',
  'payments': 'Payment',
  'messages': 'Message',
  'calls': 'Call',
  'reminders': 'Reminder',
  'expiry': 'Package',
  'general': 'Update',
};

String ffNotifCategoryOf(Map<String, dynamic> n) {
  final stored = '${n['category'] ?? n['kind'] ?? ''}';
  if (ffNotifCategoryLabel.containsKey(stored)) return stored;
  final t = '${n['title'] ?? ''}'.toLowerCase();
  if (RegExp(r'incoming (video|voice) call|call (declined|ended|missed)')
      .hasMatch(t)) {
    return 'calls';
  }
  if (RegExp(r'message|enquiry').hasMatch(t)) return 'messages';
  if (RegExp(r'payment|refund|receipt|enrolled|purchased').hasMatch(t)) {
    return 'payments';
  }
  if (t.contains('expir')) return 'expiry';
  if (RegExp(
    r'diet plan|workout plan|plan assigned|plan updated|plan deactivated|plan reactivated',
  ).hasMatch(t)) {
    return 'plans';
  }
  if (RegExp(r'booking|session|check-in|scheduled').hasMatch(t)) {
    return 'bookings';
  }
  if (RegExp(r'reminder|pending|today|tomorrow|still').hasMatch(t)) {
    return 'reminders';
  }
  return 'general';
}

IconData ffNotifCategoryIcon(String category) => switch (category) {
  'plans' => LucideIcons.dumbbell,
  'bookings' => LucideIcons.calendarCheck,
  'payments' => LucideIcons.wallet,
  'messages' => LucideIcons.messageCircle,
  'calls' => LucideIcons.phone,
  'expiry' => LucideIcons.calendarDays,
  _ => LucideIcons.bell,
};

String ffStripEmojiText(String t) => t
    .replaceAll(
      RegExp(
        r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]',
        unicode: true,
      ),
      '',
    )
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

/// Prototype NotificationsSheet list: deduped (same title+body+day,
/// latest wins), newest first, max 30, "N unread / All caught up" +
/// Mark all read only when unread, category label · date/time.
class FFNotificationsList extends StatelessWidget {
  const FFNotificationsList({
    super.key,
    required this.store,
    required this.items,
    this.onOpen,
  });
  final FFStore store;
  final List<Map<String, dynamic>> items;
  final void Function(Map<String, dynamic> n)? onOpen;
  @override
  Widget build(BuildContext context) {
    final seen = <String>{};
    final mine = <Map<String, dynamic>>[];
    for (final n in items) {
      final key =
          "${n['title']}|${n['body']}|${'${n['at'] ?? ''}'.substring(0, '${n['at'] ?? ''}'.length < 10 ? '${n['at'] ?? ''}'.length : 10)}";
      if (seen.add(key)) mine.add(n);
    }
    final unread = mine.where((n) => n['read'] != true).length;
    if (mine.isEmpty) {
      return const Text(
        'All quiet here. Updates will appear here.',
        style: TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody, height: 1.375),
      );
    }
    String when(Map<String, dynamic> n) {
      final d = DateTime.tryParse('${n['at'] ?? n['ts'] ?? ''}');
      if (d == null) return '';
      final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
      final min = d.minute.toString().padLeft(2, '0');
      return '${d.day} ${monthsShort[d.month - 1]}, $h:$min ${d.hour >= 12 ? 'pm' : 'am'}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                unread > 0 ? '$unread unread' : 'All caught up',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (unread > 0)
              GestureDetector(
                onTap: () {
                  for (final n in items) {
                    n['read'] = true;
                  }
                  store.save();
                },
                child: const Text(
                  'Mark all read',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                    color: FFColors.accent,
                    height: 1.25,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        for (final n in mine.take(30)) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              n['read'] = true;
              store.save();
              if (onOpen != null) {
                Navigator.of(context).maybePop();
                onOpen!(n);
              }
            },
            child: Container(
              padding: const EdgeInsets.all(FFDesign.cardPadding),
              decoration: BoxDecoration(
                color: n['read'] == true
                    ? FFColors.surface
                    : FFColors.accentSoft,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                border: Border.all(
                  color: n['read'] == true
                      ? FFColors.border
                      : FFColors.accent.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: n['read'] == true
                          ? FFColors.surface2
                          : FFColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      ffNotifCategoryIcon(ffNotifCategoryOf(n)),
                      size: FFDesign.iconSm,
                      color: n['read'] == true
                          ? FFColors.muted
                          : FFColors.onAccent,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ffStripEmojiText('${n['title'] ?? ''}'),
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                            height: 1.375,
                          ),
                        ),
                        if ('${n['body'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              ffStripEmojiText('${n['body']}'),
                              style: const TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                                height: 1.375,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            '${ffNotifCategoryLabel[ffNotifCategoryOf(n)]} · ${when(n)}',
                            style: const TextStyle(
                              color: FFColors.muted,
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w600,
                              height: 1.375,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (n['read'] != true)
                    Container(
                      width: 10,
                      height: 10,
                      margin: const EdgeInsets.only(top: 8),
                      decoration: const BoxDecoration(
                        color: FFColors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
        ],
      ],
    );
  }
}

/// Real notifications (prototype NotificationsSheet): role-scoped list,
/// unread count, mark-all-read, tap marks read.
void showNotificationsSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'Notifications',
    child: AnimatedBuilder(
      animation: store,
      builder: (context, _) => FFNotificationsList(
        store: store,
        items: store
            .list('notifications')
            .where(
              (n) =>
                  n['toRole'] == (store.isTrainer ? 'trainer' : 'user') &&
                  (store.isTrainer ||
                      n['toClientPhone'] == null ||
                      n['toClientPhone'] == store.phone ||
                      n['toKey'] == store.phone),
            )
            .toList()
            .reversed
            .toList(),
      ),
    ),
  );
}

void showAccountSheet(BuildContext context, FFStore store) {
  final me = store.me;
  showFFSheet(
    context,
    title: 'Account',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Avatar(store.myName, size: 56),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    store.myName,
                    style: const TextStyle(
                      fontSize: FFDesign.textSection,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '+91 ${store.phone ?? ''} · ${store.isTrainer ? 'Trainer' : 'Client'}',
                    style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textBody),
                  ),
                ],
              ),
            ),
          ],
        ),
        if ((me?['goal'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: FFDesign.spaceXl),
          Pill('Goal: ${me!['goal']}', soft: true),
        ],
        const SizedBox(height: FFDesign.spaceXxl),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              store.signOut();
            },
            icon: const Icon(LucideIcons.logOut, size: FFDesign.iconMd),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Log out', maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Prototype Sheet: max-h-92dvh, max-w-560, rounded-t-[28px], border,
/// p-4, grab handle, 20px extrabold title, 44px circle close, ff-sheet-in
/// entrance (260ms, 26px rise from opacity .4) over a fading backdrop.
/// Dirty-discard guard (prototype): typed-but-unsaved form input never
/// closes silently on backdrop tap, system back, the X, or a long
/// handle/title drag — it asks "Discard unsaved changes?" first.
/// Search fields don't count; saving/cancelling from inside the sheet
/// (Navigator.pop) closes directly and never prompts, as in prototype.
Future<void> showFFSheet(
  BuildContext context, {
  required String title,
  required Widget child,
}) {
  // Opening a sheet clears a success/info toast so it can never cover
  // the sheet's actions; errors stay until read (prototype ff-sheet-open).
  if (_ffLastToastKind != null && _ffLastToastKind != FFToastKind.error) {
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    _ffLastToastKind = null;
  }
  final reduce = ffReduceMotion(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    backgroundColor: FFColors.sheet,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    constraints: const BoxConstraints(maxWidth: 560),
    sheetAnimationStyle: AnimationStyle(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
      reverseDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: ffMotionCurve,
      reverseCurve: Curves.easeOut,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
      side: BorderSide(color: FFColors.border),
    ),
    builder: (c) => _FFSheetBody(title: title, child: child),
  );
}

class _FFSheetBody extends StatefulWidget {
  const _FFSheetBody({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  State<_FFSheetBody> createState() => _FFSheetBodyState();
}

class _FFSheetBodyState extends State<_FFSheetBody> {
  bool _dirty = false;
  bool _confirmDiscard = false;
  double _dragY = 0;
  final _initialText = <TextEditingController, String>{};
  final _listened = <TextEditingController>{};
  final _excluded = <TextEditingController>{};

  @override
  void dispose() {
    for (final c in _listened) {
      c.removeListener(_onTextChanged);
    }
    super.dispose();
  }

  void _onTextChanged() {
    if (_dirty || !mounted) return;
    for (final e in _initialText.entries) {
      if (e.key.text != e.value) {
        setState(() => _dirty = true);
        return;
      }
    }
  }

  /// Snapshot every text field in this sheet (search fields excluded,
  /// as in prototype markDirty) and watch for typed changes. Fields in
  /// a nested sheet are a separate route, never this sheet's work.
  void _scanFields() {
    if (!mounted) return;
    void visit(Element el) {
      final w = el.widget;
      TextEditingController? controller;
      var isSearch = false;
      if (w is TextField) {
        controller = w.controller;
        final hint =
            '${w.decoration?.hintText ?? ''} '
            '${w.decoration?.labelText ?? ''}';
        isSearch = hint.toLowerCase().contains('search');
      } else if (w is EditableText) {
        controller = w.controller;
      }
      if (controller != null && isSearch) _excluded.add(controller);
      if (controller != null &&
          !isSearch &&
          !_excluded.contains(controller) &&
          !_listened.contains(controller)) {
        _listened.add(controller);
        _initialText[controller] = controller.text;
        controller.addListener(_onTextChanged);
      }
      el.visitChildElements(visit);
    }

    context.visitChildElements(visit);
  }

  void _requestClose() {
    if (_dirty) {
      setState(() => _confirmDiscard = true);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _scanFields());
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) setState(() => _confirmDiscard = true);
      },
      child: Padding(
        // Lift sheet above keyboard; content scrolls, focused field stays visible.
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  (MediaQuery.of(context).size.height -
                      MediaQuery.of(context).viewInsets.bottom) *
                  0.92,
            ),
            child: FFEntrance(
              duration: const Duration(milliseconds: 260),
              rise: 26,
              fromOpacity: 0.4,
              child: Transform.translate(
                offset: Offset(0, _dragY),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Handle + title row: drag down to close like a
                      // native sheet; short drag snaps back, long one
                      // closes (dirty forms still ask).
                      Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerMove: (e) {
                          if (e.delta.dy == 0) return;
                          setState(
                            () => _dragY = (_dragY + e.delta.dy).clamp(
                              0.0,
                              400.0,
                            ),
                          );
                        },
                        onPointerUp: (_) {
                          final shouldClose = _dragY > 90;
                          if (_dragY != 0) setState(() => _dragY = 0);
                          if (shouldClose) _requestClose();
                        },
                        onPointerCancel: (_) {
                          if (_dragY != 0) setState(() => _dragY = 0);
                        },
                        child: Column(
                          children: [
                            Center(
                              child: Container(
                                width: 44,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: FFColors.border,
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                ),
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceMd),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textSection,
                                      fontWeight: FontWeight.w800,
                                      height: 1.25,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: _requestClose,
                                  child: Container(
                                    width: FFDesign.minTapTarget,
                                    height: FFDesign.minTapTarget,
                                    decoration: BoxDecoration(
                                      color: FFColors.surface2,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: FFColors.border,
                                      ),
                                    ),
                                    child: Icon(
                                      LucideIcons.x,
                                      size: FFDesign.iconMd,
                                      color: FFColors.muted,
                                      semanticLabel: 'Close ${widget.title}',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceLg),
                      if (_confirmDiscard) ...[
                        FFEntrance(
                          duration: const Duration(milliseconds: 260),
                          rise: -6,
                          fromScale: 0.99,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.warningBg,
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              border: Border.all(
                                color: FFColors.warning
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Discard unsaved changes?',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: FFColors.warningPale,
                                    height: 1.25,
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceSm),
                                Text(
                                  'What you typed in this form has not been saved yet.',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    color: const Color(0xFFFEF3C7)
                                        .withValues(alpha: 0.8),
                                    height: 1.375,
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceLg),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton(
                                        onPressed: () => setState(
                                          () => _confirmDiscard = false,
                                        ),
                                        child: const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            'Keep editing',
                                            maxLines: 1,
                                            softWrap: false,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: FFDesign.spaceSm),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () => Navigator.pop(context),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: FFColors.danger,
                                          backgroundColor: FFColors.dangerBg
                                              .withValues(alpha: 0.4),
                                          side: const BorderSide(
                                            color: FFColors.dangerBorder,
                                          ),
                                        ),
                                        child: const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            'Discard',
                                            maxLines: 1,
                                            softWrap: false,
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
                        const SizedBox(height: FFDesign.spaceLg),
                      ],
                      // FormField changes (dropdowns etc.) count as
                      // unsaved work too; immediate-save toggles are
                      // not FormFields and never mark the sheet dirty.
                      Listener(
                        // Conditional fields appearing after a tap get
                        // scanned (and snapshotted) before typing.
                        onPointerDown: (_) => WidgetsBinding.instance
                            .addPostFrameCallback((_) => _scanFields()),
                        child: Form(
                          onChanged: () {
                            if (!_dirty && mounted) {
                              setState(() => _dirty = true);
                            }
                          },
                          child: widget.child,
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

/// Field: textBody extrabold sentence-case dim label, spaceSm above
/// input (fieldHeight 52, fieldRadius 16, px-14 py-3, textBody semibold).
class FFField extends StatelessWidget {
  const FFField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
    this.onChanged,
    this.maxLines = 1,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: FFDesign.textBody,
          fontWeight: FontWeight.w800,
          height: 1.375,
          color: FFColors.muted,
        ),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      TextField(
        textAlign: TextAlign.left,
        textAlignVertical: maxLines > 1
            ? TextAlignVertical.top
            : TextAlignVertical.center,
        controller: controller,
        keyboardType: keyboardType,
        onChanged: onChanged,
        maxLines: maxLines,
        style: const TextStyle(
          fontSize: FFDesign.textBody,
          fontWeight: FontWeight.w600,
          height: 1.5,
          color: FFColors.text,
        ),
        textInputAction: maxLines > 1
            ? TextInputAction.newline
            : TextInputAction.done,
        scrollPadding: const EdgeInsets.only(bottom: 120),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
            color: FFColors.placeholder,
            fontSize: FFDesign.textBody,
            fontWeight: FontWeight.w500,
            height: 1.5,
          ),
          constraints: BoxConstraints(
            minHeight: maxLines > 1 ? 72 : FFDesign.fieldHeight,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
        ),
      ),
    ],
  );
}

/// Exact prototype DateStrip: card p-3, month header, Jump to today,
/// week chevrons, 7-day strip, lime selected circle, today ring, dots.
class DateStrip extends StatefulWidget {
  const DateStrip({
    super.key,
    required this.selected,
    required this.onSelect,
    this.marked = const {},
    this.label = 'Date',
    this.allowFuture = true,
    this.compact = false,
  });
  final String selected;
  final ValueChanged<String> onSelect;
  final Set<String> marked;
  final String label;
  final bool allowFuture;

  /// Diet's clean compact style: one slim row of day pills, no tall card.
  final bool compact;
  @override
  State<DateStrip> createState() => _DateStripState();
}

class _DateStripState extends State<DateStrip> {
  late DateTime _start;
  @override
  void initState() {
    super.initState();
    _start = parseKey(widget.selected).subtract(const Duration(days: 2));
  }

  @override
  void didUpdateWidget(DateStrip old) {
    super.didUpdateWidget(old);
    final sel = parseKey(widget.selected);
    if (sel.isBefore(_start) ||
        sel.isAfter(_start.add(const Duration(days: 6)))) {
      _start = sel.subtract(const Duration(days: 2));
    }
  }

  Widget _weekBtn(IconData icon, String label, VoidCallback? onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.3 : 1,
          child: Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: FFColors.well,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: FFDesign.iconSm,
              color: FFColors.muted,
              semanticLabel: label,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final sel = parseKey(widget.selected);
    final isToday = widget.selected == todayKey();
    final nextDisabled =
        !widget.allowFuture &&
        !_start.add(const Duration(days: 6)).isBefore(todayDate);
    if (widget.compact) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: FFColors.surface,
          borderRadius: BorderRadius.circular(FFDesign.cardRadius),
          border: Border.all(color: FFColors.border),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            isToday
                                ? 'Today'
                                : '${daysShort[sel.weekday - 1]}, ${sel.day} ${monthsShort[sel.month - 1]}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Flexible(
                          child: Text(
                            '${monthsLong[sel.month - 1]} ${sel.year}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                  if (!isToday)
                    GestureDetector(
                      onTap: () {
                        widget.onSelect(todayKey());
                        setState(
                          () => _start = todayDate.subtract(
                            const Duration(days: 2),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.accentSoft,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: const Text(
                          'Today',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent2,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: FFDesign.spaceSm),
                  _weekBtn(
                    LucideIcons.chevronLeft,
                    'Previous week — ${widget.label}',
                    () => setState(
                      () => _start = _start.subtract(const Duration(days: 7)),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  _weekBtn(
                    LucideIcons.chevronRight,
                    'Next week — ${widget.label}',
                    nextDisabled
                        ? null
                        : () => setState(
                            () => _start = _start.add(const Duration(days: 7)),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: List.generate(7, (i) {
                final d = _start.add(Duration(days: i));
                final key = dateKey(d);
                final selected = key == widget.selected;
                final isDayToday = key == todayKey();
                final disabled = d.isAfter(todayDate) && !widget.allowFuture;
                final marked = widget.marked.contains(key);
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                    child: GestureDetector(
                      onTap: disabled ? null : () => widget.onSelect(key),
                      child: Opacity(
                        opacity: disabled ? 0.35 : 1,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: selected ? FFColors.accent : FFColors.well,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            border: !selected && isDayToday
                                ? Border.all(
                                    color: FFColors.accent.withValues(
                                      alpha: 0.7,
                                    ),
                                  )
                                : null,
                          ),
                          child: Column(
                            children: [
                              Text(
                                daysShort[d.weekday - 1].toUpperCase(),
                                style: TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  letterSpacing: 0.4,
                                  color: selected
                                      ? FFColors.onAccent
                                      : FFColors.muted,
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceXs),
                              Text(
                                '${d.day}',
                                style: TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                  color: selected
                                      ? FFColors.onAccent
                                      : FFColors.text,
                                ),
                              ),
                              const SizedBox(height: FFDesign.spaceXs),
                              Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: marked
                                      ? (selected
                                            ? FFColors.onAccent
                                            : FFColors.accent)
                                      : Colors.transparent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      );
    }
    return FFCard(
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.calendarDays,
                  size: FFDesign.iconSm,
                  color: FFColors.accent,
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    '${monthsLong[sel.month - 1]} ${sel.year}'
                    '${isToday ? ' · Today' : ' · ${daysShort[sel.weekday - 1]}, ${sel.day} ${monthsShort[sel.month - 1]}'}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (!isToday)
                  GestureDetector(
                    onTap: () {
                      widget.onSelect(todayKey());
                      setState(
                        () => _start = todayDate.subtract(
                          const Duration(days: 2),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.accentSoft,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: const Text(
                        'Jump to today',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week — ${widget.label}',
                onPressed: () => setState(
                  () => _start = _start.subtract(const Duration(days: 7)),
                ),
                icon: const Icon(
                  LucideIcons.chevronLeft,
                  size: FFDesign.iconMd,
                  color: FFColors.muted,
                ),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
              Expanded(
                child: Row(
                  children: List.generate(7, (i) {
                    final d = _start.add(Duration(days: i));
                    final key = dateKey(d);
                    final selected = key == widget.selected;
                    final isDayToday = key == todayKey();
                    final future = d.isAfter(todayDate);
                    final disabled = future && !widget.allowFuture;
                    final marked = widget.marked.contains(key);
                    return Expanded(
                      child: GestureDetector(
                        onTap: disabled ? null : () => widget.onSelect(key),
                        child: Opacity(
                          opacity: disabled ? 0.35 : 1,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              children: [
                                Text(
                                  daysShort[d.weekday - 1].toUpperCase(),
                                  style: TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: selected
                                        ? FFColors.accent
                                        : FFColors.muted,
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceSm),
                                Container(
                                  width: 36,
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? FFColors.accent
                                        : Colors.transparent,
                                    shape: BoxShape.circle,
                                    border: !selected && isDayToday
                                        ? Border.all(
                                            color: FFColors.accent.withValues(
                                              alpha: 0.7,
                                            ),
                                          )
                                        : null,
                                  ),
                                  child: Text(
                                    '${d.day}',
                                    style: TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w800,
                                      color: selected
                                          ? FFColors.onAccent
                                          : isDayToday
                                          ? FFColors.accent2
                                          : FFColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceSm),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: marked
                                        ? FFColors.accent
                                        : isDayToday
                                        ? FFColors.accent.withValues(alpha: 0.5)
                                        : Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              IconButton(
                tooltip: 'Next week — ${widget.label}',
                onPressed: nextDisabled
                    ? null
                    : () => setState(
                        () => _start = _start.add(const Duration(days: 7)),
                      ),
                icon: const Icon(
                  LucideIcons.chevronRight,
                  size: FFDesign.iconMd,
                  color: FFColors.muted,
                ),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bottom nav, exact prototype (App.tsx nav[aria-label=Main] +
/// .ff-bottomnav): wrapper px-20 mb-12 max-w-520, bar radius-20
/// padding-6 well@0.95 blur-18 border, tab min-h-56 radius-20
/// py-8 gap-4, icon 23, label 11 bold leading-none, active
/// accent-soft2 pill + accent2. SafeArea bottom = prototype
/// pb-safe; the 12 below is its mb-3. (CSS border adds 1px outside
/// the padding; Flutter paints it inside, so bar height is
/// 56 + 6*2 = 68, 2px under the CSS auto height — deliberate, the
/// build-13 complaint was that the nav looked too big.)
class FFBottomNav extends StatelessWidget {
  const FFBottomNav({
    super.key,
    required this.index,
    required this.onSelect,
    required this.items,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final List<({IconData icon, String label})> items;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: FFDesign.navMaxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FFDesign.navRadius),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                padding: const EdgeInsets.all(FFDesign.navPadding),
                decoration: BoxDecoration(
                  color: FFColors.well.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(FFDesign.navRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: Row(
                  children: List.generate(items.length, (i) {
                    final active = i == index;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => onSelect(i),
                        child: AnimatedContainer(
                          // Prototype tab is justify-center; content
                          // (23+4+11) + py-8 = 54 < min-h-56.
                          alignment: Alignment.center,
                          duration: const Duration(milliseconds: 200),
                          constraints: const BoxConstraints(
                            minHeight: FFDesign.navTabMinHeight,
                          ),
                          curve: Curves.easeOut,
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 0,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? FFColors.accentSoft2
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              FFDesign.navRadius,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Prototype icon is 23 in both states
                              // (active only thickens stroke 2 -> 2.5,
                              // which font icons cannot do); no scale.
                              Icon(
                                items[i].icon,
                                size: FFDesign.iconLg,
                                color: active
                                    ? FFColors.accent2
                                    : FFColors.muted,
                              ),
                              const SizedBox(height: FFDesign.spaceXs),
                              Text(
                                items[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: FFDesign.navLabelSize,
                                  height: 1,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// TStrip: one flat strip of numbers with dividers.
class TStrip extends StatelessWidget {
  const TStrip(this.items, {super.key, this.starIndex});
  final List<({String value, String label})> items;
  final int? starIndex;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 16),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    child: Row(
      children: List.generate(items.length, (i) {
        return Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: i > 0
                ? const BoxDecoration(
                    border: Border(left: BorderSide(color: FFColors.border)),
                  )
                : null,
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (starIndex == i) ...[
                      const Icon(
                        LucideIcons.star,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceXs),
                    ],
                    Text(
                      items[i].value,
                      style: const TextStyle(
                        fontSize: FFDesign.textSection,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  items[i].label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ),
  );
}

/// TSeg: pill segmented control.
class TSeg extends StatelessWidget {
  const TSeg({
    super.key,
    required this.options,
    required this.value,
    required this.onChange,
  });
  final List<({String id, String label})> options;
  final String value;
  final ValueChanged<String> onChange;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: FFColors.well,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: Border.all(color: FFColors.border),
    ),
    child: Row(
      children: options.map((o) {
        final active = o.id == value;
        return Expanded(
          child: GestureDetector(
            onTap: () => onChange(o.id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? FFColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  o.label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                    color: active ? FFColors.onAccent : FFColors.muted,
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    ),
  );
}

/// Progress ring (calorie / adherence), ff-ring easing approximated.
class FFRing extends StatelessWidget {
  const FFRing({
    super.key,
    required this.pct,
    required this.child,
    this.size = 132,
    this.stroke = 12,
    this.color,
  });
  final double pct;
  final Widget child;
  final double size;
  final double stroke;
  final Color? color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(
          size: Size(size, size),
          painter: _RingPainter(pct.clamp(0, 1).toDouble(), stroke, color),
        ),
        child,
      ],
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.pct, this.stroke, [this.color]);
  final double pct;
  final double stroke;
  final Color? color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect =
        Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);
    final track = Paint()
      ..color = FFColors.barTrack
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final arc = Paint()
      ..color = color ?? FFColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * pct, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.pct != pct || old.stroke != stroke || old.color != color;
}

/// Page scaffold: FFBackground + px-5, max-w-[560px], pb-124 for the
/// floating nav, ff-page entrance (240ms fade + 10px rise) with the
/// prototype stagger: top-level blocks rise 8px over 280ms at
/// 0/25/50/75/90ms delays. Reduced motion shows content instantly.
class FFPage extends StatelessWidget {
  const FFPage({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) => FFBackground(
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth >= 900 ? 720 : 560,
              maxHeight: constraints.maxHeight,
            ),
            child: FFEntrance(
              duration: const Duration(milliseconds: 240),
              rise: 10,
              // Builder form: off-screen blocks (and their entrance
              // animations) are not built until scrolled near, instead
              // of every block being mounted up front. Same padding,
              // order and per-block entrance as before.
              child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                cacheExtent: 600,
                padding:
                    padding ??
                    EdgeInsets.fromLTRB(
                      constraints.maxWidth < 360 ? 16 : 20,
                      12,
                      constraints.maxWidth < 360 ? 16 : 20,
                      124,
                    ),
                itemCount: children.length,
                itemBuilder: (context, i) => FFEntrance(
                  duration: const Duration(milliseconds: 280),
                  delay: Duration(
                    milliseconds: switch (i) {
                      0 => 0,
                      1 => 25,
                      2 => 50,
                      3 => 75,
                      _ => 90,
                    },
                  ),
                  rise: 8,
                  child: children[i],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// [FFPage] variant for pages whose body is one long list (clients,
/// coaches, ...): [header] blocks keep the exact FFPage padding and
/// staggered entrance, while [slivers] (e.g. a SliverList.builder) build
/// only the rows near the viewport instead of every row up front.
/// Callers give their slivers the same 20px horizontal padding FFPage
/// applies to header blocks; the 124px bottom clearance for the
/// floating nav is added here, exactly as in FFPage.
class FFPageSlivers extends StatelessWidget {
  const FFPageSlivers({
    super.key,
    required this.header,
    required this.slivers,
    this.cacheExtent = 600,
  });
  final List<Widget> header;
  final List<Widget> slivers;
  final double cacheExtent;
  @override
  Widget build(BuildContext context) => FFBackground(
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: LayoutBuilder(
        builder: (context, constraints) => Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth >= 900 ? 720 : 560,
              maxHeight: constraints.maxHeight,
            ),
            child: FFEntrance(
              duration: const Duration(milliseconds: 240),
              rise: 10,
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                cacheExtent: cacheExtent,
                slivers: [
                  for (var i = 0; i < header.length; i++)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        constraints.maxWidth < 360 ? 16 : 20,
                        i == 0 ? 12 : 0,
                        constraints.maxWidth < 360 ? 16 : 20,
                        0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: FFEntrance(
                          duration: const Duration(milliseconds: 280),
                          delay: Duration(
                            milliseconds: switch (i) {
                              0 => 0,
                              1 => 25,
                              2 => 50,
                              3 => 75,
                              _ => 90,
                            },
                          ),
                          rise: 8,
                          child: header[i],
                        ),
                      ),
                    ),
                  ...slivers,
                  const SliverToBoxAdapter(child: SizedBox(height: 124)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Prototype notice kinds: success (lime check), info (amber), error
/// (red warning, stays 12s; others 4s). Every notice is dismissible
/// and arrives with ff-toast-in (300ms, -12px, scale .98).
enum FFToastKind { success, info, error }

FFToastKind? _ffLastToastKind;

void toast(
  BuildContext context,
  String message, {
  FFToastKind kind = FFToastKind.success,
}) {
  if (message.isEmpty) return;
  _ffLastToastKind = kind;
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final (border, bg, fg, icon, iconColor) = switch (kind) {
    FFToastKind.error => (
      const Color(0xFF991B1B),
      const Color(0xFF2A0D0D).withValues(alpha: 0.97),
      const Color(0xFFFEE2E2),
      LucideIcons.triangleAlert,
      FFColors.danger,
    ),
    FFToastKind.info => (
      FFColors.warning.withValues(alpha: 0.5),
      FFColors.warningBg.withValues(alpha: 0.97),
      const Color(0xFFFEF3C7),
      LucideIcons.info,
      FFColors.warningSoft,
    ),
    FFToastKind.success => (
      FFColors.accent.withValues(alpha: 0.5),
      FFColors.accentSoft.withValues(alpha: 0.97),
      FFColors.text,
      LucideIcons.circleCheck,
      FFColors.accent,
    ),
  };
  final width = math.min(520.0, MediaQuery.sizeOf(context).width - 40);
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      width: width > 0 ? width : null,
      margin: width > 0 ? null : const EdgeInsets.fromLTRB(20, 0, 20, 24),
      padding: EdgeInsets.zero,
      elevation: 0,
      backgroundColor: Colors.transparent,
      duration: Duration(seconds: kind == FFToastKind.error ? 12 : 4),
      content: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: FFEntrance(
          duration: const Duration(milliseconds: 300),
          rise: -12,
          fromScale: 0.98,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: border),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 32,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Icon(icon, size: FFDesign.iconMd, color: iconColor),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      color: fg,
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w600,
                      height: 1.375,
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                GestureDetector(
                  onTap: () {
                    _ffLastToastKind = null;
                    messenger.hideCurrentSnackBar();
                  },
                  child: Container(
                    width: 44,
                    height: 28,
                    alignment: Alignment.center,
                    child: const Icon(
                      LucideIcons.x,
                      size: FFDesign.iconSm,
                      color: FFColors.muted,
                      semanticLabel: 'Dismiss message',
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

/// Profile/cover crop (prototype PhotoCropSheet): drag to position,
/// pinch or slider to zoom (1-3x), Rotate 90° steps, Reset restores
/// the centred fit; only the framed area is saved. Profile crops
/// square (shown round), cover wide. Returns the cropped file path,
/// the original path for "Use photo as-is", or null if cancelled.
Future<String?> showFFPhotoCrop(
  BuildContext context, {
  required String path,
  required double aspect,
  required String title,
}) async {
  String? result;
  final label = title.toLowerCase().contains('cover')
      ? 'cover photo'
      : title.toLowerCase().contains('progress')
      ? 'progress photo'
      : 'profile picture';
  await showFFSheet(
    context,
    title: 'Crop $label',
    child: _FFCropBody(
      path: path,
      aspect: aspect,
      label: label,
      onDone: (v) => result = v,
    ),
  );
  return result;
}

class _FFCropBody extends StatefulWidget {
  const _FFCropBody({
    required this.path,
    required this.aspect,
    required this.label,
    required this.onDone,
  });
  final String path;
  final double aspect;
  final String label;
  final ValueChanged<String?> onDone;
  @override
  State<_FFCropBody> createState() => _FFCropBodyState();
}

class _FFCropBodyState extends State<_FFCropBody> {
  double _zoom = 1;
  Offset _offset = Offset.zero;
  int _rotation = 0;
  bool _busy = false;
  bool _loadError = false;
  String _applyError = '';
  Size? _natural;
  double _frameW = 0;
  double _scaleStartZoom = 1;
  Offset _scaleStartOffset = Offset.zero;
  Offset _scaleStartFocal = Offset.zero;
  final _focus = FocusNode();

  bool get _isProfile => widget.label == 'profile picture';
  double get _frameH => _frameW / widget.aspect;

  @override
  void initState() {
    super.initState();
    _loadNatural();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadNatural() async {
    try {
      final bytes = await File(widget.path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(
        () => _natural = Size(
          frame.image.width.toDouble(),
          frame.image.height.toDouble(),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _loadError = true);
    }
  }

  Size get _effective {
    final n = _natural!;
    return _rotation % 180 == 0 ? n : Size(n.height, n.width);
  }

  double get _baseScale {
    if (_natural == null || _frameW == 0) return 0;
    final e = _effective;
    return math.max(_frameW / e.width, _frameH / e.height);
  }

  Offset _clamp(Offset o, double zoom, int rotation) {
    if (_natural == null || _frameW == 0) return o;
    final n = _natural!;
    final e = rotation % 180 == 0 ? n : Size(n.height, n.width);
    final scale = math.max(_frameW / e.width, _frameH / e.height) * zoom;
    final maxX = math.max(0.0, (e.width * scale - _frameW) / 2);
    final maxY = math.max(0.0, (e.height * scale - _frameH) / 2);
    return Offset(o.dx.clamp(-maxX, maxX), o.dy.clamp(-maxY, maxY));
  }

  void _setZoom(double z) {
    final next = z.clamp(1.0, 3.0);
    setState(() {
      _zoom = next;
      _offset = _clamp(_offset, next, _rotation);
    });
  }

  void _reset() => setState(() {
    _zoom = 1;
    _offset = Offset.zero;
    _rotation = 0;
  });

  void _rotate() {
    final next = (_rotation + 90) % 360;
    setState(() {
      _rotation = next;
      _offset = _clamp(_offset, _zoom, next);
    });
  }

  Future<void> _apply() async {
    if (_natural == null || _frameW == 0 || _busy) return;
    setState(() {
      _busy = true;
      _applyError = '';
    });
    try {
      final bytes = await File(widget.path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final outW = widget.aspect > 1.5 ? 1600.0 : 800.0;
      final outH = (outW / widget.aspect).roundToDouble();
      final scale = _baseScale * _zoom;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW, outH),
        Paint()..color = FFColors.well,
      );
      final k = outW / _frameW;
      canvas.translate(outW / 2, outH / 2);
      canvas.scale(k, k);
      canvas.translate(_offset.dx, _offset.dy);
      canvas.rotate(_rotation * math.pi / 180);
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromCenter(
          center: Offset.zero,
          width: img.width * scale,
          height: img.height * scale,
        ),
        Paint()..filterQuality = FilterQuality.high,
      );
      final pic = rec.endRecording();
      final out = await pic.toImage(outW.round(), outH.round());
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw Exception('crop failed');
      final f = File(
        '${Directory.systemTemp.path}/ff-crop-${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await f.writeAsBytes(png.buffer.asUint8List(), flush: true);
      widget.onDone(f.path);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _applyError = "Couldn't save that crop. Try again.";
        });
      }
    }
  }

  Widget _ghostBtn(
    IconData icon,
    String label,
    String semantics,
    VoidCallback? onTap,
  ) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    ),
    icon: Icon(icon, size: FFDesign.iconSm, semanticLabel: semantics),
    label: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label, maxLines: 1, softWrap: false),
    ),
  );

  Widget _zoomBtn(IconData icon, String label, VoidCallback? onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: FFColors.surface,
              shape: BoxShape.circle,
              border: Border.all(color: FFColors.border),
            ),
            child: Icon(icon, size: FFDesign.iconSm, semanticLabel: label),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ready = _natural != null && !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Drag the photo to position it, pinch or use the slider to zoom.'
          '${_isProfile
              ? ' The circle is exactly how your profile picture shows everywhere.'
              : widget.label == 'cover photo'
              ? ' This wide frame is exactly how your cover shows. Keep faces away from the bottom-left — your profile picture sits there.'
              : ''}',
          style: const TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textBody,
            height: 1.625,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (_loadError) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: FFColors.warningBg,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(
                color: FFColors.warning.withValues(alpha: 0.5),
              ),
            ),
            child: const Text(
              "This photo format can't be previewed for cropping here. You can still use it as-is — the centre of the photo will show.",
              style: TextStyle(
                fontSize: FFDesign.textBody,
                color: FFColors.warningPale,
                height: 1.375,
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancel', maxLines: 1, softWrap: false),
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          widget.onDone(widget.path);
                          Navigator.pop(context);
                        },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _busy ? 'Uploading…' : 'Use photo as-is',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ] else ...[
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: _isProfile ? 320 : double.infinity,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  _frameW = constraints.maxWidth;
                  final scale = _baseScale * _zoom;
                  return Focus(
                    focusNode: _focus,
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                        return KeyEventResult.ignored;
                      }
                      final step = HardwareKeyboard.instance.isShiftPressed
                          ? 24.0
                          : 8.0;
                      final key = event.logicalKey;
                      if (key == LogicalKeyboardKey.arrowLeft) {
                        setState(
                          () => _offset = _clamp(
                            _offset - Offset(step, 0),
                            _zoom,
                            _rotation,
                          ),
                        );
                      } else if (key == LogicalKeyboardKey.arrowRight) {
                        setState(
                          () => _offset = _clamp(
                            _offset + Offset(step, 0),
                            _zoom,
                            _rotation,
                          ),
                        );
                      } else if (key == LogicalKeyboardKey.arrowUp) {
                        setState(
                          () => _offset = _clamp(
                            _offset - Offset(0, step),
                            _zoom,
                            _rotation,
                          ),
                        );
                      } else if (key == LogicalKeyboardKey.arrowDown) {
                        setState(
                          () => _offset = _clamp(
                            _offset + Offset(0, step),
                            _zoom,
                            _rotation,
                          ),
                        );
                      } else if (key == LogicalKeyboardKey.equal ||
                          key == LogicalKeyboardKey.add) {
                        _setZoom(_zoom + 0.1);
                      } else if (key == LogicalKeyboardKey.minus) {
                        _setZoom(_zoom - 0.1);
                      } else {
                        return KeyEventResult.ignored;
                      }
                      return KeyEventResult.handled;
                    },
                    child: GestureDetector(
                      onTap: () => _focus.requestFocus(),
                      onScaleStart: (d) {
                        _scaleStartZoom = _zoom;
                        _scaleStartOffset = _offset;
                        _scaleStartFocal = d.localFocalPoint;
                      },
                      onScaleUpdate: (d) {
                        final nextZoom = (_scaleStartZoom * d.scale).clamp(
                          1.0,
                          3.0,
                        );
                        setState(() {
                          _zoom = nextZoom;
                          _offset = _clamp(
                            _scaleStartOffset +
                                (d.localFocalPoint - _scaleStartFocal),
                            nextZoom,
                            _rotation,
                          );
                        });
                      },
                      child: Semantics(
                        label:
                            'Crop frame for ${widget.label}. Drag to position the photo, pinch or use the zoom slider to zoom. Arrow keys move the photo, plus and minus zoom.',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                          child: AspectRatio(
                            aspectRatio: widget.aspect,
                            child: Container(
                              color: Colors.black,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (_natural != null && scale > 0)
                                    Center(
                                      child: Transform.translate(
                                        offset: _offset,
                                        child: Transform.rotate(
                                          angle: _rotation * math.pi / 180,
                                          child: Image.file(
                                            File(widget.path),
                                            width: _natural!.width * scale,
                                            height: _natural!.height * scale,
                                            fit: BoxFit.fill,
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    Image.file(
                                      File(widget.path),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                                  // Rule-of-thirds guides.
                                  for (final f in const [1 / 3, 2 / 3]) ...[
                                    Positioned(
                                      left: _frameW * f,
                                      top: 0,
                                      bottom: 0,
                                      child: Container(
                                        width: 1,
                                        color: FFColors.text.withValues(
                                          alpha: 0.25,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      top: _frameH * f,
                                      left: 0,
                                      right: 0,
                                      child: Container(
                                        height: 1,
                                        color: FFColors.text.withValues(
                                          alpha: 0.25,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (_isProfile)
                                    CustomPaint(
                                      painter: _CropCirclePainter(),
                                      size: Size.infinite,
                                    )
                                  else
                                    Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                                        border: Border.all(
                                          color: FFColors.text.withValues(
                                            alpha: 0.6,
                                          ),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  if (_natural == null)
                                    const Center(
                                      child: Text(
                                        'Loading photo…',
                                        style: TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xCCFFFFFF),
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
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              _ghostBtn(
                LucideIcons.rotateCw,
                'Rotate',
                'Rotate ${widget.label} 90 degrees',
                ready ? _rotate : null,
              ),
              const SizedBox(width: FFDesign.spaceSm),
              _ghostBtn(
                LucideIcons.refreshCw,
                'Reset',
                'Reset ${widget.label} crop',
                _reset,
              ),
              const Spacer(),
              Text(
                '${(_zoom * 100).round()}%',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              _zoomBtn(
                LucideIcons.minus,
                'Zoom out',
                _zoom > 1 ? () => _setZoom(_zoom - 0.15) : null,
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 6,
                    activeTrackColor: const Color(0xFF33463A),
                    inactiveTrackColor: const Color(0xFF33463A),
                    thumbColor: FFColors.accent,
                    overlayColor: FFColors.accent.withValues(alpha: 0.16),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 13,
                    ),
                  ),
                  child: Slider(
                    value: _zoom,
                    min: 1,
                    max: 3,
                    label: 'Zoom ${widget.label}',
                    onChanged: _setZoom,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              _zoomBtn(
                LucideIcons.plus,
                'Zoom in',
                _zoom < 3 ? () => _setZoom(_zoom + 0.15) : null,
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceXl),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Cancel', maxLines: 1, softWrap: false),
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: ready ? _apply : null,
                  icon: const Icon(LucideIcons.check, size: FFDesign.iconSm),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _busy ? 'Uploading…' : 'Use this ${widget.label}',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
        if (_applyError.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: FFColors.dangerBg.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.dangerBorder),
            ),
            child: Text(
              _applyError,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                color: FFColors.dangerSoft,
                height: 1.375,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CropCirclePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final circle = Path()
      ..addOval(
        Rect.fromCircle(
          center: rect.center,
          radius: math.min(size.width, size.height) / 2,
        ),
      );
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect),
      circle,
    );
    canvas.drawPath(
      outside,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.drawCircle(
      rect.center,
      math.min(size.width, size.height) / 2 - 1,
      Paint()
        ..color = FFColors.text.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CropCirclePainter old) => false;
}

/// Prototype RotationGlyph (App.tsx): hand-drawn SVG in a 44px lime
/// tile radius-13, glyph 24px, stroke 2.6/40 viewBox, on-accent.
/// Push = barbell, Pull = hanging pull-up, Leg = legs, else diagonal
/// dumbbell. The tile itself is the caller's; [size] is the glyph
/// (prototype 24). Callers passing a bigger tile should pass [focus]
/// (plan focus / muscle list) as the prototype does, so a generic
/// title like "Today's workout" can still resolve to its real kind;
/// with no focus it is 'other', never a default push barbell.
class FFRotationGlyph extends StatelessWidget {
  const FFRotationGlyph({
    super.key,
    required this.title,
    this.focus,
    this.size = 24,
  });
  final String title;
  final String? focus;
  final double size;

  /// Prototype keyword order (push > pull > leg > other), widened to
  /// exercise/muscle names a plan title or focus actually carries,
  /// with phrase exceptions first so e.g. leg press/curl is not
  /// push/pull and lateral raise is not a lat pull.
  static String kindFor(String title, [String? focus]) {
    final t = '$title ${focus ?? ''}'.toLowerCase();
    bool has(String pattern) => RegExp(pattern).hasMatch(t);
    if (has(r'leg (press|curl|extension)|hip thrust|glute bridge')) {
      return 'leg';
    }
    if (has(r'(lateral|side|front) raise')) return 'push';
    if (has(r'rear delt')) return 'pull';
    if (has(
      r'\bpush|chest|\bpecs?\b|shoulder|\bdelts?\b|tricep|bench|'
      r'overhead|military press|incline|decline|\bflye?s?\b|\bdips?\b|'
      r'push-?ups?',
    )) {
      return 'push';
    }
    if (has(
      r'\bpull|back|bicep|\blats?\b|\brows?\b|chin-?ups?|pull-?ups?|'
      r'\bcurls?\b|dead hang',
    )) {
      return 'pull';
    }
    if (has(
      r'\blegs?\b|glute|quad|hamstring|\bcalf\b|calves|squat|lunge|'
      r'lower( body)?|romanian|\brdl\b|step-?ups?|adductor|abductor|'
      r'kickback',
    )) {
      return 'leg';
    }
    return 'other';
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(size, size),
    painter: _RotationPainter(kindFor(title, focus)),
  );
}

class _RotationPainter extends CustomPainter {
  _RotationPainter(this.kind);
  final String kind;
  @override
  void paint(Canvas canvas, Size size) {
    // Exact prototype SVG: viewBox 0 0 40 40, strokeWidth 2.6.
    final s = size.width / 40;
    final p = Paint()
      ..color = FFColors.onAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(double x1, double y1, double x2, double y2) =>
        canvas.drawLine(Offset(x1 * s, y1 * s), Offset(x2 * s, y2 * s), p);
    switch (kind) {
      case 'push': // barbell
        line(5, 20, 35, 20);
        line(9, 12, 9, 28);
        line(13.5, 15, 13.5, 25);
        line(31, 12, 31, 28);
        line(26.5, 15, 26.5, 25);
      case 'pull': // hanging pull-up, filled head
        line(6, 7, 34, 7);
        line(14, 7, 18.5, 15);
        line(26, 7, 21.5, 15);
        canvas.drawCircle(
          Offset(20 * s, 17.5 * s),
          2.6 * s,
          Paint()..color = FFColors.onAccent,
        );
        line(20, 20, 20, 28);
        line(20, 28, 15.5, 35);
        line(20, 28, 24.5, 35);
      case 'leg': // legs
        line(13, 6, 14.5, 24);
        line(14.5, 24, 14, 33);
        line(27, 6, 25.5, 24);
        line(25.5, 24, 26, 33);
        line(11, 35, 17, 35);
        line(23, 35, 29, 35);
        line(13, 6, 27, 6);
      default: // other: diagonal dumbbell
        line(12, 28, 28, 12);
        line(8, 20, 20, 32);
        line(20, 8, 32, 20);
    }
  }

  @override
  bool shouldRepaint(_RotationPainter old) => old.kind != kind;
}
