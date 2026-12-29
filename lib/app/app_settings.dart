import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/host.dart';
import '../core/system_locale.dart';
import '../data/catalog_api.dart';
import 'home_rows.dart';


const uiLanguages = {'en': 'English', 'ro': 'Română', 'fr': 'Français', 'de': 'Deutsch', 'es': 'Español', 'pl': 'Polski', 'zh': '简体中文'};

const metadataLanguages = {
  '': 'From the server (Emby)',
  'en-US': 'English',
  'ro-RO': 'Română',
  'fr-FR': 'Français',
  'de-DE': 'Deutsch',
  'es-ES': 'Español',
  'it-IT': 'Italiano',
  'pt-PT': 'Português',
  'pt-BR': 'Português (Brasil)',
  'pl-PL': 'Polski',
  'hu-HU': 'Magyar',
  'ja-JP': '日本語',
  'ko-KR': '한국어',
  'zh-CN': '简体中文',
};

enum TrailerMode {
  autoplay,

  onRequest,

  off,
}

enum PosterSize {
  tiny(120),
  small(160),
  medium(200),
  large(300);

  const PosterSize(this.cardWidth);

  final double cardWidth;
}

enum HeroSize { full, half, quarter, off }

enum RowScrolling { anchored, edges }

enum LibraryView {
  posters,

  cards,

  list,
}

enum CollectionLayout { timeline, grid }

const guideWindowChoices = [150, 240, 360];

enum TextSize {
  small(0.88),
  medium(1.0),
  large(1.2);

  const TextSize(this.scale);

  final double scale;
}

enum ReduceEffects { auto, on, off }

enum ContinueWatchingAction { details, play }

enum CollectionsView {
  cinematic,

  covers,

  wide,
}

enum CollectionsOrder { recent, alphabetical, random }

enum MenuLayout { side, pinned, top }

enum LauncherEpisodeArt {
  series,

  episode,
}

enum TechInfoPlacement { bottom, underButtons }

enum RatingSource { community, imdb, tmdb, tomatoes, popcorn, metacritic }

const defaultRatingSources = [RatingSource.community, RatingSource.tomatoes, RatingSource.popcorn];

enum ClockStyle { auto, h12, h24 }

const screensaverChoices = [0, 2, 5, 10, 15, 30];

const defaultScreensaverMinutes = 10;

const spotlightChoices = [5, 8, 12, 20, 0];

const defaultSpotlightSeconds = 8;

final class AppSettings {
  const AppSettings({
    this.seerrUrl = '',
    this.seerrApiKey = '',
    this.tmdbApiKey = '',
    this.mdblistApiKey = '',
    this.metadataLanguage = '',
    this.hubMetadataLanguage,
    this.hubInterface = const {},
    this.sounds = true,
    this.hideAnimation = true,
    this.favoriteBadge = true,
    this.groupCollections = false,
    this.foldersView = false,
    this.folderDefaults = const [],
    this.folderSorts = const {},
    this.homeClock = false,
    this.menuLayout = MenuLayout.side,
    this.hiddenTabs = const {},
    this.clockStyle = ClockStyle.auto,
    this.screensaverMinutes = defaultScreensaverMinutes,
    this.launcherEpisodeArt = LauncherEpisodeArt.series,
    this.techInfoPlacement = TechInfoPlacement.bottom,
    this.acceptInvalidCertificates = false,
    this.versionPreferences = const {},
    this.uiLanguage = '',
    this.onboarded = false,
    this.trailers = TrailerMode.autoplay,
    this.trailerSound = false,
    this.xtreamUrl = '',
    this.xtreamAccounts = const [],
    this.playlistUrl = '',
    this.playlistGuideUrl = '',
    this.startFullScreen = false,
    this.frameRateLimit = 0,
    this.monitor = '',
    this.interfaceRefreshRate = 0,
    this.steadyFrames = false,
    this.vrrOff = false,
    this.posterSize = PosterSize.medium,
    this.heroSize = HeroSize.full,
    this.rowScrolling = RowScrolling.anchored,
    this.coverTitles = true,
    this.coverYears = true,
    this.collectionsView = CollectionsView.cinematic,
    this.collectionFrame = true,
    this.roundedCorners = true,
    this.roundCast = true,
    this.seasonPosters = false,
    this.collectionsOrder = CollectionsOrder.recent,
    this.spotlightSeconds = defaultSpotlightSeconds,
    this.reduceEffects = ReduceEffects.auto,
    this.collectionsSource = CollectionsSource.both,
    this.continueWatchingAction = ContinueWatchingAction.details,
    this.libraryView = LibraryView.posters,
    this.homeCollections = const {},
    this.cardTrailers = true,
    this.textSize = TextSize.medium,
    this.interfaceScale = 1,
    this.homeRows = const {},
    this.hiddenLibraries = const {},
    this.libraryPicks = const {},
    this.posterSizes = const {},
    this.librarySorts = const {},
    this.collectionLayout = CollectionLayout.timeline,
    this.guideWindow = 150,
    this.guideFirst = false,
    this.rotateBackdrops = true,
    this.newestFirstSeries = const [],
    this.ratingSources = defaultRatingSources,
  });

  final String seerrUrl;
  final String seerrApiKey;

  final String tmdbApiKey;

  final String mdblistApiKey;

  final String metadataLanguage;

  final String? hubMetadataLanguage;

  final Map<String, Object> hubInterface;
  final bool sounds;

  final bool hideAnimation;
  final bool favoriteBadge;
  final bool groupCollections;
  final bool foldersView;
  final List<String> folderDefaults;
  final Map<String, String> folderSorts;
  final bool homeClock;
  final MenuLayout menuLayout;
  final Set<String> hiddenTabs;
  final ClockStyle clockStyle;
  final int screensaverMinutes;
  final LauncherEpisodeArt launcherEpisodeArt;
  final TechInfoPlacement techInfoPlacement;
  final bool acceptInvalidCertificates;

  final Map<String, String> versionPreferences;

  final String uiLanguage;

  final bool onboarded;

  final TrailerMode trailers;

  final bool trailerSound;


  final String xtreamUrl;
  final List<(String, String)> xtreamAccounts;

  final String playlistUrl;
  final String playlistGuideUrl;

  final bool startFullScreen;

  final int frameRateLimit;

  final String monitor;

  final int interfaceRefreshRate;
  final bool steadyFrames;
  final bool vrrOff;
  final PosterSize posterSize;
  final HeroSize heroSize;
  final RowScrolling rowScrolling;
  final bool coverTitles;
  final bool coverYears;
  final CollectionsView collectionsView;
  final bool collectionFrame;
  final bool roundedCorners;
  final bool roundCast;
  final bool seasonPosters;
  final CollectionsOrder collectionsOrder;
  final int spotlightSeconds;
  final ReduceEffects reduceEffects;
  final CollectionsSource collectionsSource;
  final ContinueWatchingAction continueWatchingAction;
  final LibraryView libraryView;

  final Map<String, List<(String, String)>> homeCollections;

  final bool cardTrailers;

  final TextSize textSize;

  final double interfaceScale;

  final Map<String, HomeRowLayout> homeRows;

  final Map<String, List<String>> hiddenLibraries;

  final Map<String, String> libraryPicks;
  final Map<String, String> posterSizes;

  final Map<String, String> librarySorts;
  final CollectionLayout collectionLayout;
  final int guideWindow;

  final bool guideFirst;

  final bool rotateBackdrops;
  final List<String> newestFirstSeries;

  final List<RatingSource> ratingSources;

  bool showsRating(RatingSource source) => ratingSources.contains(source);

  AppSettings withRating(RatingSource source, bool on) => copyWith(ratingSources: [
        for (final s in RatingSource.values)
          if (s == source ? on : ratingSources.contains(s)) s,
      ]);

  bool newestFirst(String seriesId) => newestFirstSeries.contains(seriesId);

  AppSettings withNewestFirst(String seriesId, bool on) => copyWith(newestFirstSeries: [
        for (final id in newestFirstSeries) if (id != seriesId) id,
        if (on) seriesId,
      ]);

  HomeRowLayout homeRowsOf(String userId) => homeRows[userId] ?? const HomeRowLayout();

  AppSettings withHomeRows(String userId, HomeRowLayout layout) =>
      copyWith(homeRows: {...homeRows, userId: layout}..removeWhere((_, v) => v.isDefault));

  Set<String> hiddenLibrariesOf(String userId) => {...?hiddenLibraries[userId]};

  AppSettings withHiddenLibraries(String userId, Set<String> ids) =>
      copyWith(hiddenLibraries: {...hiddenLibraries, userId: ids.toList()..sort()}..removeWhere((_, v) => v.isEmpty));

  String? libraryPickOf(String userId, String page) => libraryPicks['$userId/$page'];

  AppSettings withLibraryPick(String userId, String page, String? libraryId) => copyWith(
      libraryPicks: {...libraryPicks, '$userId/$page': libraryId ?? ''}..removeWhere((_, v) => v.isEmpty));

  Map<String, Object?> get serverState => {
        'seerrUrl': seerrUrl,
        'seerrApiKey': seerrApiKey,
        'tmdbApiKey': tmdbApiKey,
        'mdblistApiKey': mdblistApiKey,
        'metadataLanguage': metadataLanguage,
        'hubMetadataLanguage': hubMetadataLanguage ?? '',
        'xtreamUrl': xtreamUrl,
        'xtreamAccounts': [for (final (u, p) in xtreamAccounts) [u, p]],
        'playlistUrl': playlistUrl,
        'playlistGuideUrl': playlistGuideUrl,
      };

  AppSettings withServerState(Map<String, Object?> j) {
    String text(String key) => j[key] is String ? j[key] as String : '';
    return copyWith(
      seerrUrl: text('seerrUrl'),
      seerrApiKey: text('seerrApiKey'),
      tmdbApiKey: text('tmdbApiKey'),
      mdblistApiKey: text('mdblistApiKey'),
      metadataLanguage: text('metadataLanguage'),
      hubMetadataLanguage: text('hubMetadataLanguage'),
      xtreamUrl: text('xtreamUrl'),
      xtreamAccounts: [
        for (final a in j['xtreamAccounts'] is List ? j['xtreamAccounts'] as List : const [])
          if (a is List && a.length == 2) ('${a[0]}', '${a[1]}'),
      ],
      playlistUrl: text('playlistUrl'),
      playlistGuideUrl: text('playlistGuideUrl'),
    );
  }

  String? librarySortOf(String userId, String page) => librarySorts['$userId/$page'];

  AppSettings withLibrarySort(String userId, String page, String sort) =>
      copyWith(librarySorts: {...librarySorts, '$userId/$page': sort});

  PosterSize posterSizeOf(String userId, String page) =>
      PosterSize.values.asNameMap()[posterSizes['$userId/$page']] ?? posterSize;

  PosterSize? posterSizeOverrideOf(String userId, String page) => PosterSize.values.asNameMap()[posterSizes['$userId/$page']];

  AppSettings withPosterSizeOverride(String userId, String page, PosterSize? size) =>
      copyWith(posterSizes: {...posterSizes, '$userId/$page': size?.name ?? ''}..removeWhere((_, v) => v.isEmpty));

  List<(String, String)> homeCollectionsOf(String userId) => homeCollections[userId] ?? const [];

  AppSettings withHomeCollections(String userId, List<(String, String)> picked) =>
      copyWith(homeCollections: {...homeCollections, userId: picked});

  String get resolvedUiLanguage {
    if (uiLanguages.containsKey(uiLanguage)) return uiLanguage;
    final system = systemLanguageCode();
    return uiLanguages.containsKey(system) ? system : 'en';
  }

  String get uiMetadataLanguage =>
      const {'ro': 'ro-RO', 'fr': 'fr-FR', 'de': 'de-DE', 'es': 'es-ES', 'pl': 'pl-PL', 'zh': 'zh-CN'}[resolvedUiLanguage] ?? 'en-US';

  String get tmdbLanguage => metadataLanguage.isEmpty ? 'en-US' : metadataLanguage;

  bool get tmdbMetadataEnabled => tmdbApiKey.trim().isNotEmpty && metadataLanguage.isNotEmpty;

  bool get xtreamConfigured => xtreamUrl.trim().isNotEmpty && xtreamAccounts.isNotEmpty;

  bool get seerrConfigured => seerrUrl.trim().isNotEmpty && seerrApiKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? seerrUrl,
    String? seerrApiKey,
    String? tmdbApiKey,
    String? mdblistApiKey,
    String? metadataLanguage,
    String? hubMetadataLanguage,
    Map<String, Object>? hubInterface,
    bool? sounds,
    bool? hideAnimation,
    bool? favoriteBadge,
    bool? groupCollections,
    bool? foldersView,
    List<String>? folderDefaults,
    Map<String, String>? folderSorts,
    bool? homeClock,
    MenuLayout? menuLayout,
    Set<String>? hiddenTabs,
    ClockStyle? clockStyle,
    int? screensaverMinutes,
    LauncherEpisodeArt? launcherEpisodeArt,
    TechInfoPlacement? techInfoPlacement,
    bool? acceptInvalidCertificates,
    Map<String, String>? versionPreferences,
    String? uiLanguage,
    bool? onboarded,
    TrailerMode? trailers,
    bool? trailerSound,
    String? xtreamUrl,
    List<(String, String)>? xtreamAccounts,
    String? playlistUrl,
    String? playlistGuideUrl,
    bool? startFullScreen,
    int? frameRateLimit,
    String? monitor,
    int? interfaceRefreshRate,
    bool? steadyFrames,
    bool? vrrOff,
    PosterSize? posterSize,
    HeroSize? heroSize,
    RowScrolling? rowScrolling,
    bool? coverTitles,
    bool? coverYears,
    CollectionsView? collectionsView,
    bool? collectionFrame,
    bool? roundedCorners,
    bool? roundCast,
    bool? seasonPosters,
    CollectionsOrder? collectionsOrder,
    int? spotlightSeconds,
    ReduceEffects? reduceEffects,
    CollectionsSource? collectionsSource,
    ContinueWatchingAction? continueWatchingAction,
    LibraryView? libraryView,
    Map<String, List<(String, String)>>? homeCollections,
    bool? cardTrailers,
    TextSize? textSize,
    double? interfaceScale,
    Map<String, HomeRowLayout>? homeRows,
    Map<String, List<String>>? hiddenLibraries,
    Map<String, String>? libraryPicks,
    Map<String, String>? posterSizes,
    Map<String, String>? librarySorts,
    CollectionLayout? collectionLayout,
    int? guideWindow,
    bool? guideFirst,
    bool? rotateBackdrops,
    List<String>? newestFirstSeries,
    List<RatingSource>? ratingSources,
  }) =>
      AppSettings(
        seerrUrl: seerrUrl ?? this.seerrUrl,
        seerrApiKey: seerrApiKey ?? this.seerrApiKey,
        tmdbApiKey: tmdbApiKey ?? this.tmdbApiKey,
        mdblistApiKey: mdblistApiKey ?? this.mdblistApiKey,
        metadataLanguage: metadataLanguage ?? this.metadataLanguage,
        hubMetadataLanguage: hubMetadataLanguage ?? this.hubMetadataLanguage,
        hubInterface: hubInterface ?? this.hubInterface,
        sounds: sounds ?? this.sounds,
        hideAnimation: hideAnimation ?? this.hideAnimation,
        favoriteBadge: favoriteBadge ?? this.favoriteBadge,
        groupCollections: groupCollections ?? this.groupCollections,
        foldersView: foldersView ?? this.foldersView,
        folderDefaults: folderDefaults ?? this.folderDefaults,
        folderSorts: folderSorts ?? this.folderSorts,
        homeClock: homeClock ?? this.homeClock,
        menuLayout: menuLayout ?? this.menuLayout,
        hiddenTabs: hiddenTabs ?? this.hiddenTabs,
        clockStyle: clockStyle ?? this.clockStyle,
        screensaverMinutes: screensaverMinutes ?? this.screensaverMinutes,
        launcherEpisodeArt: launcherEpisodeArt ?? this.launcherEpisodeArt,
        techInfoPlacement: techInfoPlacement ?? this.techInfoPlacement,
        acceptInvalidCertificates: acceptInvalidCertificates ?? this.acceptInvalidCertificates,
        versionPreferences: versionPreferences ?? this.versionPreferences,
        uiLanguage: uiLanguage ?? this.uiLanguage,
        onboarded: onboarded ?? this.onboarded,
        trailers: trailers ?? this.trailers,
        trailerSound: trailerSound ?? this.trailerSound,
        xtreamUrl: xtreamUrl ?? this.xtreamUrl,
        xtreamAccounts: xtreamAccounts ?? this.xtreamAccounts,
        playlistUrl: playlistUrl ?? this.playlistUrl,
        playlistGuideUrl: playlistGuideUrl ?? this.playlistGuideUrl,
        startFullScreen: startFullScreen ?? this.startFullScreen,
        frameRateLimit: frameRateLimit ?? this.frameRateLimit,
        monitor: monitor ?? this.monitor,
        interfaceRefreshRate: interfaceRefreshRate ?? this.interfaceRefreshRate,
        steadyFrames: steadyFrames ?? this.steadyFrames,
        vrrOff: vrrOff ?? this.vrrOff,
        posterSize: posterSize ?? this.posterSize,
        heroSize: heroSize ?? this.heroSize,
        rowScrolling: rowScrolling ?? this.rowScrolling,
        coverTitles: coverTitles ?? this.coverTitles,
        coverYears: coverYears ?? this.coverYears,
        collectionsView: collectionsView ?? this.collectionsView,
        collectionFrame: collectionFrame ?? this.collectionFrame,
        roundedCorners: roundedCorners ?? this.roundedCorners,
        roundCast: roundCast ?? this.roundCast,
        seasonPosters: seasonPosters ?? this.seasonPosters,
        collectionsOrder: collectionsOrder ?? this.collectionsOrder,
        spotlightSeconds: spotlightSeconds ?? this.spotlightSeconds,
        reduceEffects: reduceEffects ?? this.reduceEffects,
        collectionsSource: collectionsSource ?? this.collectionsSource,
        continueWatchingAction: continueWatchingAction ?? this.continueWatchingAction,
        libraryView: libraryView ?? this.libraryView,
        homeCollections: homeCollections ?? this.homeCollections,
        cardTrailers: cardTrailers ?? this.cardTrailers,
        textSize: textSize ?? this.textSize,
        interfaceScale: interfaceScale ?? this.interfaceScale,
        homeRows: homeRows ?? this.homeRows,
        hiddenLibraries: hiddenLibraries ?? this.hiddenLibraries,
        libraryPicks: libraryPicks ?? this.libraryPicks,
        posterSizes: posterSizes ?? this.posterSizes,
        librarySorts: librarySorts ?? this.librarySorts,
        collectionLayout: collectionLayout ?? this.collectionLayout,
        guideWindow: guideWindow ?? this.guideWindow,
        guideFirst: guideFirst ?? this.guideFirst,
        rotateBackdrops: rotateBackdrops ?? this.rotateBackdrops,
        newestFirstSeries: newestFirstSeries ?? this.newestFirstSeries,
        ratingSources: ratingSources ?? this.ratingSources,
      );

  static Future<bool> exist() async => (await SharedPreferences.getInstance()).containsKey(_key);

  static const _key = 'app.settings.v2';

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return AppSettings(cardTrailers: !Host.isAndroid);
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return AppSettings(
        seerrUrl: j['seerrUrl'] as String? ?? '',
        seerrApiKey: j['seerrApiKey'] as String? ?? '',
        tmdbApiKey: j['tmdbApiKey'] as String? ?? '',
        mdblistApiKey: j['mdblistApiKey'] as String? ?? '',
        metadataLanguage: j['metadataLanguage'] as String? ?? '',
        hubMetadataLanguage: j['hubMetadataLanguage'] as String?,
        hubInterface: {
          for (final MapEntry(:key, :value) in ((j['hubInterface'] as Map?) ?? const {}).entries)
            if (value is bool || value is num || value is String) '$key': value as Object,
        },
        sounds: j['sounds'] as bool? ?? true,
        hideAnimation: j['hideAnimation'] as bool? ?? true,
        favoriteBadge: j['favoriteBadge'] as bool? ?? true,
        groupCollections: j['groupCollections'] as bool? ?? false,
        foldersView: j['foldersView'] as bool? ?? false,
        folderDefaults: [for (final id in (j['folderDefaults'] as List?) ?? const []) if (id is String) id],
        folderSorts: {
          for (final MapEntry(:key, :value) in ((j['folderSorts'] as Map?) ?? const {}).entries)
            if (value is String) '$key': value,
        },
        homeClock: j['homeClock'] as bool? ?? false,
        menuLayout: MenuLayout.values.asNameMap()[j['menuLayout']] ??
            (j['pinSideMenu'] == true ? MenuLayout.pinned : MenuLayout.side),
        hiddenTabs: {for (final t in (j['hiddenTabs'] as List?) ?? const []) t.toString()},
        clockStyle: ClockStyle.values.asNameMap()[j['clockStyle']] ?? ClockStyle.auto,
        screensaverMinutes: screensaverChoices.contains(j['screensaverMinutes'])
            ? j['screensaverMinutes'] as int
            : defaultScreensaverMinutes,
        launcherEpisodeArt:
            LauncherEpisodeArt.values.asNameMap()[j['launcherEpisodeArt']] ?? LauncherEpisodeArt.series,
        techInfoPlacement: TechInfoPlacement.values.asNameMap()[j['techInfoPlacement']] ?? TechInfoPlacement.bottom,
        acceptInvalidCertificates: j['badCerts'] as bool? ?? false,
        versionPreferences: (j['versions'] as Map?)?.cast<String, String>() ?? const {},
        uiLanguage: j['uiLanguage'] as String? ?? '',
        onboarded: j['onboarded'] as bool? ?? true,
        trailers: switch (j['trailers']) {
          'onRequest' => TrailerMode.onRequest,
          'off' => TrailerMode.off,
          _ => TrailerMode.autoplay,
        },
        trailerSound: j['trailerSound'] as bool? ?? j['trailers'] == 'autoplaySound',
        xtreamUrl: j['xtreamUrl'] as String? ?? '',
        xtreamAccounts: [
          for (final a in j['xtreamAccounts'] as List? ?? const []) (a[0] as String, a[1] as String),
          if (j['xtreamAccounts'] == null && (j['xtreamUser'] as String? ?? '').isNotEmpty)
            (j['xtreamUser'] as String, j['xtreamPassword'] as String? ?? ''),
        ],
        playlistUrl: j['playlistUrl'] as String? ?? '',
        playlistGuideUrl: j['playlistGuideUrl'] as String? ?? '',
        startFullScreen: j['startFullScreen'] as bool? ?? false,
        frameRateLimit: j['frameRateLimit'] as int? ?? 0,
        monitor: j['monitor'] as String? ?? '',
        interfaceRefreshRate: j['interfaceRefreshRate'] as int? ?? 0,
        steadyFrames: j['steadyFrames'] as bool? ?? false,
        vrrOff: j['vrrOff'] as bool? ?? false,
        posterSize: PosterSize.values.asNameMap()[j['posterSize']] ?? PosterSize.medium,
        heroSize: HeroSize.values.asNameMap()[j['heroSize']] ?? HeroSize.full,
        rowScrolling: RowScrolling.values.asNameMap()[j['rowScrolling']] ?? RowScrolling.anchored,
        coverTitles: j['coverTitles'] as bool? ?? true,
        coverYears: j['coverYears'] as bool? ?? true,
        collectionsView: j['collectionsViewV'] != 2
            ? CollectionsView.cinematic
            : CollectionsView.values.asNameMap()[j['collectionsView']] ?? CollectionsView.cinematic,
        collectionFrame: j['collectionFrame'] as bool? ?? true,
        roundedCorners: j['roundedCorners'] as bool? ?? true,
        roundCast: j['roundCast'] as bool? ?? true,
        seasonPosters: j['seasonPosters'] as bool? ?? false,
        collectionsOrder: CollectionsOrder.values.asNameMap()[j['collectionsOrder']] ?? CollectionsOrder.recent,
        spotlightSeconds: spotlightChoices.contains(j['spotlightSeconds'])
            ? j['spotlightSeconds'] as int
            : defaultSpotlightSeconds,
        reduceEffects: ReduceEffects.values.asNameMap()[j['reduceEffects']] ?? ReduceEffects.auto,
        collectionsSource: CollectionsSource.values.asNameMap()[j['collectionsSource']] ?? CollectionsSource.both,
        continueWatchingAction:
            ContinueWatchingAction.values.asNameMap()[j['continueWatchingAction']] ?? ContinueWatchingAction.details,
        libraryView: LibraryView.values.asNameMap()[j['libraryView']] ?? LibraryView.posters,
        homeCollections: {
          for (final MapEntry(:key, :value) in ((j['homeCollections'] as Map?) ?? const {}).entries)
            '$key': [for (final c in value as List) (c[0] as String, c[1] as String)],
        },
        cardTrailers: Host.isAndroid && j['cardTrailersV'] != 2 ? false : j['cardTrailers'] as bool? ?? !Host.isAndroid,
        textSize: TextSize.values.asNameMap()[j['textSize']] ?? TextSize.medium,
        interfaceScale: ((j['interfaceScale'] as num?) ?? 1).toDouble().clamp(0.7, 1),
        homeRows: {
          for (final MapEntry(:key, :value) in ((j['homeRows'] as Map?) ?? const {}).entries)
            '$key': HomeRowLayout.fromJson(value),
        },
        hiddenLibraries: {
          for (final MapEntry(:key, :value) in ((j['hiddenLibraries'] as Map?) ?? const {}).entries)
            '$key': [for (final id in value as List) if (id is String) id],
        },
        libraryPicks: {
          for (final MapEntry(:key, :value) in ((j['libraryPicks'] as Map?) ?? const {}).entries)
            if (value is String) '$key': value,
        },
        posterSizes: {
          for (final MapEntry(:key, :value) in ((j['posterSizes'] as Map?) ?? const {}).entries)
            if (value is String) '$key': value,
        },
        librarySorts: {
          for (final MapEntry(:key, :value) in ((j['librarySorts'] as Map?) ?? const {}).entries)
            if (value is String) '$key': value,
        },
        collectionLayout: CollectionLayout.values.asNameMap()[j['collectionLayout']] ?? CollectionLayout.timeline,
        guideWindow: guideWindowChoices.contains(j['guideWindow']) ? j['guideWindow'] as int : 150,
        guideFirst: j['guideFirst'] == true,
        rotateBackdrops: j['rotateBackdrops'] != false,
        newestFirstSeries: [for (final id in (j['newestFirstSeries'] as List?) ?? const []) if (id is String) id],
        ratingSources: j['ratingSources'] is List
            ? [for (final n in j['ratingSources'] as List) ?RatingSource.values.asNameMap()[n]]
            : defaultRatingSources,
      );
    } catch (_) {
      return AppSettings(cardTrailers: !Host.isAndroid);
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'seerrUrl': seerrUrl,
        'seerrApiKey': seerrApiKey,
        'tmdbApiKey': tmdbApiKey,
        'mdblistApiKey': mdblistApiKey,
        'metadataLanguage': metadataLanguage,
        if (hubMetadataLanguage != null) 'hubMetadataLanguage': hubMetadataLanguage,
        if (hubInterface.isNotEmpty) 'hubInterface': hubInterface,
        'sounds': sounds,
        'hideAnimation': hideAnimation,
        'favoriteBadge': favoriteBadge,
        'groupCollections': groupCollections,
        'foldersView': foldersView,
        'folderDefaults': folderDefaults,
        'folderSorts': folderSorts,
        'homeClock': homeClock,
        'menuLayout': menuLayout.name,
        'hiddenTabs': hiddenTabs.toList()..sort(),
        'clockStyle': clockStyle.name,
        'screensaverMinutes': screensaverMinutes,
        'launcherEpisodeArt': launcherEpisodeArt.name,
        'techInfoPlacement': techInfoPlacement.name,
        'badCerts': acceptInvalidCertificates,
        'versions': versionPreferences,
        'uiLanguage': uiLanguage,
        'onboarded': onboarded,
        'trailers': trailers.name,
        'trailerSound': trailerSound,
        'xtreamUrl': xtreamUrl,
        'xtreamAccounts': [for (final (u, p) in xtreamAccounts) [u, p]],
        'playlistUrl': playlistUrl,
        'playlistGuideUrl': playlistGuideUrl,
        'startFullScreen': startFullScreen,
        'frameRateLimit': frameRateLimit,
        'monitor': monitor,
        'interfaceRefreshRate': interfaceRefreshRate,
        'steadyFrames': steadyFrames,
        'vrrOff': vrrOff,
        'posterSize': posterSize.name,
        'heroSize': heroSize.name,
        'rowScrolling': rowScrolling.name,
        'coverTitles': coverTitles,
        'coverYears': coverYears,
        'collectionsView': collectionsView.name,
        'collectionFrame': collectionFrame,
        'roundedCorners': roundedCorners,
        'roundCast': roundCast,
        'seasonPosters': seasonPosters,
        'collectionsOrder': collectionsOrder.name,
        'spotlightSeconds': spotlightSeconds,
        'reduceEffects': reduceEffects.name,
        'collectionsSource': collectionsSource.name,
        'continueWatchingAction': continueWatchingAction.name,
        'libraryView': libraryView.name,
        'homeCollections': {
          for (final MapEntry(:key, :value) in homeCollections.entries) key: [for (final (id, name) in value) [id, name]],
        },
        'cardTrailers': cardTrailers,
        'cardTrailersV': 2,
        'collectionsViewV': 2,
        'textSize': textSize.name,
        'interfaceScale': interfaceScale,
        'homeRows': {for (final MapEntry(:key, :value) in homeRows.entries) key: value.toJson()},
        'hiddenLibraries': hiddenLibraries,
        'libraryPicks': libraryPicks,
        'posterSizes': posterSizes,
        'librarySorts': librarySorts,
        'collectionLayout': collectionLayout.name,
        'guideWindow': guideWindow,
        'guideFirst': guideFirst,
        'rotateBackdrops': rotateBackdrops,
        'newestFirstSeries': newestFirstSeries,
        'ratingSources': [for (final s in ratingSources) s.name],
      }),
    );
  }
}
