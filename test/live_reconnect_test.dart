import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Display, FlutterView;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/core/storage/local_store.dart';
import 'package:zerk_play/core/windows/native_window.dart';
import 'package:zerk_play/l10n/l10n.dart';
import 'package:zerk_play/playback/emby_playback_api.dart';
import 'package:zerk_play/playback/kept_display.dart';
import 'package:zerk_play/playback/playback_session.dart';
import 'package:zerk_play/playback/player_backend.dart';
import 'package:zerk_play/playback/player_settings.dart';
import 'package:zerk_play/services/janus/janus_service.dart';
import 'package:zerk_play/ui/core/tv_scale.dart';

final class _Store implements LocalStore {
  final _values = <String, String>{};

  @override
  Future<void> init() async {}

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> remove(String key) async => _values.remove(key);
}

final class _Player implements PlayerBackend {
  @override
  final ValueNotifier<PlayerState> state = ValueNotifier(const PlayerState());

  final _events = StreamController<PlayerEvent>();
  final loads = <Uri>[];
  final states = <Map<Object?, Object?>>[];
  final pauses = <bool>[];
  bool closed = false;

  static const _tracks = [PlayerTrack(id: '1', type: 'video', selected: true)];

  @override
  Stream<PlayerEvent> get events => _events.stream;

  @override
  bool get selectsFileTracks => true;
  @override
  bool get streamSubtitles => false;
  @override
  bool get readsFileSubtitles => true;
  @override
  String? get textSubtitleFormat => null;
  @override
  bool get canDecodeAudio => false;
  @override
  bool get adjustsSpeed => false;

  @override
  Future<void> open() async {}

  @override
  void load(Uri url,
      {Duration? start, int? audioOrdinal, int? subtitleOrdinal, String? dolbyVision, dynamic source,
      bool decodeAudio = false,
      bool live = false}) {
    loads.add(url);
    state.value = const PlayerState();
    _events.add(const PlayerLoaded());
  }

  void play(Duration position) => state.value = PlayerState(position: position, tracks: _tracks);

  void end(Duration position) => state.value = PlayerState(position: position, ended: true, paused: true, tracks: _tracks);

  void press(String name) => _events.add(PlayerOsdEvent(name));

  @override
  void osd(String command, Object? data) {
    if (command == 'state') states.add(data! as Map<Object?, Object?>);
  }

  @override
  void setPaused(bool paused) => pauses.add(paused);

  @override
  Future<void> close() async => closed = true;

  @override
  Future<DisplayHdrStatus> displayHdr() async => const DisplayHdrStatus();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LostView implements FlutterView {
  @override
  Display get display => (null as Display?)!;

  @override
  Size get physicalSize => const Size(1920, 1080);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  final l10n = lookupL10n(const Locale('en'));
  late HttpServer server;
  late EmbyPlaybackApi api;
  late _Player player;
  late List<String> asked;
  var broken = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    broken = false;
    asked = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      await r.drain<void>();
      final path = r.uri.path;
      asked.add(path);
      if (broken && !path.endsWith('AuthenticateByName')) {
        r.response.statusCode = 502;
      } else {
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(path.endsWith('AuthenticateByName')
            ? {'AccessToken': 't', 'User': {'Id': 'u'}}
            : {
                'PlaySessionId': 'p${asked.length}',
                'MediaSources': [
                  {
                    'Id': 'm',
                    'Container': 'ts',
                    'SupportsDirectPlay': true,
                    'SupportsDirectStream': true,
                    'MediaStreams': [
                      {'Index': 0, 'Type': 'Video', 'Codec': 'mpeg2video', 'Width': 1920, 'Height': 1080},
                    ],
                  },
                ],
              }));
      }
      await r.response.close();
    });
    final janus = JanusService(store: _Store(), deviceName: 'Test', appVersion: '1');
    await janus.login(serverUrl: 'http://127.0.0.1:${server.port}', username: 'u', password: 'p');
    api = EmbyPlaybackApi(janus: janus);
    player = _Player();
  });

  tearDown(() => server.close(force: true));

  Future<void> until(bool Function() ready, {int seconds = 8}) async {
    final clock = Stopwatch()..start();
    while (!ready()) {
      if (clock.elapsed > Duration(seconds: seconds)) fail('timed out, states ${player.states}, asked $asked');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  PlaybackSession session() =>
      PlaybackSession(player: player, api: api, settings: const PlayerSettings(), l10n: l10n);

  EmbyItem item(String type) => EmbyItem.fromJson({'Id': 'c1', 'Name': 'KARE', 'Type': type, 'MediaType': 'Video'});

  bool playing() => player.states.lastOrNull?['phase'] == 'playing';

  test('a live channel whose stream ends is opened again and stays in the player', () async {
    final s = session();
    final done = s.run(PlaybackRequest(item('TvChannel')));
    await until(playing);
    player.play(const Duration(minutes: 35));
    player.end(const Duration(minutes: 35));
    expect(player.states.last['phase'], 'loading');
    expect(player.states.last['subtitle'], l10n.liveReconnecting);
    await until(() => player.loads.length == 2 && playing());
    expect(player.states.last['subtitle'], isNot(l10n.liveReconnecting));
    expect(player.pauses, [false]);
    expect(player.closed, isFalse);
    expect(asked.where((p) => p.endsWith('/Sessions/Playing/Stopped')), hasLength(1));
    expect(asked.indexWhere((p) => p.endsWith('/Stopped')), lessThan(asked.lastIndexWhere((p) => p.endsWith('/PlaybackInfo'))));
    player.press('back');
    expect(await done, PlaybackEndReason.userExit);
  });

  test('it keeps trying while the server answers 502', () async {
    final s = session();
    final done = s.run(PlaybackRequest(item('TvChannel')));
    await until(playing);
    player.play(const Duration(minutes: 5));
    broken = true;
    player.end(const Duration(minutes: 5));
    await until(() => asked.where((p) => p.endsWith('/PlaybackInfo')).length == 2);
    expect(player.states.map((e) => e['phase']), isNot(contains('error')));
    broken = false;
    await until(() => player.loads.length == 2 && playing());
    player.press('back');
    expect(await done, PlaybackEndReason.userExit);
  });

  test('back works while it is reconnecting, and nothing opens afterwards', () async {
    final s = session();
    final done = s.run(PlaybackRequest(item('TvChannel')));
    await until(playing);
    player.play(const Duration(minutes: 5));
    player.end(const Duration(minutes: 5));
    player.press('back');
    expect(await done, PlaybackEndReason.userExit);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(player.loads, hasLength(1));
    expect(player.closed, isTrue);
  });

  test('a film that ends still closes the player', () async {
    final s = session();
    final done = s.run(PlaybackRequest(item('Movie')));
    await until(playing);
    player.play(const Duration(minutes: 90));
    player.end(const Duration(minutes: 90));
    expect(await done, PlaybackEndReason.finished);
    expect(player.loads, hasLength(1));
  });

  test('a stream that keeps ending gives up with a message', () async {
    final s = session();
    final done = s.run(PlaybackRequest(item('TvChannel')));
    await until(playing);
    for (var i = 0; i < 5; i++) {
      final loads = player.loads.length;
      player.end(const Duration(seconds: 2));
      await until(() => player.loads.length == loads + 1 && playing(), seconds: 18);
    }
    player.end(const Duration(seconds: 2));
    expect(player.states.last['phase'], 'error');
    expect(player.states.last['message'], l10n.liveStreamLost);
    player.press('back');
    expect(await done, PlaybackEndReason.userExit);
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a window whose display is gone falls back to the window size', () {
    expect(TvScale.displaySize(_LostView()), const Size(1920, 1080));
  });

  test('closing the app puts back a rate that playback changed', () async {
    var restored = 0;
    KeptDisplay.restoreRefresh = () => restored++;
    await KeptDisplay.restore();
    await KeptDisplay.restore();
    expect(restored, 1);
  });
}
