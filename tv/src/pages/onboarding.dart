import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/data/tmdb_api.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/l10n/problems.dart';
import '../../../lib/playback/language.dart';
import '../../../lib/playback/player_settings.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../assets.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../settings_rows.dart';
import '../widgets.dart';
import 'title_page.dart';

enum _Step { language, metadata, requests }

final _none = ElementsZone(const []);

class OnboardingPage extends Page {
  OnboardingPage(this.s, this.l10n, this.actions) : super(div('page onboarding')) {
    final app = s.settings;
    _tmdbKey = app.tmdbApiKey;
    _seerrUrl = app.seerrUrl;
    _seerrKey = app.seerrApiKey;
    root.appendChild(div('onboarding-column', [
      img(asset('logo.svg'), cls: 'onboarding-logo'),
      _caption,
      _title,
      _body,
      _rows,
      _buttons,
      _error,
    ]));
    PlayerSettings.load().then((p) {
      _subsFollowUi = p.preferredSubtitleLanguage.isEmpty;
      _player = _subsFollowUi ? p.copyWith(preferredSubtitleLanguage: s.settings.resolvedUiLanguage) : p;
      _build();
    });
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _steps = [_Step.language, _Step.metadata, _Step.requests];
  final _caption = div('onboarding-step');
  final _title = el('h1', cls: 'display onboarding-title');
  final _body = el('p', cls: 'body');
  final _rows = div('onboarding-rows');
  final _buttons = div('dialog-buttons onboarding-buttons');
  final _error = el('p', cls: 'error')..hide(true);
  int _index = 0;
  PlayerSettings? _player;
  bool _subsFollowUi = false;
  bool _useTmdb = true;
  String _tmdbKey = '';
  String _seerrUrl = '';
  String _seerrKey = '';
  bool _busy = false;
  SettingsZone? _rowZone;
  ElementsZone? _buttonZone;

  _Step get _step => _steps[_index];

  bool get _last => _index == _steps.length - 1;

  @override
  List<Zone> get zones => [?_rowZone, ?_buttonZone];

  @override
  bool get hasRail => false;

  String get _languageName => uiLanguages[s.settings.resolvedUiLanguage] ?? l10n.langEnglish;

  void _showError(String? text) {
    _error
      ..textContent = text ?? ''
      ..hide(text == null);
  }

  void _build() {
    final app = s.settings;
    final wasButtons = current != null && current == _buttonZone;
    final oldRows = _rowZone;
    _caption.textContent = l10n.stepOf(_index + 2, _steps.length + 1);
    final (title, body) = switch (_step) {
      _Step.language => (l10n.obLanguageTitle, l10n.obLanguageBody),
      _Step.metadata => (l10n.obMetadataTitle, l10n.obMetadataBody(_languageName)),
      _Step.requests => (l10n.obRequestsTitle, l10n.obRequestsBody),
    };
    _title.textContent = title;
    _body.textContent = body;
    final settings = _settings(app);
    _rows.clear();
    for (final x in settings) {
      _rows.appendChild(x.element);
    }
    final rowZone = _rowZone = SettingsZone.column(settings, track: _rows, viewHeight: 2000)..upZone = _none;
    if (oldRows != null && oldRows.count == settings.length) {
      rowZone
        ..index = oldRows.index
        ..visited = true;
    }
    final buttons = [
      tvButton(_last ? Ic.check : Ic.chevronRight, _busy ? l10n.checking : (_last ? l10n.finish : l10n.continueAction), primary: true),
      if (_step != _Step.language) tvButton(Ic.close, l10n.skip),
      if (_index > 0) tvButton(Ic.chevronLeft, l10n.back),
    ];
    final actionsList = [_continue, if (_step != _Step.language) _skip, if (_index > 0) () => back()];
    _buttons.clear();
    for (final b in buttons) {
      _buttons.appendChild(b);
    }
    final old = _buttonZone;
    final buttonZone = _buttonZone = ElementsZone(buttons, onActivate: (i) => actionsList[i]())
      ..downZone = _none
      ..visited = true;
    if (old != null) {
      buttonZone
        ..index = old.index.clamp(0, buttons.length - 1)
        ..visited = true;
    }
    if (!active) return;
    current = null;
    Nav.focusZone(this, wasButtons ? buttonZone : rowZone);
  }

  List<Setting> _settings(AppSettings app) {
    switch (_step) {
      case _Step.language:
        final player = _player;
        return [
          choiceSetting<String>(actions, l10n.appLanguage,
              value: app.resolvedUiLanguage, options: uiLanguages, onChanged: _setUiLanguage),
          if (player != null)
            choiceSetting<String>(actions, l10n.preferredSubtitles,
                subtitle: l10n.preferredSubtitlesHint,
                value: player.preferredSubtitleLanguage,
                options: {'': l10n.languageFromFile, ...languageNames}, onChanged: (v) {
              _subsFollowUi = false;
              _player = player.copyWith(preferredSubtitleLanguage: v);
              _build();
            }),
        ];
      case _Step.metadata:
        return [
          choiceSetting<bool>(actions, l10n.metadataSource,
              subtitle: _useTmdb ? l10n.metadataSourceTmdbHint : l10n.metadataSourceEmbyHint,
              value: _useTmdb,
              options: {true: l10n.metadataSourceTmdb(_languageName), false: l10n.metadataSourceEmby}, onChanged: (v) {
            _useTmdb = v;
            _showError(null);
            _build();
          }),
          textSetting(actions, l10n, l10n.tmdbApiKey, value: _tmdbKey, hint: l10n.tmdbApiKeyHint, obscure: true, onChanged: (v) {
            _tmdbKey = v;
            _build();
          }),
        ];
      case _Step.requests:
        return [
          textSetting(actions, l10n, l10n.seerrAddress, value: _seerrUrl, hint: l10n.seerrAddressHint, onChanged: (v) {
            _seerrUrl = v;
            _build();
          }),
          textSetting(actions, l10n, l10n.seerrApiKey, value: _seerrKey, hint: l10n.seerrApiKeyHint, obscure: true, onChanged: (v) {
            _seerrKey = v;
            _build();
          }),
        ];
    }
  }

  Future<void> _setUiLanguage(String language) async {
    final player = _player;
    if (_subsFollowUi && player != null) _player = player.copyWith(preferredSubtitleLanguage: language);
    if (!_subsFollowUi) await player?.save();
    await s.updateSettings(s.settings.copyWith(uiLanguage: language));
    _build();
  }

  Future<void> _continue() async {
    if (_busy) return;
    _busy = true;
    _showError(null);
    _build();
    String? problem;
    try {
      problem = await _apply(_step);
    } catch (e) {
      problem = '$e';
    }
    _busy = false;
    if (problem != null) {
      UiSounds.play(UiSound.error);
      _showError(problem);
      _build();
      return;
    }
    await _next();
  }

  Future<String?> _apply(_Step step) async {
    final app = s.settings;
    switch (step) {
      case _Step.language:
        await _player?.save();
        return null;
      case _Step.metadata:
        final key = _tmdbKey.trim();
        if (key.isEmpty) {
          if (_useTmdb) return l10n.tmdbKeyMissing;
          await s.updateSettings(app.copyWith(metadataLanguage: ''));
          return null;
        }
        final problem = await TmdbApi(apiKey: key).check();
        if (problem != null) return l10n.tmdbProblem(problem);
        await s.updateSettings(app.copyWith(tmdbApiKey: key, metadataLanguage: _useTmdb ? app.uiMetadataLanguage : ''));
        return null;
      case _Step.requests:
        final url = _seerrUrl.trim(), key = _seerrKey.trim();
        if (url.isEmpty && key.isEmpty) return null;
        if (url.isEmpty || key.isEmpty) return l10n.seerrIncomplete;
        await s.updateSettings(app.copyWith(seerrUrl: url, seerrApiKey: key));
        final problem = await s.checkSeerr();
        return problem == null ? null : l10n.seerrProblem(problem);
    }
  }

  Future<void> _skip() async {
    if (_step == _Step.metadata) await s.updateSettings(s.settings.copyWith(metadataLanguage: ''));
    await _next();
  }

  Future<void> _next() async {
    if (_last) {
      UiSounds.play(UiSound.select);
      await s.updateSettings(s.settings.copyWith(onboarded: true));
      return;
    }
    _index++;
    _showError(null);
    _rowZone = null;
    _buttonZone = null;
    current = null;
    _build();
  }

  @override
  bool back() {
    if (_index == 0) return false;
    UiSounds.play(UiSound.back);
    _index--;
    _showError(null);
    _rowZone = null;
    _buttonZone = null;
    current = null;
    _build();
    if (active) Nav.focusFirst(this);
    return true;
  }
}
