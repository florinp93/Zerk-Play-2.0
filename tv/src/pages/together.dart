import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/sync/watch_together.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart' show pill;
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../settings_rows.dart';
import '../widgets.dart';
import 'title_page.dart';

String togetherProblemText(L10n l10n, TogetherProblem problem) => switch (problem) {
      TogetherProblem.unreachable => l10n.togetherUnreachable,
      TogetherProblem.signedOut => l10n.togetherSignedOut,
      TogetherProblem.noRoom => l10n.togetherNoRoom,
      TogetherProblem.roomFull => l10n.togetherRoomFull,
    };

Uri? memberAvatar(AppServices s, RoomMember member) {
  final mine = s.profiles.profile;
  if (mine != null && member.userId == mine.id) return mine.avatarUrl;
  return s.profiles.avatarOf(member.userId);
}

web.HTMLElement memberStatus(L10n l10n, RoomState room, RoomMember m) {
  if (m.watching == null || m.watching != room.itemId) return pill(l10n.togetherBrowsing);
  if (!m.ready) return pill(l10n.togetherLoading, color: 'var(--request-deep)');
  return pill(l10n.togetherWatching, color: 'var(--accent)', textColor: '#fff');
}

class TogetherPage extends Page {
  TogetherPage(this.s, this.l10n, this.actions) : super(div('page together')) {
    root.appendChild(_body);
    s.together.addListener(_render);
    _render();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _body = div('together-body');
  ElementsZone? _zone;

  WatchTogether get _together => s.together;

  @override
  List<Zone> get zones => [?_zone];

  @override
  void dispose() => _together.removeListener(_render);

  void _render() {
    final together = _together;
    final room = together.room;
    final old = _zone;
    _body.clear();
    _body
      ..appendChild(el('h1', cls: 'headline', text: l10n.watchTogether))
      ..appendChild(el('p', cls: 'body together-intro', text: room == null ? l10n.togetherIntro : l10n.togetherShare));
    final buttons = <(web.HTMLElement, void Function())>[];
    if (room == null) {
      buttons
        ..add((tvButton(Ic.add, l10n.togetherStart, primary: true), () => together.busy ? null : together.create()))
        ..add((tvButton(Ic.login, l10n.togetherJoin), _join));
      final row = div('together-buttons', [for (final b in buttons) b.$1]);
      _body.appendChild(row);
      final problem = together.problem;
      if (together.busy) {
        _body.appendChild(el('p', cls: 'together-status', text: l10n.togetherConnecting));
      } else if (problem != null) {
        _body.appendChild(el('p', cls: 'together-status error', text: togetherProblemText(l10n, problem)));
      }
    } else {
      _body
        ..appendChild(el('div', cls: 'together-code-label', text: l10n.togetherCodeTitle.toUpperCase()))
        ..appendChild(el('div', cls: 'together-code', text: room.code));
      if (room.itemTitle != null) _body.appendChild(el('div', cls: 'together-playing', text: l10n.togetherNowPlaying(room.itemTitle!)));
      _body.appendChild(el('h2', cls: 'together-people', text: l10n.togetherPeople));
      for (final m in room.members) {
        _body.appendChild(div('together-member', [
          avatar(memberAvatar(s, m), m.name, 52),
          el('span', cls: 'together-name', text: m.id == together.me ? l10n.togetherYou(m.name) : m.name),
          if (m.device.isNotEmpty) el('span', cls: 'together-device', text: m.device),
          memberStatus(l10n, room, m),
        ]));
      }
      buttons.add((tvButton(Ic.logout, l10n.togetherLeave), together.leave));
      _body.appendChild(div('together-buttons', [for (final b in buttons) b.$1]));
    }
    final zone = _zone = ElementsZone([for (final b in buttons) b.$1], onActivate: (i) {
      UiSounds.play(UiSound.select);
      buttons[i].$2();
    });
    if (old != null) {
      zone
        ..index = math.min(old.index, buttons.length - 1)
        ..visited = true;
    }
    if (current == old) current = null;
    if (active) Nav.focusZone(this, zone);
  }

  void _join() {
    actions.push(TextInputPage(l10n, title: l10n.togetherCodeTitle, hint: l10n.togetherCodeHint, action: l10n.togetherJoin,
        onDone: (code) {
      actions.pop();
      if (code != null && code.trim().isNotEmpty) _together.join(code);
    }));
  }
}
