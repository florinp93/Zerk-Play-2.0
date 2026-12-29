import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zerk_play/app/app_services.dart';
import 'package:zerk_play/app/hub_link.dart';
import 'package:zerk_play/core/emby/emby_api_exception.dart';
import 'package:zerk_play/core/emby/models/emby_item.dart';
import 'package:zerk_play/l10n/l10n.dart';
import 'package:zerk_play/services/remote_setup/remote_setup_server.dart';
import 'package:zerk_play/ui/core/artwork.dart';
import 'package:zerk_play/ui/core/ui_sounds.dart';
import 'package:zerk_play/ui/pages/sign_in_page.dart';
import 'package:zerk_play/ui/widgets/backdrop.dart';
import 'package:zerk_play/ui/widgets/home_silence.dart';
import 'package:zerk_play/ui/widgets/rotating_backdrop.dart';
import 'package:zerk_play/ui/widgets/trailer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  UiSounds.enabled = false;

  late HttpServer server;
  late String base;
  late List<(String, String, Object?)> asked;
  var refuse = false;

  setUp(() async {
    refuse = false;
    asked = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((r) async {
      final raw = await utf8.decodeStream(r);
      final path = r.uri.path;
      final sent = raw.isEmpty ? null : jsonDecode(raw);
      asked.add((r.method, '${r.uri}', sent));
      Object body = {'Items': <Object>[], 'TotalRecordCount': 0};
      var status = 200;
      if (path == '/api/app/link') {
        if ((sent as Map)['code'] == 'INVT-INVT-INVT') {
          status = 404;
          body = {'code': 'invite-code', 'message': 'That is an invite.'};
        } else if ('${sent['code']}'.startsWith('ONCE')) {
          status = 404;
          body = {'code': 'one-time-code', 'message': 'That is a one-time code.'};
        } else {
          body = {
            'hub': '$base/s/abc/',
            'server': {'name': 'Test Fin', 'url': base, 'kind': 'jellyfin'},
          };
        }
      } else if (path == '/api/app/invite/INVTINVTINVT') {
        body = r.method == 'GET'
            ? {'server': 'Test Fin', 'kind': 'jellyfin', 'usable': true, 'accessDays': 30, 'mail': true}
            : {'username': (sent as Map)['username'], 'code': 'SYNC-SYNC-SYNC', 'server': 'Test Fin'};
      } else if (path.startsWith('/api/app/invite/ONCE')) {
        final existing = path.endsWith('ONCEONCEQUIC');
        body = r.method == 'GET'
            ? {
                'server': 'Test Fin', 'kind': 'jellyfin', 'usable': true, 'oneTime': true,
                'username': 'Ana', 'existing': existing, 'url': base,
              }
            : {'username': 'Ana', 'code': 'SYNC-SYNC-SYNC', if (!existing) 'password': 'made-by-the-hub'};
      } else if (path == '/QuickConnect/Initiate') {
        body = {'Code': '123456', 'Secret': 'quick-secret'};
      } else if (path.endsWith('/Users/AuthenticateByName') || path.endsWith('/Users/AuthenticateWithQuickConnect')) {
        if (refuse) {
          status = 403;
          body = {'message': 'blocked'};
        } else {
          body = {
            'AccessToken': 'tok',
            'ServerId': 'srv',
            'User': {'Id': 'aaaa1111bbbb2222cccc3333dddd4444', 'Name': 'Ana'},
          };
        }
      } else if (path == '/Persons') {
        body = {
          'Items': [
            {'Id': 'p1', 'Name': 'Ana de Armas', 'Type': 'Person', 'ImageTags': {'Primary': 't'}},
            {'Name': 'No id'},
          ],
        };
      } else if (path.endsWith('/UserViews')) {
        body = {
          'Items': [
            {'Id': 'l1', 'Name': 'Movies', 'CollectionType': 'movies'},
            {'Name': 'Broken'},
          ],
        };
      }
      r.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await r.response.close();
    });
    SharedPreferences.setMockInitialValues({});
    await HubLink.unlink();
  });

  tearDown(() => server.close(force: true));

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  testWidgets('an invite code in the app creates the account, links the server and signs in', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => HubLink.restore(jsonEncode({'hub': base})));
    final services = (await tester.runAsync(AppServices.create))!;
    await tester.pumpWidget(AppServicesScope(
      services: services,
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: const SignInPage(),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, 'invtinvtinvt');
    await tester.tap(find.text('Continue'));
    await until(tester, () => find.text('Join Test Fin').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
    expect(find.text('Email (optional)'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'ana');
    await tester.enterText(find.byType(TextField).at(1), 'secret1');
    await tester.tap(find.text('Create my account'));
    await until(tester, () => services.isSignedIn);
    final created = asked.where((a) => a.$1 == 'POST' && a.$2.startsWith('/api/app/invite/')).single;
    expect(created.$3, {'username': 'ana', 'password': 'secret1'});
    expect(HubLink.code, 'SYNC-SYNC-SYNC');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  Future<AppServices> typeCode(WidgetTester tester, String code) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => HubLink.restore(jsonEncode({'hub': base})));
    final services = (await tester.runAsync(AppServices.create))!;
    await tester.pumpWidget(AppServicesScope(
      services: services,
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: const SignInPage(),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, code);
    await tester.tap(find.text('Continue'));
    return services;
  }

  testWidgets('a one-time code for a new account signs in without asking for anything', (tester) async {
    final services = await typeCode(tester, 'ONCEONCENEWA');
    await until(tester, () => services.isSignedIn);
    final used = asked.where((a) => a.$1 == 'POST' && a.$2.startsWith('/api/app/invite/')).single.$3! as Map;
    expect(used['device'], isNotEmpty);
    expect(used.containsKey('quickCode'), isFalse);
    expect(asked.singleWhere((a) => a.$2.endsWith('/Users/AuthenticateByName')).$3, {'Username': 'Ana', 'Pw': 'made-by-the-hub'});
    expect(HubLink.code, 'SYNC-SYNC-SYNC');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('a one-time code for an existing account signs in with Quick Connect', (tester) async {
    final services = await typeCode(tester, 'ONCEONCEQUIC');
    await until(tester, () => services.isSignedIn);
    final used = asked.where((a) => a.$1 == 'POST' && a.$2.startsWith('/api/app/invite/')).single.$3! as Map;
    expect(used['quickCode'], '123456');
    expect(asked.singleWhere((a) => a.$2.endsWith('/Users/AuthenticateWithQuickConnect')).$3, {'Secret': 'quick-secret'});
    expect(asked.where((a) => a.$2.endsWith('/Users/AuthenticateByName')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('a one-time sign-in the server refuses leaves the code screen with the reason', (tester) async {
    refuse = true;
    final services = await typeCode(tester, 'ONCEONCENEWA');
    await until(tester, () => find.textContaining('blocked').evaluate().isNotEmpty);
    expect(services.isSignedIn, isFalse);
    expect(HubLink.linked, isFalse);
    expect(find.text('Continue'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('title backgrounds turn every 15 seconds, and stay put with the switch off', (tester) async {
    final services = (await tester.runAsync(AppServices.create))!;
    final trailer = TrailerController(services);
    final urls = [for (final n in ['a', 'b']) Uri.parse('$base/$n')];
    await tester.pumpWidget(AppServicesScope(
      services: services,
      child: MaterialApp(home: RotatingBackdrop(urls: urls, trailer: trailer)),
    ));
    Uri? shown() => tester.widget<Backdrop>(find.byType(Backdrop)).url;
    expect(shown(), urls[0]);
    await tester.pump(const Duration(seconds: 15));
    expect(shown(), urls[1]);
    await tester.pump(const Duration(seconds: 15));
    expect(shown(), urls[0]);
    await tester.pump(const Duration(seconds: 15));
    await tester.runAsync(() => services.updateSettings(services.settings.copyWith(rotateBackdrops: false)));
    await tester.pump();
    expect(shown(), urls[0]);
    await tester.pump(const Duration(seconds: 30));
    expect(shown(), urls[0]);
    await tester.pumpWidget(const SizedBox());
    trailer.dispose();
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('a Home without a library says what the server answered and offers another try', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tries = 0;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Material(
        child: SingleChildScrollView(
          child: HomeSilence(
            cause: EmbyApiException(statusCode: 403, reasonPhrase: null, body: '已被服务端禁用'),
            onRetry: () => tries++,
          ),
        ),
      ),
    ));
    expect(find.textContaining('已被服务端禁用'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(tries, 1);
    await tester.pumpAndSettle();
  });

  test('the phone form only signs in, and reports what went wrong', () async {
    final services = await AppServices.create();
    String? problem = 'nope';
    final seen = <(String, String)>[];
    final setup = RemoteSetupServer(
      services,
      signIn: PhoneSignIn(
        title: 'Sign in <b>',
        submit: (u, p, _) async {
          seen.add((u, p));
          return problem;
        },
      ),
    );
    try {
      await setup.start();
    } on SocketException {
      markTestSkipped('no local network');
      return;
    }
    addTearDown(setup.stop);
    final at = Uri.parse('http://127.0.0.1:${setup.baseUrl!.port}/${setup.code}');
    final page = await http.get(at);
    expect(page.body, contains('Sign in &lt;b&gt;'));
    expect(page.body, isNot(contains('seerrUrl')));
    Future<Map<String, dynamic>> apply() async {
      final r = await http.post(at.replace(path: '/${setup.code}/apply'),
          headers: {'content-type': 'application/json'}, body: jsonEncode({'username': ' ana ', 'password': ' pw '}));
      return (jsonDecode(r.body) as Map<String, dynamic>)['signIn'] as Map<String, dynamic>;
    }

    expect(await apply(), {'ok': false, 'message': 'nope'});
    expect(setup.event.value, RemoteSetupEvent.failed);
    problem = null;
    expect((await apply())['ok'], isTrue);
    expect(setup.event.value, RemoteSetupEvent.applied);
    expect(seen, [('ana', ' pw '), ('ana', ' pw ')]);
    expect((await http.get(at.replace(path: '/000000'))).statusCode, setup.code == '000000' ? 200 : 404);
  });

  test('people are searched on the server, and one broken entry does not empty a list', () async {
    final services = await AppServices.create();
    await services.linkHub('SYNC-SYNC-SYNC', hub: base);
    await services.signIn(server: base, kind: HubLink.config!.serverKind, username: 'ana', password: 'pw');
    final people = await services.catalog.searchPeople('ana');
    expect([for (final p in people) (p.id, p.name, p.imageTag)], [('p1', 'Ana de Armas', 't')]);
    expect([for (final v in await services.catalog.views()) v.name], ['Movies']);
    expect(services.noLibraries, isFalse);

    final film = EmbyItem.fromJson({
      'Id': 'm1',
      'Name': 'Film',
      'Type': 'Movie',
      'BackdropImageTags': ['a', 'b', 'c'],
    });
    final urls = services.catalog.backdrops(film);
    expect([for (final u in urls) u.path], ['/Items/m1/Images/Backdrop/0', '/Items/m1/Images/Backdrop/1', '/Items/m1/Images/Backdrop/2']);
    final episode = EmbyItem.fromJson({
      'Id': 'e1',
      'Name': 'One',
      'Type': 'Episode',
      'ParentBackdropItemId': 's1',
      'ParentBackdropImageTags': ['a', 'b'],
    });
    expect([for (final u in services.catalog.backdrops(episode)) u.path], ['/Items/s1/Images/Backdrop/0', '/Items/s1/Images/Backdrop/1']);
  });
}
