import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:qr/qr.dart';
import 'package:web/web.dart' as web;

import '../../../lib/l10n/app_localizations.dart';
import '../assets.dart';
import '../dom.dart';
import '../nav.dart';

const _consentKey = 'zerk.privacy.consent.v1';

bool get privacyConsented => web.window.localStorage.getItem(_consentKey) != null;

void givePrivacyConsent() => web.window.localStorage.setItem(_consentKey, DateTime.now().toUtc().toIso8601String());

String privacyUrl(L10n l10n) => l10n.localeName.startsWith('ro') ? 'https://zerk.digital/ro/privacy/' : 'https://zerk.digital/privacy/';

web.HTMLElement qrCode(String data, {double size = 300}) {
  final image = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
  final n = image.moduleCount;
  final rects = StringBuffer();
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (image.isDark(y, x)) rects.write('<rect x="$x" y="$y" width="1.02" height="1.02"/>');
    }
  }
  final box = div('qr-code')
    ..px('width', size)
    ..px('height', size);
  box.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-2 -2 ${n + 4} ${n + 4}" width="100%" height="100%">'
          '<rect x="-2" y="-2" width="${n + 4}" height="${n + 4}" fill="#fff"/><g fill="#000">$rects</g></svg>'
      .toJS;
  return box;
}

class _ScrollZone extends Zone {
  _ScrollZone(this.viewport, this.track);

  final web.HTMLElement viewport;
  final web.HTMLElement track;
  static const _step = 180.0;

  double get _max => math.max(0, track.scrollHeight - viewport.clientHeight + 60).toDouble();

  int get _steps => (_max / _step).ceil();

  @override
  int get count => 1;

  @override
  double centerX(int i) => 600;

  int position = 0;

  @override
  bool step(Dir d) {
    if (d == Dir.down && position < _steps) {
      position++;
      render();
      return true;
    }
    if (d == Dir.up && position > 0) {
      position--;
      render();
      return true;
    }
    return false;
  }

  @override
  void render() => track.moveTo(0, -math.min(position * _step, _max));
}

class PrivacyPage extends Page {
  PrivacyPage(this.l10n) : super(div('page privacy')) {
    final url = privacyUrl(l10n);
    root
      ..appendChild(_viewport)
      ..appendChild(div('privacy-side', [
        qrCode(url, size: 300),
        el('p', cls: 'privacy-url', text: url),
        el('p', cls: 'sign-note', text: l10n.privacyQrHint(url.replaceFirst('https://', ''))),
        div('privacy-delete', [el('p', cls: 'body', text: l10n.privacyDeleteData)]),
      ]));
    _track.appendChild(el('h1', cls: 'headline', text: l10n.privacyPolicy));
    _load();
  }

  final L10n l10n;
  late final _track = div('privacy-track');
  late final _viewport = div('privacy-viewport', [_track]);
  late final _zone = _ScrollZone(_viewport, _track);

  @override
  List<Zone> get zones => [_zone];

  @override
  bool get hasRail => false;

  Future<void> _load() async {
    final lang = l10n.localeName.startsWith('ro') ? 'ro' : 'en';
    List<Object?> blocks;
    try {
      final res = await http.get(asset('privacy/$lang.json'));
      blocks = jsonDecode(utf8.decode(res.bodyBytes)) as List<Object?>;
    } catch (e) {
      _track.appendChild(el('p', cls: 'body', text: '${privacyUrl(l10n)}\n$e'));
      return;
    }
    _track.clear();
    for (final raw in blocks) {
      if (raw is! Map) continue;
      final text = raw['text'] as String? ?? '';
      switch (raw['t']) {
        case 'h1':
          _track.appendChild(el('h1', cls: 'headline', text: text));
        case 'h2' || 'h3':
          _track.appendChild(el('h2', cls: 'privacy-h2', text: text));
        case 'li':
          _track.appendChild(el('p', cls: 'body privacy-li', text: text));
        case 'table':
          final rows = [for (final r in raw['rows'] as List? ?? const []) [for (final c in r as List) '$c']];
          if (rows.isEmpty) continue;
          final head = rows.first;
          for (final row in rows.skip(1)) {
            _track.appendChild(div('privacy-row', [
              el('p', cls: 'privacy-row-title', text: row.first),
              for (var i = 1; i < row.length; i++)
                if (row[i].isNotEmpty)
                  el('p', cls: 'body', children: [el('span', cls: 'privacy-label', text: i < head.length ? '${head[i]}: ' : ''), web.Text(row[i])]),
            ]));
          }
        default:
          _track.appendChild(el('p', cls: 'body', text: text));
      }
    }
    _track.appendChild(div('privacy-delete', [el('p', cls: 'body', text: l10n.privacyDeleteData)]));
    _zone.render();
  }
}
