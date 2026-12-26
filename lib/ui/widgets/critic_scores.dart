import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/title_ratings.dart';
import '../theme/tokens.dart';
import 'brand_marks.dart';

class CriticScores extends StatefulWidget {
  const CriticScores({super.key, required this.tmdbId, required this.tv}) : item = null;

  const CriticScores.forItem(EmbyItem this.item, {super.key})
      : tmdbId = null,
        tv = false;

  final int? tmdbId;
  final bool tv;
  final EmbyItem? item;

  @override
  State<CriticScores> createState() => _CriticScoresState();
}

class _CriticScoresState extends State<CriticScores> {
  Future<TitleRatings?>? _ratings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ratings ??= _load(AppServicesScope.read(context));
  }

  Future<TitleRatings?> _load(AppServices services) async {
    final item = widget.item;
    if (item == null) {
      final id = widget.tmdbId;
      return id == null ? null : services.titleRatings(id, tv: widget.tv);
    }
    final seriesId = item.seriesId;
    if (!item.isEpisode && !item.isSeason || seriesId == null) {
      final id = item.tmdbId;
      return id == null ? null : services.titleRatings(id, tv: item.isSeries);
    }
    final id = (await services.catalog.seriesTmdbIds({seriesId}))[seriesId];
    return id == null ? null : services.titleRatings(id, tv: true);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppServicesScope.of(context).settings;
    return FutureBuilder(
      future: _ratings,
      builder: (context, snapshot) {
        final r = snapshot.data;
        if (r == null) return const SizedBox.shrink();
        final style = Zt.meta.copyWith(color: Zc.text);
        Widget score(Widget mark, String value) => Padding(
              padding: Phone.on ? const EdgeInsets.only(right: 18) : const EdgeInsets.only(left: 22),
              child: Row(mainAxisSize: MainAxisSize.min, children: [mark, const SizedBox(width: 8), Text(value, style: style)]),
            );
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (r.tmdb != null && settings.showsRating(RatingSource.tmdb))
            score(const BrandMark(Brand.tmdb, height: 22, semanticLabel: 'TMDB'), '${r.tmdb}%'),
          if (r.imdb != null && settings.showsRating(RatingSource.imdb))
            score(const BrandMark(Brand.imdb, height: 22, semanticLabel: 'IMDb'), r.imdb!.toStringAsFixed(1)),
          if (r.critics != null && settings.showsRating(RatingSource.tomatoes))
            score(
              Stack(clipBehavior: Clip.none, children: [
                BrandMark(r.fresh ? Brand.rtFresh : Brand.rtRotten, height: 24, semanticLabel: 'Rotten Tomatoes'),
                if (r.certified)
                  const Positioned(right: -6, bottom: -4, child: Icon(Icons.verified_rounded, size: 14, color: Zc.rating)),
              ]),
              '${r.critics}%',
            ),
          if (r.audience != null && settings.showsRating(RatingSource.popcorn))
            score(BrandMark(Brand.rtAudience, height: 24, muted: r.audience! < 60, semanticLabel: 'Popcornmeter'), '${r.audience}%'),
          if (r.metacritic != null && settings.showsRating(RatingSource.metacritic))
            score(const BrandMark(Brand.metacritic, height: 24, semanticLabel: 'Metacritic'), '${r.metacritic}'),
        ]);
      },
    );
  }
}
