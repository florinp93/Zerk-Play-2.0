import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_services.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/app/hub_link.dart';
import 'package:zerk_play/app/server_profiles.dart';
import 'package:zerk_play/core/emby/server_kind.dart';

ServerProfile profile(String url, {String token = 't', Map<String, Object?> settings = const {}, String? hubLink}) =>
    ServerProfile(url: url, kind: ServerKind.jellyfin, token: token, userId: 'u', settings: settings, hubLink: hubLink);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the list keeps one entry per server and user', () {
    var list = ServerProfiles.upsert(const [], profile('http://a.test/'));
    list = ServerProfiles.upsert(list, profile('http://b.test'));
    list = ServerProfiles.upsert(list, profile('HTTP://A.test', token: 'new'));
    expect([for (final p in list) p.token], ['new', 't']);
    final read = ServerProfiles.parse(jsonEncode([for (final p in list) p.toJson()]));
    expect((read.first.token, read.first.kind), ('new', ServerKind.jellyfin));
    expect(ServerProfiles.without(list, 'http://a.test', 'u'), hasLength(1));
    expect(ServerProfiles.parse('nonsense'), isEmpty);
  });

  test('server settings survive a round trip', () {
    const s = AppSettings(seerrUrl: 'http://seerr', seerrApiKey: 'k', xtreamAccounts: [('a', 'b')], tmdbApiKey: 't');
    final state = jsonDecode(jsonEncode(s.serverState)) as Map<String, Object?>;
    final back = const AppSettings().withServerState(state);
    expect((back.seerrUrl, back.seerrApiKey, back.xtreamAccounts.single, back.tmdbApiKey), ('http://seerr', 'k', ('a', 'b'), 't'));
  });

  test('switching swaps the session, settings and sync code, and comes back', () async {
    const link = '{"code":"ABCDEFGHJKMN","hub":"http://127.0.0.1:1","linkedAt":"2999-01-01T00:00:00Z",'
        '"config":{"server":{"name":"B","url":"http://127.0.0.1:1","kind":"jellyfin"},"hub":"http://127.0.0.1:1/r/"}}';
    SharedPreferences.setMockInitialValues({
      'emby.serverUrl': 'http://127.0.0.1:2',
      'emby.serverKind': 'emby',
      'emby.accessToken': 'token-a',
      'emby.userId': 'user-a',
      'servers.v1': jsonEncode([
        profile('http://127.0.0.1:1', token: 'token-b', settings: {'seerrUrl': 'http://seerr-b'}, hubLink: link).toJson(),
      ]),
    });
    final s = await AppServices.create();
    addTearDown(s.dispose);
    await s.updateSettings(s.settings.copyWith(seerrUrl: 'http://seerr-a', seerrApiKey: 'a'));
    final era = s.serverEra;
    expect(await s.switchServer(s.otherServers.single), true);
    expect((s.janus.session.accessToken, s.settings.seerrUrl, HubLink.linked), ('token-b', 'http://seerr-b', true));
    expect(s.serverEra, isNot(era));

    expect(await s.switchServer(s.otherServers.single), true);
    expect((s.janus.session.accessToken, s.settings.seerrUrl, HubLink.linked), ('token-a', 'http://seerr-a', false));

    expect(await s.addServer(), true);
    expect(s.isSignedIn, false);
    expect(s.settings.seerrUrl, '');
    expect(s.otherServers, hasLength(2));
    final a = s.otherServers.firstWhere((p) => p.token == 'token-a');
    expect(await s.switchServer(a), true);
    expect((s.janus.session.accessToken, s.settings.seerrUrl), ('token-a', 'http://seerr-a'));

    await s.signOut();
    expect([for (final p in s.otherServers) p.token], ['token-b']);
  });
}
