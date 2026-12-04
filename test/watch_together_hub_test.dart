import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/playback/sync/watch_together.dart';

const _users = {
  'tok-alice': {'Id': 'aaaa1111bbbb2222cccc3333dddd4444', 'Name': 'Alice'},
  'tok-bob': {'Id': 'bbbb1111cccc2222dddd3333eeee4444', 'Name': 'Bob'},
};

String get _hubDir => Platform.environment['ZERK_HUB_DIR'] ?? '../zerk-play-hub';

Future<HttpServer> _fakeJellyfin() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((r) async {
    final auth = r.headers.value('authorization') ?? '';
    final token = RegExp(r'Token="([^"]*)"').firstMatch(auth)?.group(1) ?? r.headers.value('x-emby-token');
    final user = _users[token];
    final path = r.uri.path;
    Object? body;
    var status = 200;
    if (path == '/System/Info/Public') {
      body = {'Id': 'srv', 'ServerName': 'Fake Fin', 'Version': '10.10.7', 'ProductName': 'Jellyfin Server'};
    } else if (path == '/Users/Me' && user != null) {
      body = user;
    } else {
      status = 401;
    }
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body ?? {}));
    await r.response.close();
  });
  return server;
}

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

WatchTogether _client(String token, String device) {
  final id = _users[token]?['Id'] ?? 'ffff0000ffff0000ffff0000ffff0000';
  return WatchTogether(credentials: () => (token: token, userId: id), device: device);
}

Future<RoomState> _until(WatchTogether w, bool Function(RoomState r) test) {
  final now = w.room;
  if (now != null && test(now)) return Future.value(now);
  return w.updates.firstWhere(test).timeout(const Duration(seconds: 10));
}

Future<void> _untilProblem(WatchTogether w) async {
  final done = Completer<void>();
  void check() {
    if (w.problem != null && !done.isCompleted) done.complete();
  }

  w.addListener(check);
  check();
  try {
    await done.future.timeout(const Duration(seconds: 10));
  } finally {
    w.removeListener(check);
  }
}

void main() {
  final hubPresent = File('$_hubDir/bin/server.dart').existsSync();

  late HttpServer fin;
  late Process hub;
  late Directory dir;
  late Uri origin;
  late Uri base;
  late String serverId;
  final cookies = <Cookie>[];
  final hubLog = StringBuffer();

  Future<(int, Object?)> call(String method, String path, {Object? body}) async {
    final client = HttpClient();
    final req = await client.openUrl(method, origin.resolve(path));
    req.cookies.addAll(cookies);
    req.headers.set('x-zerk-dashboard', '1');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    for (final c in res.cookies) {
      cookies.removeWhere((x) => x.name == c.name);
      if (c.value.isNotEmpty) cookies.add(c);
    }
    final text = await utf8.decodeStream(res);
    client.close();
    return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  setUpAll(() async {
    if (!hubPresent) return;
    dir = await Directory.systemTemp.createTemp('together_hub_test');
    await Directory('${dir.path}/site').create();
    await File('${dir.path}/site/index.html').writeAsString('<h1>hub</h1>');
    fin = await _fakeJellyfin();
    final port = await _freePort();
    hub = await Process.start(
      'dart',
      ['run', 'bin/server.dart'],
      workingDirectory: _hubDir,
      runInShell: true,
      environment: {
        'PORT': '$port',
        'DATA_DIR': '${dir.path}/data',
        'SITE_DIR': '${dir.path}/site',
        'AVATARS_DIR': '${dir.path}/avatars',
        'ALLOW_PRIVATE': 'true',
      },
    );
    hub.stdout.transform(utf8.decoder).listen(hubLog.write);
    hub.stderr.transform(utf8.decoder).listen(hubLog.write);
    origin = Uri.parse('http://127.0.0.1:$port/');
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (true) {
      try {
        final (status, _) = await call('GET', '/healthz');
        if (status == 200) break;
      } catch (_) {
        if (DateTime.now().isAfter(deadline)) fail('The hub did not start:\n$hubLog');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    var (status, body) = await call('POST', '/api/auth/register', body: {'email': 'o@zerk.test', 'password': 'long enough pass'});
    expect(status, 200, reason: '$body');
    (status, body) = await call('POST', '/api/servers', body: {'url': 'http://127.0.0.1:${fin.port}'});
    expect(status, 201, reason: '$body');
    final detail = body as Map;
    serverId = detail['server']['id'] as String;
    final code = (detail['codes'] as List).first['code'] as String;
    (status, body) = await call('POST', '/api/app/link', body: {'code': code, 'device': {'id': 'test', 'name': 'Test'}});
    expect(status, 200, reason: '$body');
    final config = body as Map;
    expect(config['features']['together'], true);
    base = Uri.parse(config['hub'] as String);
  });

  tearDownAll(() async {
    if (!hubPresent) return;
    if (Platform.isWindows) {
      await Process.run('taskkill', ['/T', '/F', '/PID', '${hub.pid}']);
    } else {
      hub.kill();
    }
    await hub.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
    await fin.close(force: true);
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('two clients share a room through the hub', () async {
    final alice = _client('tok-alice', 'Windows');
    final bob = _client('tok-bob', 'Android TV');
    addTearDown(() {
      alice.dispose();
      bob.dispose();
    });

    await alice.detect(server: base);
    await bob.detect(server: base);
    expect(alice.available, true, reason: '$hubLog');
    expect(bob.available, true);

    await alice.create();
    final created = await _until(alice, (r) => r.code.isNotEmpty);
    expect(created.members.single.name, 'Alice');
    expect(alice.me, isNotNull);

    await bob.join(created.code.toLowerCase());
    final joined = await _until(alice, (r) => r.members.length == 2);
    expect(joined.members.map((m) => m.name), unorderedEquals(['Alice', 'Bob']));
    expect(joined.member(bob.me)?.device, 'Android TV');
    expect((await _until(bob, (r) => r.members.length == 2)).code, created.code);

    alice.watch('item-1', title: 'Big Buck Bunny', position: const Duration(seconds: 10));
    final started = await _until(bob, (r) => r.itemId == 'item-1');
    expect(started.action, 'item');
    expect(started.by, alice.me);
    expect(started.itemTitle, 'Big Buck Bunny');

    bob.watch('item-1', title: 'Big Buck Bunny', position: const Duration(seconds: 10));
    alice.ready(true);
    bob.ready(true);
    final running = await _until(alice, (r) => r.running && r.waitingFor.isEmpty);
    expect(running.positionAt(alice.serverNow).inSeconds, inInclusiveRange(9, 13));
    expect((alice.serverNow - DateTime.now().millisecondsSinceEpoch).abs(), lessThan(2000));

    alice.action('pause', const Duration(seconds: 42));
    final paused = await _until(bob, (r) => r.action == 'pause');
    expect(paused.running, false);
    expect(paused.by, alice.me);
    expect(paused.positionAt(bob.serverNow), const Duration(seconds: 42));

    bob.action('seek', const Duration(minutes: 5));
    final seeked = await _until(alice, (r) => r.action == 'seek');
    expect(seeked.by, bob.me);
    expect(seeked.positionAt(alice.serverNow), const Duration(minutes: 5));

    alice.stop();
    final stopped = await _until(bob, (r) => r.action == 'stop');
    expect(stopped.itemId, isNull);

    bob.leave();
    final left = await _until(alice, (r) => r.members.length == 1);
    expect(left.members.single.id, alice.me);
    expect(bob.room, isNull);
  }, skip: hubPresent ? false : 'zerk-play-hub not found at $_hubDir');

  test('a wrong code and an unknown user report problems', () async {
    final carol = _client('tok-alice', 'Linux');
    final mallory = _client('tok-nobody', 'Windows');
    addTearDown(() {
      carol.dispose();
      mallory.dispose();
    });

    await carol.detect(server: base);
    await carol.join('ZZZZ');
    await _untilProblem(carol);
    expect(carol.problem, TogetherProblem.noRoom);
    expect(carol.room, isNull);

    await mallory.detect(server: base);
    await mallory.create();
    await _untilProblem(mallory);
    expect(mallory.problem, TogetherProblem.signedOut);
  }, skip: hubPresent ? false : 'zerk-play-hub not found at $_hubDir');

  test('turning the feature off in the dashboard hides watch together', () async {
    final dave = _client('tok-bob', 'Windows');
    addTearDown(dave.dispose);
    await dave.detect(server: base);
    expect(dave.available, true);
    final (status, _) = await call('PATCH', '/api/servers/$serverId', body: {'features': {'together': false}});
    expect(status, 200);
    await dave.detect(server: base);
    expect(dave.available, false);
  }, skip: hubPresent ? false : 'zerk-play-hub not found at $_hubDir');
}
