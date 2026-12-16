import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../lib/l10n/app_localizations.dart';
import '../../lib/ui/core/ui_sounds.dart';
import 'dom.dart';
import 'icons.dart';
import 'keyboard.dart';
import 'nav.dart';
import 'pages/title_page.dart';
import 'widgets.dart';

class Setting {
  Setting(this.element, {this.onActivate, this.onAdjust});

  final web.HTMLElement element;
  final void Function()? onActivate;
  final bool Function(int delta)? onAdjust;
}

web.HTMLElement settingHeader(String text, {bool first = false}) =>
    div('setting-header${first ? ' first' : ''}', [web.Text(text.toUpperCase())]);

web.HTMLElement settingIntro(String text) => el('p', cls: 'body setting-intro', text: text);

web.HTMLElement _shell(String title, String? subtitle, List<web.Node> trailing, {String cls = ''}) =>
    el('button', cls: 'setting-row $cls', children: [
      div('setting-text', [
        div('setting-title', [web.Text(title)]),
        if (subtitle != null) div('setting-sub', [web.Text(subtitle)]),
      ]),
      div('setting-trailing', trailing),
    ])
      ..tabIndex = -1;

Setting toggleSetting(String title, {String? subtitle, required bool value, required void Function(bool) onChanged, bool enabled = true}) =>
    Setting(_shell(title, subtitle, [div('switch${value ? ' on' : ''}', [div('knob')])], cls: enabled ? '' : 'disabled'),
        onActivate: () {
      if (!enabled) {
        UiSounds.play(UiSound.bump);
        return;
      }
      UiSounds.play(UiSound.select);
      onChanged(!value);
    });

Setting choiceSetting<T>(PageActions actions, String title,
        {String? subtitle, required T value, required Map<T, String> options, required void Function(T) onChanged}) =>
    Setting(
      _shell(title, subtitle, [span('setting-value', options[value] ?? '$value'), icon(Ic.chevronRight)]),
      onActivate: () {
        UiSounds.play(UiSound.select);
        actions.push(SidePanelPage<T>(
          title,
          [for (final e in options.entries) PanelOption(value: e.key, title: e.value, selected: e.key == value)],
          (chosen) {
            UiSounds.play(UiSound.select);
            actions.pop();
            onChanged(chosen);
          },
        ));
      },
    );

Setting textSetting(PageActions actions, L10n l10n, String title,
    {required String value, String? hint, bool obscure = false, required void Function(String) onChanged}) {
  final shown = value.isEmpty ? l10n.notSet : (obscure ? '•' * value.length.clamp(0, 16) : value);
  return Setting(
    _shell(title, hint, [span('setting-value clipped', shown)]),
    onActivate: () {
      UiSounds.play(UiSound.select);
      actions.push(TextInputPage(l10n, title: title, initial: value, hint: hint, obscure: obscure, onDone: (text) {
        actions.pop();
        if (text != null) onChanged(text.trim());
      }));
    },
  );
}

Setting actionSetting(String title, int iconCode, void Function() onSelect, {String? subtitle}) =>
    Setting(_shell(title, subtitle, [icon(iconCode)]), onActivate: () {
      UiSounds.play(UiSound.select);
      onSelect();
    });

Setting sliderSetting(String title,
    {String? subtitle,
    required double value,
    required double min,
    required double max,
    required double step,
    required List<double> marks,
    required String Function(double) format,
    required void Function(double) onChanged}) {
  var current = value;
  final label = span('setting-value', format(current));
  final fill = div('slider-fill');
  final track = div('slider-track', [
    fill,
    for (final m in marks) div('slider-mark')..style.left = '${(m - min) / (max - min) * 100}%',
  ]);
  void paint() {
    label.textContent = format(current);
    fill.style.width = '${(current - min) / (max - min) * 100}%';
  }

  paint();
  final row = el('button', cls: 'setting-row slider', children: [
    div('setting-text', [
      div('setting-title', [web.Text(title), label]),
      if (subtitle != null) div('setting-sub', [web.Text(subtitle)]),
      track,
    ]),
  ])
    ..tabIndex = -1;
  return Setting(row, onAdjust: (delta) {
    final next = ((current + delta * step) * 1000).round() / 1000;
    if (next < min - 1e-9 || next > max + 1e-9) {
      if (delta > 0) UiSounds.play(UiSound.bump);
      return delta > 0;
    }
    current = next;
    paint();
    onChanged(current);
    return true;
  });
}

class SettingsZone extends Zone {
  SettingsZone(this.lines, {required this.track, required this.viewHeight})
      : settings = [for (final line in lines) ...line];

  SettingsZone.column(List<Setting> settings, {required web.HTMLElement track, required double viewHeight})
      : this([for (final x in settings) [x]], track: track, viewHeight: viewHeight);

  final List<List<Setting>> lines;
  final List<Setting> settings;
  final web.HTMLElement track;
  final double viewHeight;

  (int, int) get _position {
    var rest = index;
    for (final (i, line) in lines.indexed) {
      if (rest < line.length) return (i, rest);
      rest -= line.length;
    }
    return (0, 0);
  }

  int _flat(int line, int column) {
    var i = 0;
    for (var l = 0; l < line; l++) {
      i += lines[l].length;
    }
    return i + column;
  }

  @override
  int get count => settings.length;

  @override
  double centerX(int i) {
    final r = settings[i].element.getBoundingClientRect();
    return r.left + r.width / 2;
  }

  @override
  bool step(Dir d) {
    if (settings.isEmpty) return false;
    final (line, column) = _position;
    final adjust = settings[index].onAdjust;
    if (adjust != null && (d == Dir.left || d == Dir.right) && adjust(d == Dir.left ? -1 : 1)) return true;
    switch (d) {
      case Dir.left when column > 0:
        index--;
      case Dir.right when column < lines[line].length - 1:
        index++;
      case Dir.up when line > 0:
        index = _flat(line - 1, math.min(column, lines[line - 1].length - 1));
      case Dir.down when line < lines.length - 1:
        index = _flat(line + 1, math.min(column, lines[line + 1].length - 1));
      default:
        return false;
    }
    return true;
  }

  @override
  void render() {
    for (final (i, x) in settings.indexed) {
      x.element.toggle('focused', focused && i == index);
    }
    if (settings.isEmpty) return;
    final top = offsetWithin(settings[index].element, track);
    final max = math.max(0, track.scrollHeight - viewHeight);
    track.moveTo(0, -(top - viewHeight * 0.35).clamp(0, max));
  }

  @override
  web.HTMLElement? get focusTarget => settings.isEmpty ? null : settings[index].element;

  @override
  void activate() => settings[index].onActivate?.call();
}

class TextInputPage extends Page {
  TextInputPage(L10n l10n,
      {required String title,
      String initial = '',
      String? hint,
      bool obscure = false,
      String? action,
      String? Function(String)? validate,
      required this.onDone})
      : _validate = validate,
        super(div('page overlay')) {
    field
      ..value = initial
      ..type = obscure ? 'password' : 'text'
      ..placeholder = hint ?? ''
      ..autocomplete = 'off'
      ..spellcheck = false;
    final keyboard = TvKeyboard(l10n, field, onInput: () => _error.textContent = '', full: true);
    final buttons = [tvButton(Ic.check, action ?? l10n.save, primary: true), tvButton(Ic.close, l10n.cancel)];
    _zones = [
      ElementsZone([field], onActivate: (_) => _submit()),
      ...keyboard.zones,
      ElementsZone(buttons, onActivate: (i) => i == 0 ? _submit() : onDone(null)),
    ];
    root
      ..appendChild(div('barrier'))
      ..appendChild(div('dialog text-dialog', [
        el('h2', cls: 'headline', text: title),
        field,
        _error,
        keyboard.root,
        div('dialog-buttons', buttons),
      ]));
  }

  final field = el('input', cls: 'search-field dialog-field') as web.HTMLInputElement;
  final _error = el('p', cls: 'field-error');
  final String? Function(String)? _validate;
  final void Function(String? text) onDone;
  late final List<Zone> _zones;

  void _submit() {
    final error = _validate?.call(field.value);
    if (error != null) {
      UiSounds.play(UiSound.error);
      _error.textContent = error;
      return;
    }
    onDone(field.value);
  }

  @override
  List<Zone> get zones => _zones;

  @override
  bool get hasRail => false;

  @override
  bool get overlay => true;

  @override
  bool back() {
    onDone(null);
    return true;
  }
}
