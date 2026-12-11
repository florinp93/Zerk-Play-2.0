import 'package:flutter/material.dart';

import '../../app/app_services.dart';
import '../../core/emby/models/emby_item.dart';
import '../../data/moods.dart';
import '../../data/seerr_api.dart';
import '../../data/title_tags.dart';
import '../../l10n/l10n.dart';
import '../core/artwork.dart';
import '../core/navigation.dart';
import '../focus/focus_zone.dart';
import '../focus/tv_focusable.dart';
import '../pages/hero.dart';
import '../pages/mood_page.dart';
import '../theme/tokens.dart';
import 'common.dart';
import 'media_row.dart';
import 'net_image.dart';
import 'scroll_arrows.dart';

({String title, String tagline, IconData icon}) moodText(L10n l, Mood m) => switch (m.id) {
      'trueStory' => (title: l.moodTrueStory, tagline: l.moodTrueStoryHint, icon: Icons.history_edu_rounded),
      'heist' => (title: l.moodHeist, tagline: l.moodHeistHint, icon: Icons.diamond_outlined),
      'whodunit' => (title: l.moodWhodunit, tagline: l.moodWhodunitHint, icon: Icons.search_rounded),
      'mindBending' => (title: l.moodMindBending, tagline: l.moodMindBendingHint, icon: Icons.psychology_alt_rounded),
      'space' => (title: l.moodSpace, tagline: l.moodSpaceHint, icon: Icons.rocket_launch_rounded),
      'survival' => (title: l.moodSurvival, tagline: l.moodSurvivalHint, icon: Icons.local_fire_department_rounded),
      'revenge' => (title: l.moodRevenge, tagline: l.moodRevengeHint, icon: Icons.bolt_rounded),
      'conspiracy' => (title: l.moodConspiracy, tagline: l.moodConspiracyHint, icon: Icons.visibility_rounded),
      'roadTrip' => (title: l.moodRoadTrip, tagline: l.moodRoadTripHint, icon: Icons.directions_car_rounded),
      'comingOfAge' => (title: l.moodComingOfAge, tagline: l.moodComingOfAgeHint, icon: Icons.school_rounded),
      'feelGood' => (title: l.moodFeelGood, tagline: l.moodFeelGoodHint, icon: Icons.sentiment_very_satisfied_rounded),
      'serialKiller' => (title: l.moodSerialKiller, tagline: l.moodSerialKillerHint, icon: Icons.fingerprint_rounded),
      'lateNightHorror' => (title: l.moodLateNightHorror, tagline: l.moodLateNightHorrorHint, icon: Icons.nightlight_round),
      'classics' => (title: l.moodClassics, tagline: l.moodClassicsHint, icon: Icons.album_rounded),
      'hiddenGems' => (title: l.moodHiddenGems, tagline: l.moodHiddenGemsHint, icon: Icons.auto_awesome_rounded),
      'quickWatch' => (title: l.moodQuickWatch, tagline: l.moodQuickWatchHint, icon: Icons.timer_outlined),
      'bingeWorthy' => (title: l.moodBingeWorthy, tagline: l.moodBingeWorthyHint, icon: Icons.live_tv_rounded),
      'timeTravel' => (title: l.moodTimeTravel, tagline: l.moodTimeTravelHint, icon: Icons.hourglass_bottom_rounded),
      'dystopia' => (title: l.moodDystopia, tagline: l.moodDystopiaHint, icon: Icons.location_city_rounded),
      'machines' => (title: l.moodMachines, tagline: l.moodMachinesHint, icon: Icons.smart_toy_outlined),
      'undead' => (title: l.moodUndead, tagline: l.moodUndeadHint, icon: Icons.bloodtype_rounded),
      'hauntings' => (title: l.moodHauntings, tagline: l.moodHauntingsHint, icon: Icons.door_front_door_outlined),
      'spies' => (title: l.moodSpies, tagline: l.moodSpiesHint, icon: Icons.policy_rounded),
      'gangsters' => (title: l.moodGangsters, tagline: l.moodGangstersHint, icon: Icons.local_bar_rounded),
      'courtroom' => (title: l.moodCourtroom, tagline: l.moodCourtroomHint, icon: Icons.gavel_rounded),
      'martialArts' => (title: l.moodMartialArts, tagline: l.moodMartialArtsHint, icon: Icons.sports_martial_arts_rounded),
      'war' => (title: l.moodWar, tagline: l.moodWarHint, icon: Icons.military_tech_rounded),
      'westerns' => (title: l.moodWesterns, tagline: l.moodWesternsHint, icon: Icons.landscape_rounded),
      'underdogs' => (title: l.moodUnderdogs, tagline: l.moodUnderdogsHint, icon: Icons.emoji_events_rounded),
      'disaster' => (title: l.moodDisaster, tagline: l.moodDisasterHint, icon: Icons.tsunami_rounded),
      'highSeas' => (title: l.moodHighSeas, tagline: l.moodHighSeasHint, icon: Icons.sailing_rounded),
      'darkComedy' => (title: l.moodDarkComedy, tagline: l.moodDarkComedyHint, icon: Icons.theater_comedy_rounded),
      'christmas' => (title: l.moodChristmas, tagline: l.moodChristmasHint, icon: Icons.ac_unit_rounded),
      _ => (title: m.label ?? m.id, tagline: l.moodForYouHint, icon: Icons.auto_awesome_rounded),
    };

final class MoodPreview {
  const MoodPreview({this.titles = const [], this.inLibrary = 0, this.backdrop, this.posters = const []});

  final List<String> titles;
  final int inLibrary;
  final Uri? backdrop;
  final List<Uri> posters;
}

class MoodShelf extends StatefulWidget {
  const MoodShelf({super.key, required this.favoriteGenres, required this.onFocusHero, this.taste});

  final Future<List<String>> favoriteGenres;
  final Future<List<TitleTag>>? taste;
  final ValueChanged<HeroInfo> onFocusHero;

  @override
  State<MoodShelf> createState() => _MoodShelfState();
}

class _MoodShelfState extends State<MoodShelf> {
  late final AppServices _s = AppServicesScope.read(context);
  late final Future<List<Mood>> _moods = () async {
    final (genres, taste) = await (
      widget.favoriteGenres.catchError((Object _) => const <String>[]),
      (widget.taste ?? Future.value(const <TitleTag>[])).catchError((Object _) => const <TitleTag>[]),
    ).wait;
    return Mood.pick(favoriteGenres: genres, taste: taste.skip(4).toList());
  }();
  final _previews = <String, Future<MoodPreview>>{};
  final _controller = RevealController(mode: RevealMode.anchored, anchor: contentLeft);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<MoodPreview> _preview(Mood m) => _previews.putIfAbsent(m.id, () async {
        final items = await m.items(_s.recommender, tv: m.movie == null, pages: 1);
        final c = _s.catalog;
        Uri? backdrop(Object i) => i is EmbyItem ? c.backdrop(i, width: 1280) : (i as SeerrMedia).backdrop(width: 1280);
        Uri? poster(Object i) => i is EmbyItem ? c.poster(i, width: 300) : (i as SeerrMedia).poster(width: 342);
        final ordered = [...items.whereType<EmbyItem>(), ...items.whereType<SeerrMedia>()];
        return MoodPreview(
          titles: [for (final i in ordered.take(3)) i is EmbyItem ? i.name : (i as SeerrMedia).title],
          inLibrary: items.whereType<EmbyItem>().length,
          backdrop: ordered.map(backdrop).nonNulls.firstOrNull,
          posters: ordered.map(poster).nonNulls.take(3).toList(),
        );
      });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Mood>>(
      future: _moods,
      builder: (context, snap) {
        final moods = snap.data;
        if (moods == null || moods.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: Zs.rowGap),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(left: contentLeft, bottom: 18),
              child: Text(context.l10n.moodShelfTitle, style: Zt.rowTitle),
            ),
            SizedBox(
              height: MoodTile.height + 40,
              child: PointerScrollArrows(
                controller: _controller,
                leftInset: contentLeft,
                child: FocusZone(
                debugLabel: 'moods',
                child: ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.only(left: contentLeft, right: contentLeft, top: 14),
                  itemCount: moods.length,
                  separatorBuilder: (_, _) => const SizedBox(width: Zs.cardGap),
                  itemBuilder: (context, i) {
                    final mood = moods[i];
                    return FutureBuilder<MoodPreview>(
                      future: _preview(mood),
                      builder: (context, p) => MoodTile(
                        mood: mood,
                        preview: p.data,
                        onFocus: () => _focus(mood, p.data),
                        onSelect: () => Navigator.of(context).push(tvRoute(MoodPage(mood: mood), name: 'mood:${mood.id}')),
                      ),
                    );
                  },
                ),
              ),
              ),
            ),
          ]),
        );
      },
    );
  }

  void _focus(Mood mood, MoodPreview? p) {
    final t = moodText(context.l10n, mood);
    widget.onFocusHero(HeroInfo(
      key: 'mood:${mood.id}',
      title: t.title,
      backdrop: p?.backdrop ?? mood.backdropUrl(width: 1280),
      overview: t.tagline,
      meta: [if (p != null && p.titles.isNotEmpty) p.titles.join(' · ')],
    ));
  }
}

class MoodTile extends StatelessWidget {
  const MoodTile({super.key, required this.mood, this.preview, this.onFocus, this.onSelect});

  static const width = 460.0;
  static const height = width * 9 / 16;

  final Mood mood;
  final MoodPreview? preview;
  final VoidCallback? onFocus;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    final t = moodText(context.l10n, mood);
    final color = Color(mood.color);
    final p = preview;
    final deep = Color.lerp(color, Colors.black, 0.78)!;
    return TvFocusable(
      onSelect: onSelect,
      onFocusChange: (f) => f ? onFocus?.call() : null,
      builder: (context, focused) => FocusFrame(
        focused: focused,
        scale: 1.06,
        radius: Zs.radiusLarge,
        glowColor: color,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: Color.lerp(color, Zc.background, 0.6)!),
            AnimatedScale(
              scale: focused ? 1.12 : 1,
              duration: focused ? const Duration(seconds: 8) : Zm.slow,
              curve: focused ? Curves.easeOut : Zm.curve,
              child: NetImage(url: p?.backdrop ?? mood.backdropUrl(), width: width, fallback: const SizedBox.shrink()),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [deep.withValues(alpha: 0.96), deep.withValues(alpha: 0.7), color.withValues(alpha: focused ? 0.05 : 0.3)],
                  stops: const [0, 0.45, 1],
                ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment(0, 0.2),
                  colors: [Color(0xB3000000), Color(0x00000000)],
                ),
              ),
            ),
            if (p != null && p.posters.isNotEmpty)
              Positioned(right: 18, bottom: 18, width: 170, height: 132, child: _Fan(posters: p.posters)),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: ColoredBox(color: color),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 20, 22, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(t.icon, color: Color.lerp(color, Colors.white, 0.55), size: 22),
                  const SizedBox(width: 8),
                  Text(
                    (mood.forYou ? context.l10n.moodForYou : context.l10n.moodEyebrow).toUpperCase(),
                    style: Zt.caption.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.2,
                      color: Color.lerp(color, Colors.white, 0.55),
                    ),
                  ),
                  const Spacer(),
                  if (p != null && p.inLibrary > 0)
                    Pill(context.l10n.moodInLibrary(p.inLibrary), color: Colors.black.withValues(alpha: 0.55)),
                ]),
                const Spacer(),
                SizedBox(
                  width: p != null && p.posters.isNotEmpty ? width * 0.55 : null,
                  child: Text(t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Zt.title.copyWith(fontSize: 30, fontWeight: FontWeight.w800, height: 1.05, letterSpacing: -0.4)),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: p != null && p.posters.isNotEmpty ? width * 0.55 : null,
                  child: Text(
                    p == null || p.titles.isEmpty ? t.tagline : p.titles.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Zt.caption.copyWith(color: Zc.textMuted, height: 1.3),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Fan extends StatelessWidget {
  const _Fan({required this.posters});

  final List<Uri> posters;

  @override
  Widget build(BuildContext context) {
    const h = 118.0, w = h / 1.5;
    final n = posters.length;
    return Stack(clipBehavior: Clip.none, children: [
      for (var i = n - 1; i >= 0; i--)
        Positioned(
          right: (n - 1 - i) * w * 0.62,
          bottom: i == 0 ? 0 : 6,
          child: Transform.rotate(
            angle: (i - (n - 1) / 2) * 0.06,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: NetImage(url: posters[i], width: w, height: h),
              ),
            ),
          ),
        ),
    ]);
  }
}
