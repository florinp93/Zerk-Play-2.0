import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/release.dart';
import '../../core/host.dart';

final class AppUpdate {
  const AppUpdate({required this.tag, required this.name, required this.download, required this.size});

  final String tag;
  final String name;
  final Uri download;
  final int size;
}

final class UpdateNotAllowed implements Exception {
  const UpdateNotAllowed();
}

abstract final class Updater {
  static const _channel = MethodChannel('zerk/updater');

  static String get _assetName => Host.isAndroid ? 'ZerkPlay-Public-Android.apk' : 'ZerkPlay-Public-Windows-setup.exe';

  static const playStore = bool.fromEnvironment('PLAY_STORE');

  static const msStore = bool.fromEnvironment('MS_STORE');

  static const fireTv = bool.fromEnvironment('FIRE_TV');

  static const store = playStore || msStore || fireTv;

  static bool get supported => !store && (Host.isWindows || Host.isAndroid);

  static Future<AppUpdate?> check() async {
    try {
      return await _checkApi();
    } catch (e) {
      debugPrint('[update] GitHub API check failed ($e), trying the releases feed');
      return _checkFeed();
    }
  }

  static Future<AppUpdate?> _checkApi() async {
    final res = await http.get(
      Uri.https('api.github.com', '/repos/${Release.repository}/releases', {'per_page': '10'}),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw HttpException('GitHub answered ${res.statusCode}');
    final releases = (jsonDecode(res.body) as List).cast<Map<String, dynamic>>().where((r) => r['draft'] != true).toList()
      ..sort((a, b) => '${b['published_at']}'.compareTo('${a['published_at']}'));
    final latest = releases.firstOrNull;
    if (latest == null || latest['tag_name'] == Release.tag) return null;
    final asset = (latest['assets'] as List).cast<Map<String, dynamic>>().where((a) => a['name'] == _assetName).firstOrNull;
    if (asset == null) return null;
    final tag = latest['tag_name'] as String;
    final name = (latest['name'] as String?)?.trim() ?? '';
    debugPrint('[update] ${Release.tag} -> $tag');
    return AppUpdate(
      tag: tag,
      name: name.isEmpty ? tag : name,
      download: Uri.parse(asset['browser_download_url'] as String),
      size: (asset['size'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<AppUpdate?> _checkFeed() async {
    final res = await http.get(Uri.https('github.com', '/${Release.repository}/releases.atom')).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw HttpException('GitHub answered ${res.statusCode}');
    final latest = latestFromFeed(res.body);
    if (latest == null) throw const FormatException('No releases in the GitHub feed');
    if (latest.tag == Release.tag) return null;
    final download = Uri.https('github.com', '/${Release.repository}/releases/download/${latest.tag}/$_assetName');
    final head = await http.head(download).timeout(const Duration(seconds: 15));
    if (head.statusCode == 404) return null;
    if (head.statusCode != 200) throw HttpException('GitHub answered ${head.statusCode}');
    debugPrint('[update] ${Release.tag} -> ${latest.tag} (feed)');
    return AppUpdate(
      tag: latest.tag,
      name: latest.name,
      download: download,
      size: int.tryParse(head.headers['content-length'] ?? '') ?? 0,
    );
  }

  static ({String tag, String name})? latestFromFeed(String atom) {
    final entry = RegExp(r'<entry>([\s\S]*?)</entry>').firstMatch(atom)?.group(1);
    if (entry == null) return null;
    final tag = RegExp(r'/releases/tag/([^"<>\s]+)').firstMatch(entry)?.group(1);
    if (tag == null) return null;
    final title = RegExp(r'<title[^>]*>([\s\S]*?)</title>').firstMatch(entry)?.group(1)?.trim() ?? '';
    final name = title
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    final decodedTag = Uri.decodeComponent(tag);
    return (tag: decodedTag, name: name.isEmpty ? decodedTag : name);
  }

  static Future<File> download(AppUpdate update, {void Function(double progress)? onProgress}) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'zerk_play_update'));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, _assetName));
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', update.download));
      if (res.statusCode != 200) throw HttpException('Download answered ${res.statusCode}');
      final total = res.contentLength ?? update.size;
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
      if (total > 0 && received != total) throw const HttpException('The download was cut short');
      debugPrint('[update] downloaded $received bytes to ${file.path}');
      return file;
    } finally {
      client.close();
    }
  }

  static Future<void> install(File file) async {
    if (Host.isAndroid) {
      if (await _channel.invokeMethod<bool>('canInstall') != true) {
        await _channel.invokeMethod('allowInstalls');
        throw const UpdateNotAllowed();
      }
      await _channel.invokeMethod('install', file.path);
      return;
    }
    await Process.start(
      file.path,
      ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/FORCECLOSEAPPLICATIONS'],
      mode: ProcessStartMode.detached,
    );
    Timer(const Duration(seconds: 4), () => exit(0));
    await ServicesBinding.instance.exitApplication(AppExitType.required);
  }
}
