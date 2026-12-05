import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../playback/playback_session.dart';
import '../../ui/core/gamepad.dart';
import '../remote_setup/remote_setup_server.dart';
import 'remote_page.dart';

final class PhoneRemote {
  PhoneRemote._();

  static final instance = PhoneRemote._();

  static const _preferredPort = 8766;
  static const _maxFailures = 30;

  final running = ValueNotifier(false);
  final lastPress = ValueNotifier<DateTime?>(null);

  String code = _newCode();
  HttpServer? _http;
  InternetAddress? _address;
  int _failures = 0;

  static String _newCode() => (Random.secure().nextInt(900000) + 100000).toString();

  Uri? get baseUrl => _http == null || _address == null ? null : Uri(scheme: 'http', host: _address!.address, port: _http!.port);

  Uri? get url => baseUrl?.replace(path: '/$code');

  Future<void> start() async {
    if (_http != null) return;
    final address = await RemoteSetupServer.lanAddress();
    if (address == null) throw const SocketException('No local network connection.');
    HttpServer http;
    try {
      http = await HttpServer.bind(InternetAddress.anyIPv4, _preferredPort);
    } on SocketException {
      http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _address = address;
    _http = http;
    _failures = 0;
    http.listen((r) => unawaited(_handle(r)), onError: (_) {});
    running.value = true;
    debugPrint('[remote] phone remote on ${baseUrl?.host}:${http.port}');
  }

  Future<void> stop() async {
    final http = _http;
    _http = null;
    running.value = false;
    code = _newCode();
    await http?.close(force: true);
    debugPrint('[remote] phone remote off');
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Frame-Options', 'DENY')
      ..set('Referrer-Policy', 'no-referrer');
    try {
      final segments = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (_failures >= _maxFailures) return await _send(res, HttpStatus.tooManyRequests, 'Too many wrong codes. Turn the phone remote off and on again on the TV.');
      if (req.method == 'GET' && segments.isEmpty) {
        final typed = req.uri.queryParameters['code']?.replaceAll(RegExp(r'\D'), '');
        if (typed != null && typed.isNotEmpty) {
          if (!_checkCode(typed)) return await _html(res, remoteCodePage(wrongCode: true));
          res.statusCode = HttpStatus.seeOther;
          res.headers.set(HttpHeaders.locationHeader, '/$code');
          return await res.close();
        }
        return await _html(res, remoteCodePage());
      }
      if (segments.isEmpty || !_checkCode(segments.first)) return await _send(res, HttpStatus.notFound, 'Not found.');
      if (req.method == 'GET' && segments.length == 1) return await _html(res, remotePage());
      if (req.method == 'POST' && segments.length == 2 && segments[1] == 'key') {
        final body = await utf8.decodeStream(req.take(1024));
        final key = (jsonDecode(body) as Map)['k'];
        final button = key is String ? PadButton.values.asNameMap()[key] : null;
        if (button == null) return await _send(res, HttpStatus.badRequest, 'Unknown key.');
        await _press(button);
        res.statusCode = HttpStatus.noContent;
        return await res.close();
      }
      return await _send(res, HttpStatus.notFound, 'Not found.');
    } catch (e) {
      try {
        await _send(res, HttpStatus.badRequest, 'Bad request.');
      } catch (_) {}
    }
  }

  Future<void> _press(PadButton b) async {
    lastPress.value = DateTime.now();
    if (Gamepad.playerSink == null && PlaybackSession.active != null && _sendKey(b)) return;
    Gamepad.press(b);
  }

  static bool _sendKey(PadButton b) {
    final (logical, physical) = switch (b) {
      PadButton.up => (LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp),
      PadButton.down => (LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown),
      PadButton.left => (LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft),
      PadButton.right => (LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight),
      PadButton.ok => (LogicalKeyboardKey.select, PhysicalKeyboardKey.select),
      PadButton.back => (LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape),
      PadButton.menu => (LogicalKeyboardKey.contextMenu, PhysicalKeyboardKey.contextMenu),
      PadButton.playPause => (LogicalKeyboardKey.mediaPlayPause, PhysicalKeyboardKey.mediaPlayPause),
      PadButton.rewind => (LogicalKeyboardKey.mediaRewind, PhysicalKeyboardKey.mediaRewind),
      PadButton.forward => (LogicalKeyboardKey.mediaFastForward, PhysicalKeyboardKey.mediaFastForward),
      PadButton.info => (LogicalKeyboardKey.info, PhysicalKeyboardKey.info),
    };
    final stamp = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    final down = KeyDownEvent(physicalKey: physical, logicalKey: logical, timeStamp: stamp);
    final up = KeyUpEvent(physicalKey: physical, logicalKey: logical, timeStamp: stamp);
    var handled = false;
    for (final event in [down, up]) {
      for (FocusNode? n = FocusManager.instance.primaryFocus; n != null; n = n.parent) {
        final result = n.onKeyEvent?.call(n, event) ?? KeyEventResult.ignored;
        if (result == KeyEventResult.ignored) continue;
        if (event is KeyDownEvent) handled = result == KeyEventResult.handled;
        break;
      }
    }
    return handled;
  }

  bool _checkCode(String candidate) {
    if (!RegExp(r'^\d+$').hasMatch(candidate)) return false;
    var diff = candidate.length ^ code.length;
    for (var i = 0; i < min(candidate.length, code.length); i++) {
      diff |= candidate.codeUnitAt(i) ^ code.codeUnitAt(i);
    }
    if (diff != 0) _failures++;
    return diff == 0;
  }

  static Future<void> _html(HttpResponse res, String html) {
    res.headers.contentType = ContentType.html;
    res.write(html);
    return res.close();
  }

  static Future<void> _send(HttpResponse res, int status, String text) {
    res.statusCode = status;
    res.headers.contentType = ContentType.text;
    res.write(text);
    return res.close();
  }
}
