import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/core/emby/emby_api_exception.dart';
import 'package:zerk_play/core/emby/emby_client.dart';
import 'package:zerk_play/l10n/l10n.dart';

EmbyClient _client(int status, List<int> body) => EmbyClient(
      serverUrl: Uri.parse('http://server'),
      clientName: 'Zerk Play',
      deviceName: 'Test',
      deviceId: 'test',
      appVersion: '1',
      httpClient: MockClient((_) async => http.Response.bytes(body, status)),
    );

void main() {
  const said = '该客户端/设备已被服务端禁用';
  final en = lookupL10n(const Locale('en'));

  test('a refusal is shown in the server\'s own words, without a declared charset', () async {
    Object? error;
    try {
      await _client(403, utf8.encode(said)).postJson('/Users/AuthenticateByName');
    } catch (e) {
      error = e;
    }
    expect(error, isA<EmbyApiException>());
    expect((error! as EmbyApiException).serverMessage, said);
    final text = en.serverProblem(error, signIn: true);
    expect(text, contains(en.errorServerRefused));
    expect(text, contains(said));
    expect(text, isNot(contains('EmbyApiException')));
  });

  test('names without a declared charset are read as UTF-8', () async {
    final json = await _client(200, utf8.encode('{"Name":"电影"}')).getJson('/x');
    expect(json['Name'], '电影');
  });

  test('a wrong password, a broken server and an HTML error page read plainly', () {
    EmbyApiException e(int status, [Object? body]) => EmbyApiException(statusCode: status, reasonPhrase: null, body: body);
    expect(en.serverProblem(e(401), signIn: true), en.errorWrongCredentials);
    expect(en.serverProblem(e(401)), en.errorServerRefused);
    expect(en.serverProblem(e(502, '<html><body>Bad gateway</body></html>')), en.errorServerProblem('502'));
    expect(e(503).temporary, isTrue);
    expect(e(403).temporary, isFalse);
  });

  test('the new switches are saved and keep their defaults', () async {
    SharedPreferences.setMockInitialValues({});
    const fresh = AppSettings();
    expect(fresh.guideFirst, isFalse);
    expect(fresh.rotateBackdrops, isTrue);
    await fresh.copyWith(guideFirst: true, rotateBackdrops: false).save();
    final saved = await AppSettings.load();
    expect(saved.guideFirst, isTrue);
    expect(saved.rotateBackdrops, isFalse);
  });
}
