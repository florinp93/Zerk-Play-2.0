import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../app/app_settings.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/recommendations.dart';
import '../../data/seerr_api.dart';
import '../../l10n/l10n.dart';
import '../focus/focus_zone.dart';
import '../theme/tokens.dart';
import '../widgets/backdrop.dart';
import '../widgets/media_row.dart';
import '../widgets/rows_scroll_view.dart';
import '../widgets/mixed_cards.dart';
import '../widgets/trailer.dart';
import 'hero.dart';

final class MixedRowSpec {
  const MixedRowSpec(this.title, this.items, {this.style = CardStyle.poster, this.chip});

  final String Function(L10n) title;
  final Future<MixedItems> items;
  final CardStyle style;

  final String? Function(L10n, EmbyItem)? chip;
}

class MixedRowsView extends StatefulWidget {
  const MixedRowsView({super.key, required this.rows, this.left, this.header, this.hero});

  final List<MixedRowSpec> rows;

  final double? left;

  double get inset => left ?? contentLeft;

  final Widget? header;

  final HeroInfo Function(L10n, AppServices, EmbyItem)? hero;

  @override
  State<MixedRowsView> createState() => _MixedRowsViewState();
}

class _MixedRowsViewState extends State<MixedRowsView> {
  final _hero = Debounced<HeroInfo?>(null);
  final _scroll = RevealController(mode: RevealMode.anchored, anchor: 64);

  late final Future<int> _firstNonEmpty = Future.wait(
          widget.rows.map((r) => r.items.then((v) => v.isNotEmpty, onError: (Object _) => false)))
      .then((nonEmpty) => nonEmpty.indexOf(true));

  @override
  void dispose() {
    _hero.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _focus(Object data) {
    final l10n = context.l10n;
    final services = AppServicesScope.read(context);
    _hero.set(data is EmbyItem
        ? (widget.hero ?? HeroInfo.fromItem)(l10n, services, data)
        : HeroInfo.fromRequest(l10n, data as SeerrMedia));
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final heroSize = AppServicesScope.of(context).settings.heroSize;
    final heroOff = heroSize == HeroSize.off;
    final heroHeight = widget.header == null
        ? heroHeightOf(heroSize, height, full: 0.42)
        : heroOff
            ? Zs.pageTop + 66
            : math.max(heroHeightOf(heroSize, height, full: 0.42), 340.0);
    final hero = Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.only(bottom: heroSize == HeroSize.quarter ? 16 : 24),
            child: ValueListenableBuilder(
                valueListenable: _hero, builder: (_, info, _) => HeroPanel(info: info, size: heroSize)),
          ),
        );
    return Stack(children: [
      Positioned.fill(
        child: ValueListenableBuilder(
            valueListenable: _hero, builder: (_, info, _) => Backdrop(url: info?.backdrop, dim: heroOff ? 0.35 : 0)),
      ),
      if (widget.header != null && !Phone.on) Positioned(left: widget.inset, top: Zs.pageTop, child: widget.header!),
      if (!heroOff && !Phone.on)
        Positioned(
          left: widget.inset,
          right: Phone.right(600),
          top: 0,
          height: heroHeight,
          child: hero,
        ),
      Positioned.fill(
        top: Phone.on ? 0 : heroHeight,
        child: CardTrailers(
          child: FutureBuilder<int>(
            future: _firstNonEmpty,
            builder: (context, first) => RowsScrollView(
              key: ValueKey(first.data),
              controller: _scroll,
              top: Phone.on ? 0 : heroOff && widget.header == null ? 64 : 20,
              children: [
                if (Phone.on && widget.header != null)
                  Padding(
                    padding: EdgeInsets.only(left: widget.inset, right: Phone.side, top: Zs.pageTop, bottom: heroOff ? 24 : 0),
                    child: widget.header!,
                  ),
              if (Phone.on && !heroOff)
                SizedBox(
                  height: heroHeight,
                  child: Padding(
                    padding: EdgeInsets.only(left: widget.inset, right: Phone.right(600)),
                    child: hero,
                  ),
                ),
                for (final (i, row) in widget.rows.indexed) _row(row, autofocus: first.data == i),
              ],
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _row(MixedRowSpec row, {required bool autofocus}) {
    return FutureBuilder<MixedItems>(
      future: row.items,
      builder: (context, snap) {
        if (snap.hasError) debugPrint('[rows] ${row.title(context.l10n)}: ${snap.error}');
        final items = snap.data;
        if (items == null && !snap.hasError) {
          return Padding(
            padding: const EdgeInsets.only(bottom: Zs.rowGap),
            child: SkeletonRow(cardWidth: cardWidth(row.style), cardHeight: cardImageHeight(row.style)),
          );
        }
        if (items == null || items.isEmpty) return const SizedBox.shrink();
        if (autofocus && _hero.value == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _hero.value == null) _focus(items.first);
          });
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: Zs.rowGap),
          child: MediaRow(
            left: widget.inset,
            title: row.title(context.l10n),
            height: cardAreaHeight(row.style),
            gap: row.style == CardStyle.ranked ? 8 : Zs.cardGap,
            itemCount: items.length,
            itemBuilder: (context, j) => Padding(
              padding: const EdgeInsets.only(top: 14),
              child: mixedCard(context, items[j],
                  style: row.style,
                  rank: j + 1,
                  autofocus: autofocus && j == 0,
                  chip: items[j] is EmbyItem ? row.chip?.call(context.l10n, items[j] as EmbyItem) : null,
                  onFocus: () => _focus(items[j])),
            ),
          ),
        );
      },
    );
  }
}
