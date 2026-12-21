import 'dart:async';
import 'dart:js_interop';

import 'package:intl/intl.dart';
import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/app/screensaver_rules.dart';
import '../../lib/core/emby/models/emby_item.dart';
import '../../lib/data/screensaver_feed.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/ui/core/artwork.dart';
import '../../lib/ui/core/clock_format.dart';
import 'cards.dart' show netImage;
import 'dom.dart';
import 'hero.dart';
import 'player/launch.dart';

class TvScreensaver {
  TvScreensaver(this.s, this.l10n, this.host) {
    _watch.addListener(_onWatch);
    s.addListener(_sync);
    _sync();
  }

  final AppServices s;
  final L10n l10n;
  final web.HTMLElement host;
  late final _watch = IdleWatch(allowed: _allowed);
  web.HTMLElement? _root;
  Backdrop? _backdrop;
  ScreensaverFeed? _feed;
  Timer? _slides;
  Timer? _clock;
  Timer? _finish;
  int _slide = 0;

  static const _shifts = [(0, 0), (-14, 8), (12, -10), (-8, -12), (10, 10)];

  bool get shown => _root != null;

  bool _allowed() => s.isSignedIn && s.settings.onboarded && !playbackActive;

  void _sync() => _watch.delay = screensaverDelay(s.settings.screensaverMinutes);

  void input() => _watch.input();

  bool handleKey() {
    if (!shown) {
      _watch.input();
      return false;
    }
    _watch.input();
    _close();
    return true;
  }

  void playbackEnded() => _watch.input();

  void _onWatch() {
    if (_watch.active && !shown) {
      _open();
    } else if (!_watch.active && shown) {
      _close();
    }
  }

  void _open() {
    _finish?.cancel();
    final backdrop = _backdrop = Backdrop();
    final clock = el('div', cls: 'saver-clock');
    final date = el('div', cls: 'saver-date');
    final title = div('saver-title');
    final layer = div('saver-layer', [div('saver-clock-box', [clock, date]), title]);
    final root = _root = div('screensaver', [backdrop.root, layer]);
    host.appendChild(root);
    void tick() {
      final now = DateTime.now();
      clock.textContent = ClockFormat.time(l10n.localeName, now);
      date.textContent = DateFormat.MMMMEEEEd(l10n.localeName).format(now);
    }

    tick();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => tick());
    final catalog = s.catalog;
    _feed = ScreensaverFeed(
      (limit) async => (await catalog.query(types: const ['Movie', 'Series'], sortBy: 'Random', limit: limit, imageTypes: 'Backdrop')).items,
      usable: (item) => catalog.backdrop(item) != null,
    );
    print('[screensaver] on');
    web.window.requestAnimationFrame(((num _) => root.classList.add('in')).toJS);
    unawaited(_advance(title, layer));
    _slides = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(_advance(title, layer)));
  }

  Future<void> _advance(web.HTMLElement title, web.HTMLElement layer) async {
    final feed = _feed;
    if (feed == null) return;
    final item = await feed.next();
    if (!shown || item == null || feed != _feed) return;
    _slide++;
    _backdrop?.show(s.catalog.backdrop(item, width: 1920));
    final (dx, dy) = _shifts[_slide % _shifts.length];
    layer.style.transform = 'translate(${dx}px, ${dy}px)';
    _renderTitle(title, item);
  }

  void _renderTitle(web.HTMLElement host, EmbyItem item) {
    host.clear();
    final logo = s.catalog.logo(item);
    final name = el('div', cls: 'saver-name', text: item.name);
    host.appendChild(logo == null ? name : netImage(logo, name, cls: 'saver-logo'));
    if (item.productionYear != null) host.appendChild(el('div', cls: 'saver-year', text: '${item.productionYear}'));
  }

  void _close() {
    final root = _root;
    if (root == null) return;
    _root = null;
    _feed = null;
    _slides?.cancel();
    _clock?.cancel();
    print('[screensaver] off');
    root.classList.remove('in');
    _finish = Timer(const Duration(milliseconds: 280), () => root.remove());
  }
}
