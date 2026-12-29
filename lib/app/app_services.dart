import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/frame_rate_limit_stub.dart' if (dart.library.ui) '../core/frame_rate_limit.dart';
import '../core/host.dart';
import '../core/http/trust_all_certs.dart';
import '../core/log/app_log.dart';
import '../core/storage/shared_preferences_store.dart';
import '../core/emby/emby_api_exception.dart';
import '../core/emby/models/emby_item.dart';
import '../core/emby/server_kind.dart';
import '../data/anime.dart';
import '../data/catalog_api.dart';
import '../data/collection_index.dart';
import '../data/metadata_localizer.dart';
import '../core/windows/display_tweaks.dart';
import '../data/recommendations.dart';
import '../data/season_events.dart';
import '../data/seerr_api.dart';
import '../data/title_tags.dart';
import '../data/tmdb_api.dart';
import '../data/user_profile.dart';
import '../data/emby_live_tv.dart';
import '../data/libraries.dart';
import '../data/title_ratings.dart';
import '../data/xtream/live_catalog.dart';
import '../data/xtream/xtream.dart';
import '../playback/emby_playback_api.dart';
import '../playback/interface_refresh.dart';
import '../playback/player_settings.dart';
import '../playback/sync/watch_together.dart';
import '../services/janus/janus_service.dart';
import '../services/updater/updater.dart';
import '../ui/core/clock_format.dart';
import '../ui/core/card_marks.dart';
import '../ui/core/cover_text.dart';
import '../ui/core/effects.dart';
import '../ui/core/ui_sounds.dart';
import '../ui/focus/reveal_scrolling.dart';
import 'app_settings.dart';
import 'hub_link.dart';
import 'interface_defaults.dart';
import 'notifications.dart';
import 'promo.dart';
import 'server_profiles.dart';

final class AppServices extends ChangeNotifier {
  AppServices._({
    required this.janus,
    required this.catalog,
    required this.playback,
    required this.together,
    required this.profiles,
    required this._settings,
    required this._servers,
  }) {
    var togetherAvailable = together.available;
    together.addListener(() {
      if (together.available == togetherAvailable) return;
      togetherAvailable = together.available;
      notifyListeners();
    });
    var hasProfile = profiles.profile != null;
    profiles.addListener(() {
      if ((profiles.profile != null) == hasProfile) return;
      hasProfile = profiles.profile != null;
      notifyListeners();
    });
    HubLink.changed.addListener(_detectHub);
    var promoKey = _promoKey;
    promo.addListener(() {
      if (_promoKey == promoKey) return;
      promoKey = _promoKey;
      notifyListeners();
    });
    _rebuildSeerr();
    _rebuildMetadata();
    _syncHidden();
    _warmLiveTv();
    unawaited(_detectEmbyTv());
    unawaited(_detectRole());
  }

  final promo = Promo();

  bool? _admin;

  bool _pairedJustNow = false;

  bool get pairedJustNow => _pairedJustNow;

  String get _promoKey {
    final c = promo.config;
    final s = c.surfaces;
    return [c.enabled, s.locked, s.settings, s.home, s.moments, s.viewer].join(',');
  }

  PromoRole? get promoRole {
    final admin = _admin;
    if (Updater.store || HubLink.linked || !isSignedIn || admin == null) return null;
    return admin ? PromoRole.owner : PromoRole.viewer;
  }

  bool promoAllows(PromoSrc src) {
    final role = promoRole;
    return role != null && promo.config.allows(src, role);
  }

  bool get featuresLocked => promoAllows(PromoSrc.lockedTogether);

  static bool Function() mediaBusy = () => false;

  static void Function(int? accent) onAccent = (_) {};

  bool get promoBusy => mediaBusy() || together.room != null;

  Future<void> _detectRole() async {
    if (Updater.store || !janus.isAuthenticated) return _setAdmin(null);
    final userId = janus.session.userId;
    try {
      final user = await janus.client.getJson('/Users/$userId');
      if (!janus.isAuthenticated || janus.session.userId != userId) return;
      final policy = user['Policy'];
      _setAdmin(policy is Map && policy['IsAdministrator'] == true);
      if (promoRole != null) {
        await promo.ensureFresh();
        offerPromoMoment();
      }
    } catch (e) {
      debugPrint('[promo] role: $e');
    }
  }

  void _setAdmin(bool? admin) {
    if (admin == _admin) return;
    _admin = admin;
    notifyListeners();
  }

  Future<void> promoMoment(PromoSrc src) async {
    if (!promoAllows(src)) return;
    await promo.queue(src);
    offerPromoMoment();
  }

  bool offerPromoMoment() {
    if (promoRole != PromoRole.owner || !promo.config.enabled || !promo.config.surfaces.moments) return false;
    return promo.offerMoment(busy: promoBusy);
  }

  Future<String> serverName() async {
    try {
      final info = await janus.client.getJson('/System/Info/Public');
      final name = info['ServerName'];
      if (name is String && name.trim().isNotEmpty) return name.trim();
    } catch (e) {
      debugPrint('[promo] server name: $e');
    }
    return janus.session.serverUrl.host;
  }

  Future<bool> _hasOtherZerkDevice() async {
    final session = janus.session;
    final json = await janus.client.getJson('/Devices', queryParameters: {'UserId': session.userId});
    final items = json['Items'];
    if (items is! List) return false;
    String norm(Object? id) => '${id ?? ''}'.replaceAll('-', '').toLowerCase();
    return items.any((d) =>
        d is Map &&
        d['Id'] != session.deviceId &&
        '${d['AppName'] ?? ''}'.startsWith(session.clientName) &&
        norm(d['LastUserId']) == norm(session.userId));
  }

  Future<void> _checkSecondDevice() async {
    if (promoRole != PromoRole.owner || !promo.config.surfaces.moments) return;
    try {
      if (await _hasOtherZerkDevice()) await promoMoment(PromoSrc.momentSecondDevice);
    } catch (e) {
      debugPrint('[promo] devices: $e');
    }
  }

  Future<void> linkFromPair(String code) async {
    final before = janus.isAuthenticated ? '${janus.session.serverUrl}' : null;
    final config = await HubLink.redeem(code);
    _pairedJustNow = true;
    _hubChanged();
    await updateSettings(config.applyTo(_settings));
    if (before != null && !_sameServer(before, config.serverUrl)) {
      _pairedJustNow = false;
      await signOut();
      return;
    }
    await (together.detect(), profiles.detect()).wait;
    notifyListeners();
  }

  void finishPairing() {
    if (!_pairedJustNow) return;
    _pairedJustNow = false;
    notifyListeners();
  }

  final JanusService janus;
  final CatalogApi catalog;
  final EmbyPlaybackApi playback;

  final WatchTogether together;

  final ProfileService profiles;

  AppSettings _settings;
  AppSettings get settings => _settings;

  SeerrApi? _seerr;

  final libraryChanged = ValueNotifier<int>(0);

  final mediaAdded = ValueNotifier<int>(0);

  String? _newestMedia;
  bool _checkingMedia = false;

  Future<void> checkNewMedia() async {
    if (!isSignedIn || _checkingMedia || mediaBusy()) return;
    _checkingMedia = true;
    final owner = _animeOwnerNow;
    try {
      final newest = '$owner|${(await catalog.newestIds()).join(',')}';
      if (owner != _animeOwnerNow) return;
      final before = _newestMedia;
      _newestMedia = newest;
      if (before == null || before == newest || !before.startsWith('$owner|')) return;
      debugPrint('[library] new media on the server');
      mediaAdded.value++;
    } catch (e) {
      debugPrint('[library] new media check: $e');
    } finally {
      _checkingMedia = false;
    }
  }

  void markLibraryChanged() {
    _librariesLoad = null;
    catalog.forgetHiddenContent();
    libraryChanged.value++;
  }

  void _syncHidden() {
    catalog.hiddenLibraries = hiddenLibraries;
    catalog.collectionsSource = _settings.collectionsSource;
  }

  List<ServerLibrary>? _libraries;
  Future<List<ServerLibrary>>? _librariesLoad;

  List<ServerLibrary> get knownLibraries => _libraries ?? const [];

  Set<String> get hiddenLibraries =>
      isSignedIn ? _settings.hiddenLibrariesOf(janus.session.userId) : const <String>{};

  List<ServerLibrary> get visibleLibraries => Libraries.visible(knownLibraries, hiddenLibraries);

  Future<List<ServerLibrary>> libraries() => _librariesLoad ??= () async {
        try {
          final views = await catalog.views();
          final before = [for (final l in knownLibraries) '${l.id}:${l.name}'].join('|');
          _libraries = views;
          _librariesError = null;
          if (before != [for (final l in views) '${l.id}:${l.name}'].join('|')) notifyListeners();
          unawaited(refreshAnime());
          return views;
        } catch (e) {
          debugPrint('[libraries] $e');
          _librariesLoad = null;
          _librariesError = e;
          return knownLibraries;
        }
      }();

  Object? _librariesError;

  Object? get librariesError => _librariesError;

  bool get noLibraries => _libraries?.isEmpty ?? false;

  Future<List<ServerLibrary>> reloadLibraries() {
    _librariesLoad = null;
    _librariesError = null;
    return libraries();
  }

  void _forgetLibraries() {
    _librariesError = null;
    _libraries = null;
    _librariesLoad = null;
    _syncHidden();
  }

  AnimeIndex _anime = AnimeIndex.empty;
  String _animeOwner = '';
  DateTime? _animeAt;
  Future<void>? _animeLoad;

  static const _animeIndexKey = 'anime.index.v1';
  static const _animeTmdbKey = 'anime.tmdb.v2';

  AnimeIndex get anime => isSignedIn && _animeOwner == _animeOwnerNow ? _anime : AnimeIndex.empty;

  String get _animeOwnerNow => isSignedIn ? '${janus.session.serverUrl}|${janus.session.userId}' : '';

  Future<void> _restoreAnime() async {
    if (!isSignedIn) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(_animeIndexKey) ?? 'null');
      if (raw is! Map || raw['owner'] != _animeOwnerNow) return;
      _anime = AnimeIndex.fromJson(raw);
      _animeOwner = _animeOwnerNow;
    } catch (e) {
      debugPrint('[anime] restore: $e');
    }
  }

  Future<void> refreshAnime({bool force = false}) {
    if (!isSignedIn) return Future.value();
    final owner = _animeOwnerNow;
    final at = _animeAt;
    final fresh = _animeOwner == owner && at != null && DateTime.now().difference(at) < const Duration(minutes: 10);
    if (fresh && !force) return Future.value();
    return _animeLoad ??= _findAnime(owner).whenComplete(() => _animeLoad = null);
  }

  Future<void> _findAnime(String owner) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString(_animeTmdbKey) ?? '{}');
      final t = tmdb;
      final finder = AnimeFinder(
        scan: catalog.animeScan,
        tmdbDetails: t == null
            ? null
            : (series, id) => t.get('/${series ? 'tv' : 'movie'}/$id', query: const {'append_to_response': 'keywords'}),
        known: {
          if (stored is Map)
            for (final e in stored.entries)
              if (e.value is bool) '${e.key}': e.value as bool,
        },
      );
      final libraries = _libraries ?? await catalog.views();
      final found = await finder.find(Libraries.visible(libraries, hiddenLibraries));
      if (_animeOwnerNow != owner) return;
      if (finder.looked > 0) await prefs.setString(_animeTmdbKey, jsonEncode(finder.known));
      debugPrint('[anime] ${found.series.length} series, ${found.movies.length} films, ${finder.looked} TMDB lookups');
      _animeAt = DateTime.now();
      final changed = _animeOwner != owner || found != _anime;
      _anime = found;
      _animeOwner = owner;
      if (!changed) return;
      await prefs.setString(_animeIndexKey, jsonEncode({'owner': owner, ...found.toJson()}));
      notifyListeners();
    } catch (e) {
      debugPrint('[anime] $e');
    }
  }

  SeerrApi? get seerr => _seerr;

  Recommender get recommender => Recommender(
        catalog: catalog,
        seerr: _seerr,
        tmdb: tmdb,
        language: _settings.tmdbLanguage,
      );

  TitleTags? _titleTags;

  TitleTags? get titleTags {
    final t = tmdb;
    if (t == null) return _titleTags = null;
    final language = _settings.tmdbLanguage;
    final cached = _titleTags;
    if (cached != null && cached.tmdb.apiKey == t.apiKey && cached.language == language) return cached;
    return _titleTags = TitleTags(t, language: language);
  }

  bool get isSignedIn => janus.isAuthenticated;

  Future<MixedItems> myList() async {
    final entries = profiles.profile?.list ?? const <ListEntry>[];
    if (entries.isEmpty) return const [];
    final libraryIds = [for (final e in entries) if (e.isLibraryOnly && e.embyId != null) e.embyId!];
    final media = [for (final e in entries) ?e.media];
    final (byId, resolved) = await (
      libraryIds.isEmpty
          ? Future.value(const <String, EmbyItem>{})
          : catalog.query(ids: libraryIds, limit: libraryIds.length).then((p) => {
                for (final i in p.items) i.id.replaceAll('-', '').toLowerCase(): i,
              }),
      recommender.resolve(media),
    ).wait;
    final byKey = <String, Object>{
      for (final r in resolved)
        if (ListEntry.of(r) case final e?) e.key: r,
    };
    return [
      for (final e in entries)
        if (e.isLibraryOnly)
          ?byId[e.embyId]
        else if (byKey[e.key] case final item? when item is EmbyItem || _seerr != null)
          item,
    ];
  }

  void _detectHub() {
    unawaited(together.detect());
    unawaited(profiles.detect());
  }

  static Future<AppServices> create() async {
    final store = SharedPreferencesStore();
    await store.init();
    final hadSettings = await AppSettings.exist();
    var settings = await AppSettings.load();
    await HubLink.load();
    if (HubLink.config case final hub?) {
      final followed = InterfaceDefaults.apply(settings, hub.interfaceDefaults);
      if (!mapEquals(followed.hubInterface, settings.hubInterface)) await followed.save();
      settings = followed;
    }
    await loadRepairedCertificates();
    setAcceptInvalidCertificates(settings.acceptInvalidCertificates);
    UiSounds.enabled = settings.sounds;
    ClockFormat.style = settings.clockStyle;
    Effects.apply(settings.reduceEffects);
    CoverText.apply(title: settings.coverTitles, year: settings.coverYears);
    CardMarks.favorites = settings.favoriteBadge;
    CardMarks.collectionFrame = settings.collectionFrame;
    CardMarks.rounded = settings.roundedCorners;
    CardMarks.roundCast = settings.roundCast;
    RevealScrolling.edges = settings.rowScrolling == RowScrolling.edges;
    if (Host.isDesktop) ZerkBinding.maxFps = settings.frameRateLimit;
    InterfaceRefresh.setTarget(settings.interfaceRefreshRate);
    SteadyFrames.setEnabled(settings.steadyFrames);
    if (settings.vrrOff) VrrPreference.apply(true);
    RecommendationFilter.hideAnimation = settings.hideAnimation;

    final janus = JanusService(
      store: store,
      deviceName: Host.deviceName,
      appVersion: AppLog.appVersion.split('+').first,
    );
    await janus.init();
    await janus.restoreSession();
    if (!hadSettings && janus.isAuthenticated) {
      settings = settings.copyWith(onboarded: true);
      await settings.save();
    }
    final services = AppServices._(
      janus: janus,
      catalog: CatalogApi(janus: janus),
      playback: EmbyPlaybackApi(janus: janus),
      together: WatchTogether(
        credentials: () => janus.isAuthenticated ? (token: janus.session.accessToken, userId: janus.session.userId) : null,
        device: Host.isAndroid ? 'Android TV' : Host.isLinux ? 'Linux' : 'Windows',
      ),
      profiles: ProfileService(janus: janus),
      settings: settings,
      servers: await ServerProfiles.load(),
    );
    if (janus.isAuthenticated) unawaited(services._rememberServer());
    services._detectHub();
    await services._restoreAnime();
    if (janus.isAuthenticated) {
      unawaited(services.playback.registerCapabilities().catchError((Object e) {
        debugPrint('[emby] capabilities: $e');
      }));
      unawaited(services.playback.flushPendingStops());
    }
    if (HubLink.linked) unawaited(services.refreshHub());
    services._eventsKey = [for (final e in services.activeEvents) e.id].join(',');
    services._hubChanged();
    services._hubTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (HubLink.due) unawaited(services.refreshHub());
      services._checkEvents();
      services.refreshNotices();
    });
    Timer(const Duration(seconds: 20), services.refreshNotices);
    services._statusTimer = Timer.periodic(const Duration(minutes: 3), (_) {
      final s = HubLink.status.value;
      if (s != null && (!s.up || s.maintenance)) unawaited(HubLink.checkStatus());
    });
    services._mediaTimer = Timer.periodic(const Duration(minutes: 3), (_) => unawaited(services.checkNewMedia()));
    unawaited(services.checkNewMedia());
    return services;
  }

  Timer? _mediaTimer;
  Timer? _hubTimer;
  Timer? _statusTimer;

  Object? _testEvents;

  List<SeasonEvent> get activeEvents =>
      SeasonEvent.active(SeasonEvent.list(_testEvents ?? HubLink.config?.json['events']), DateTime.now());

  void showTestEvents(Object? json) {
    _testEvents = json;
    _checkEvents();
  }

  SeasonEventLoader get eventLoader =>
      SeasonEventLoader(catalog: catalog, recommender: recommender, tmdb: tmdb, requests: seerr != null);

  String _eventsKey = '';

  void _checkEvents() {
    final key = [for (final e in activeEvents) e.id].join(',');
    if (key == _eventsKey) return;
    _eventsKey = key;
    applyHubLook();
    notifyListeners();
  }

  int? get _accent =>
      activeEvents.map((e) => e.accent).nonNulls.firstOrNull ?? HubLink.config?.branding.accent;

  void refreshNotices() {
    if (!HubLink.linked || !isSignedIn) return;
    unawaited(HubNotices.refresh(token: janus.session.accessToken, userId: janus.session.userId));
  }

  void applyHubLook() {
    onAccent(_accent);
  }

  void _hubChanged() {
    applyHubLook();
    final config = HubLink.config;
    HubLink.status.value = config?.status;
    if (config != null && (!config.status.up || config.status.message.isNotEmpty)) {
      unawaited(HubLink.checkStatus(force: true));
    }
    unawaited(_applyFixes());
  }

  Future<void> _applyFixes() async {
    final fixes = [for (final f in HubLink.config?.fixes ?? const <Map<String, Object?>>[]) if (!HubLink.fixDone(f['id'] as String)) f];
    if (fixes.isEmpty) return;
    var player = await PlayerSettings.load();
    for (final f in fixes) {
      final value = f['value'];
      player = switch (f['setting']) {
        'maxBitrate' when value is num => player.copyWith(maxStreamingBitrate: value.toInt()),
        'hwdec' when value is String => player.copyWith(hwdec: value),
        'passthrough' when value is List => player.copyWith(passthrough: {
            for (final v in value) ?PassthroughCodec.values.asNameMap()['$v'],
          }),
        'exclusive' when value is bool => player.copyWith(audioExclusive: value),
        'matchHz' when value is bool => player.copyWith(matchRefreshRate: value),
        'subMode' when value is String => player.copyWith(subtitleMode: SubtitleMode.values.asNameMap()[value]),
        'resetPlayer' => const PlayerSettings().copyWith(showTimeRemaining: Host.isDesktop),
        _ => player,
      };
      debugPrint('[hub] applied fix ${f['setting']}');
    }
    await player.save();
    for (final f in fixes) {
      await HubLink.markFixDone(f['id'] as String);
    }
    unawaited(HubLink.refresh().then((_) {}, onError: (Object e) => debugPrint('[hub] fixes ack: $e')));
  }

  @override
  void dispose() {
    _mediaTimer?.cancel();
    _hubTimer?.cancel();
    _statusTimer?.cancel();
    promo.dispose();
    super.dispose();
  }

  void checkHub() {
    unawaited(checkNewMedia());
    if (HubLink.olderThan(const Duration(minutes: 5))) unawaited(refreshHub());
  }

  bool get liveTvAvailable => _settings.xtreamConfigured || playlist.configured;

  late final embyLiveTv = EmbyLiveTv(janus);
  bool _embyTvAvailable = false;

  bool get embyTvAvailable => !liveTvAvailable && _embyTvAvailable;

  bool get serverTvAvailable => _embyTvAvailable;

  Future<void> _detectEmbyTv() async {
    if (!janus.isAuthenticated) return;
    final available = await embyLiveTv.available();
    if (available == _embyTvAvailable) return;
    _embyTvAvailable = available;
    notifyListeners();
  }

  XtreamServer get xtream =>
      XtreamServer(_settings.xtreamUrl, [for (final (u, p) in _settings.xtreamAccounts) XtreamAccount(u, p)]);

  M3uPlaylist get playlist => M3uPlaylist(_settings.playlistUrl, _settings.playlistGuideUrl);

  void _warmLiveTv() => LiveTv(xtream, playlist).warmUp();

  MdbListApi? _mdblist;

  MdbListApi? get mdblist {
    final key = _settings.mdblistApiKey.trim();
    if (key.isEmpty) return null;
    return _mdblist?.apiKey == key ? _mdblist : _mdblist = MdbListApi(key);
  }

  Future<TitleRatings?> titleRatings(int tmdbId, {required bool tv}) async =>
      await mdblist?.ratings(tmdbId, tv: tv) ?? await seerr?.ratings(tmdbId, tv ? SeerrMediaType.tv : SeerrMediaType.movie);

  TmdbApi? get tmdb {
    final key = _settings.tmdbApiKey.trim();
    return key.isEmpty ? null : TmdbApi(apiKey: key);
  }

  Future<void> updateSettings(AppSettings next) async {
    final metadataChanged =
        next.tmdbApiKey != _settings.tmdbApiKey || next.metadataLanguage != _settings.metadataLanguage;
    final recommendationsChanged = next.hideAnimation != _settings.hideAnimation;
    final hiddenBefore = hiddenLibraries;
    final xtreamChanged = next.xtreamUrl != _settings.xtreamUrl || next.xtreamAccounts.length != _settings.xtreamAccounts.length ||
        next.xtreamAccounts.indexed.any((e) => e.$2 != _settings.xtreamAccounts[e.$1]) ||
        next.playlistUrl != _settings.playlistUrl || next.playlistGuideUrl != _settings.playlistGuideUrl;
    final vrrChanged = next.vrrOff != _settings.vrrOff;
    _settings = next;
    setAcceptInvalidCertificates(next.acceptInvalidCertificates);
    _syncHidden();
    UiSounds.enabled = next.sounds;
    ClockFormat.style = next.clockStyle;
    Effects.apply(next.reduceEffects);
    CoverText.apply(title: next.coverTitles, year: next.coverYears);
    CardMarks.favorites = next.favoriteBadge;
    CardMarks.collectionFrame = next.collectionFrame;
    CardMarks.rounded = next.roundedCorners;
    CardMarks.roundCast = next.roundCast;
    RevealScrolling.edges = next.rowScrolling == RowScrolling.edges;
    if (Host.isDesktop) ZerkBinding.maxFps = next.frameRateLimit;
    InterfaceRefresh.setTarget(next.interfaceRefreshRate);
    SteadyFrames.setEnabled(next.steadyFrames);
    if (vrrChanged) VrrPreference.apply(next.vrrOff);
    RecommendationFilter.hideAnimation = next.hideAnimation;
    _rebuildSeerr();
    if (metadataChanged) _rebuildMetadata();
    if (xtreamChanged) _warmLiveTv();
    await next.save();
    notifyListeners();
    if (xtreamChanged) unawaited(_detectEmbyTv());
    final hiddenNow = hiddenLibraries;
    final hiddenChanged = hiddenNow.length != hiddenBefore.length || !hiddenNow.containsAll(hiddenBefore);
    if (hiddenChanged) _animeAt = null;
    if (metadataChanged || recommendationsChanged || hiddenChanged) markLibraryChanged();
  }

  Future<void> signIn(
      {required String server, ServerKind kind = ServerKind.emby, required String username, required String password, String? quickSecret}) async {
    await janus.login(serverUrl: server, kind: kind, username: username, password: password, quickSecret: quickSecret);
    _forgetLibraries();
    HubLink.droppedMessage = null;
    catalog.collections?.invalidate();
    try {
      await playback.registerCapabilities();
    } catch (_) {}
    notifyListeners();
    unawaited(_detectEmbyTv());
    _detectHub();
    unawaited(_rememberServer(username: username));
    _admin = null;
    unawaited(_detectRole().then((_) => _checkSecondDevice()));
  }

  Future<void> signInOneTime(HubInvite invite) async {
    final quick = invite.existing ? await janus.startQuickConnect(invite.url, invite.kind) : null;
    if (quick == null) await janus.reach(invite.url, invite.kind);
    final used = await HubLink.useOneTime(invite, quickCode: quick?.code);
    final config = await linkHub(used.code, hub: invite.hub);
    try {
      await signIn(
          server: config.serverUrl,
          kind: config.serverKind,
          username: used.username,
          password: used.password ?? '',
          quickSecret: quick?.secret);
    } catch (_) {
      await unlinkHub();
      rethrow;
    }
  }

  Future<HubConfig> linkHub(String code, {String? hub}) async {
    final config = await HubLink.redeem(code, hub: hub);
    _hubChanged();
    await updateSettings(config.applyTo(_settings));
    return config;
  }

  Future<void>? _refreshing;

  Future<void> refreshHub() => _refreshing ??= _refreshHub().whenComplete(() => _refreshing = null);

  Future<void> _refreshHub() async {
    final linkedServer = HubLink.config?.serverUrl;
    final era = HubLink.era;
    final previousLanguage = HubLink.config?.json['metadataLanguage'];
    try {
      final config = await HubLink.refresh();
      if (config != null && era == HubLink.era) {
        _hubChanged();
        await updateSettings(
            config.applyTo(_settings, previousLanguage: previousLanguage is String ? previousLanguage : null));
        await _followServerMove(linkedServer, config);
      }
    } on HubLinkException catch (e) {
      if (!e.dropsLink) return;
      debugPrint('[hub] link dropped: ${e.code}');
      HubLink.droppedMessage = e.message;
      applyHubLook();
      await updateSettings(InterfaceDefaults.apply(_settings, const {}).copyWith(
        seerrUrl: '',
        seerrApiKey: '',
        tmdbApiKey: '',
        mdblistApiKey: '',
        xtreamUrl: '',
        xtreamAccounts: const [],
        playlistUrl: '',
        playlistGuideUrl: '',
      ));
      if (janus.isAuthenticated && (linkedServer == null || _sameServer('${janus.session.serverUrl}', linkedServer))) {
        await signOut();
      }
    }
  }

  static const _moveFromKey = 'hub.serverMoveFrom';

  Future<void> _followServerMove(String? before, HubConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getString(_moveFromKey);
    if (!janus.isAuthenticated || config.serverUrl.isEmpty) return;
    final current = '${janus.session.serverUrl}';
    if (_sameServer(current, config.serverUrl)) {
      if (pending != null) await prefs.remove(_moveFromKey);
      return;
    }
    final from = pending ?? (before != null && !_sameServer(before, config.serverUrl) ? before : null);
    if (from == null || !_sameServer(current, from)) return;
    final target = Uri.tryParse(config.serverUrl);
    if (target == null) return;
    await prefs.setString(_moveFromKey, from);
    try {
      await janus.moveServer(target);
      await prefs.remove(_moveFromKey);
      debugPrint('[hub] server moved to ${target.host}');
      _forgetLibraries();
      catalog.collections?.invalidate();
      markLibraryChanged();
      notifyListeners();
      unawaited(_detectEmbyTv());
      _detectHub();
    } on EmbyApiException catch (e) {
      debugPrint('[hub] server move: ${e.statusCode}');
      if (e.statusCode == 401 || e.statusCode == 403) {
        await prefs.remove(_moveFromKey);
        await signOut();
      }
    } catch (e) {
      debugPrint('[hub] server move failed, retrying later: $e');
    }
  }

  static bool _sameServer(String a, String b) {
    String norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');
    return norm(a) == norm(b);
  }

  Future<void> unlinkHub() async {
    final wasRelay = _settings.seerrUrl.endsWith('/seerr-proxy');
    await HubLink.unlink();
    HubNotices.clear();
    applyHubLook();
    final own = InterfaceDefaults.apply(_settings, const {});
    await updateSettings(wasRelay ? own.copyWith(seerrUrl: '', seerrApiKey: '') : own);
    notifyListeners();
  }

  List<ServerProfile> _servers;
  bool _switching = false;
  int _serverEra = 0;

  int get serverEra => _serverEra;

  List<ServerProfile> get otherServers => [
        for (final p in _servers)
          if (!isSignedIn || !p.isFor('${janus.session.serverUrl}', janus.session.userId)) p,
      ];

  Future<void> _rememberServer({String? username}) async {
    if (!isSignedIn) return;
    final session = janus.session;
    final url = '${session.serverUrl}';
    final known = _servers.where((p) => p.isFor(url, session.userId)).firstOrNull;
    var user = username ?? known?.username ?? '';
    final name = HubLink.config?.displayName ?? '';
    await _storeServer(known, username: user, name: name.isNotEmpty ? name : known?.name ?? '');
    final (fetchedName, fetchedUser) = await (
      name.isNotEmpty ? Future.value(name) : serverName(),
      user.isNotEmpty
          ? Future.value(user)
          : janus.client.getJson('/Users/${session.userId}').then((j) => '${j['Name'] ?? ''}', onError: (Object _) => ''),
    ).wait;
    user = fetchedUser;
    if (!isSignedIn || !identical(janus.session, session)) return;
    await _storeServer(known, username: user, name: fetchedName);
    notifyListeners();
  }

  Future<void> _storeServer(ServerProfile? known, {String? username, String? name}) async {
    if (!isSignedIn) return;
    final session = janus.session;
    final settings = _settings.serverState;
    final hubLink = HubLink.linked ? await HubLink.stored() : null;
    final moveFrom = (await SharedPreferences.getInstance()).getString(_moveFromKey);
    if (!isSignedIn || !identical(janus.session, session)) return;
    _servers = ServerProfiles.upsert(
      _servers,
      ServerProfile(
        url: '${session.serverUrl}',
        kind: session.kind,
        token: session.accessToken,
        userId: session.userId,
        name: name ?? known?.name ?? '',
        username: username ?? known?.username ?? '',
        hubLink: hubLink,
        moveFrom: moveFrom,
        settings: settings,
      ),
    );
    await ServerProfiles.save(_servers);
  }

  Future<void> _keepCurrentServer() async {
    if (!isSignedIn) return;
    final url = '${janus.session.serverUrl}', userId = janus.session.userId;
    await _storeServer(_servers.where((p) => p.isFor(url, userId)).firstOrNull);
  }

  void _leaveServer() {
    together.leave();
    profiles.clear();
    HubNotices.clear();
    RequestStatuses.clear();
    _embyTvAvailable = false;
    _admin = null;
    _pairedJustNow = false;
    _animeAt = null;
    HubLink.droppedMessage = null;
    _serverEra++;
  }

  Future<bool> switchServer(ServerProfile target) async {
    if (_switching || mediaBusy()) return false;
    _switching = true;
    try {
      await _keepCurrentServer();
      final next = _servers.where((p) => p.isFor(target.url, target.userId)).firstOrNull;
      if (next == null) return false;
      _leaveServer();
      await HubLink.restore(next.hubLink);
      final prefs = await SharedPreferences.getInstance();
      final moveFrom = next.moveFrom;
      moveFrom == null ? await prefs.remove(_moveFromKey) : await prefs.setString(_moveFromKey, moveFrom);
      await janus.adopt(serverUrl: next.url, kind: next.kind, accessToken: next.token, userId: next.userId);
      _forgetLibraries();
      catalog.forgetHiddenContent();
      await updateSettings(InterfaceDefaults.apply(_settings, HubLink.config?.interfaceDefaults ?? const {})
          .withServerState(next.settings)
          .copyWith(onboarded: true));
      _rebuildMetadata();
      _hubChanged();
      await _restoreAnime();
      debugPrint('[servers] switched to ${next.host}');
      notifyListeners();
      unawaited(_rememberServer());
      unawaited(playback.registerCapabilities().catchError((Object e) {
        debugPrint('[emby] capabilities: $e');
      }));
      unawaited(playback.flushPendingStops());
      unawaited(_detectEmbyTv());
      unawaited(_detectRole());
      unawaited(checkNewMedia());
      _detectHub();
      if (HubLink.linked) unawaited(refreshHub());
      refreshNotices();
      return true;
    } finally {
      _switching = false;
    }
  }

  Future<bool> addServer() async {
    if (_switching || !isSignedIn || mediaBusy()) return false;
    _switching = true;
    try {
      await _keepCurrentServer();
      final own = _settings.serverState;
      final linked = HubLink.linked;
      _leaveServer();
      await HubLink.restore(null);
      await janus.logout();
      _forgetLibraries();
      applyHubLook();
      await updateSettings(InterfaceDefaults.apply(_settings, const {}).withServerState({
        if (!linked)
          for (final key in const ['tmdbApiKey', 'mdblistApiKey', 'metadataLanguage']) key: own[key],
      }));
      _detectHub();
      return true;
    } finally {
      _switching = false;
    }
  }

  Future<void> removeServer(ServerProfile profile) async {
    _servers = ServerProfiles.without(_servers, profile.url, profile.userId);
    await ServerProfiles.save(_servers);
    notifyListeners();
  }

  Future<void> signOut() async {
    final leaving = isSignedIn ? janus.session : null;
    together.leave();
    profiles.clear();
    await janus.logout();
    if (leaving != null) {
      _servers = ServerProfiles.without(_servers, '${leaving.serverUrl}', leaving.userId);
      await ServerProfiles.save(_servers);
    }
    _forgetLibraries();
    _embyTvAvailable = false;
    _admin = null;
    _pairedJustNow = false;
    _detectHub();
    notifyListeners();
  }

  void _rebuildSeerr() {
    final s = _settings;
    if (!s.seerrConfigured) {
      _seerr = null;
      return;
    }
    _seerr = SeerrApi(
      baseUrl: seerrBaseUrl(s.seerrUrl),
      apiKey: s.seerrApiKey.trim(),
      language: s.tmdbMetadataEnabled ? s.metadataLanguage : null,
      embyUserId: () => janus.isAuthenticated ? janus.session.userId : null,
      embyToken: () => janus.isAuthenticated ? janus.session.accessToken : null,
    );
  }

  static Uri seerrBaseUrl(String raw) {
    final url = raw.trim();
    if (url.contains('://')) return Uri.parse(url);
    final host = Uri.parse('http://$url').host.toLowerCase();
    final ip = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host) || host.contains(':');
    final lan = ip ||
        host == 'localhost' ||
        !host.contains('.') ||
        ['.local', '.lan', '.home', '.internal'].any(host.endsWith);
    return Uri.parse('${lan ? 'http' : 'https'}://$url');
  }

  Future<SeerrProblem?> checkSeerr() async {
    final seerr = _seerr;
    if (seerr == null) return const SeerrProblem(SeerrProblemKind.notConfigured);
    final problem = await seerr.check();
    debugPrint('[seerr] check ${seerr.baseUrl}: ${problem ?? 'ok'}');
    final raw = _settings.seerrUrl.trim();
    if (problem == null || raw.contains('://')) return problem;
    final other = seerr.baseUrl.replace(scheme: seerr.baseUrl.scheme == 'http' ? 'https' : 'http');
    final alt = SeerrApi(baseUrl: other, apiKey: seerr.apiKey, language: seerr.language);
    final altProblem = await alt.check();
    debugPrint('[seerr] check $other: ${altProblem ?? 'ok'}');
    if (altProblem != null) return problem;
    await updateSettings(_settings.copyWith(seerrUrl: other.toString()));
    return null;
  }

  void _rebuildMetadata() {
    final s = _settings;
    final localizer = catalog.localizer = s.tmdbMetadataEnabled
        ? MetadataLocalizer(
            tmdb: TmdbApi(apiKey: s.tmdbApiKey),
            language: s.metadataLanguage,
            seriesTmdbIds: catalog.seriesTmdbIds,
          )
        : null;
    final key = s.tmdbApiKey.trim();
    catalog.collections = key.isEmpty
        ? null
        : CollectionIndex(
            movies: catalog.movieRefs,
            tmdb: localizer ??
                MetadataLocalizer(tmdb: TmdbApi(apiKey: key), language: 'en-US', seriesTmdbIds: catalog.seriesTmdbIds),
          );
  }
}

final class AppServicesScope extends InheritedNotifier<AppServices> {
  const AppServicesScope({super.key, required AppServices services, required super.child})
      : super(notifier: services);

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppServicesScope>()!.notifier!;

  static AppServices read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppServicesScope>()!.notifier!;
}
