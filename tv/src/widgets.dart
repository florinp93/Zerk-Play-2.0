import 'dart:async';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../lib/l10n/app_localizations.dart';
import 'dom.dart';
import 'icons.dart';
import 'media_row.dart';
import 'nav.dart';

web.HTMLElement tvButton(int iconCode, String label, {bool primary = false, bool collapsed = false}) =>
    el('button', cls: 'tv-button${primary ? ' primary' : ''}${collapsed ? ' collapsed' : ''}', children: [
      icon(iconCode),
      el('span', cls: 'label', text: label),
    ])
      ..tabIndex = -1;

web.HTMLElement avatar(Uri? url, String name, double size, {String cls = ''}) {
  final trimmed = name.trim();
  final letter = trimmed.isEmpty ? '?' : String.fromCharCode(trimmed.runes.first).toUpperCase();
  final hue = (name.hashCode % 360).abs();
  final e = div('avatar $cls', [el('span', text: letter)])
    ..px('width', size)
    ..px('height', size)
    ..px('font-size', size * 0.45)
    ..px('line-height', size);
  e.style.background = 'hsl($hue, 45%, 35%)';
  if (url != null) {
    late final web.HTMLImageElement image;
    image = img(url, onError: () => image.remove());
    e.appendChild(image);
  }
  return e;
}

double offsetWithin(web.HTMLElement e, web.HTMLElement ancestor) {
  var top = 0.0;
  web.HTMLElement? node = e;
  while (node != null && node != ancestor) {
    top += node.offsetTop;
    node = node.offsetParent as web.HTMLElement?;
  }
  return top;
}

class ScrollGridZone extends GridZone {
  ScrollGridZone(super.elements, {required super.columns, required this.track, required this.viewHeight, super.onActivate});

  final web.HTMLElement track;
  final double viewHeight;

  @override
  void render() {
    super.render();
    if (elements.isEmpty) return;
    final top = offsetWithin(elements[index], track);
    final max = math.max(0, track.scrollHeight - viewHeight);
    track.moveTo(0, -(top - viewHeight * 0.3).clamp(0, max));
  }
}

class StripZone extends ElementsZone {
  StripZone(super.elements, {required this.track, this.left = 0, super.onActivate, super.onMove});

  final web.HTMLElement track;
  final double left;
  double _scroll = 0;

  @override
  void render() {
    super.render();
    if (elements.isEmpty) return;
    final last = elements.last;
    final width = last.offsetLeft + last.offsetWidth + left;
    _scroll = math.max(0, math.min(elements[index].offsetLeft.toDouble(), width - screenWidth)).toDouble();
    track.moveTo(-_scroll, 0);
  }

  @override
  double centerX(int i) => left + elements[i].offsetLeft - _scroll + elements[i].offsetWidth / 2;
}

class PanelOption<T> {
  const PanelOption({required this.value, required this.title, this.subtitle, this.selected = false, this.iconCode});

  final T value;
  final String title;
  final String? subtitle;
  final bool selected;
  final int? iconCode;
}

class SidePanelPage<T> extends Page {
  SidePanelPage(String title, List<PanelOption<T>> options, this.onChosen) : super(div('page overlay')) {
    final items = [
      for (final o in options)
        el('button', cls: 'panel-option', children: [
          if (o.iconCode != null) icon(o.iconCode!, cls: 'lead'),
          div('panel-text', [
            el('div', cls: 'panel-title', text: o.title),
            if (o.subtitle != null) el('div', cls: 'panel-sub', text: o.subtitle),
          ]),
          if (o.selected) icon(Ic.check, cls: 'tick'),
        ])
          ..tabIndex = -1,
    ];
    _list = div('panel-list', items);
    _zone = ElementsZone(items, vertical: true, onActivate: (i) => onChosen(options[i].value), onMove: (_) => _reveal());
    _zone.index = math.max(0, options.indexWhere((o) => o.selected));
    root
      ..appendChild(div('barrier'))
      ..appendChild(div('side-panel', [el('h2', cls: 'headline', text: title), div('panel-viewport', [_list])]));
  }

  final void Function(T value) onChosen;
  late final ElementsZone _zone;
  late final web.HTMLElement _list;

  @override
  List<Zone> get zones => [_zone];

  @override
  bool get hasRail => false;

  @override
  bool get overlay => true;

  void _reveal() {
    final item = _zone.elements[_zone.index];
    final top = item.offsetTop - 300;
    _list.moveTo(0, -math.max(0, top));
  }
}

class SynopsisPage extends Page {
  SynopsisPage(String title, String text) : super(div('page overlay')) {
    root
      ..appendChild(div('barrier'))
      ..appendChild(div('synopsis', [el('h2', cls: 'headline', text: title), el('p', cls: 'synopsis-text', text: text)]));
  }

  @override
  List<Zone> get zones => const [];

  @override
  bool get hasRail => false;

  @override
  bool get overlay => true;
}

class Toast {
  Toast(this.host);

  final web.HTMLElement host;
  Timer? _timer;
  web.HTMLElement? _shown;

  void show(String text) {
    _timer?.cancel();
    _shown?.remove();
    final t = _shown = div('toast', [el('span', text: text)]);
    host.appendChild(t);
    _timer = Timer(const Duration(milliseconds: 2400), () => t.remove());
  }
}

class ConfirmPage extends Page {
  ConfirmPage({
    required int iconCode,
    required String title,
    required String body,
    required String cancel,
    required String confirm,
    required int confirmIcon,
    required void Function(bool confirmed) onDone,
  }) : super(div('page overlay')) {
    final buttons = [tvButton(Ic.close, cancel), tvButton(confirmIcon, confirm, primary: true)];
    _zone = ElementsZone(buttons, onActivate: (i) => onDone(i == 1));
    root
      ..appendChild(div('barrier'))
      ..appendChild(div('dialog', [
        div('dialog-head', [icon(iconCode, cls: 'dialog-icon'), el('h2', cls: 'headline', text: title)]),
        el('p', cls: 'body', text: body),
        div('dialog-buttons', buttons),
      ]));
  }

  late final ElementsZone _zone;

  @override
  List<Zone> get zones => [_zone];

  @override
  bool get hasRail => false;

  @override
  bool get overlay => true;
}

const supportEmail = 'admin@zerk.digital';

web.HTMLElement supportLine(L10n l10n) => el('p', cls: 'support-line', text: l10n.supportContact(supportEmail));
