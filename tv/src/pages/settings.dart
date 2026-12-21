import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../../../lib/app/app_services.dart';
import '../../../lib/app/app_settings.dart';
import '../../../lib/app/home_rows.dart';
import '../../../lib/app/hub_link.dart';
import '../../../lib/app/release.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/data/catalog_api.dart' show CollectionsSource;
import '../../../lib/data/home_row_labels.dart';
import '../../../lib/data/home_rows.dart' show homeRowDefaults, homeRowLayout;
import '../../../lib/data/metadata_localizer.dart';
import '../../../lib/data/xtream/live_catalog.dart' show parseM3u;
import '../../../lib/data/xtream/xtream.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/l10n/problems.dart';
import '../../../lib/playback/language.dart';
import '../../../lib/playback/player_settings.dart';
import '../../../lib/playback/subtitle_style.dart';
import '../../../lib/playback/transcode_quality.dart';
import '../../../lib/ui/core/ui_sounds.dart';
import '../dom.dart';
import '../icons.dart';
import '../nav.dart';
import '../rail.dart';
import '../settings_rows.dart';
import '../tv_log.dart';
import '../widgets.dart';
import 'libraries.dart';
import 'privacy.dart';
import 'title_page.dart';

enum _Section {
  playback(Ic.playCircleOutline),
  subtitles(Ic.subtitlesOutlined),
  languages(Ic.translate),
  interface(Ic.tune),
  content(Ic.movieFilterOutlined),
  services(Ic.hubOutlined),
  liveTv(Ic.liveTv),
  account(Ic.personOutline),
  diagnostics(Ic.bugReportOutlined);

  const _Section(this.iconCode);

  final int iconCode;

  bool get shown => true;

  String label(L10n l10n) => switch (this) {
        playback => l10n.sectionPlayback,
        subtitles => l10n.subtitles,
        languages => l10n.sectionLanguagesOnly,
        interface => l10n.sectionInterface,
        content => l10n.sectionContent,
        services => l10n.sectionServices,
        liveTv => l10n.sectionLiveTv,
        account => l10n.sectionAccount,
        diagnostics => l10n.sectionDiagnostics,
      };
}

const double _viewHeight = 1080 - 190;

final _none = ElementsZone(const []);

class SettingsPage extends Page {
  SettingsPage(this.s, this.l10n, this.actions) : super(div('page settings')) {
    final sections = _Section.values.where((x) => x.shown).toList();
    final buttons = [
      for (final x in sections)
        el('button', cls: 'settings-section${x == _section ? ' selected' : ''}', children: [icon(x.iconCode), span('label', x.label(l10n))])
          ..tabIndex = -1,
    ];
    _sectionButtons = {for (final (i, x) in sections.indexed) x: buttons[i]};
    _sections = ElementsZone(buttons, vertical: true, onMove: (i) => _show(sections[i]), onActivate: (_) => Nav.move(this, Dir.right))
      ..upZone = _none
      ..downZone = _none;
    root
      ..appendChild(div('settings-left', [el('h1', cls: 'headline', text: l10n.settings), div('settings-sections', buttons)]))
      ..appendChild(div('settings-viewport', [_track]));
    s.addListener(_rebuild);
    PlayerSettings.load().then((p) {
      _player = p;
      _rebuild();
    });
  }

  final AppServices s;
  final L10n l10n;
  final PageActions actions;
  final _track = div('settings-track');
  late final ElementsZone _sections;
  late final Map<_Section, web.HTMLElement> _sectionButtons;
  SettingsZone? _list;
  _Section _section = _Section.playback;
  PlayerSettings? _player;

  @override
  List<Zone> get zones => [_sections, if (_list != null) _list!];

  void _show(_Section section) {
    if (section == _section) return;
    _sectionButtons[_section]?.toggle('selected', false);
    _section = section;
    _sectionButtons[section]?.toggle('selected', true);
    _rebuild(keepIndex: false);
  }

  Future<void> _savePlayer(PlayerSettings next) async {
    _player = next;
    _rebuild();
    await next.save();
  }

  void _update(AppSettings next) => s.updateSettings(next);

  void _rebuild({bool keepIndex = true}) {
    if (!s.isSignedIn) return;
    final p = _player;
    if (p == null) return;
    final old = _list;
    final items = _items(_section, p);
    _track.clear();
    final settings = <Setting>[];
    for (final item in items) {
      if (item is Setting) {
        settings.add(item);
        _track.appendChild(item.element);
      } else if (item is web.HTMLElement) {
        _track.appendChild(item);
      }
    }
    final list = _list = SettingsZone.column(settings, track: _track, viewHeight: _viewHeight)
      ..leftZone = _sections
      ..upZone = _none
      ..downZone = _none;
    _sections.rightZone = list;
    if (keepIndex && old != null) {
      list.index = old.index.clamp(0, settings.isEmpty ? 0 : settings.length - 1);
      list.visited = true;
    }
    if (old != null && current == old) {
      if (settings.isEmpty) {
        Nav.focusZone(this, _sections);
      } else {
        Nav.focusZone(this, list);
      }
    } else {
      _track.moveTo(0, 0);
    }
  }

  @override
  bool back() {
    if (_list == null || current != _list) return false;
    Nav.focusZone(this, _sections);
    return true;
  }

  void _toast(String text) => actions.toast(text);

  static void Function()? exitRequested;

  bool _sendingLogs = false;

  Future<void> _sendLogs() async {
    if (_sendingLogs) return;
    _sendingLogs = true;
    _toast(l10n.sendLogsSending);
    try {
      final id = await TvLog.send();
      UiSounds.play(UiSound.select);
      actions.push(ConfirmPage(
        iconCode: Ic.outbox,
        title: l10n.sendLogsDoneTitle,
        body: '${l10n.sendLogsDoneBody}  $id',
        cancel: l10n.close,
        confirm: l10n.close,
        confirmIcon: Ic.check,
        onDone: (_) => actions.pop(),
      ));
    } catch (e) {
      UiSounds.play(UiSound.error);
      _toast(l10n.sendLogsFailed('$e'));
    } finally {
      _sendingLogs = false;
    }
  }

  void _setXtreamAccount(int i, {String? user, String? password}) {
    final list = [...s.settings.xtreamAccounts];
    final current = i < list.length ? list[i] : ('', '');
    final next = (user ?? current.$1, password ?? current.$2);
    if (i < list.length) {
      list[i] = next;
    } else {
      list.add(next);
    }
    list.removeWhere((a) => a.$1.trim().isEmpty && a.$2.isEmpty);
    _update(s.settings.copyWith(xtreamAccounts: list));
  }

  void _push(Page page) {
    UiSounds.play(UiSound.select);
    actions.push(page);
  }

  List<Object> _items(_Section section, PlayerSettings p) {
    final app = s.settings;
    final languages = {'': l10n.languageFromFile, ...languageNames};
    final skipModes = {SkipMode.off: l10n.skipModeOff, SkipMode.button: l10n.skipModeButton, SkipMode.auto: l10n.skipModeAuto};
    switch (section) {
      case _Section.playback:
        return [
          choiceSetting<int>(actions, l10n.streamingQuality,
              subtitle: l10n.streamingQualityHint,
              value: p.maxStreamingBitrate,
              options: {0: l10n.qualityOriginal, 120000000: '120 Mbps', 60000000: '60 Mbps (4K)', 20000000: '20 Mbps (1080p)', 8000000: '8 Mbps (720p)', 3000000: '3 Mbps'},
              onChanged: (v) => _savePlayer(p.copyWith(maxStreamingBitrate: v))),
          choiceSetting<int>(actions, l10n.transcodeByDefault,
              subtitle: l10n.transcodeByDefaultHint,
              value: p.transcodeBitrate,
              options: {0: l10n.qualityDirect, for (final bitrate in transcodeBitrates) bitrate: mbpsLabel(bitrate)},
              onChanged: (v) => _savePlayer(p.copyWith(transcodeBitrate: v))),
          toggleSetting(l10n.autoPlayNext, value: p.autoPlayNextEpisode, onChanged: (v) => _savePlayer(p.copyWith(autoPlayNextEpisode: v))),
          toggleSetting(l10n.showTimeRemaining,
              subtitle: l10n.showTimeRemainingHint,
              value: p.showTimeRemaining,
              onChanged: (v) => _savePlayer(p.copyWith(showTimeRemaining: v))),
          choiceSetting<SkipMode>(actions, l10n.skipIntroSetting,
              value: p.skipIntro, options: skipModes, onChanged: (v) => _savePlayer(p.copyWith(skipIntro: v))),
          choiceSetting<SkipMode>(actions, l10n.skipCreditsSetting,
              subtitle: l10n.skipCreditsHint, value: p.skipCredits, options: skipModes, onChanged: (v) => _savePlayer(p.copyWith(skipCredits: v))),
          settingHeader(l10n.settingsGroupScreen),
          choiceSetting<String>(actions, l10n.defaultAspect,
              subtitle: l10n.defaultAspectHint,
              value: p.defaultAspect,
              options: {'auto': l10n.aspectOriginal, 'zoom': l10n.aspectZoom, 'stretch': l10n.aspectStretch},
              onChanged: (v) => _savePlayer(p.copyWith(defaultAspect: v))),
          settingHeader(l10n.settingsGroupSeeking),
          choiceSetting<int>(actions, l10n.seekForwardStep,
              value: p.seekForwardSeconds,
              options: {for (final x in const [5, 10, 15, 20, 30, 45, 60, 90, 120]) x: l10n.secondsCount(x)},
              onChanged: (v) => _savePlayer(p.copyWith(seekForwardSeconds: v))),
          choiceSetting<int>(actions, l10n.seekBackStep,
              value: p.seekBackSeconds,
              options: {for (final x in const [5, 10, 15, 20, 30, 45, 60, 90, 120]) x: l10n.secondsCount(x)},
              onChanged: (v) => _savePlayer(p.copyWith(seekBackSeconds: v))),
          settingHeader(l10n.settingsGroupTrickplay),
          choiceSetting<TrickplayMode>(actions, l10n.trickplayMode,
              subtitle: l10n.trickplayModeHint,
              value: p.trickplayMode,
              options: {TrickplayMode.off: l10n.skipModeOff, TrickplayMode.single: l10n.trickplaySingle, TrickplayMode.filmstrip: l10n.trickplayFilmstrip},
              onChanged: (v) => _savePlayer(p.copyWith(trickplayMode: v))),
          if (p.trickplayMode != TrickplayMode.off) ...[
            choiceSetting<int>(actions, l10n.trickplaySize,
                subtitle: l10n.trickplaySizeHint,
                value: p.trickplaySize,
                options: {for (final v in const [10, 15, 17, 20, 25, 30, 40, 50, 60, 70, 80, 90]) v: '$v%'},
                onChanged: (v) => _savePlayer(p.copyWith(trickplaySize: v))),
            choiceSetting<int>(actions, l10n.trickplayDistance,
                subtitle: l10n.trickplayDistanceHint,
                value: p.trickplayDistance,
                options: {for (var v = 10; v <= 90; v += 10) v: '$v%'},
                onChanged: (v) => _savePlayer(p.copyWith(trickplayDistance: v))),
            toggleSetting(l10n.trickplayFollow,
                subtitle: l10n.trickplayFollowHint, value: p.trickplayFollow, onChanged: (v) => _savePlayer(p.copyWith(trickplayFollow: v))),
          ],
          toggleSetting(l10n.trickplayPause,
              subtitle: l10n.trickplayPauseHint, value: p.trickplayPause, onChanged: (v) => _savePlayer(p.copyWith(trickplayPause: v))),
        ];
      case _Section.subtitles:
        return [
          choiceSetting<SubtitleMode>(actions, l10n.subtitles,
              subtitle: l10n.subtitleModeHint,
              value: p.subtitleMode,
              options: {SubtitleMode.smart: l10n.subtitleSmart, SubtitleMode.forced: l10n.subtitleForcedOnly, SubtitleMode.always: l10n.subtitleAlways, SubtitleMode.off: l10n.subtitleOff},
              onChanged: (v) => _savePlayer(p.copyWith(subtitleMode: v))),
          settingHeader(l10n.settingsGroupSubtitleLook),
          sliderSetting(l10n.subtitleSize,
              subtitle: l10n.subtitleSizeHint,
              value: p.subtitleScale,
              min: SubtitleStyle.minScale,
              max: SubtitleStyle.maxScale,
              step: SubtitleStyle.scaleStep,
              marks: SubtitleStyle.marks,
              format: SubtitleStyle.percent,
              onChanged: (v) => _savePlayer(p.copyWith(subtitleScale: v))),
          _subtitlePreview(p),
          choiceSetting<int>(actions, l10n.subtitleColor,
              value: p.subtitleColor,
              options: {
                SubtitleStyle.white: l10n.colorWhite,
                SubtitleStyle.yellow: l10n.colorYellow,
                SubtitleStyle.lightGrey: l10n.colorLightGrey,
                SubtitleStyle.cyan: l10n.colorCyan,
                SubtitleStyle.green: l10n.colorGreen,
                if (!SubtitleStyle.colors.contains(p.subtitleColor)) p.subtitleColor: SubtitleStyle.formatHex(p.subtitleColor),
                SubtitleStyle.custom: l10n.colorCustom,
              },
              onChanged: (v) => v == SubtitleStyle.custom ? _pickCustomColor(p) : _savePlayer(p.copyWith(subtitleColor: v))),
          toggleSetting(l10n.subtitleBold, value: p.subtitleBold, onChanged: (v) => _savePlayer(p.copyWith(subtitleBold: v))),
          choiceSetting<int>(actions, l10n.subtitlePosition,
              subtitle: l10n.subtitlePositionHint,
              value: p.subtitleBottomMargin,
              options: {60: l10n.subtitlePositionHigher, 40: l10n.subtitlePositionNormal, 20: l10n.subtitlePositionLow, 4: l10n.subtitlePositionBottom},
              onChanged: (v) => _savePlayer(p.copyWith(subtitleBottomMargin: v))),
          toggleSetting(l10n.subtitleBackground,
              subtitle: l10n.subtitleBackgroundHint, value: p.subtitleBackground, onChanged: (v) => _savePlayer(p.copyWith(subtitleBackground: v))),
          choiceSetting<double>(actions, l10n.backgroundOpacity,
              subtitle: p.subtitleBackground ? null : l10n.backgroundOpacityHint,
              value: p.subtitleBackgroundOpacity,
              options: {0.25: l10n.opacityLight(25), 0.4: '40%', 0.6: l10n.opacityMedium(60), 0.75: '75%', 0.9: l10n.opacityDark(90), 1.0: l10n.opacitySolid},
              onChanged: (v) => _savePlayer(p.copyWith(subtitleBackgroundOpacity: v))),
        ];
      case _Section.languages:
        return [
          choiceSetting<String>(actions, l10n.appLanguage,
              value: app.uiLanguage, options: {'': l10n.systemLanguage, ...uiLanguages}, onChanged: (v) => _update(app.copyWith(uiLanguage: v))),
          settingHeader(l10n.settingsGroupPlaybackLanguages),
          choiceSetting<String>(actions, l10n.preferredAudioLanguage,
              value: p.preferredAudioLanguage, options: languages, onChanged: (v) => _savePlayer(p.copyWith(preferredAudioLanguage: v))),
          choiceSetting<String>(actions, l10n.preferredSubtitleLanguage,
              value: p.preferredSubtitleLanguage, options: languages, onChanged: (v) => _savePlayer(p.copyWith(preferredSubtitleLanguage: v))),
          settingHeader(l10n.settingsGroupContentLanguages),
          choiceSetting<String>(actions, l10n.metadataLanguage,
              subtitle: s.tmdb == null && app.metadataLanguage.isNotEmpty ? l10n.metadataLanguageNeedsKey : l10n.metadataLanguageHint,
              value: app.metadataLanguage,
              options: {...metadataLanguages, '': l10n.metadataFromServer},
              onChanged: (v) => _update(app.copyWith(metadataLanguage: v))),
        ];
      case _Section.interface:
        return [
          toggleSetting(l10n.navigationSounds, value: app.sounds, onChanged: (v) => _update(app.copyWith(sounds: v))),
          choiceSetting<ReduceEffects>(actions, l10n.reduceEffects,
              subtitle: l10n.reduceEffectsHint,
              value: app.reduceEffects,
              options: {ReduceEffects.auto: l10n.reduceEffectsAuto, ReduceEffects.on: l10n.reduceEffectsOn, ReduceEffects.off: l10n.reduceEffectsOff},
              onChanged: (v) => _update(app.copyWith(reduceEffects: v))),
          choiceSetting<int>(actions, l10n.screensaver,
              subtitle: l10n.screensaverHint,
              value: app.screensaverMinutes,
              options: {for (final m in screensaverChoices) m: m == 0 ? l10n.skipModeOff : l10n.screensaverMinutes(m)},
              onChanged: (v) => _update(app.copyWith(screensaverMinutes: v))),
          settingHeader(l10n.settingsGroupLayout),
          choiceSetting<MenuLayout>(actions, l10n.menuLayout,
              subtitle: l10n.menuLayoutHint,
              value: app.menuLayout,
              options: {MenuLayout.side: l10n.menuSide, MenuLayout.pinned: l10n.menuPinned, MenuLayout.top: l10n.menuTop},
              onChanged: (v) => _update(app.copyWith(menuLayout: v))),
          actionSetting(l10n.sideMenuItems, Ic.chevronRight, () => _push(SideMenuItemsPage(s, l10n)), subtitle: l10n.sideMenuItemsHint),
          choiceSetting<LibraryView>(actions, l10n.libraryViewSetting,
              value: app.libraryView,
              options: {LibraryView.posters: l10n.viewPosters, LibraryView.cards: l10n.viewCards, LibraryView.list: l10n.viewList},
              onChanged: (v) => _update(app.copyWith(libraryView: v))),
          toggleSetting(l10n.foldersView, subtitle: l10n.foldersViewHint, value: app.foldersView, onChanged: (v) => _update(app.copyWith(foldersView: v))),
          choiceSetting<PosterSize>(actions, l10n.posterSize,
              subtitle: l10n.posterSizeHint,
              value: app.posterSize,
              options: {
                PosterSize.tiny: l10n.sizeTiny,
                PosterSize.small: l10n.sizeSmall,
                PosterSize.medium: l10n.sizeNormal,
                PosterSize.large: l10n.sizeLarge,
              },
              onChanged: (v) => _update(app.copyWith(posterSize: v))),
          toggleSetting(l10n.coverTitles, subtitle: l10n.coverTitlesHint, value: app.coverTitles, onChanged: (v) => _update(app.copyWith(coverTitles: v))),
          toggleSetting(l10n.favoriteBadge,
              subtitle: l10n.favoriteBadgeHint, value: app.favoriteBadge, onChanged: (v) => _update(app.copyWith(favoriteBadge: v))),
          toggleSetting(l10n.coverYears, subtitle: l10n.coverYearsHint, value: app.coverYears, onChanged: (v) => _update(app.copyWith(coverYears: v))),
          choiceSetting<HeroSize>(actions, l10n.heroSize,
              subtitle: l10n.heroSizeHint,
              value: app.heroSize,
              options: {HeroSize.full: l10n.heroSizeFull, HeroSize.half: l10n.heroSizeHalf, HeroSize.quarter: l10n.heroSizeQuarter, HeroSize.off: l10n.heroSizeOff},
              onChanged: (v) => _update(app.copyWith(heroSize: v))),
          choiceSetting<int>(actions, l10n.spotlightInterval,
              subtitle: l10n.spotlightIntervalHint,
              value: app.spotlightSeconds,
              options: {for (final n in spotlightChoices) n: n == 0 ? l10n.spotlightStill : l10n.spotlightSeconds(n)},
              onChanged: (v) => _update(app.copyWith(spotlightSeconds: v))),
          choiceSetting<RowScrolling>(actions, l10n.rowScrolling,
              subtitle: l10n.rowScrollingHint,
              value: app.rowScrolling,
              options: {RowScrolling.anchored: l10n.rowScrollingAnchored, RowScrolling.edges: l10n.rowScrollingEdges},
              onChanged: (v) => _update(app.copyWith(rowScrolling: v))),
          choiceSetting<CollectionsSource>(actions, l10n.collectionsSource,
              subtitle: l10n.collectionsSourceHint,
              value: app.collectionsSource,
              options: {
                CollectionsSource.both: l10n.collectionsSourceBoth,
                CollectionsSource.tmdb: l10n.collectionsSourceTmdb,
                CollectionsSource.server: l10n.collectionsSourceServer,
              },
              onChanged: (v) => _update(app.copyWith(collectionsSource: v))),
          choiceSetting<CollectionsView>(actions, l10n.collectionsViewSetting,
              value: app.collectionsView,
              options: {CollectionsView.covers: l10n.viewCovers, CollectionsView.wide: l10n.viewWide},
              onChanged: (v) => _update(app.copyWith(collectionsView: v))),
          choiceSetting<CollectionsOrder>(actions, l10n.collectionsOrder,
              subtitle: l10n.collectionsOrderHint,
              value: app.collectionsOrder,
              options: {
                CollectionsOrder.recent: l10n.sortRecentlyAdded,
                CollectionsOrder.alphabetical: l10n.sortAToZ,
                CollectionsOrder.random: l10n.sortRandom,
              },
              onChanged: (v) => _update(app.copyWith(collectionsOrder: v))),
          toggleSetting(l10n.collectionFrame,
              subtitle: l10n.collectionFrameHint, value: app.collectionFrame, onChanged: (v) => _update(app.copyWith(collectionFrame: v))),
          toggleSetting(l10n.roundedCorners,
              subtitle: l10n.roundedCornersHint, value: app.roundedCorners, onChanged: (v) => _update(app.copyWith(roundedCorners: v))),
          toggleSetting(l10n.roundCast, subtitle: l10n.roundCastHint, value: app.roundCast, onChanged: (v) => _update(app.copyWith(roundCast: v))),
          toggleSetting(l10n.seasonPosters,
              subtitle: l10n.seasonPostersHint, value: app.seasonPosters, onChanged: (v) => _update(app.copyWith(seasonPosters: v))),
          toggleSetting(l10n.groupCollections,
              subtitle: l10n.groupCollectionsHint, value: app.groupCollections, onChanged: (v) => _update(app.copyWith(groupCollections: v))),
        ];
      case _Section.content:
        return [
          if (MetadataLocalizer.keyRejected.value) div('setting-error', [icon(Ic.errorOutline), span('body', l10n.tmdbKeyRejected)]),
          settingHeader(l10n.sectionHome, first: true),
          if (s.isSignedIn)
            actionSetting(l10n.homeRows, Ic.chevronRight, () => _push(HomeRowsPage(s, l10n)), subtitle: () {
              final defaults = homeRowDefaults(s);
              final layout = homeRowLayout(s);
              return l10n.homeRowsShownCount(defaults.where(layout.enabled).length, defaults.length);
            }()),
          if (s.isSignedIn)
            choiceSetting<ContinueWatchingAction>(actions, l10n.continueWatchingAction,
                value: app.continueWatchingAction,
                options: {ContinueWatchingAction.details: l10n.continueWatchingOpenDetails, ContinueWatchingAction.play: l10n.continueWatchingPlay},
                onChanged: (v) => _update(app.copyWith(continueWatchingAction: v))),
          if (s.isSignedIn)
            actionSetting(l10n.homeCollections, Ic.chevronRight, () => _push(HomeCollectionsPage(s, l10n)),
                subtitle: l10n.homeCollectionsCount(app.homeCollectionsOf(s.janus.session.userId).length)),
          toggleSetting(l10n.hideAnimation, subtitle: l10n.hideAnimationHint, value: app.hideAnimation, onChanged: (v) => _update(app.copyWith(hideAnimation: v))),
          toggleSetting(l10n.homeClock, subtitle: l10n.homeClockHint, value: app.homeClock, onChanged: (v) => _update(app.copyWith(homeClock: v))),
          choiceSetting<ClockStyle>(actions, l10n.clockFormat,
              subtitle: l10n.clockFormatHint,
              value: app.clockStyle,
              options: {ClockStyle.auto: l10n.clockAuto, ClockStyle.h12: l10n.clock12h, ClockStyle.h24: l10n.clock24h},
              onChanged: (v) => _update(app.copyWith(clockStyle: v))),
          settingHeader(l10n.sectionDetailsPage),
          choiceSetting<TechInfoPlacement>(actions, l10n.techInfoPlacement,
              subtitle: l10n.techInfoPlacementHint,
              value: app.techInfoPlacement,
              options: {TechInfoPlacement.bottom: l10n.techInfoBottom, TechInfoPlacement.underButtons: l10n.techInfoUnderButtons},
              onChanged: (v) => _update(app.copyWith(techInfoPlacement: v))),
          if (s.isSignedIn) ...[
            settingHeader(l10n.libraries),
            actionSetting(l10n.librariesSetting, Ic.chevronRight, () => _push(LibrariesSettingsPage(s, l10n)),
                subtitle: '${l10n.librariesSettingHint} · ${l10n.librariesHiddenCount(s.hiddenLibraries.length)}'),
          ],
          settingHeader(l10n.sectionMetadata),
          actionSetting(l10n.refreshMetadata, Ic.refresh, () async {
            await MetadataLocalizer.clearCache();
            s.markLibraryChanged();
            _toast(l10n.metadataCleared);
          }),
        ];
      case _Section.services:
        return [
          settingIntro(l10n.servicesIntro),
          ...[
            settingHeader('TMDB'),
            settingIntro(l10n.metadataIntro),
            textSetting(actions, l10n, l10n.tmdbApiKey,
                value: app.tmdbApiKey, obscure: true, hint: l10n.tmdbApiKeyHint, onChanged: (v) => _update(app.copyWith(tmdbApiKey: v))),
            actionSetting(l10n.testTmdbKey, Ic.wifiTethering, () async {
              final tmdb = s.tmdb;
              final problem = tmdb == null ? l10n.tmdbKeyFirst : await tmdb.check().then((x) => x == null ? null : l10n.tmdbProblem(x));
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem ?? l10n.tmdbKeyWorks);
            }),
          ],
          ...[
            settingHeader(l10n.ratingsHeader),
            settingIntro(l10n.ratingsIntro),
            textSetting(actions, l10n, l10n.mdblistApiKey,
                value: app.mdblistApiKey, obscure: true, hint: l10n.mdblistApiKeyHint, onChanged: (v) => _update(app.copyWith(mdblistApiKey: v))),
            actionSetting(l10n.testMdblistKey, Ic.wifiTethering, () async {
              final mdblist = s.mdblist;
              final problem = mdblist == null ? l10n.mdblistKeyFirst : await mdblist.check();
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem ?? l10n.mdblistKeyWorks);
            }),
            for (final (source, title, hint) in [
              (RatingSource.community, l10n.ratingCommunity, l10n.ratingCommunityHint),
              (RatingSource.tmdb, 'TMDB', l10n.ratingNeedsMdblist),
              (RatingSource.imdb, 'IMDb', l10n.ratingNeedsMdblist),
              (RatingSource.tomatoes, l10n.ratingTomatoes, l10n.ratingNeedsMdblist),
              (RatingSource.popcorn, l10n.ratingPopcorn, l10n.ratingNeedsMdblist),
              (RatingSource.metacritic, 'Metacritic', l10n.ratingNeedsMdblist),
            ])
              toggleSetting(title, subtitle: hint, value: app.showsRating(source), onChanged: (v) => _update(app.withRating(source, v))),
          ],
          ...[
            settingHeader(l10n.sectionRequests),
            settingIntro(l10n.requestsIntro),
            textSetting(actions, l10n, l10n.seerrAddress,
                value: app.seerrUrl, hint: l10n.seerrAddressHint, onChanged: (v) => _update(app.copyWith(seerrUrl: v))),
            textSetting(actions, l10n, l10n.seerrApiKey,
                value: app.seerrApiKey, obscure: true, hint: l10n.seerrApiKeyHint, onChanged: (v) => _update(app.copyWith(seerrApiKey: v))),
            actionSetting(l10n.testConnection, Ic.wifiTethering, () async {
              final problem = await s.checkSeerr();
              UiSounds.play(problem == null ? UiSound.select : UiSound.error);
              _toast(problem == null ? l10n.connected : l10n.seerrProblem(problem));
            }),
          ],
        ];
      case _Section.liveTv:
        return [
          settingIntro(l10n.liveTvIntro),
          textSetting(actions, l10n, l10n.xtreamServer,
              value: app.xtreamUrl, hint: 'http://provider.example:8080', onChanged: (v) => _update(app.copyWith(xtreamUrl: v))),
          for (var i = 0; i <= app.xtreamAccounts.length; i++) ...[
            textSetting(actions, l10n, l10n.xtreamAccountUser(i + 1),
                value: i < app.xtreamAccounts.length ? app.xtreamAccounts[i].$1 : '', onChanged: (v) => _setXtreamAccount(i, user: v)),
            if (i < app.xtreamAccounts.length)
              textSetting(actions, l10n, l10n.xtreamAccountPassword(i + 1),
                  value: app.xtreamAccounts[i].$2, obscure: true, onChanged: (v) => _setXtreamAccount(i, password: v)),
          ],
          actionSetting(l10n.testConnection, Ic.wifiTethering, () async {
            final server = XtreamServer(app.xtreamUrl, [for (final (u, p) in app.xtreamAccounts) XtreamAccount(u, p)]);
            final statuses = await server.statuses();
            UiSounds.play(statuses.isNotEmpty && statuses.every((x) => x.usable) ? UiSound.select : UiSound.error);
            _toast([
              for (final x in statuses)
                x.problem != null
                    ? l10n.xtreamAccountProblem(x.number, x.problem!)
                    : x.free
                        ? l10n.xtreamAccountFree(x.number, x.active, x.max)
                        : l10n.xtreamAccountBusy(x.number, x.active, x.max),
            ].join('\n'));
          }),
          settingHeader(l10n.livePlaylist),
          settingIntro(l10n.livePlaylistIntro),
          textSetting(actions, l10n, l10n.livePlaylistUrl,
              value: app.playlistUrl,
              hint: 'http://192.168.1.10:8000/api/channels.m3u',
              onChanged: (v) => _update(app.copyWith(playlistUrl: v))),
          textSetting(actions, l10n, l10n.livePlaylistGuide,
              value: app.playlistGuideUrl,
              hint: 'http://192.168.1.10:8000/api/xmltv.xml',
              onChanged: (v) => _update(app.copyWith(playlistGuideUrl: v))),
          actionSetting(l10n.testConnection, Ic.wifiTethering, () async {
            String message;
            try {
              final res = await http.get(Uri.parse(app.playlistUrl.trim())).timeout(const Duration(seconds: 12));
              if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
              final found = parseM3u(utf8.decode(res.bodyBytes, allowMalformed: true), res.request!.url);
              message = l10n.livePlaylistFound(found.channels.length);
            } catch (e) {
              message = l10n.livePlaylistProblem('$e');
            }
            _toast(message);
          }),
        ];
      case _Section.diagnostics:
        return [
          settingIntro(l10n.logsIntro),
          el('p', cls: 'title setting-version', text: l10n.appVersionLabel(Release.name)),
          if (TvLog.available) actionSetting(l10n.sendLogs, Ic.outbox, _sendLogs, subtitle: l10n.sendLogsHint),
          textSetting(actions, l10n, l10n.webhookUrl,
              value: p.webhookUrl,
              hint: 'http://homeassistant.local:8123/api/webhook/zerk_play',
              onChanged: (v) => _savePlayer(p.copyWith(webhookUrl: v.trim()))),
        ];
      case _Section.account:
        return [
          el('p', cls: 'title', text: s.janus.session.serverUrl.toString()),
          el('p', cls: 'body setting-intro', text: l10n.signedInOnDevice),
          if (HubLink.linked)
            actionSetting(l10n.hubLinkedSetting, Ic.sync, () => s.refreshHub(),
                subtitle: l10n.hubLinkedSettingValue(HubLink.code ?? '', HubLink.config!.serverName)),
          actionSetting(l10n.privacyPolicy, Ic.privacy, () => _push(PrivacyPage(l10n)), subtitle: l10n.privacyPolicyHint),
          actionSetting(l10n.signOut, Ic.logout, _signOut, subtitle: l10n.privacyDeleteData),
          actionSetting(l10n.exitApp, Ic.power, () => exitRequested?.call()),
        ];
    }
  }

  Future<void> _signOut() async {
    final userId = s.isSignedIn ? s.janus.session.userId : null;
    if (userId != null) {
      final a = s.settings;
      bool mine(String key, Object? _) => key.startsWith('$userId/');
      await s.updateSettings(a.copyWith(
        homeRows: {...a.homeRows}..remove(userId),
        hiddenLibraries: {...a.hiddenLibraries}..remove(userId),
        homeCollections: {...a.homeCollections}..remove(userId),
        libraryPicks: {...a.libraryPicks}..removeWhere(mine),
        posterSizes: {...a.posterSizes}..removeWhere(mine),
      ));
    }
    await s.signOut();
    final storage = web.window.localStorage;
    final keys = [for (var i = 0; i < storage.length; i++) ?storage.key(i)];
    for (final key in keys) {
      if (key == 'flutter.anime.index.v1' || key == 'flutter.playback.pendingStops.v1' || key.startsWith('flutter.tracks.')) {
        storage.removeItem(key);
      }
    }
  }

  web.HTMLElement _subtitlePreview(PlayerSettings p) {
    const width = 640.0, height = width * 9 / 16;
    const unit = height / SubtitleStyle.reference;
    final scale = p.subtitleScale;
    final caption = div('preview-caption', [
      el('span', text: l10n.subtitlePreviewLine1),
      el('br'),
      el('span', text: l10n.subtitlePreviewLine2),
    ])
      ..px('bottom', p.subtitleBottomMargin * unit)
      ..px('font-size', SubtitleStyle.fontSize * unit * scale * 0.8);
    caption.style
      ..fontWeight = p.subtitleBold ? '700' : '400'
      ..color = _css(p.subtitleColor);
    if (p.subtitleBackground) {
      caption.classList.add('boxed');
      caption.style.setProperty('--box', _css(SubtitleStyle.boxColor(p)));
    } else {
      final stroke = SubtitleStyle.outline * unit * scale * 2;
      final shadow = SubtitleStyle.shadow * unit * scale;
      caption.style
        ..setProperty('-webkit-text-stroke', '${stroke}px #000')
        ..setProperty('paint-order', 'stroke fill')
        ..textShadow = '${shadow}px ${shadow}px 0 #000';
    }
    return div('subtitle-preview', [caption]);
  }

  static String _css(int argb) =>
      'rgba(${(argb >> 16) & 255}, ${(argb >> 8) & 255}, ${argb & 255}, ${((argb >> 24) & 255) / 255})';

  void _pickCustomColor(PlayerSettings p) {
    _push(TextInputPage(l10n,
        title: l10n.colorCustom,
        initial: SubtitleStyle.formatHex(p.subtitleColor),
        hint: l10n.colorCustomHint,
        validate: (v) => SubtitleStyle.parseHex(v) == null ? l10n.colorCustomInvalid : null, onDone: (text) {
      actions.pop();
      final color = text == null ? null : SubtitleStyle.parseHex(text);
      if (color != null) _savePlayer(p.copyWith(subtitleColor: color));
    }));
  }

  @override
  void resumed() => _rebuild();

  @override
  void dispose() => s.removeListener(_rebuild);
}

class HomeRowsPage extends Page {
  HomeRowsPage(this.s, this.l10n) : super(div('page settings-sub')) {
    root.appendChild(div('settings-sub-viewport', [_track]));
    s.addListener(_build);
    s.libraries().then((_) => _build());
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final _track = div('settings-track');
  final _zones = <Zone>[];
  late final String _userId = s.janus.session.userId;

  @override
  List<Zone> get zones => _zones;

  @override
  bool get hasRail => false;

  void _save(HomeRowLayout next) => s.updateSettings(s.settings.withHomeRows(_userId, next));

  void _build() {
    final defaults = homeRowDefaults(s);
    final layout = s.settings.homeRowsOf(_userId);
    final rows = layout.arrange(defaults);
    final libraries = {for (final l in s.knownLibraries) l.id: l};
    final oldGrid = _zones.length > 1 ? _zones[1] : null;
    final onReset = current == (_zones.isEmpty ? null : _zones.first);
    _track.clear();
    _zones.clear();
    final reset = tvButton(Ic.restart, l10n.resetToDefault)..toggle('disabled', layout.isDefault);
    _track
      ..appendChild(el('h1', cls: 'headline', text: l10n.homeRows))
      ..appendChild(el('p', cls: 'body setting-intro', text: l10n.homeRowsIntro))
      ..appendChild(div('settings-reset', [reset]));
    final lines = <List<Setting>>[];
    for (final (i, row) in rows.indexed) {
      final toggle = toggleSetting(
        homeRowLabel(l10n, row.id, libraries: libraries, events: s.activeEvents),
        subtitle: switch (row.id) {
          HomeRowIds.nextUp => l10n.homeRowNextUpHint,
          HomeRowIds.homeCollections => l10n.homeCollectionsCount(s.settings.homeCollectionsOf(_userId).length),
          _ when HomeRowIds.generated(row.id) != null => l10n.homeRowGeneratedHint,
          _ => null,
        },
        value: layout.enabled(row),
        onChanged: (v) => _save(layout.toggled(row.id, v)),
      );
      Setting move(int iconCode, String label, int delta, bool enabled) => Setting(
            tvButton(iconCode, label, collapsed: true)..toggle('disabled', !enabled),
            onActivate: () {
              if (!enabled) return UiSounds.play(UiSound.bump);
              UiSounds.play(UiSound.select);
              _save(layout.moved(defaults, row.id, delta));
            },
          );
      final up = move(Ic.arrowUp, l10n.moveUp, -1, i > 0);
      final down = move(Ic.arrowDown, l10n.moveDown, 1, i < rows.length - 1);
      lines.add([toggle, up, down]);
      _track.appendChild(div('settings-line', [toggle.element, up.element, down.element]));
    }
    final resetZone = ElementsZone([reset], onActivate: (_) {
      if (layout.isDefault) return UiSounds.play(UiSound.bump);
      UiSounds.play(UiSound.select);
      _save(const HomeRowLayout());
    });
    final grid = SettingsZone(lines, track: _track, viewHeight: 1080 - 90);
    if (oldGrid != null) {
      grid
        ..index = oldGrid.index.clamp(0, grid.count - 1)
        ..visited = true;
    }
    _zones.addAll([resetZone, grid]);
    if (onReset) {
      Nav.focusZone(this, resetZone);
    } else if (oldGrid != null) {
      Nav.focusZone(this, grid);
    }
  }

  @override
  void dispose() => s.removeListener(_build);
}

class HomeCollectionsPage extends Page {
  HomeCollectionsPage(this.s, this.l10n) : super(div('page settings-sub')) {
    root.appendChild(div('settings-sub-viewport', [_track]));
    _picked = [...s.settings.homeCollectionsOf(_userId)];
    s.catalog.boxSets().then((all) {
      _all = all;
      _build();
    });
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final _track = div('settings-track');
  final _zones = <Zone>[];
  late final String _userId = s.janus.session.userId;
  late List<(String, String)> _picked;
  List<EmbyItem>? _all;

  @override
  List<Zone> get zones => _zones;

  @override
  bool get hasRail => false;

  void _save(List<(String, String)> next) {
    _picked = next;
    s.updateSettings(s.settings.withHomeCollections(_userId, next));
    _build();
  }

  void _build() {
    final old = _zones.isEmpty ? null : _zones.first as SettingsZone;
    _track.clear();
    _zones.clear();
    _track
      ..appendChild(el('h1', cls: 'headline', text: l10n.homeCollections))
      ..appendChild(el('p', cls: 'body setting-intro', text: l10n.homeCollectionsIntro));
    final lines = <List<Setting>>[];
    if (_picked.isNotEmpty) {
      _track.appendChild(settingHeader(l10n.onHome, first: true));
      for (final (i, (id, name)) in _picked.indexed) {
        final toggle = toggleSetting(name, value: true, onChanged: (_) => _save([for (final c in _picked) if (c.$1 != id) c]));
        if (i == 0) {
          lines.add([toggle]);
          _track.appendChild(div('settings-line', [toggle.element, div('settings-gap')]));
          continue;
        }
        final up = Setting(tvButton(Ic.arrowUp, l10n.moveUp, collapsed: true), onActivate: () {
          UiSounds.play(UiSound.select);
          _save([..._picked]..insert(i - 1, _picked.removeAt(i)));
        });
        lines.add([toggle, up]);
        _track.appendChild(div('settings-line', [toggle.element, up.element]));
      }
    }
    _track.appendChild(settingHeader(l10n.collections, first: _picked.isEmpty));
    final all = _all;
    final picked = {for (final (id, _) in _picked) id};
    if (all == null) {
      _track.appendChild(el('p', cls: 'body', text: l10n.loadingLine1));
    } else if (all.isEmpty) {
      _track.appendChild(el('p', cls: 'body', text: l10n.homeCollectionsNone));
    } else {
      for (final c in all) {
        if (picked.contains(c.id)) continue;
        final toggle = toggleSetting(c.name,
            subtitle: c.childCount == null ? null : '${c.childCount}', value: false, onChanged: (_) => _save([..._picked, (c.id, c.name)]));
        lines.add([toggle]);
        _track.appendChild(div('settings-line', [toggle.element, div('settings-gap')]));
      }
    }
    final zone = SettingsZone(lines, track: _track, viewHeight: 1080 - 90);
    if (old != null) {
      zone
        ..index = old.index.clamp(0, zone.count == 0 ? 0 : zone.count - 1)
        ..visited = true;
    }
    _zones.add(zone);
    if (active && old != null) Nav.focusZone(this, zone);
  }
}

class SideMenuItemsPage extends Page {
  SideMenuItemsPage(this.s, this.l10n) : super(div('page settings-sub')) {
    root.appendChild(div('settings-sub-viewport', [_track]));
    s.addListener(_build);
    _build();
  }

  final AppServices s;
  final L10n l10n;
  final _track = div('settings-track');
  SettingsZone? _zone;

  @override
  List<Zone> get zones => [?_zone];

  @override
  bool get hasRail => false;

  void _build() {
    final hidden = s.settings.hiddenTabs;
    final tabs = [for (final t in shellTabs(s, respectHidden: false)) if (tabCanHide(t)) t];
    _track
      ..clear()
      ..appendChild(el('h1', cls: 'headline', text: l10n.sideMenuItems))
      ..appendChild(el('p', cls: 'body setting-intro', text: l10n.sideMenuItemsIntro));
    final settings = <Setting>[
      for (final t in tabs)
        toggleSetting(t.label(l10n), value: !hidden.contains(t.name), onChanged: (shown) {
          final next = {...s.settings.hiddenTabs};
          shown ? next.remove(t.name) : next.add(t.name);
          s.updateSettings(s.settings.copyWith(hiddenTabs: next));
        }),
    ];
    for (final x in settings) {
      _track.appendChild(x.element);
    }
    final old = _zone;
    final zone = _zone = SettingsZone.column(settings, track: _track, viewHeight: 1080 - 90);
    if (old != null) {
      zone
        ..index = old.index.clamp(0, settings.isEmpty ? 0 : settings.length - 1)
        ..visited = true;
    }
    if (active) Nav.refocus(this);
  }

  @override
  void dispose() => s.removeListener(_build);
}
