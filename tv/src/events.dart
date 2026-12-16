import 'package:web/web.dart' as web;

import '../../lib/data/season_events.dart';
import '../../lib/l10n/app_localizations.dart';
import 'cards.dart';
import 'dom.dart';
import 'icons.dart';

abstract final class EventIc {
  static const autoAwesome = 0xf596;
  static const playlistAdd = 0xf00a8;
}

String? countdownLabel(L10n l10n, EventSpotlight? s, DateTime now) {
  final days = s?.daysLeft(now);
  if (days == null) return null;
  if (days < 0) return l10n.countdownOut;
  if (days == 0) return l10n.countdownToday;
  return l10n.countdownDays(days);
}

String eventAccent(SeasonEvent e) {
  final accent = e.accent;
  if (accent == null) return 'var(--accent)';
  return '#${(accent & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}

String eventTint(SeasonEvent e, double t, double alpha) {
  final accent = e.accent ?? 0xFF6C63FF;
  int channel(int shift, int base) => (base * (1 - t) + ((accent >> shift) & 0xFF) * t).round();
  return 'rgba(${channel(16, 0x0B)}, ${channel(8, 0x0B)}, ${channel(0, 0x12)}, $alpha)';
}

web.HTMLElement eventPill(SeasonEvent e) => pill(e.name.toUpperCase(), color: eventAccent(e), textColor: '#fff');

web.HTMLElement eventStatus(L10n l10n, EventContent content, {double barWidth = 320}) {
  final accent = eventAccent(content.event);
  final countdown = countdownLabel(l10n, content.event.spotlight, DateTime.now());
  return div('event-status', [
    if (countdown != null)
      div('event-countdown', [icon(Ic.schedule)..style.color = accent, span('', countdown)]),
    if (content.total > 0) ...[
      div('meta event-progress-text', [web.Text(l10n.eventProgress(content.watched, content.total))]),
      div('event-bar', [div('event-bar-fill')..style.width = '${content.progress * 100}%'..style.background = accent])
        ..px('width', barWidth),
    ],
  ]);
}
