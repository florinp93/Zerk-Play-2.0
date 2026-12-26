import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/recommendations.dart';
import '../../data/seerr_api.dart';
import '../../l10n/l10n.dart';
import '../core/navigation.dart';
import '../core/ui_sounds.dart';
import '../core/device_keyboard.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../theme/tokens.dart';
import '../widgets/media_row.dart';
import '../widgets/mixed_cards.dart';
import '../widgets/trailer.dart';
import '../widgets/tv_keyboard.dart';
import 'mixed_rows_view.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final _button = FocusNode(debugLabel: 'discover-search-button');
  bool _searching = false;

  late final List<MixedRowSpec> _rows = () {
    final s = AppServicesScope.read(context);
    final seerr = s.seerr!;
    final r = s.recommender;
    return [
      MixedRowSpec((l) => l.trendingThisWeek,
          r.mixed((p) => seerr.trending(page: p, timeWindow: 'week'), limit: 10), style: CardStyle.ranked),
      MixedRowSpec((l) => l.trending, r.mixed((p) => seerr.trending(page: p + 1), pages: 4)),
      MixedRowSpec((l) => l.popularMovies,
          r.mixed((p) => r.discover(SeerrMediaType.movie, page: p, voteCountGte: 200), pages: 4)),
      MixedRowSpec((l) => l.popularShows,
          r.mixed((p) => r.discover(SeerrMediaType.tv, page: p, voteCountGte: 100), pages: 4),
          style: CardStyle.landscape),
      MixedRowSpec((l) => l.comingSoon, r.mixed((p) => seerr.upcomingMovies(page: p))),
      MixedRowSpec(
          (l) => l.topRatedMovies,
          r.mixed((p) => r.discover(SeerrMediaType.movie,
              page: p, sortBy: 'vote_average.desc', voteCountGte: 3000))),
      MixedRowSpec(
          (l) => l.topRatedShows,
          r.mixed((p) => r.discover(SeerrMediaType.tv, page: p, sortBy: 'vote_average.desc', voteCountGte: 1500)),
          style: CardStyle.landscape),
    ];
  }();

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  void _open() => setState(() => _searching = true);

  void _close() {
    setState(() => _searching = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _button.canRequestFocus) _button.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasSeerr = AppServicesScope.of(context).seerr != null;
    final searching = _searching && hasSeerr;
    return Stack(fit: StackFit.expand, children: [
      Offstage(
        offstage: searching,
        child: TickerMode(
          enabled: !searching,
          child: ExcludeFocus(
            excluding: searching,
            child: MixedRowsView(
              rows: _rows,
              header: hasSeerr ? _SearchButton(focusNode: _button, onSelect: _open) : null,
            ),
          ),
        ),
      ),
      if (searching) Positioned.fill(child: _SeerrSearch(onClose: _close)),
    ]);
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.focusNode, required this.onSelect});

  final FocusNode focusNode;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return FocusZone(
      debugLabel: 'discover-search',
      child: TvFocusable(
        focusNode: focusNode,
        reveal: false,
        onSelect: onSelect,
        builder: (context, focused) => AnimatedContainer(
          duration: Zm.fast,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            color: focused ? Colors.white : Zc.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: focused ? Colors.white : Zc.outline, width: 2),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.search_rounded, size: 28, color: focused ? Colors.black : Zc.textMuted),
            const SizedBox(width: 14),
            Text(context.l10n.seerrSearchHint,
                style: Zt.body.copyWith(color: focused ? Colors.black : Zc.textMuted, fontWeight: FontWeight.w500)),
          ]),
        ),
      ),
    );
  }
}

class _SeerrSearch extends StatefulWidget {
  const _SeerrSearch({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_SeerrSearch> createState() => _SeerrSearchState();
}

class _SeerrSearchState extends State<_SeerrSearch> {
  final _controller = TextEditingController();
  final _field = FocusNode(debugLabel: 'discover-search-field');
  late final _keyboard = DeviceKeyboard(_field);
  Timer? _debounce;
  String _query = '';
  String _last = '';
  bool _loading = false;
  Object? _error;
  MixedItems _movies = const [];
  MixedItems _shows = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _keyboard.dispose();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    final cleared = text.isEmpty && _last.length > 1;
    _last = text;
    _debounce?.cancel();
    if (cleared) {
      widget.onClose();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(text.trim()));
  }

  Future<void> _search(String q) async {
    if (q == _query) return;
    _query = q;
    if (q.length < 2) {
      setState(() {
        _movies = _shows = const [];
        _error = null;
        _loading = false;
      });
      return;
    }
    final s = AppServicesScope.read(context);
    final seerr = s.seerr;
    if (seerr == null) {
      widget.onClose();
      return;
    }
    setState(() => _loading = true);
    try {
      final items = await s.recommender.resolve(await seerr.search(q));
      if (!mounted || q != _query) return;
      setState(() {
        _movies = [for (final i in items) if (!_isShow(i)) i];
        _shows = [for (final i in items) if (_isShow(i)) i];
        _error = null;
        _loading = false;
      });
    } catch (e) {
      debugPrint('[discover] search: $e');
      if (!mounted || q != _query) return;
      setState(() {
        _movies = _shows = const [];
        _error = e;
        _loading = false;
      });
    }
  }

  static bool _isShow(Object item) => switch (item) {
        final EmbyItem i => i.isSeries,
        final SeerrMedia m => m.isTv,
        _ => false,
      };

  bool _onBack() {
    UiSounds.play(UiSound.back);
    widget.onClose();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nothing = _query.length >= 2 && !_loading && _error == null && _movies.isEmpty && _shows.isEmpty;
    return BackHandler(
      onBack: _onBack,
      child: CardTrailers(
        child: ListView(
          padding: EdgeInsets.only(top: Phone.top(70), bottom: 140),
          children: [
            Padding(
              padding: EdgeInsets.only(left: contentLeft, right: Phone.right(600), bottom: 28),
              child: FocusZone(
                debugLabel: 'discover-search-field',
                child: ListenableBuilder(
                  listenable: Listenable.merge([_field, _keyboard]),
                  builder: (context, _) => AnimatedContainer(
                    duration: Zm.fast,
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 6),
                    decoration: BoxDecoration(
                      color: _field.hasFocus ? Zc.surfaceTop : Zc.surface,
                      borderRadius: BorderRadius.circular(40),
                      border: Border.all(color: _field.hasFocus ? Colors.white : Zc.outline, width: 2),
                    ),
                    child: Row(children: [
                      const Icon(Icons.search_rounded, size: 34, color: Zc.textMuted),
                      const SizedBox(width: 18),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _field,
                          autofocus: true,
                          keyboardType: _keyboard.type,
                          onChanged: _onChanged,
                          onSubmitted: (v) {
                            _debounce?.cancel();
                            _search(v.trim());
                            ZoneNavigator.move(TraversalDirection.down);
                          },
                          style: Zt.title.copyWith(fontWeight: FontWeight.w500),
                          cursorColor: Zc.accent,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: l10n.seerrSearchHint,
                            hintStyle: Zt.title.copyWith(color: Zc.textFaint, fontWeight: FontWeight.w400),
                          ),
                        ),
                      ),
                      if (_loading) const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
                      const SizedBox(width: 12),
                      TvFocusable(
                        reveal: false,
                        selectSound: UiSound.back,
                        onSelect: widget.onClose,
                        builder: (context, focused) => AnimatedContainer(
                          duration: Zm.fast,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: focused ? Colors.white : null, shape: BoxShape.circle),
                          child: Icon(Icons.close_rounded, size: 30, color: focused ? Colors.black : Zc.textMuted),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            if (!Phone.on) Padding(
              padding: EdgeInsets.only(left: contentLeft, bottom: 40),
              child: TvKeyboard(
                controller: _controller,
                onChanged: _onChanged,
                onDeviceKeyboard: _keyboard.available ? _keyboard.open : null,
              ),
            ),
            if (nothing || _error != null)
              Padding(
                padding: EdgeInsets.only(left: contentLeft, right: Phone.right(600)),
                child: Text(_error != null ? l10n.seerrSearchFailed('$_error') : l10n.noResultsFor(_query),
                    style: Zt.body),
              ),
            if (_movies.isNotEmpty) _row(l10n.movies, _movies),
            if (_shows.isNotEmpty) _row(l10n.shows, _shows),
          ],
        ),
      ),
    );
  }

  Widget _row(String title, MixedItems items) => Padding(
        padding: const EdgeInsets.only(bottom: Zs.rowGap),
        child: MediaRow(
          title: title,
          height: cardAreaHeight(CardStyle.poster),
          itemCount: items.length,
          itemBuilder: (context, i) => Padding(
            padding: const EdgeInsets.only(top: 14),
            child: mixedCard(context, items[i], style: CardStyle.poster),
          ),
        ),
      );
}
