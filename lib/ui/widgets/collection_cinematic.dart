import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/card_marks.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'net_image.dart';

class CinematicCollectionCard extends StatelessWidget {
  const CinematicCollectionCard({
    super.key,
    required this.item,
    required this.width,
    this.onSelect,
    this.onFocus,
    this.autofocus = false,
  });

  static const aspect = 0.46;

  final EmbyItem item;
  final double width;
  final VoidCallback? onSelect;
  final VoidCallback? onFocus;
  final bool autofocus;

  static final _members = <String, Future<List<EmbyItem>>>{};

  static Future<List<EmbyItem>> _membersOf(AppServices s, EmbyItem c) {
    final key = '${s.janus.session.serverUrl}|${c.id.isNotEmpty ? c.id : 'tmdb:${c.tmdbId}'}';
    return _members.putIfAbsent(key, () => s.catalog.collectionItems(c).catchError((Object _) {
          _members.remove(key);
          return const <EmbyItem>[];
        }));
  }

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.read(context);
    final catalog = services.catalog;
    final height = width * aspect;
    final logo = catalog.logo(item, width: (width * 0.8).round());
    final owned = item.childCount ?? item.recursiveItemCount ?? 0;
    final total = item.id.isEmpty ? (item.recursiveItemCount ?? owned) : owned;
    final l10n = context.l10n;
    final titleText = Text(shortName(item.name),
        maxLines: 2, overflow: TextOverflow.ellipsis, style: Zt.headline.copyWith(fontSize: height * 0.11, fontWeight: FontWeight.w800, height: 1.02));
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect,
      onFocusChange: (f) => f ? onFocus?.call() : null,
      builder: (context, focused) => FocusFrame(
        focused: focused,
        scale: 1.04,
        radius: Zs.radiusLarge,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            _Backdrop(item: item, width: width, height: height, members: _membersOf(services, item)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xF2000000), Color(0xB3000000), Color(0x1A000000)],
                  stops: [0, 0.42, 0.85],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment(0, 0.1),
                  colors: [Color(0xCC000000), Color(0x00000000)],
                ),
              ),
            ),
            Positioned(
              right: width * 0.03,
              bottom: 0,
              width: width * 0.46,
              height: height * 0.78,
              child: FutureBuilder<List<EmbyItem>>(
                future: _membersOf(services, item),
                builder: (context, snap) => _Posters(items: snap.data ?? const [], height: height * 0.62),
              ),
            ),
            Positioned(
              left: width * 0.045,
              top: height * 0.1,
              bottom: height * 0.1,
              width: width * (Phone.on ? 0.5 : 0.48),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(
                  l10n.collectionEyebrow.toUpperCase(),
                  style: Zt.caption.copyWith(
                    fontSize: height * 0.045,
                    fontWeight: FontWeight.w700,
                    letterSpacing: height * 0.012,
                    color: Zc.accentLabel,
                  ),
                ),
                SizedBox(height: height * 0.035),
                if (logo != null)
                  SizedBox(
                    height: height * 0.3,
                    width: width * 0.42,
                    child: NetImage(url: logo, fit: BoxFit.contain, alignment: Alignment.bottomLeft, fallback: titleText),
                  )
                else
                  titleText,
                SizedBox(height: height * 0.05),
                FutureBuilder<List<EmbyItem>>(
                  future: _membersOf(services, item),
                  builder: (context, snap) => Text(
                    [
                      total > owned ? l10n.filmsOwnedOfTotal(owned, total) : l10n.filmCount(owned),
                      ?_years(snap.data ?? const []),
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Zt.meta.copyWith(fontSize: height * 0.052, color: Zc.textMuted),
                  ),
                ),
                if (total > 1) ...[
                  SizedBox(height: height * 0.04),
                  _Owned(owned: owned, total: total, width: width * 0.26, height: math.max(4, height * 0.018)),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static final _suffix = RegExp(r'\s*[-–:]?\s*(collection|colecția|colectia|sammlung|filmreihe|saga|colección|kolekcja)\s*$',
      caseSensitive: false);
  static final _prefix = RegExp(r'^\s*(colecția|colectia)\s+', caseSensitive: false);

  static String shortName(String name) {
    final s = name.replaceFirst(_suffix, '').replaceFirst(_prefix, '').trim();
    return s.isEmpty ? name : s;
  }

  static String? _years(List<EmbyItem> items) {
    final years = [for (final i in items) ?(i.productionYear ?? i.premiereDate?.year)]..sort();
    if (years.isEmpty) return null;
    return years.first == years.last ? '${years.first}' : '${years.first} – ${years.last}';
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.item, required this.width, required this.height, required this.members});

  final EmbyItem item;
  final double width;
  final double height;
  final Future<List<EmbyItem>> members;

  @override
  Widget build(BuildContext context) {
    final catalog = AppServicesScope.read(context).catalog;
    final w = (width * 1.4).round();
    Widget image(Uri? url) =>
        NetImage(url: url, width: width, height: height, fallback: const ColoredBox(color: Zc.surfaceHigh));
    final own = catalog.backdrop(item, width: w) ?? catalog.landscape(item, width: width);
    if (own != null) return image(own);
    return FutureBuilder<List<EmbyItem>>(
      future: members,
      builder: (context, snap) => image(snap.data?.map((m) => catalog.backdrop(m, width: w)).nonNulls.firstOrNull),
    );
  }
}

class _Owned extends StatelessWidget {
  const _Owned({required this.owned, required this.total, required this.width, required this.height});

  final int owned;
  final int total;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final n = math.min(total, 12);
    final filled = (owned / total * n).round();
    return SizedBox(
      width: width,
      height: height,
      child: Row(children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) SizedBox(width: height),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: i < filled ? Zc.accent : Colors.white.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(height / 2),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Posters extends StatelessWidget {
  const _Posters({required this.items, required this.height});

  final List<EmbyItem> items;
  final double height;

  @override
  Widget build(BuildContext context) {
    final catalog = AppServicesScope.read(context).catalog;
    final shown = items.where((i) => catalog.poster(i) != null).take(Phone.on ? 3 : 4).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final w = height / 1.5;
    final step = w * 0.62;
    return Stack(clipBehavior: Clip.none, children: [
      for (var i = shown.length - 1; i >= 0; i--)
        Positioned(
          right: (shown.length - 1 - i) * step,
          bottom: height * 0.12 + (i.isEven ? 0 : height * 0.06),
          child: Transform.rotate(
            angle: (i - (shown.length - 1) / 2) * 0.035,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(CardMarks.rounded ? 8 : 0),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 1.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(CardMarks.rounded ? 7 : 0),
                child: NetImage(url: catalog.poster(shown[i], width: w), width: w, height: height),
              ),
            ),
          ),
        ),
    ]);
  }
}
