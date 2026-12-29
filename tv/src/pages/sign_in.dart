import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/hub_link.dart';
import '../../../lib/app/release.dart';
import '../../../lib/core/emby/server_kind.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../assets.dart';
import '../dom.dart';
import '../icons.dart';
import '../keys.dart';
import '../nav.dart';
import '../widgets.dart';
import 'privacy.dart';

enum _Mode { code, linked, manual }

class SignInPage extends Page {
  SignInPage(this.s, this.l10n, {required this.onSignedIn, required this.onPrivacy}) : super(div('page sign-in')) {
    _error.textContent = HubLink.droppedMessage ?? '';
    _error.hide(HubLink.droppedMessage == null);
    _code.addEventListener('input', ((web.Event _) => _formatCode()).toJS);
    s.janus.getServerUrl().then((url) {
      if (url.isNotEmpty && _server.value.isEmpty) _server.value = url;
    });
    s.janus.getServerKind().then((kind) {
      _kind = kind;
      if (_mode == _Mode.manual) _renderKind();
    });
    _build(HubLink.linked ? _Mode.linked : _Mode.code);
  }

  final AppServices s;
  final L10n l10n;
  final void Function() onSignedIn;
  final void Function() onPrivacy;
  final _declined = el('p', cls: 'body consent-declined')..hide(true);

  late final _code = _input('one-time-code', code: true);
  late final _hub = _input('url')..value = HubLink.hub;
  late final _user = _input('username');
  late final _pass = _input('current-password', password: true);
  late final _server = _input('url');
  final _error = el('p', cls: 'error')..hide(true);
  final _kindChoice = div('kind-choice');

  _Mode _mode = _Mode.code;
  ServerKind _kind = ServerKind.emby;
  bool _busy = false;
  ElementsZone _zone = ElementsZone(const []);
  List<(web.HTMLElement, void Function())> _items = const [];

  @override
  List<Zone> get zones => [_zone];

  @override
  bool get hasRail => false;

  web.HTMLInputElement _input(String autocomplete, {bool password = false, bool code = false}) =>
      web.document.createElement('input') as web.HTMLInputElement
        ..type = password ? 'password' : 'text'
        ..autocomplete = autocomplete
        ..spellcheck = false
        ..setAttribute('autocapitalize', code ? 'characters' : 'off')
        ..placeholder = ' ';

  web.HTMLElement _field(web.HTMLInputElement input, String label, {String cls = ''}) {
    input.remove();
    return el('label', cls: 'field $cls', children: [input, el('span', cls: 'field-label', text: label)]);
  }

  final _codeShown = div('code-display');

  String get _codeChars {
    final clean = _code.value.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return clean.length > 12 ? clean.substring(0, 12) : clean;
  }

  String _dashed(String chars) {
    final out = StringBuffer();
    for (var i = 0; i < chars.length; i++) {
      if (i > 0 && i % 4 == 0) out.write('-');
      out.write(chars[i]);
    }
    return out.toString();
  }

  void _formatCode() {
    final chars = _codeChars;
    if (_code.value.length > 12 && chars.length == 12) {
      _code.value = chars;
      _code.setSelectionRange(12, 12);
    }
    final full = _dashed(chars.padRight(12, 'X'));
    final typed = _dashed(chars).length;
    _codeShown
      ..clear()
      ..appendChild(el('span', text: full.substring(0, typed)))
      ..appendChild(el('span', cls: 'code-rest', text: full.substring(typed)));
  }

  void _build(_Mode mode) {
    _mode = mode;
    root.clear();
    if (!privacyConsented) {
      root.appendChild(_consent());
      _zone = ElementsZone([for (final (e, _) in _items) e], onActivate: (i) => _items[i].$2());
      current = _zone;
      _zone.focused = true;
      _zone.render();
      return;
    }
    final firstRun = !s.settings.onboarded;
    final step = firstRun ? el('p', cls: 'sign-note sign-in-step', text: l10n.stepOf(1, 4)) : null;
    switch (mode) {
      case _Mode.code:
      case _Mode.linked:
        root.appendChild(_pitch(step));
        root.appendChild(_card(mode));
      case _Mode.manual:
        root.appendChild(_manual(step));
    }
    _zone = ElementsZone([for (final (e, _) in _items) e], vertical: true, onActivate: (i) => _items[i].$2());
    current = _zone;
    _zone.focused = true;
    _zone.render();
    web.window.setTimeout((() => _focusInput()).toJS, 0.toJS);
  }

  web.HTMLElement _consent() {
    final agree = tvButton(Ic.check, l10n.privacyAgree, primary: true);
    final decline = tvButton(Ic.close, l10n.privacyDecline);
    final view = tvButton(Ic.privacy, l10n.privacyView);
    _items = [
      (agree, () {
        UiSounds.play(UiSound.select);
        givePrivacyConsent();
        _build(_mode);
      }),
      (decline, () {
        UiSounds.play(UiSound.back);
        _declined
          ..textContent = l10n.privacyDeclined
          ..hide(false);
      }),
      (view, onPrivacy),
    ];
    return div('sign-in-column consent', [
      img(asset('logo.svg'), cls: 'sign-in-logo'),
      el('h1', cls: 'display', text: l10n.privacyNoticeTitle),
      el('p', cls: 'body consent-body', text: l10n.privacyNoticeBody),
      div('code-buttons', [agree, decline, view]),
      _declined,
    ]);
  }

  web.HTMLElement _pitch(web.HTMLElement? step) {
    final site = Uri.tryParse(Release.hub)?.host ?? '';
    web.HTMLElement feature(int code, String color, String text) =>
        div('code-feature', [div('code-feature-icon $color', [icon(code)]), el('span', text: text)]);
    return div('sign-in-pitch', [
      img(asset('logo.svg'), cls: 'sign-in-logo'),
      ?step,
      el('h1', cls: 'display code-headline', text: l10n.codeHeadline),
      el('p', cls: 'body code-pitch', text: l10n.codePitch),
      div('code-features', [
        feature(Ic.addCircle, 'request', l10n.codeFeatureRequests),
        feature(Ic.groups, 'cinema', l10n.codeFeatureTogether),
        feature(Ic.account, 'accent', l10n.codeFeatureProfiles),
        feature(Ic.liveTv, 'success', l10n.codeFeatureLiveTv),
      ]),
      if (site.isNotEmpty) el('p', cls: 'sign-note code-owner', text: l10n.codeOwnerHint(site)),
    ]);
  }

  web.HTMLElement _card(_Mode mode) {
    final card = div('code-card');
    final items = <(web.HTMLElement, void Function())>[];
    if (mode == _Mode.code) {
      card.appendChild(el('h2', cls: 'headline', text: l10n.codeEnterTitle));
      card.appendChild(el('p', cls: 'sign-note', text: l10n.codeEnterHint));
      final codeField = _field(_code, '', cls: 'code-field')..appendChild(_codeShown);
      _formatCode();
      card.appendChild(codeField);
      items.add((codeField, _redeem));
      if (Release.hub.isEmpty || _hub.value != Release.hub) {
        final hubField = _field(_hub, l10n.hubAddress);
        card.appendChild(hubField);
        items.add((hubField, _redeem));
      }
      final go = tvButton(Ic.arrowForward, _busy ? l10n.codeChecking : l10n.codeContinue, primary: true);
      card.appendChild(go);
      items.add((go, _redeem));
    } else {
      final config = HubLink.config!;
      card.appendChild(div('code-linked', [
        div('code-linked-icon', [icon(Ic.verified)]),
        div('code-linked-text', [
          el('div', cls: 'code-linked-name', text: l10n.codeEyebrow(config.serverName)),
          el('div', cls: 'sign-note code-linked-code', text: HubLink.code ?? ''),
        ]),
      ]));
      card.appendChild(el('h2', cls: 'headline', text: l10n.codeSignInTitle));
      card.appendChild(el('p', cls: 'sign-note', text: l10n.codeSignInBody(config.serverKind.label)));
      final user = _field(_user, l10n.username);
      final pass = _field(_pass, l10n.password);
      card.appendChild(user);
      card.appendChild(pass);
      items.add((user, _nextField));
      items.add((pass, _signInLinked));
      final signIn = tvButton(Ic.login, l10n.signIn, primary: true);
      final other = tvButton(Ic.swapHoriz, l10n.unlinkHub);
      card.appendChild(div('code-buttons', [signIn, other]));
      items.add((signIn, _signInLinked));
      items.add((other, _otherCode));
    }
    card.appendChild(_error);
    card.appendChild(div('code-divider'));
    card.appendChild(el('p', cls: 'sign-note', text: l10n.codeNoCode));
    final manual = tvButton(Ic.tune, l10n.signInManually);
    card.appendChild(manual);
    items.add((manual, () => _switch(_Mode.manual)));
    _items = items;
    return card;
  }

  web.HTMLElement _manual(web.HTMLElement? step) {
    final items = <(web.HTMLElement, void Function())>[];
    _renderKind();
    final server = _field(_server, l10n.serverAddress);
    _server.placeholder = ' ';
    final user = _field(_user, l10n.username);
    final pass = _field(_pass, l10n.password);
    final signIn = tvButton(Ic.login, l10n.signIn, primary: true);
    final back = tvButton(Ic.qrCode, l10n.codeBack);
    items
      ..add((_kindChoice, () => _setKind(_kind == ServerKind.emby ? ServerKind.jellyfin : ServerKind.emby)))
      ..add((server, _nextField))
      ..add((user, _nextField))
      ..add((pass, _signInManual))
      ..add((signIn, _signInManual))
      ..add((back, () => _switch(HubLink.linked ? _Mode.linked : _Mode.code)));
    _items = items;
    return div('sign-in-column', [
      img(asset('logo.svg'), cls: 'sign-in-logo'),
      ?step,
      el('h1', cls: 'display', text: l10n.signInWelcome),
      el('p', cls: 'body', text: l10n.signInSubtitle),
      el('p', cls: 'sign-note kind-title', text: l10n.mediaServer),
      _kindChoice,
      server,
      el('p', cls: 'sign-note field-hint', text: l10n.serverAddressHint),
      user,
      pass,
      div('code-buttons', [signIn, back]),
      _error,
    ]);
  }

  void _renderKind() {
    _kindChoice.clear();
    for (final kind in ServerKind.values) {
      _kindChoice.appendChild(div('kind-pill${kind == _kind ? ' selected' : ''}', [
        if (kind == _kind) icon(Ic.check),
        el('span', text: kind.label),
      ]));
    }
  }

  void _setKind(ServerKind kind) {
    if (kind == _kind) return;
    UiSounds.play(UiSound.select);
    _kind = kind;
    _renderKind();
  }

  void _switch(_Mode mode) {
    UiSounds.play(UiSound.select);
    _error.hide(true);
    _build(mode);
  }

  void _nextField() {
    if (_zone.index + 1 >= _zone.count) return;
    _zone.index++;
    _zone.render();
    _focusInput();
  }

  web.HTMLInputElement? get _focusedInput {
    final target = _zone.count == 0 ? null : _zone.elements[_zone.index];
    final input = target?.querySelector('input');
    return input == null ? null : input as web.HTMLInputElement;
  }

  void _focusInput() {
    final input = _focusedInput;
    if (input != null) {
      focusQuietly(input);
    } else {
      (web.document.activeElement as web.HTMLElement?)?.blur();
    }
  }

  @override
  void zoneFocused(Zone zone) => _focusInput();

  @override
  bool back() {
    if (_mode != _Mode.manual) return false;
    _switch(HubLink.linked ? _Mode.linked : _Mode.code);
    return true;
  }

  @override
  bool handleKey(Key key) {
    if (key == Key.up || key == Key.down) {
      if (!Nav.move(this, key == Key.up ? Dir.up : Dir.down)) UiSounds.play(UiSound.bump);
      _focusInput();
      return true;
    }
    if (_mode == _Mode.manual && _zone.index == 0 && (key == Key.left || key == Key.right)) {
      _setKind(key == Key.left ? ServerKind.emby : ServerKind.jellyfin);
      return true;
    }
    return false;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error.hide(true);
    UiSounds.play(UiSound.select);
    try {
      await action();
    } on HubLinkException catch (e) {
      _fail(e.message);
    } catch (e) {
      _fail(_describe('$e'));
    } finally {
      _busy = false;
    }
  }

  void _fail(String message) {
    UiSounds.play(UiSound.error);
    _error
      ..clear()
      ..appendChild(web.Text(message))
      ..appendChild(supportLine(l10n))
      ..hide(false);
  }

  String _describe(String text) => text.contains('401')
      ? l10n.errorWrongCredentials
      : text.contains('Connection') || text.contains('XMLHttpRequest') || text.contains('Failed to fetch') || text.contains('EmbyApiException')
          ? l10n.errorUnreachable
          : text;

  Future<void> _redeem() => _run(() async {
        final code = _dashed(_codeChars);
        if (code.isEmpty) return;
        try {
          await s.linkHub(code, hub: _hub.value);
        } on HubLinkException catch (e) {
          if (e.code != 'one-time-code') rethrow;
          final invite = await HubLink.invite(code, hub: _hub.value);
          if (!invite.usable && !invite.canRetry) throw HubLinkException('unusable', l10n.inviteUnusable);
          await s.signInOneTime(invite);
          onSignedIn();
          return;
        }
        _build(_Mode.linked);
      });

  Future<void> _signInLinked() => _run(() async {
        final config = HubLink.config!;
        await s.signIn(server: config.serverUrl, kind: config.serverKind, username: _user.value.trim(), password: _pass.value);
        onSignedIn();
      });

  Future<void> _signInManual() => _run(() async {
        var url = _server.value.trim();
        if (url.isEmpty) {
          _zone.index = 1;
          _zone.render();
          _focusInput();
          return _fail(l10n.errorUnreachable);
        }
        if (url.isNotEmpty && !url.contains('://')) url = 'http://$url';
        await s.signIn(server: url, kind: _kind, username: _user.value.trim(), password: _pass.value);
        onSignedIn();
      });

  Future<void> _otherCode() async {
    UiSounds.play(UiSound.select);
    await s.unlinkHub();
    _code.value = '';
    _formatCode();
    _error.hide(true);
    _build(_Mode.code);
  }

  @override
  void shown() => web.window.setTimeout((() => _focusInput()).toJS, 0.toJS);
}
