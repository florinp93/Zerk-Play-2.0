import 'package:web/web.dart' as web;

import '../../../lib/ui/core/age_rating.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/core/emby/models/media_source.dart';
import '../../../lib/data/details_model.dart';
import '../../../lib/data/title_text.dart';
import '../../../lib/data/folders.dart';
import '../../../lib/data/seerr_api.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/track_labels.dart';
import '../../../lib/playback/versions.dart';
import '../../../lib/ui/core/artwork.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../cards.dart';
import '../dom.dart';

import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import '../widgets.dart';
import 'title_page.dart';

List<String?> standardMeta(L10n l10n, EmbyItem item) => [
      if (!item.isEpisode) item.productionYear?.toString(),
      if (item.isEpisode && item.premiereDate != null) formatDate(l10n, item.premiereDate!),
      formatRuntime(l10n, item.runtime),
      AgeRating.local(item.officialRating, l10n.localeName),
      endsAt(l10n, item.runtime, position: item.resumePosition),
    ];

class DetailsPage extends TitlePage {
  DetailsPage(super.s, super.l10n, this._itemId, super.actions, {EmbyItem? initial}) : _m = DetailsModel(s, initial: initial) {
    _m.addListener(rebuild);
    rebuild();
    _load();
  }

  final String _itemId;
  final DetailsModel _m;

  @override
  List<String> get order => const ['actions', 'siblings', 'collection-button', 'collection-films', 'chapters', 'cast', 'extras', 'tags', 'similar'];

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _m.dispose();
  }

  void _load() {
    _m.load(_itemId).then((item) {
      if (item != null) Nav.focusFirst(this);
    });
  }

  @override
  void fill(Put put) {
    final item = _m.item;
    if (item == null) {
      final error = _m.error;
      if (error == null) {
        put('loading', '', (_) => loading());
      } else {
        put('error', '$error', (z) => errorView(z, l10n.couldNotLoadTitle, error, () {
              _m.error = null;
              rebuild();
              _load();
            }));
      }
      return;
    }
    showBackdrop(s.catalog.backdrop(item, width: 1280) ?? s.catalog.landscape(item, width: 1280));
    final source = _m.source;
    final r = _m.ratings;
    put('title', [item.id, item.communityRating, item.officialRating, item.runTimeTicks, item.playbackPositionTicks, source?.id, r?.critics, r?.audience].join('|'),
        (_) => titleBlock(item, meta: standardMeta(l10n, item), ratings: r, version: source == null ? null : VersionInfo(source)));
    if (item.tagline != null) put('tagline', item.tagline!, (_) => el('p', cls: 'tagline', text: item.tagline));
    if (item.overview != null) put('overview', item.overview!, (_) => el('p', cls: 'details-overview', text: item.overview));
    put(
        'actions',
        [item.id, item.isPlayed, item.isFavorite, item.playbackPositionTicks, item.mediaSources.length, source?.id, _m.audio, _m.subtitle, s.profiles.inList(item), _m.canReport]
            .join('|'),
        (z) => _actions(item, z));
    final techUnder = s.settings.techInfoPlacement == TechInfoPlacement.underButtons;
    if (source != null && techUnder) put('tech', source.id, (_) => _techInfo(source));
    if (_m.siblings.length > 1) put('siblings', '${item.id}|${_m.siblings.length}', (z) => _siblings(item, z));
    if (_m.collection case final col?) {
      put('collection', '${col.collection.id}|${col.films.length}|${_m.collectionRequestable.length}', (z) => _collection(item, col, z));
    }
    if (_m.chapters.length > 1 && _m.chapters.any((c) => c.isNamed || c.imageTag != null)) {
      put('chapters', '${item.id}|${_m.chapters.length}', (z) => _chapters(item, z));
    }
    put('cast', '${item.id}|${item.people.length}|${s.settings.roundCast}', (z) => castRow(item.people, z));
    if (_m.specials.isNotEmpty) put('extras', '${item.id}|${_m.specials.length}', (z) => _extras(z));
    if (_m.tags.isNotEmpty) put('tags', '${_m.tags.length}', (z) => tagsRow(_m.tags, z));
    if (_m.similar.isNotEmpty) put('similar', '${_m.similar.length}', (z) => similarRow(_m.similar, z));
    if (source != null && !techUnder) put('tech', source.id, (_) => _techInfo(source));
  }

  void _play(EmbyItem item, {Duration? start}) {
    UiSounds.play(UiSound.select);
    actions
        .play(item, start: start, mediaSourceId: _m.source?.id, audioIndex: _m.audio, subtitleIndex: _m.subtitle ?? -1)
        .then((last) {
      if (last != null && !_disposed) _m.load(last.id);
    });
  }

  web.HTMLElement _actions(EmbyItem item, Zones zones) {
    final resume = item.resumePosition;
    final source = _m.source;
    final audio = source == null || _m.audio == null ? null : source.streamByIndex(_m.audio!);
    final sub = source == null || _m.subtitle == null ? null : source.streamByIndex(_m.subtitle!);
    return actionStrip(zones, [
      if (item.isPlayable)
        (
          tvButton(Ic.play, resume != null ? l10n.resumeTimeLeft(formatRuntime(l10n, (item.runtime ?? resume) - resume) ?? '') : l10n.play,
              primary: true),
          () => _play(item),
        ),
      if (resume != null) (tvButton(Ic.replay, l10n.fromBeginning, collapsed: true), () => _play(item, start: Duration.zero)),
      if (item.mediaSources.length > 1) (tvButton(Ic.layers, source == null ? l10n.version : VersionInfo(source).label), _pickVersion),
      if ((source?.subtitleStreams.length ?? 0) > 0)
        (
          tvButton(
              Ic.subtitles,
              sub == null
                  ? l10n.subtitlesOff
                  : sub.isForced
                      ? l10n.forcedTrack(TrackLabels.title(sub, l10n))
                      : TrackLabels.title(sub, l10n)),
          _pickSubtitle,
        ),
      if (item.isMovie) ?myListButton(item),
      if (overviewIsLong(item.overview)) synopsisButton(item.name, item.overview!),
      if ((source?.audioStreams.length ?? 0) > 1)
        (
          tvButton(Ic.graphicEq, audio == null ? l10n.audio : '${TrackLabels.title(audio, l10n)} · ${TrackLabels.audioCodec(audio)}',
              collapsed: true),
          _pickAudio,
        ),
      (
        tvButton(item.isPlayed ? Ic.checkCircle : Ic.checkCircleOutline, item.isPlayed ? l10n.watched : l10n.markWatched),
        () => _m.toggleWatched().then((ok) => ok ? null : UiSounds.play(UiSound.error)),
      ),
      (
        tvButton(item.isFavorite ? Ic.favorite : Ic.favoriteBorder, l10n.favorite, collapsed: true),
        () => _m.toggleFavorite().then((ok) => ok ? null : UiSounds.play(UiSound.error)),
      ),
      if (item.isEpisode && item.seriesId != null)
        (tvButton(Ic.tv, l10n.goToSeries, collapsed: true), () => actions.openSeries(item.seriesId!, item.id)),
      if (canReport && _m.canReport)
        (
          tvButton(Ic.reportProblem, l10n.reportProblem, collapsed: true),
          () => _m.problemTarget().then(reportProblem, onError: (Object _) => UiSounds.play(UiSound.error)),
        ),
    ]);
  }

  void _pickVersion() {
    final item = _m.item!;
    panel<MediaSourceInfo>(l10n.version, [
      for (final src in item.mediaSources)
        PanelOption(
          value: src,
          title: VersionInfo(src).label,
          subtitle: VersionInfo(src).summary,
          selected: src.id == _m.source?.id,
          iconCode: VersionInfo(src).is4k ? Ic.fourK : Ic.hd,
        ),
    ], _m.chooseVersion);
  }

  void _pickAudio() {
    final src = _m.source;
    if (src == null) return;
    panel<int>(l10n.audio, [
      for (final a in src.audioStreams)
        PanelOption(value: a.index, title: TrackLabels.title(a, l10n), subtitle: TrackLabels.detail(a, l10n), selected: a.index == _m.audio),
    ], _m.chooseAudio);
  }

  void _pickSubtitle() {
    final src = _m.source;
    if (src == null) return;
    panel<int>(l10n.subtitles, [
      PanelOption(value: -1, title: l10n.subtitleOff, selected: _m.subtitle == null),
      for (final t in src.subtitleStreams)
        PanelOption(value: t.index, title: TrackLabels.title(t, l10n), subtitle: TrackLabels.detail(t, l10n), selected: t.index == _m.subtitle),
    ], (v) => _m.chooseSubtitle(v < 0 ? null : v));
  }

  web.HTMLElement _siblings(EmbyItem item, Zones zones) => row(
      'siblings',
      MediaRowZone(
        title: item.seasonName ?? l10n.episodes,
        items: _m.siblings,
        cardWidth: landscapeWidth,
        areaHeight: landscapeWidth * 9 / 16 + 90,
        left: pageLeft,
        build: (data, i) {
          final e = data as EmbyItem;
          return cards.landscape(e,
              title: episodeListTitle(l10n, e, marksSpecials: _m.siblings.any((o) => o.parentIndexNumber != 0)), subtitle: e.id == item.id ? l10n.nowShowing : formatRuntime(l10n, e.runtime))
            ..px('top', 12);
        },
        onActivateItem: (data) {
          final e = data as EmbyItem;
          if (e.id != item.id && !e.isVirtual) actions.replace(e);
        },
      ),
      zones);

  web.HTMLElement _extras(Zones zones) => row(
      'extras',
      MediaRowZone(
        title: l10n.foldersExtras,
        items: _m.specials,
        cardWidth: landscapeWidth,
        areaHeight: landscapeWidth * 9 / 16 + 90,
        left: pageLeft,
        build: (data, i) {
          final e = data as EmbyItem;
          return cards.landscape(e, title: displayName(e), subtitle: formatRuntime(l10n, e.runtime))..px('top', 12);
        },
        onActivateItem: (data) {
          final e = data as EmbyItem;
          UiSounds.play(UiSound.select);
          actions.play(e, start: e.resumePosition);
        },
      ),
      zones);

  web.HTMLElement _collection(EmbyItem current, CollectionOf col, Zones zones) {
    const cardW = 150.0;
    final c = col.collection;
    int year(Object o) => switch (o) {
          EmbyItem f => f.productionYear ?? f.premiereDate?.year ?? 9999,
          SeerrMedia m => m.year ?? 9999,
          _ => 9999,
        };
    final indexed = <Object>[...col.films, ..._m.collectionRequestable].indexed.toList()
      ..sort((a, b) {
        final byYear = year(a.$2).compareTo(year(b.$2));
        return byYear != 0 ? byYear : a.$1.compareTo(b.$1);
      });
    final entries = [for (final (_, o) in indexed) o];
    final years = [
      for (final f in col.films) ?(f.productionYear ?? f.premiereDate?.year),
      for (final m in _m.collectionRequestable) ?m.year,
    ]..sort();
    final span = years.isEmpty ? null : (years.first == years.last ? '${years.first}' : '${years.first} – ${years.last}');
    final owned = col.films.length;
    final total = col.total;
    final size = total != null && total > owned ? l10n.filmsOwnedOfTotal(owned, total) : l10n.filmCount(owned);
    final backdrop = s.catalog.backdrop(c, width: 1280) ?? s.catalog.landscape(c, width: 1280) ?? s.catalog.backdrop(current, width: 1280);
    final logo = s.catalog.logo(c, width: 640);
    final name = el('div', cls: 'headline coll-name', text: c.name);
    final view = tvButton(Ic.collections, l10n.viewCollection);
    zones.add(('collection-button', ElementsZone([view], onActivate: (_) => actions.open(c))));
    final films = MediaRowZone(
      title: '',
      items: entries,
      cardWidth: cardW,
      areaHeight: cardW * 1.5 + 74,
      left: 56,
      build: (data, i) => data is SeerrMedia
          ? cards.requestPoster(data, width: cardW)
          : cards.poster(data as EmbyItem, width: cardW, marked: data.id == current.id ? l10n.nowViewing : null),
      onActivateItem: (data) => data is EmbyItem && data.id == current.id ? focusKey('actions') : actions.open(data),
    )..live = true;
    final at = entries.indexWhere((f) => f is EmbyItem && f.id == current.id);
    if (at >= 4) films.index = at - 1;
    zones.add(('collection-films', films));
    return div('collection-highlight', [
      if (backdrop != null) img(backdrop, cls: 'coll-backdrop'),
      div('coll-shade'),
      div('coll-head', [
        el('div', cls: 'eyebrow', text: l10n.partOfCollection),
        logo == null ? name : netImage(logo, name, cls: 'coll-hero-logo'),
        metaLine([size, span]),
        view,
      ]),
      div('coll-films', [films.root]),
    ]);
  }

  web.HTMLElement _chapters(EmbyItem item, Zones zones) {
    const width = 320.0;
    String clock(Duration d) {
      String two(int v) => v.toString().padLeft(2, '0');
      final h = d.inHours, m = d.inMinutes % 60, sec = d.inSeconds % 60;
      return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
    }

    return row(
        'chapters',
        MediaRowZone(
          title: l10n.chapters,
          items: _m.chapters,
          cardWidth: width,
          areaHeight: width * 9 / 16 + 96,
          left: pageLeft,
          build: (data, i) {
            final ch = data as ChapterInfo;
            final title = ch.name ?? l10n.chapterNumber('${i + 1}');
            return div('card landscape chapter', [
              cards.frame([netImage(s.playback.chapterImage(item.id, ch, width: 640), titleArt(title, iconCode: Ic.bookmark))]),
              cards.caption(title, clock(ch.start), always: true),
            ])
              ..px('top', 12);
          },
          onActivateItem: (data) => _play(item, start: (data as ChapterInfo).start),
        ),
        zones);
  }

  web.HTMLElement _techInfo(MediaSourceInfo source) {
    final v = VersionInfo(source);
    return el('p', cls: 'tech-info', text: [
      v.summary,
      ?v.bitrate,
      ?source.container?.toUpperCase(),
      ?source.path?.split(RegExp(r'[\\/]')).last,
    ].join('   ·   '));
  }
}
