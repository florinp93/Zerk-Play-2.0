import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../lib/app/release.dart';
import '../../lib/core/host.dart';

abstract final class TvLog {
  static const _limit = 700 * 1024;
  static final _lines = <String>[];
  static int _size = 0;
  static final _clock = Stopwatch()..start();

  static void add(String line) {
    final stamp = (_clock.elapsedMilliseconds / 1000).toStringAsFixed(1).padLeft(8);
    final entry = '$stamp  $line';
    _lines.add(entry);
    _size += entry.length + 1;
    while (_size > _limit && _lines.isNotEmpty) {
      _size -= _lines.removeAt(0).length + 1;
    }
  }

  static R capture<R>(R Function() body) => runZoned(body, zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {
        add(line);
        parent.print(zone, line);
      }));

  static bool get available => Release.hub.isNotEmpty;

  static Future<String> send() async {
    final hub = Uri.parse(Release.hub.contains('://') ? Release.hub : 'https://${Release.hub}');
    final http.Response res;
    try {
      res = await http
          .post(
            hub.replace(path: '/api/app/logs'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'device': {'platform': 'tizen', 'version': '${Release.name} (${Host.webDeviceName})'},
              'text': _lines.join('\n'),
            }),
          )
          .timeout(const Duration(seconds: 40));
    } catch (_) {
      throw 'Could not reach the server. Check the connection and try again.';
    }
    final json = res.statusCode == 200 ? jsonDecode(res.body) : null;
    if (json is! Map || json['id'] is! String) throw 'The upload failed (HTTP ${res.statusCode}).';
    return json['id'] as String;
  }
}
