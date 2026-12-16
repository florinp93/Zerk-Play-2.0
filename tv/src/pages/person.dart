import 'package:web/web.dart' as web;

import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/ui/core/artwork.dart';
import '../cards.dart';
import '../dom.dart';
import '../icons.dart';
import '../media_row.dart';
import '../nav.dart';
import 'title_page.dart';

class PersonPage extends TitlePage {
  PersonPage(super.s, super.l10n, this.person, super.actions) : super(top: 90) {
    rebuild();
    s.catalog.personTitles(person.id).then((titles) {
      _titles = titles;
      rebuild();
      Nav.focusFirst(this);
    }, onError: (Object e) {
      _titles = (const <EmbyItem>[], const <EmbyItem>[]);
      rebuild();
    });
  }

  final Person person;
  (List<EmbyItem>, List<EmbyItem>)? _titles;

  @override
  List<String> get order => const ['movies', 'shows'];

  @override
  void fill(Put put) {
    put('header', person.id, (_) => _header());
    final titles = _titles;
    if (titles == null) {
      put('loading', '', (_) => _skeleton());
      return;
    }
    final (movies, shows) = titles;
    if (movies.isEmpty && shows.isEmpty) {
      put('empty', '', (_) => el('p', cls: 'body person-empty', text: l10n.nothingElseWith(person.name)));
      return;
    }
    if (movies.isNotEmpty) put('movies', '${movies.length}', (z) => _row('movies', l10n.movies, movies, z));
    if (shows.isNotEmpty) put('shows', '${shows.length}', (z) => _row('shows', l10n.shows, shows, z));
  }

  web.HTMLElement _header() => div('person-header', [
        div('person-photo', [netImage(s.catalog.personPhoto(person, width: 360), div('center', [icon(Ic.person)]))]),
        div('person-title', [el('div', cls: 'display', text: person.name), el('div', cls: 'meta', text: l10n.inYourLibrary)]),
      ]);

  web.HTMLElement _skeleton() {
    final boxes = div('skeleton-row');
    for (var i = 0; i < 8; i++) {
      boxes.appendChild(div('skeleton')
        ..px('left', pageLeft + i * (posterWidth + cardGap))
        ..px('width', posterWidth)
        ..px('height', posterWidth * 1.5));
    }
    return div('details-row person-skeleton', [boxes]);
  }

  web.HTMLElement _row(String key, String title, List<EmbyItem> items, Zones zones) => row(
      key,
      MediaRowZone(
        title: title,
        items: items,
        cardWidth: posterWidth,
        areaHeight: posterWidth * 1.5 + 90,
        left: pageLeft,
        build: (data, i) => cards.poster(data as EmbyItem)..px('top', 12),
        onActivateItem: actions.open,
      ),
      zones);
}
