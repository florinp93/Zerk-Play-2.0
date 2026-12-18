import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/release_info.dart';
import '../../data/seerr_api.dart';
import '../../l10n/l10n.dart';
import '../core/age_rating.dart';
import '../core/artwork.dart';
import '../theme/tokens.dart';
import '../widgets/cards.dart';
import '../widgets/common.dart';
import '../widgets/net_image.dart';

@immutable
class LogoHeroTag {
  const LogoHeroTag(this.url);

  final Uri url;

  @override
  bool operator ==(Object other) => other is LogoHeroTag && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

@immutable
class HeroInfo {
  const HeroInfo({
    required this.key,
    required this.title,
    this.backdrop,
    this.logo,
    this.meta = const [],
    this.rating,
    this.overview,
    this.request,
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

  final Availability? request;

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
        request: request,
        media: media,
        progress: progress,
        badge: badge,
        eyebrow: text,
      );

  static HeroInfo fromItem(L10n l10n, AppServices s, EmbyItem item, {EmbyItem? series}) {
    final c = s.catalog;
    final ep = item.isEpisode;
    return HeroInfo(
      key: item.id,
      title: ep ? (item.seriesName ?? item.name) : item.name,
      backdrop: c.backdrop(item) ?? c.landscape(item, width: 1280),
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
      badge: item.resumePosition != null ? l10n.timeLeft(formatRuntime(l10n, (item.runtime ?? Duration.zero) - item.resumePosition!) ?? '') : null,
    );
  }

  static HeroInfo fromRequest(L10n l10n, SeerrMedia m) => HeroInfo(
        key: m.key,
        title: m.title,
        backdrop: m.backdrop(),
        meta: [m.year?.toString(), m.isTv ? l10n.series : l10n.movie, if (m.genres.isNotEmpty) m.genres.take(3).join(', ')],
        rating: m.voteAverage == null || m.voteAverage == 0 ? null : m.voteAverage,
        overview: m.overview,
        request: RequestStatuses.of(m),
        media: m,
      );
}

String? formatRuntime(L10n l10n, Duration? d) {
  if (d == null || d.inMinutes <= 0) return null;
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? (m > 0 ? l10n.runtimeHoursMinutes(h, m) : l10n.runtimeHours(h)) : l10n.runtimeMinutes(m);
}

String episodeListTitle(L10n l10n, EmbyItem e, {bool marksSpecials = false}) {
  if (marksSpecials && e.parentIndexNumber == 0) return '${l10n.specialEpisode} - ${e.name}';
  final end = e.indexNumberEnd != null && e.indexNumberEnd != e.indexNumber ? '-${e.indexNumberEnd}' : '';
  return '${e.indexNumber ?? '•'}$end. ${e.name}';
}

double heroHeightOf(HeroSize size, double screenHeight, {required double full}) => switch (size) {
      HeroSize.full => screenHeight * full,
      HeroSize.half => screenHeight * 0.34,
      HeroSize.quarter => screenHeight * 0.25,
      HeroSize.off => 0,
    };

class HeroPanel extends StatelessWidget {
  const HeroPanel({super.key, required this.info, this.size = HeroSize.full});

  final HeroInfo? info;
  final HeroSize size;

  @override
  Widget build(BuildContext context) {
    if (size == HeroSize.off) return const SizedBox.shrink();
    final panel = _panel(context);
    if (size == HeroSize.full) return panel;
    return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.bottomLeft, child: panel);
  }

  Widget _panel(BuildContext context) {
    final i = info;
    final quarter = size == HeroSize.quarter;
    final compact = size != HeroSize.full;
    final gap = quarter ? 10.0 : compact ? 14.0 : 18.0;
    final logoHeight = quarter ? 72.0 : compact ? 100.0 : 130.0;
    final logoWidth = quarter ? 340.0 : compact ? 440.0 : 520.0;
    final title = _Title(i?.title ?? '', compact: quarter);
    return AnimatedSwitcher(
      duration: Zm.normal,
      switchInCurve: Zm.curve,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(position: Tween(begin: const Offset(0.02, 0), end: Offset.zero).animate(anim), child: child),
      ),
      child: i == null
          ? const SizedBox.shrink()
          : SizedBox(
              key: ValueKey(i.key),
              width: 980,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (i.eyebrow != null) ...[
                  Text(i.eyebrow!.toUpperCase(),
                      style: Zt.caption.copyWith(color: Zc.accentLabel, fontWeight: FontWeight.w700, letterSpacing: 2)),
                  SizedBox(height: quarter ? 8 : 12),
                ],
                if (i.pill != null) ...[
                  Pill(i.pill!.toUpperCase(), color: Zc.accent, textColor: Colors.white),
                  SizedBox(height: quarter ? 8 : 12),
                ],
                if (i.request != null) ...[
                  i.media != null
                      ? RequestStateBuilder(media: i.media!, builder: (_, a, r) => _RequestBanner(a, release: r))
                      : _RequestBanner(i.request!),
                  SizedBox(height: quarter ? 10 : 16),
                ],
                if (i.logo != null)
                  Hero(
                    tag: LogoHeroTag(i.logo!),
                    child: SizedBox(
                      height: logoHeight,
                      width: logoWidth,
                      child: NetImage(
                        url: i.logo,
                        width: logoWidth,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomLeft,
                        fallback: title,
                      ),
                    ),
                  )
                else
                  title,
                SizedBox(height: gap),
                MetaLine(i.meta, leading: [if (i.rating != null && AppServicesScope.of(context).settings.showsRating(RatingSource.community)) RatingPill(i.rating!)]),
                if (i.badge != null || i.progress != null) ...[
                  SizedBox(height: quarter ? 10 : 14),
                  Row(children: [
                    if (i.progress != null)
                      SizedBox(width: 220, child: ClipRRect(borderRadius: BorderRadius.circular(3), child: ProgressStrip(i.progress!, height: 6))),
                    if (i.badge != null) ...[const SizedBox(width: 14), Text(i.badge!, style: Zt.caption.copyWith(color: Zc.textMuted))],
                  ]),
                ],
                if (i.steps != null && i.steps!.$2 > 1) ...[
                  SizedBox(height: quarter ? 10 : 14),
                  _Steps(done: i.steps!.$1, total: i.steps!.$2, label: context.l10n.animeWatchedOf(i.steps!.$1, i.steps!.$2)),
                ],
                if (i.overview != null) ...[
                  SizedBox(height: gap),
                  Text(i.overview!,
                      maxLines: quarter || MediaQuery.textScalerOf(context).scale(1) > 1.05 ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: Zt.body),
                ],
              ]),
            ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.done, required this.total, required this.label});

  final int done;
  final int total;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dots = total.clamp(2, 12);
    final lit = (done / total * dots).round().clamp(0, dots);
    return Row(children: [
      for (var i = 0; i < dots; i++)
        Container(
          width: 22,
          height: 5,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(color: i < lit ? Zc.accent : Colors.white24, borderRadius: BorderRadius.circular(3)),
        ),
      const SizedBox(width: 10),
      Text(label, style: Zt.caption.copyWith(color: Zc.textMuted, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text, {this.compact = false});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) => Text(text,
      maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis, style: compact ? Zt.headline : Zt.display);
}

class _RequestBanner extends StatelessWidget {
  const _RequestBanner(this.a, {this.release});

  final Availability a;
  final ReleaseInfo? release;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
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
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Pill(label, color: color, textColor: Zc.background),
      if (waiting) ...[const SizedBox(width: 10), ReleasePill(release)],
      const SizedBox(width: 14),
      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Zt.meta.copyWith(color: color))),
    ]);
  }
}
