import 'dart:math' as math;

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/details_model.dart';
import '../../../lib/data/recommendations.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/data/tag_titles.dart';
import '../../../lib/data/title_ratings.dart';
import '../../../lib/data/title_tags.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/live_session.dart';
import '../../../lib/playback/versions.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';

import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';

const double pageLeft = contentLeft;

String? endsAt(L10n l10n, Duration? runtime, {Duration? position}) {
  if (runtime == null || runtime.inMinutes <= 0) return null;
  final end = DateTime.now().add(runtime - (position ?? Duration.zero));
  return l10n.endsAt('${end.hour.toString().padLeft(2, '0')}:${end.minute.toString().padLeft(2, '0')}');
}

String formatDate(L10n l10n, DateTime d) => '${d.day} ${l10n.monthsShort.split(' ')[d.month - 1]} ${d.year}';

bool overviewIsLong(String? text) => text != null && text.length > 260;

class PageActions {
  const PageActions(
      {required this.open,
      required this.openSeries,
      required this.replace,
      required this.push,
      required this.toast,
      required this.pop,
      required this.play,
      required this.playLive});

  final void Function(Object data) open;
  final void Function(String seriesId, String focusEpisodeId) openSeries;
  final void Function(Object data) replace;
  final void Function(Page page) push;
  final void Function(String text) toast;
  final void Function() pop;
  final Future<EmbyItem?> Function(EmbyItem item,
      {Duration? start, String? mediaSourceId, int? audioIndex, int? subtitleIndex, List<EmbyItem> queue}) play;
  final Future<void> Function(LiveShare share, {ZapList? zap, int channel}) playLive;
}

typedef Zones = List<(String, Zone)>;

typedef Put = void Function(String key, String sig, web.HTMLElement Function(Zones zones) build);

typedef Action = (web.HTMLElement, void Function());

class _Part {
  _Part(this.sig, this.element, this.zones);

  final String sig;
  final web.HTMLElement element;
  final Zones zones;
}

abstract class TitlePage extends Page {
  TitlePage(this.s, this.l10n, this.actions, {double top = 216})
      : cards = Cards(s, l10n),
        super(div('page details')) {
    _content.px('padding-top', top);
    root
      ..appendChild(_backdrop)
      ..appendChild(div('details-viewport', [_content]));
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final Cards cards;
  final _backdrop = div('details-backdrop');
  final _content = div('details-content');
  Uri? _backdropUrl;
  var _parts = <String, _Part>{};
  final zoneMap = <String, Zone>{};
  final _sections = <Zone, web.HTMLElement>{};
  double _scroll = 0;

  List<String> get order;

  void fill(Put put);

  @override
  List<Zone> get zones => [
        for (final key in order)
          if (zoneMap[key] case final z?) z,
      ];

  @override
  bool get hasRail => false;

  void rebuild() {
    final focusedKey = zoneMap.entries.where((e) => e.value == current).map((e) => e.key).firstOrNull;
    final previous = Map.of(zoneMap);
    final next = <String, _Part>{};
    fill((key, sig, build) {
      final old = _parts[key];
      if (old != null && old.sig == sig) {
        next[key] = old;
      } else {
        final zones = <(String, Zone)>[];
        next[key] = _Part(sig, build(zones), zones);
      }
    });
    _parts = next;
    _content.clear();
    zoneMap.clear();
    _sections.clear();
    for (final part in next.values) {
      _content.appendChild(part.element);
      for (final (key, zone) in part.zones) {
        zoneMap[key] = zone;
        _sections[zone] = part.element;
        final old = previous[key];
        if (old != null && old != zone && old.visited && zone.count > 0) {
          zone
            ..index = math.min(old.index, zone.count - 1)
            ..visited = true;
        }
      }
    }
    final keep = focusedKey == null ? null : zoneMap[focusedKey];
    if (keep == current && keep != null) return;
    current = null;
    if (!active) {
      current = keep;
      return;
    }
    if (keep != null) {
      Nav.focusZone(this, keep);
    } else if (focusedKey != null) {
      Nav.focusFirst(this);
    }
  }

  void focusKey(String key) {
    final zone = zoneMap[key];
    if (zone != null) Nav.focusZone(this, zone);
  }

  void showBackdrop(Uri? url) {
    if (url == _backdropUrl) return;
    _backdropUrl = url;
    _backdrop.clear();
    if (url != null) _backdrop.appendChild(img(url, cls: 'drift'));
    _backdrop.appendChild(div('scrim'));
  }

  web.HTMLElement loading() => div('details-loading', [
        div('skeleton')..style.cssText = 'position:relative;width:520px;height:120px',
        div('skeleton')..style.cssText = 'position:relative;width:420px;height:28px;margin-top:24px;border-radius:6px',
        div('skeleton')..style.cssText = 'position:relative;width:900px;height:90px;margin-top:24px;border-radius:8px',
      ]);

  web.HTMLElement errorView(Zones zones, String title, Object error, void Function() retry) {
    final button = tvButton(Ic.refresh, l10n.tryAgain);
    zones.add(('actions', ElementsZone([button], onActivate: (_) => retry())));
    return div('details-error', [el('h2', cls: 'headline', text: title), el('p', cls: 'body', text: '$error'), supportLine(l10n), button]);
  }

  web.HTMLElement titleBlock(EmbyItem item, {required List<String?> meta, TitleRatings? ratings, VersionInfo? version}) {
    final title = item.isEpisode ? (item.seriesName ?? item.name) : item.name;
    final logo = s.catalog.logo(item);
    final titleText = el('div', cls: 'details-title', text: title);
    return div('title-block', [
      logo == null ? titleText : netImage(logo, titleText, cls: 'details-logo'),
      if (item.isEpisode) el('div', cls: 'episode-line', text: [item.episodeCode, item.name].whereType<String>().join('  ·  ')),
      metaLine(meta, leading: [
        if (item.communityRating != null && s.settings.showsRating(RatingSource.community)) ratingPill(item.communityRating!)
      ])
        ..appendChild(criticScores(ratings, s.settings)),
      if (version != null)
        mediaBadges(version, trailing: [
          if (item.mediaSources.length > 1) pill(l10n.versionCount(item.mediaSources.length), color: 'var(--accent)'),
        ]),
    ]);
  }

  web.HTMLElement actionStrip(Zones zones, List<Action> buttons, {double left = pageLeft}) {
    final track = div('strip-track', [for (final b in buttons) b.$1])..px('left', left);
    zones.add(('actions', StripZone([for (final b in buttons) b.$1], track: track, left: left, onActivate: (i) => buttons[i].$2())));
    return div('actions', [track]);
  }

  Action? myListButton(EmbyItem item) {
    final profiles = s.profiles;
    if (profiles.profile == null || !profiles.canList(item)) return null;
    return (tvButton(profiles.inList(item) ? Ic.check : Ic.add, l10n.myList, collapsed: true), () => _toggleList(item));
  }

  Future<void> _toggleList(EmbyItem item) async {
    final listed = s.profiles.inList(item);
    try {
      await s.profiles.toggle(item);
      actions.toast(listed ? l10n.myListRemoved : l10n.myListAdded);
      rebuild();
    } catch (_) {
      UiSounds.play(UiSound.error);
      actions.toast(l10n.profileSaveFailed);
    }
  }

  Action synopsisButton(String title, String text) =>
      (tvButton(Ic.notes, l10n.fullSynopsis, collapsed: true), () => actions.push(SynopsisPage(title, text)));

  bool get canReport => s.seerr?.canRedownload ?? false;

  void reportProblem(ProblemTarget? target) {
    final seerr = s.seerr;
    if (target == null || seerr == null) return;
    final season = target.season;
    actions.push(ConfirmPage(
      iconCode: Ic.reportProblem,
      title: l10n.reportProblem,
      body: season == null ? l10n.reportMovieBody(target.title) : l10n.reportSeasonBody(target.title, season),
      cancel: l10n.cancel,
      confirm: l10n.reportConfirm,
      confirmIcon: Ic.restart,
      onDone: (confirmed) async {
        actions.pop();
        if (!confirmed) return;
        UiSounds.play(UiSound.select);
        try {
          await seerr.redownload(target.tmdbId, season == null ? SeerrMediaType.movie : SeerrMediaType.tv,
              season: season, tvdbId: target.tvdbId);
          actions.toast(l10n.reportSent);
          s.markLibraryChanged();
        } catch (e) {
          UiSounds.play(UiSound.error);
          actions.toast(l10n.reportFailed(e is SeerrException ? e.message : '$e'));
        }
      },
    ));
  }

  void panel<T>(String title, List<PanelOption<T>> options, void Function(T value) chosen) {
    actions.push(SidePanelPage<T>(title, options, (value) {
      UiSounds.play(UiSound.select);
      actions.pop();
      chosen(value);
    }));
  }

  web.HTMLElement row(String key, MediaRowZone zone, Zones zones) {
    zone.live = true;
    zones.add((key, zone));
    return div('details-row', [zone.root]);
  }

  web.HTMLElement castRow(List<Person> people, Zones zones) {
    final cast = people.where((p) => p.type == 'Actor' || p.type == 'GuestStar').take(24).toList();
    final directors = people.where((p) => p.type == 'Director').toList();
    final shown = [...directors.take(1), ...cast];
    if (shown.isEmpty) return div('');
    final round = s.settings.roundCast;
    return row(
        'cast',
        MediaRowZone(
          title: l10n.castAndCrew,
          items: shown,
          cardWidth: 150,
          areaHeight: round ? 260 : 330,
          left: pageLeft,
          build: (data, i) {
            final p = data as Person;
            final initials = p.name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join().toUpperCase();
            return div('card person', [
              div(round ? 'frame round' : 'frame portrait', [netImage(s.catalog.personPhoto(p), div('initials', [el('span', text: initials)]))]),
              el('div', cls: 'person-name', text: p.name),
              el('div', cls: 'person-role', text: p.type == 'Director' ? l10n.director : (p.role ?? '')),
            ]);
          },
          onActivateItem: actions.open,
        ),
        zones);
  }

  web.HTMLElement tagsRow(List<TitleTag> tags, Zones zones) {
    final chips = [
      for (final tag in tags)
        el('button', cls: 'tag-chip', children: [icon(tag.isKeyword ? Ic.sell : Ic.category), el('span', text: tagLabel(l10n, tag))])
          ..tabIndex = -1,
    ];
    final track = div('strip-track', chips);
    zones.add(('tags', StripZone(chips, track: track, left: pageLeft, onActivate: (i) => actions.open(tags[i]))));
    return div('details-strip', [el('h2', cls: 'row-title static', text: l10n.tags), div('strip-viewport', [track])]);
  }

  web.HTMLElement similarRow(MixedItems items, Zones zones) => row(
      'similar',
      MediaRowZone(
        title: l10n.moreLikeThis,
        items: items,
        cardWidth: posterWidth,
        areaHeight: cardAreaHeight(CardStyle.poster),
        left: pageLeft,
        build: (data, i) => cards.mixed(data, CardStyle.poster, i + 1)..px('top', 12),
        onActivateItem: actions.open,
      ),
      zones);

  @override
  void zoneFocused(Zone zone) {
    final section = _sections[zone];
    if (section == null) return;
    if (zone == zoneMap['actions']) {
      _scroll = 0;
    } else {
      final top = section.offsetTop.toDouble();
      final bottom = top + section.offsetHeight;
      const margin = 140.0, view = 1080.0;
      if (top - _scroll < margin) _scroll = top - margin;
      if (bottom - _scroll > view - margin) _scroll = bottom - view + margin;
      _scroll = math.max(0, _scroll);
    }
    _content.moveTo(0, -_scroll);
  }
}
