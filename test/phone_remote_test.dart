import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/services/phone_remote/phone_remote.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('the phone remote serves its page behind the code and accepts keys', () async {
    final remote = PhoneRemote.instance;
    try {
      await remote.start();
    } on SocketException {
      markTestSkipped('no local network here');
      return;
    }
    final client = HttpClient();
    try {
      final base = Uri(scheme: 'http', host: '127.0.0.1', port: remote.baseUrl!.port);
      Future<(int, String)> get(String path) async {
        final res = await (await client.getUrl(base.replace(path: path))).close();
        return (res.statusCode, await utf8.decodeStream(res));
      }

      Future<int> post(String path, Object body) async {
        final req = await client.postUrl(base.replace(path: path));
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
        final res = await req.close();
        await res.drain<void>();
        return res.statusCode;
      }

      expect((await get('/')).$1, 200);
      expect((await get('/000000')).$1, 404);
      final page = await get('/${remote.code}');
      expect(page.$1, 200);
      expect(page.$2, contains('data-k="playPause"'));
      expect(await post('/${remote.code}/key', {'k': 'nothing'}), 400);
      expect(await post('/000000/key', {'k': 'up'}), 404);
      expect(await post('/${remote.code}/key', {'k': 'up'}), 204);
      expect(remote.lastPress.value, isNotNull);
    } finally {
      client.close(force: true);
      await remote.stop();
    }
    expect(remote.running.value, isFalse);
  });
}
