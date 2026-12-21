import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/l10n/app_localizations.dart';
import 'title_page.dart';
import '../../../lib/data/card_style.dart';
import '../../../lib/data/search_model.dart';
import '../dom.dart';
import '../keyboard.dart';
import '../nav.dart';
import 'browse.dart';

class SearchPage extends BrowsePage {
  SearchPage(AppServices s, L10n l10n, PageActions actions) : super(s, l10n, actions, l10n.search) {
    _model = SearchModel(s)..addListener(_changed);
    field
      ..placeholder = l10n.searchHint
      ..setAttribute('aria-label', l10n.search)
      ..addEventListener('input', ((web.Event _) => _input()).toJS);
    header.appendChild(field);
    headerZones.add(ElementsZone([field], onActivate: (_) {
      _debounce?.cancel();
      _model.search(field.value);
      Nav.move(this, Dir.down);
    }));
    final keyboard = TvKeyboard(l10n, field, onInput: _input);
    headerZones.addAll(keyboard.zones);
    header.appendChild(keyboard.root);
  }

  final field = el('input', cls: 'search-field') as web.HTMLInputElement;
  late final SearchModel _model;
  Timer? _debounce;

  void _input() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _model.search(field.value));
  }

  void _changed() {
    if (disposed) return;
    setRows([
      (l10n.movies, _model.movies, CardStyle.poster, null),
      (l10n.shows, _model.shows, CardStyle.poster, null),
      (l10n.collections, _model.collections, CardStyle.poster, null),
      (l10n.episodes, _model.episodes, CardStyle.landscape, null),
      (l10n.notInLibrary, _model.requestable, CardStyle.poster, null),
    ]);
    message.textContent = _model.searching ? l10n.loadingLine1
        : _model.query.length >= 2 && _model.empty ? l10n.noResultsFor(_model.query) : '';
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _model.dispose();
    super.dispose();
  }
}
