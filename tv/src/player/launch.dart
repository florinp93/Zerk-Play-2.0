import 'dart:async';

import '../../../lib/app/app_services.dart';
import '../../../lib/core/emby/models/emby_item.dart';
import '../../../lib/l10n/app_localizations.dart';
import '../../../lib/playback/live_session.dart';
import '../../../lib/playback/playback_session.dart';
import '../../../lib/playback/player_settings.dart';
import '../../../lib/ui/core/artwork.dart';
import '../pages/title_page.dart';
import '../pages/together.dart' show memberAvatar;
import 'avplay.dart';
import 'player_page.dart';
import 'video_backend.dart';

bool _playing = false;

bool get playbackActive => _playing;

void Function()? onPlaybackEnded;

Future<EmbyItem?> playItem(
  AppServices s,
  L10n l10n,
  PageActions actions,
  void Function(PlayerPage page) remove,
  EmbyItem item, {
  Duration? start,
  String? mediaSourceId,
  int? audioIndex,
  int? subtitleIndex,
  List<EmbyItem> queue = const [],
}) async {
  if (_playing) return null;
  _playing = true;
  try {
    final resent = await s.playback.flushPendingStops().timeout(const Duration(seconds: 3), onTimeout: () => {});
    final target = item.isSeries || item.isSeason ? await s.catalog.episodeToPlay(item) : item;
    if (target == null) return null;
    final stale = resent.contains(target.id) && start == null;
    final full = target.mediaSources.isNotEmpty && !stale ? target : await s.catalog.item(target.id);
    final settings = await PlayerSettings.load();
    final session = PlaybackSession(
      player: AvPlay.available
          ? AvPlayBackend(settings: settings, l10n: l10n, actions: actions, remove: remove)
          : TvVideoBackend(settings: settings, l10n: l10n, actions: actions, remove: remove),
      api: s.playback,
      artwork: (item) => (
        backdrop: s.catalog.backdrop(item),
        logo: s.catalog.logo(item),
        still: s.catalog.landscape(item, width: 640),
      ),
      cover: (item) => s.catalog.albumCover(item, width: 800),
      localize: s.catalog.localize,
      together: s.together,
      avatarOf: (member) => memberAvatar(s, member),
      fetchItem: s.catalog.item,
      settings: settings,
      l10n: l10n,
      versionPreferences: s.settings.versionPreferences,
      onVersionChosen: (scope, key) {
        final prefs = Map<String, String>.from(s.settings.versionPreferences)..[scope] = key;
        unawaited(s.updateSettings(s.settings.copyWith(versionPreferences: prefs)));
      },
    );
    await session.run(PlaybackRequest(full,
        start: start, mediaSourceId: mediaSourceId, audioIndex: audioIndex, subtitleIndex: subtitleIndex, queue: queue));
    s.markLibraryChanged();
    return session.lastItem ?? full;
  } catch (e) {
    actions.toast(l10n.couldNotPlayVideo('$e'));
    return null;
  } finally {
    _playing = false;
    onPlaybackEnded?.call();
  }
}

Future<void> playLive(
  AppServices s,
  L10n l10n,
  PageActions actions,
  void Function(PlayerPage page) remove,
  LiveShare share, {
  ZapList? zap,
  int channel = 0,
}) async {
  if (_playing) return;
  _playing = true;
  try {
    final settings = await PlayerSettings.load();
    final session = LiveSession(
      player: AvPlay.available
          ? AvPlayBackend(settings: settings, l10n: l10n, actions: actions, remove: remove)
          : TvVideoBackend(settings: settings, l10n: l10n, actions: actions, remove: remove),
      server: s.xtream,
      title: share.title,
      sources: share.sources,
      settings: settings,
      l10n: l10n,
      together: s.together,
      share: share,
      zap: zap,
      channel: channel,
    );
    await session.run(share.first);
  } catch (e) {
    actions.toast(l10n.couldNotPlayVideo('$e'));
  } finally {
    _playing = false;
    onPlaybackEnded?.call();
  }
}
