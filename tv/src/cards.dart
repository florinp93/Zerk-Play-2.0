import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/app/app_settings.dart';
import '../../lib/core/emby/models/emby_item.dart';
import '../../lib/data/brands.dart';
import '../../lib/data/card_style.dart';
import '../../lib/data/release_info.dart';
import '../../lib/data/seerr_api.dart';
import '../../lib/data/title_ratings.dart';
import '../../lib/data/title_text.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/playback/versions.dart';
import '../../lib/ui/core/artwork.dart';
import 'assets.dart';
import 'dom.dart';
import 'icons.dart';

export '../../lib/data/title_text.dart' show formatRuntime;

const double posterWidth = 200;
const double landscapeWidth = 380;
const double spotlightWidth = 640;
const double rankWidth = 118;
const double collectionWidth = 560;

double cardWidth(CardStyle style) => switch (style) {
      CardStyle.poster => posterWidth,
      CardStyle.ranked => posterWidth + rankWidth,
      CardStyle.landscape => landscapeWidth,
      CardStyle.spotlight => spotlightWidth,
    };

double cardAreaHeight(CardStyle style) => switch (style) {
      CardStyle.poster || CardStyle.ranked => posterWidth * 1.5 + 100,
      CardStyle.landscape => landscapeWidth * 9 / 16 + 100,
      CardStyle.spotlight => spotlightWidth * 9 / 16 + 44,
    };

(String, String) requestStatusLabel(L10n l10n, Availability a, {ReleaseInfo? release}) => switch (a) {
      Availability.pending || Availability.processing when release?.notOut ?? false => (l10n.statusAwaitingRelease, 'var(--cinema)'),
      Availability.none => (l10n.statusRequest, 'var(--request)'),
      Availability.pending || Availability.processing => (l10n.statusRequested, 'var(--accent-label)'),
      Availability.downloading => (l10n.statusDownloading, '#7fd8ff'),
      Availability.partial => (l10n.statusPartial, 'var(--request)'),
      Availability.available => (l10n.statusAvailable, 'var(--success)'),
      Availability.blocked => (l10n.statusUnavailable, 'var(--text-faint)'),
    };

web.HTMLElement pill(String text, {String? color, String? textColor, int? iconCode}) {
  final p = el('span', cls: 'pill', children: [if (iconCode != null) icon(iconCode), el('span', text: text)]);
  if (color != null) p.style.background = color;
  if (textColor != null) p.style.color = textColor;
  return p;
}

web.HTMLElement? releasePill(L10n l10n, ReleaseInfo? r) => switch (r?.stage) {
      ReleaseStage.inCinemas => pill(l10n.releaseInCinemas, iconCode: Ic.theaters, color: 'var(--cinema)', textColor: 'var(--background)'),
      ReleaseStage.upcoming => pill(r!.cinema != null ? l10n.releaseComing(r.cinema!).toUpperCase() : l10n.releaseNotYet,
          iconCode: Ic.event, color: 'var(--cinema)', textColor: 'var(--background)'),
      _ => null,
    };

web.HTMLElement titleArt(String title, {String? subtitle, int iconCode = Ic.movieOutlined}) {
  final hue = (title.hashCode % 360).abs();
  return div('title-art', [
    icon(iconCode),
    if (title.isNotEmpty) el('span', cls: 'art-title', text: title),
    if (subtitle != null) el('span', cls: 'art-sub', text: subtitle),
  ])
    ..style.background = 'linear-gradient(135deg, hsl($hue, 35%, 22%), hsl(${(hue + 40) % 360}, 40%, 12%))';
}

web.HTMLElement netImage(Uri? url, web.HTMLElement fallback, {String cls = ''}) {
  final box = div('net-image $cls', [fallback]);
  if (url != null) {
    late final web.HTMLImageElement image;
    image = img(url, onError: () => image.remove());
    image.onload = ((web.Event _) => fallback.remove()).toJS;
    box.appendChild(image);
  }
  return box;
}

class Cards {
  Cards(this.s, this.l10n);

  final AppServices s;
  final L10n l10n;

  web.HTMLElement frame(List<web.Node?> children, {String cls = ''}) => div('frame $cls', children);

  web.HTMLElement progress(double value, {double height = 5}) =>
      div('progress', [div('progress-fill')..style.width = '${(value.clamp(0.02, 1.0) * 100).toStringAsFixed(1)}%'])
        ..px('height', height);

  web.HTMLElement? statusBadge(EmbyItem item) {
    final unwatched = item.unplayedItemCount ?? 0;
    if (item.isPlayed) return div('corner', [icon(Ic.check)]);
    if ((item.isSeries || item.isSeason) && unwatched > 0) return div('corner', [el('span', text: '$unwatched')]);
    return null;
  }

  web.HTMLElement caption(String title, String? subtitle, {bool always = false}) => div(always ? 'caption always' : 'caption', [
        el('span', cls: 'cap-title', text: title),
        if (subtitle != null) el('span', cls: 'cap-sub', text: subtitle),
      ]);

  static String? _posterSubtitle(EmbyItem i) {
    if (i.isSeries) {
      final y = i.productionYear;
      if (y == null) return null;
      final end = i.endDate?.year;
      return i.status == 'Continuing' ? '$y –' : (end != null && end != y ? '$y – $end' : '$y');
    }
    return i.productionYear?.toString();
  }

  web.HTMLElement sized(web.HTMLElement card, double width) {
    if (width == posterWidth) return card;
    final frame = card.querySelector('.frame') as web.HTMLElement;
    frame
      ..px('width', width)
      ..px('height', width * 1.5);
    (card.querySelector('.caption') as web.HTMLElement)
      ..px('top', width * 1.5 + 18)
      ..px('width', width);
    return card;
  }

  web.HTMLElement? favoriteBadge(EmbyItem item) =>
      item.isFavorite && s.settings.favoriteBadge ? div('fav-badge', [icon(Ic.favorite)]) : null;

  web.HTMLElement chipMark(String text) => div('card-chip', [el('span', text: text)]);

  web.HTMLElement poster(EmbyItem item, {double width = posterWidth, String? marked, String? chip}) {
    final stacked = item.isCollection && s.settings.collectionFrame;
    final count = item.childCount ?? item.recursiveItemCount ?? 0;
    final lift = stacked ? (width * 0.11).clamp(14.0, 26.0) : 0.0;
    final card = sized(
        div('card poster${stacked ? ' stacked' : ''}', [
          if (stacked)
            div('sheets', [
              div('sheet back')..style.margin = '0 ${width * 0.13}px',
              div('sheet front')..style.margin = '0 ${width * 0.065}px',
            ])
              ..px('height', lift),
          frame([
            netImage(s.catalog.poster(item, width: width),
                titleArt(item.name,
                    subtitle: item.productionYear?.toString(),
                    iconCode: item.isSeries ? Ic.tv : item.isCollection ? Ic.collectionsOutlined : Ic.movieOutlined)),
            statusBadge(item),
            favoriteBadge(item),
            if (chip != null && marked == null) chipMark(chip),
            if (marked != null)
              el('div', cls: 'marked', text: marked)
            else if (item.progress != null)
              progress(item.progress!)
            else if (stacked)
              div('coll-strip${width < 180 ? ' compact' : ''}',
                  [icon(Ic.collections), el('span', text: count > 0 ? l10n.filmCount(count) : l10n.collectionTitle)]),
          ]),
          caption(item.name, item.isCollection ? l10n.collectionTitle : _posterSubtitle(item)),
        ]),
        width);
    if (stacked) (card.querySelector('.frame') as web.HTMLElement).px('height', width * 1.5 - lift);
    return card;
  }

  web.HTMLElement requestPoster(SeerrMedia m, {double width = posterWidth}) {
    final availability = RequestStatuses.of(m);
    final release = ReleaseInfos.of(m);
    if (release == null) ReleaseInfos.ensure(s.seerr, m);
    final (label, color) = requestStatusLabel(l10n, availability, release: release);
    final notOut = release?.notOut ?? false;
    return sized(div('card poster request', [
      frame([
        netImage(m.poster(width: width > 200 ? 500 : 342), titleArt(m.title, subtitle: m.year?.toString()), cls: 'tinted'),
        div('request-bar', [
          icon(availability.canRequest ? Ic.addCircle : notOut ? Ic.hourglass : Ic.schedule),
          el('span', text: label),
        ])
          ..style.background = color,
        if (notOut) div('release-corner', [releasePill(l10n, release)]),
      ]),
      caption(m.title, m.year?.toString()),
    ]), width);
  }

  web.HTMLElement landscape(EmbyItem item,
      {String? title, String? subtitle, bool preferEpisodeStill = true, double width = landscapeWidth, String? chip}) {
    final missing = item.isVirtual;
    final card = _landscape(item, title: title, subtitle: subtitle, preferEpisodeStill: preferEpisodeStill, missing: missing, chip: chip);
    if (width == landscapeWidth) return card;
    final height = width * 9 / 16;
    (card.querySelector('.frame') as web.HTMLElement)
      ..px('width', width)
      ..px('height', height);
    (card.querySelector('.play-circle') as web.HTMLElement?)
      ?..px('left', width / 2 - 38)
      ..px('top', height / 2 - 38);
    (card.querySelector('.caption') as web.HTMLElement)
      ..px('top', height + 14)
      ..px('width', width);
    return card;
  }

  web.HTMLElement _landscape(EmbyItem item,
      {String? title, String? subtitle, required bool preferEpisodeStill, required bool missing, String? chip}) {
    return div('card landscape', [
      frame([
        netImage(s.catalog.landscape(item, width: landscapeWidth, preferEpisodeStill: preferEpisodeStill),
            titleArt(item.seriesName ?? item.name, subtitle: item.episodeCode, iconCode: Ic.play), cls: missing ? 'missing' : ''),
        statusBadge(item),
        favoriteBadge(item),
        if (chip != null) chipMark(chip),
        if (missing)
          div('center', [
            pill(item.premiereDate != null && item.premiereDate!.isAfter(DateTime.now()) ? l10n.upcoming : l10n.missing),
          ])
        else
          div('play-circle', [icon(Ic.play)]),
        if (item.progress != null) progress(item.progress!, height: 6),
      ]),
      caption(title ?? item.name, subtitle, always: true),
    ]);
  }

  web.HTMLElement requestLandscape(SeerrMedia m) {
    final availability = RequestStatuses.of(m);
    final release = ReleaseInfos.of(m);
    if (release == null) ReleaseInfos.ensure(s.seerr, m);
    final (label, color) = requestStatusLabel(l10n, availability, release: release);
    return div('card landscape request', [
      frame([
        netImage(m.backdrop(width: 780) ?? m.poster(), titleArt(m.title, subtitle: m.year?.toString()), cls: 'tinted'),
        div('pills', [pill(label, color: color, textColor: 'var(--background)'), if (release?.notOut ?? false) releasePill(l10n, release)]),
      ]),
      caption(m.title, m.year?.toString() ?? '', always: true),
    ]);
  }

  web.HTMLElement ranked(web.HTMLElement card, int rank) => div('card ranked', [
        div('rank', [el('span', cls: 'rank-stroke', text: '$rank'), el('span', cls: 'rank-fill', text: '$rank')]),
        card..classList.remove('card'),
      ]);

  web.HTMLElement spotlight({
    required String title,
    required Uri? backdrop,
    Uri? logo,
    List<String?> meta = const [],
    String? overview,
    SeerrMedia? media,
  }) {
    final availability = media == null ? null : RequestStatuses.of(media);
    final release = media == null ? null : ReleaseInfos.of(media);
    if (media != null && release == null) ReleaseInfos.ensure(s.seerr, media);
    final titleText = el('div', cls: 'spot-title', text: title);
    return div('card spotlight${availability != null ? ' request' : ''}', [
      frame([
        netImage(backdrop, titleArt('', iconCode: Ic.movieOutlined)),
        div('spot-scrim'),
        if (availability != null)
          div('pills', [
            pill(requestStatusLabel(l10n, availability, release: release).$1,
                color: requestStatusLabel(l10n, availability, release: release).$2, textColor: 'var(--background)'),
            if (release?.notOut ?? false) releasePill(l10n, release),
          ]),
        div('spot-body', [
          logo == null ? titleText : netImage(logo, titleText, cls: 'spot-logo'),
          metaLine(meta, cls: 'spot-meta'),
          if (overview != null) el('div', cls: 'spot-overview', text: overview),
        ]),
      ], cls: 'large'),
    ]);
  }

  web.HTMLElement collection(EmbyItem item, {double width = collectionWidth}) {
    final owned = item.childCount ?? item.recursiveItemCount ?? 0;
    final total = item.id.isEmpty ? item.recursiveItemCount : null;
    final size = total != null && total > owned ? l10n.filmsOwnedOfTotal(owned, total) : l10n.filmCount(owned);
    final logo = s.catalog.logo(item, width: 600);
    final name = el('div', cls: 'coll-title', text: item.name);
    return div('card collection', [
      frame([
        netImage(s.catalog.backdrop(item, width: (width * 1.5).round()) ?? s.catalog.landscape(item, width: width),
            titleArt('', iconCode: Ic.collectionsOutlined)),
        div('coll-scrim'),
        div('coll-body', [logo == null ? name : netImage(logo, name, cls: 'coll-logo'), el('div', cls: 'coll-size', text: size)]),
      ], cls: 'large')..px('width', width)..px('height', width * .42),
    ]);
  }

  web.HTMLElement mixed(Object data, CardStyle style, int rank, {String? chip}) {
    if (data is SeerrMedia) {
      return switch (style) {
        CardStyle.poster => requestPoster(data),
        CardStyle.ranked => ranked(requestPoster(data), rank),
        CardStyle.landscape => requestLandscape(data),
        CardStyle.spotlight => spotlight(
            title: data.title,
            backdrop: data.backdrop() ?? data.poster(width: 780),
            meta: [data.year?.toString(), data.genres.take(2).join(', ')],
            overview: data.overview,
            media: data),
      };
    }
    if (data is! EmbyItem) return div('card landscape');
    final item = data;
    return switch (style) {
      CardStyle.poster => poster(item, chip: chip),
      CardStyle.ranked => ranked(poster(item, chip: chip), rank),
      CardStyle.landscape when item.isEpisode => landscape(item,
          title: item.seriesName ?? item.name, subtitle: [item.episodeCode, item.name].whereType<String>().join('  '), chip: chip),
      CardStyle.landscape => landscape(item,
          title: item.name,
          subtitle: [item.productionYear?.toString(), item.genres.firstOrNull].nonNulls.join('  ·  '),
          preferEpisodeStill: false,
          chip: chip),
      CardStyle.spotlight => spotlight(
          title: item.name,
          backdrop: s.catalog.backdrop(item, width: 1280) ?? s.catalog.landscape(item, width: 1280),
          logo: s.catalog.logo(item, width: 500),
          meta: [item.productionYear?.toString(), item.genres.take(2).join(', ')],
          overview: item.overview),
    };
  }

  web.HTMLElement continueWatching(EmbyItem item) {
    final remaining =
        item.resumePosition == null || item.runtime == null ? null : formatRuntime(l10n, item.runtime! - item.resumePosition!);
    return landscape(
      item,
      title: item.isEpisode ? item.seriesName ?? item.name : item.name,
      subtitle: item.isEpisode
          ? [item.episodeCode, item.name].whereType<String>().join('  ')
          : remaining != null
              ? l10n.timeLeft(remaining)
              : item.productionYear?.toString(),
      preferEpisodeStill: false,
    );
  }
}

web.HTMLElement metaLine(List<String?> parts, {List<web.Node> leading = const [], String cls = 'meta'}) {
  final line = div(cls, leading);
  var first = leading.isEmpty;
  for (final t in parts) {
    if (t == null || t.isEmpty) continue;
    if (!first) line.appendChild(el('span', cls: 'dot', text: '  ·  '));
    line.appendChild(el('span', text: t));
    first = false;
  }
  return line;
}

web.HTMLElement ratingPill(double value) =>
    el('span', cls: 'rating', children: [icon(Ic.star), el('span', text: value.toStringAsFixed(1))]);

web.HTMLElement brandMark(Brand brand, double height, {bool muted = false}) =>
    img(asset('assets/assets/brands/${brand.file}.png'), cls: 'brand${brand.tint ? ' tint' : ''}${muted ? ' muted' : ''}')
      ..px('height', height)
      ..px('width', height * brand.aspect);

web.HTMLElement criticScores(TitleRatings? r, AppSettings settings) {
  web.HTMLElement score(web.HTMLElement mark, String value) => el('span', cls: 'score', children: [mark, el('span', text: value)]);
  return el('span', cls: 'critic-scores', children: [
    if (r?.tmdb != null && settings.showsRating(RatingSource.tmdb)) score(brandMark(Brand.tmdb, 22), '${r!.tmdb}%'),
    if (r?.imdb != null && settings.showsRating(RatingSource.imdb)) score(brandMark(Brand.imdb, 22), r!.imdb!.toStringAsFixed(1)),
    if (r?.critics != null && settings.showsRating(RatingSource.tomatoes))
      score(
          el('span', cls: 'rt-mark', children: [
            brandMark(r!.fresh ? Brand.rtFresh : Brand.rtRotten, 24),
            if (r.certified) icon(Ic.verified, cls: 'rt-certified'),
          ]),
          '${r.critics}%'),
    if (r?.audience != null && settings.showsRating(RatingSource.popcorn))
      score(brandMark(Brand.rtAudience, 24, muted: r!.audience! < 60), '${r.audience}%'),
    if (r?.metacritic != null && settings.showsRating(RatingSource.metacritic))
      score(brandMark(Brand.metacritic, 24), '${r!.metacritic}'),
  ]);
}

web.HTMLElement mediaBadges(VersionInfo info, {List<web.HTMLElement> trailing = const []}) {
  final hdr = info.hdr;
  final audio = info.bestAudio;
  web.HTMLElement badge(int code, String label) => el('span', cls: 'badge', children: [icon(code), el('span', text: label)]);
  web.HTMLElement audioMark(String audio) {
    final channels = RegExp(r'\d\.\d$').firstMatch(audio)?.group(0);
    final (brand, height) = switch (audio) {
      'Atmos' => (Brand.dolbyAtmos, 20.0),
      'DTS:X' => (Brand.dtsX, 26.0),
      _ when audio.startsWith('TrueHD') => (Brand.dolbyTrueHd, 26.0),
      _ when audio.startsWith('DTS-HD MA') => (Brand.dtsHdMa, 28.0),
      _ when audio.startsWith('DD+') => (Brand.dolbyDigitalPlus, 26.0),
      _ => (null, 0.0),
    };
    if (brand == null) return badge(channels == '5.1' || channels == '7.1' ? Ic.surroundSound : Ic.speaker, audio);
    return el('span', cls: 'badge', children: [
      brandMark(brand, height),
      if (channels != null && channels != '2.0') el('span', text: channels),
    ]);
  }

  return div('media-badges', [
    icon(switch (info.resolution) { '2160p' => Ic.fourK, '1080p' || '720p' => Ic.hd, _ => Ic.sd }, cls: 'res'),
    if (hdr != null)
      switch (hdr) {
        'Dolby Vision' => brandMark(Brand.dolbyVision, 20),
        'HDR10' => brandMark(Brand.hdr10, 26),
        'HDR10+' => brandMark(Brand.hdr10Plus, 24),
        _ => badge(Ic.hdrOn, hdr),
      },
    if (audio != null) audioMark(audio),
    ...trailing,
  ]);
}

web.HTMLElement tomato({required bool fresh, required bool certified}) {
  final body = fresh ? '#fa320a' : '#0ac855';
  final leaves = fresh ? '<ellipse cx="7.9" cy="3.3" rx="4.4" ry="2" fill="#00912d"/><ellipse cx="14.1" cy="3.3" rx="4.4" ry="2" fill="#00912d"/>' : '';
  final ring = fresh && certified ? '<circle cx="11" cy="11.9" r="9.5" fill="none" stroke="#ffc94d" stroke-width="1.8"/>' : '';
  return el('span', cls: 'tomato')
    ..innerHTML = '<svg width="22" height="22" viewBox="0 0 22 22"><circle cx="11" cy="11.9" r="9.5" fill="$body"/>$leaves$ring</svg>'.toJS;
}

String? releaseNote(L10n l10n, ReleaseInfo? r, {required bool requested}) {
  if (r == null || !r.notOut) return null;
  final digital = r.digital;
  if (requested) return digital != null ? l10n.requestedWaitsDigital(digital) : l10n.requestedWaits;
  return switch (r.stage) {
    ReleaseStage.inCinemas => digital != null ? l10n.noteInCinemasDigital(digital) : l10n.noteInCinemas,
    _ => r.cinema != null ? l10n.noteUpcoming(r.cinema!) : l10n.noteUpcomingNoDate,
  };
}
