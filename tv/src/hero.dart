import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../lib/app/app_services.dart';
import '../../lib/app/app_settings.dart';
import '../../lib/core/emby/models/emby_item.dart';
import '../../lib/data/release_info.dart';
import '../../lib/data/seerr_api.dart';
import '../../lib/l10n/app_localizations.dart';
import '../../lib/ui/core/age_rating.dart';
import '../../lib/ui/core/artwork.dart';
import 'cards.dart';
import 'dom.dart';

class HeroInfo {
  const HeroInfo({
    required this.key,
    required this.title,
    this.backdrop,
    this.logo,
    this.meta = const [],
    this.rating,
    this.overview,
    this.media,
    this.progress,
    this.badge,
    this.eyebrow,
    this.pill,
    this.steps,
  });

  final String key;
  final String title;
  final Uri? backdrop;
  final Uri? logo;
  final List<String?> meta;
  final double? rating;
  final String? overview;
  final SeerrMedia? media;
  final double? progress;
  final String? badge;
  final String? eyebrow;
  final String? pill;
  final (int, int)? steps;

  HeroInfo withEyebrow(String text) => HeroInfo(
        key: 'spotlight:$key',
        title: title,
        backdrop: backdrop,
        logo: logo,
        meta: meta,
        rating: rating,
        overview: overview,
        media: media,
        progress: progress,
        badge: badge,
        eyebrow: text,
        pill: pill,
        steps: steps,
      );

  static HeroInfo of(L10n l10n, AppServices s, Object data) => switch (data) {
        final EmbyItem item => fromItem(l10n, s, item),
        final SeerrMedia media => fromRequest(l10n, media),
        _ => HeroInfo(key: '$data', title: ''),
      };

  static HeroInfo fromItem(L10n l10n, AppServices s, EmbyItem item) {
    final c = s.catalog;
    final ep = item.isEpisode;
    return HeroInfo(
      key: item.id,
      title: ep ? (item.seriesName ?? item.name) : item.name,
      backdrop: c.backdrop(item, width: 1280) ?? c.landscape(item, width: 1280),
      logo: c.logo(item),
      meta: [
        if (ep) [item.episodeCode, item.name].whereType<String>().join('  '),
        if (!ep) item.productionYear?.toString(),
        if (item.isSeries && item.childCount != null) l10n.seasonCount(item.childCount!),
        if (!item.isSeries) formatRuntime(l10n, item.runtime),
        AgeRating.local(item.officialRating, l10n.localeName),
        if (item.genres.isNotEmpty) item.genres.take(3).join(', '),
      ],
      rating: item.communityRating,
      overview: item.overview,
      progress: item.progress,
      badge: item.resumePosition != null
          ? l10n.timeLeft(formatRuntime(l10n, (item.runtime ?? Duration.zero) - item.resumePosition!) ?? '')
          : null,
    );
  }

  static HeroInfo fromRequest(L10n l10n, SeerrMedia m) => HeroInfo(
        key: m.key,
        title: m.title,
        backdrop: m.backdrop(),
        meta: [m.year?.toString(), m.isTv ? l10n.series : l10n.movie, if (m.genres.isNotEmpty) m.genres.take(3).join(', ')],
        rating: m.voteAverage == null || m.voteAverage == 0 ? null : m.voteAverage,
        overview: m.overview,
        media: m,
      );
}

class Backdrop {
  Backdrop() : root = div('backdrop', [div('scrim')]);

  final web.HTMLElement root;
  web.HTMLElement? _shown;
  Uri? _url;

  void show(Uri? url) {
    if (url == _url) return;
    _url = url;
    final old = _shown;
    if (old != null) {
      old.classList.remove('in');
      Timer(const Duration(milliseconds: 450), () => old.remove());
    }
    if (url == null) {
      _shown = null;
      return;
    }
    final layer = div('backdrop-layer');
    final image = img(url, onError: () => layer.remove());
    layer.appendChild(image);
    root.insertBefore(layer, root.lastChild);
    _shown = layer;
    image.onload = ((web.Event _) => layer.classList.add('in')).toJS;
  }
}

class HeroPanel {
  HeroPanel(this.l10n, this.s) : root = div('hero');

  final L10n l10n;
  final AppServices s;
  final web.HTMLElement root;
  String? _key;

  void show(HeroInfo? info) {
    if (info?.key == _key) return;
    _key = info?.key;
    for (var old = root.firstElementChild; old != null; old = old.nextElementSibling) {
      final leaving = old as web.HTMLElement;
      if (!leaving.classList.contains('leaving')) {
        leaving.classList
          ..add('leaving')
          ..remove('in');
        Timer(const Duration(milliseconds: 220), () => leaving.remove());
      }
    }
    if (info == null) return;
    final title = el('div', cls: 'hero-title', text: info.title);
    final media = info.media;
    final request = media == null ? null : RequestStatuses.of(media);
    final release = media == null ? null : ReleaseInfos.of(media);
    final body = div('hero-body', [
      if (info.eyebrow != null) el('div', cls: 'hero-eyebrow', text: info.eyebrow!.toUpperCase()),
      if (info.pill != null) div('hero-pill', [pill(info.pill!.toUpperCase(), color: 'var(--accent)', textColor: '#fff')]),
      if (request != null) _banner(request, release),
      info.logo == null ? title : netImage(info.logo, title, cls: 'hero-logo'),
      metaLine(info.meta, leading: [if (info.rating != null && s.settings.showsRating(RatingSource.community)) ratingPill(info.rating!)]),
      if (info.badge != null || info.progress != null)
        div('hero-progress', [
          if (info.progress != null) div('hero-bar', [progressBar(info.progress!)]),
          if (info.badge != null) el('span', cls: 'hero-badge', text: info.badge),
        ]),
      if (info.steps case (final done, final total) when total > 1) _steps(done, total),
      if (info.overview != null) el('p', cls: 'hero-overview', text: info.overview),
    ]);
    root.appendChild(body);
    web.window.requestAnimationFrame(((num _) {
      if (!body.classList.contains('leaving')) body.classList.add('in');
    }).toJS);
  }

  web.HTMLElement _steps(int done, int total) {
    final dots = total.clamp(2, 12);
    final lit = (done / total * dots).round().clamp(0, dots);
    return div('hero-steps', [
      for (var i = 0; i < dots; i++) div(i < lit ? 'hero-step lit' : 'hero-step'),
      el('span', cls: 'hero-steps-label', text: l10n.animeWatchedOf(done, total)),
    ]);
  }

  web.HTMLElement _banner(Availability a, ReleaseInfo? release) {
    final (label, color) = requestStatusLabel(l10n, a, release: release);
    final waiting = release?.notOut ?? false;
    final text = switch (a) {
      Availability.pending || Availability.processing when waiting => l10n.bannerAwaitingRelease,
      Availability.none => l10n.bannerNotInLibrary,
      Availability.pending => l10n.bannerPending,
      Availability.processing => l10n.bannerProcessing,
      Availability.downloading => l10n.bannerDownloading,
      Availability.partial => l10n.bannerPartial,
      Availability.available => l10n.inYourLibrary,
      Availability.blocked => l10n.bannerBlocked,
    };
    return div('hero-banner', [
      pill(label, color: color, textColor: 'var(--background)'),
      if (waiting) releasePill(l10n, release),
      el('span', cls: 'banner-text', text: text)..style.color = color,
    ]);
  }
}

web.HTMLElement progressBar(double value) =>
    div('progress', [div('progress-fill')..style.width = '${(value.clamp(0.02, 1.0) * 100).toStringAsFixed(1)}%']);
