import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../core/cover_text.dart';
import '../widgets/cards.dart';
import '../widgets/media_row.dart';
import '../widgets/net_image.dart';
import '../widgets/rows_scroll_view.dart';
import 'details_parts.dart';
import 'routes.dart';

class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.person});

  final Person person;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final Future<(List<EmbyItem>, List<EmbyItem>)> _load = () async {
    final c = AppServicesScope.read(context).catalog;
    final results = await Future.wait([
      c.query(personIds: widget.person.id, types: ['Movie'], sortBy: 'PremiereDate,SortName', descending: true, limit: 100),
      c.query(personIds: widget.person.id, types: ['Series'], sortBy: 'PremiereDate,SortName', descending: true, limit: 100),
    ]);
    return (results[0].items, results[1].items);
  }();

  late final Future<_Bio?> _bio = _loadBio(AppServicesScope.read(context));

  Future<_Bio?> _loadBio(AppServices s) async {
    try {
      final person = await s.catalog.item(widget.person.id);
      var bio = _Bio(text: person.overview, born: _calendarDay(person.premiereDate), died: _calendarDay(person.endDate));
      final tmdb = s.tmdb, id = person.tmdbId;
      if (tmdb != null && id != null && (bio.text == null || bio.text!.isEmpty || bio.born == null)) {
        var j = await tmdb.get('/person/$id', language: s.settings.tmdbLanguage);
        if (j != null && (j['biography'] as String? ?? '').isEmpty && !s.settings.tmdbLanguage.startsWith('en')) {
          final en = await tmdb.get('/person/$id', language: 'en-US');
          if (en != null) j = {...j, 'biography': en['biography']};
        }
        if (j != null) {
          final text = (j['biography'] as String?)?.trim();
          bio = _Bio(
            text: bio.text == null || bio.text!.isEmpty ? text : bio.text,
            born: bio.born ?? DateTime.tryParse(j['birthday'] as String? ?? ''),
            died: bio.died ?? DateTime.tryParse(j['deathday'] as String? ?? ''),
            place: j['place_of_birth'] as String?,
          );
        }
      }
      return bio.isEmpty ? null : bio;
    } catch (e) {
      debugPrint('[person] ${widget.person.id}: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppServicesScope.of(context).catalog;
    final p = widget.person;
    return PageScrollView(
      padding: const EdgeInsets.only(top: Zs.pageTop, bottom: 120),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: pageLeft, bottom: 50),
          child: Row(children: [
            Container(
              width: 180,
              height: 180,
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Zc.surfaceHigh),
              child: NetImage(
                url: c.personPhoto(p, width: 360),
                width: 180,
                fallback: const Icon(Icons.person_rounded, size: 90, color: Zc.textFaint),
              ),
            ),
            const SizedBox(width: 40),
            Expanded(
              child: FutureBuilder(
                future: _bio,
                builder: (context, snap) {
                  final bio = snap.data;
                  final l10n = context.l10n;
                  final facts = [
                    if (bio?.born != null) l10n.personBorn(formatDate(l10n, bio!.born!)),
                    ?bio?.place,
                    if (bio?.died != null) l10n.personDied(formatDate(l10n, bio!.died!)),
                  ];
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: Zt.display),
                    const SizedBox(height: 8),
                    Text(facts.isEmpty ? l10n.inYourLibrary : facts.join('  ·  '), style: Zt.meta),
                    if (bio?.text != null && bio!.text!.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.only(right: 360),
                        child: OverviewText(title: p.name, text: bio.text!, maxLines: 3),
                      ),
                      if (overviewIsLong(bio.text)) ...[
                        const SizedBox(height: 18),
                        FocusZone(debugLabel: 'bio', child: SynopsisButton(title: p.name, text: bio.text!)),
                      ],
                    ],
                  ]);
                },
              ),
            ),
          ]),
        ),
        FutureBuilder(
          future: _load,
          builder: (context, snap) {
            if (!snap.hasData) {
              return const SkeletonRow(cardWidth: Zs.posterWidth, cardHeight: Zs.posterWidth * 1.5);
            }
            final (movies, shows) = snap.data!;
            if (movies.isEmpty && shows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(left: pageLeft),
                child: Text(context.l10n.nothingElseWith(p.name), style: Zt.body),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (title, items) in [(context.l10n.movies, movies), (context.l10n.shows, shows)])
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Zs.rowGap),
                    child: MediaRow(
                      left: pageLeft,
                      title: title,
                      height: Zs.posterWidth * 1.5 + 24 + CoverText.rowExtent,
                      itemCount: items.length,
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: PosterCard(item: items[i], autofocus: i == 0 && items == (movies.isNotEmpty ? movies : shows),
                            onSelect: () => openItem(context, items[i])),
                      ),
                    ),
                  ),
            ]);
          },
        ),
      ],
    );
  }
}

class _Bio {
  const _Bio({this.text, this.born, this.died, this.place});

  final String? text;
  final DateTime? born;
  final DateTime? died;
  final String? place;

  bool get isEmpty => (text == null || text!.isEmpty) && born == null && died == null && place == null;
}

DateTime? _calendarDay(DateTime? d) {
  if (d == null) return null;
  final noon = d.toUtc().add(const Duration(hours: 12));
  return DateTime(noon.year, noon.month, noon.day);
}
