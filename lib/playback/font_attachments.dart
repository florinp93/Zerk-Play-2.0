import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/emby/models/media_source.dart';

const maxFontFiles = 40;
const maxFontBytes = 60 * 1024 * 1024;
const _keptSources = 10;
const _fontCodecs = {'ttf', 'otf', 'ttc', 'otc'};

bool isFontAttachment(MediaStream s) {
  if (!s.isAttachment) return false;
  if (_fontCodecs.contains(s.codecLower)) return true;
  final mime = (s.mimeType ?? '').toLowerCase();
  if (mime.startsWith('font/') || mime.contains('font') || mime.contains('opentype')) return true;
  final name = (s.path ?? s.title ?? '').toLowerCase();
  return _fontCodecs.any((e) => name.endsWith('.$e'));
}

List<MediaStream> fontAttachments(MediaSourceInfo source) =>
    source.streams.where(isFontAttachment).take(maxFontFiles).toList(growable: false);

String fontAttachmentPath(String itemId, String sourceId, MediaStream stream, {required bool jellyfin}) =>
    jellyfin
        ? '/Videos/$itemId/$sourceId/Attachments/${stream.index}'
        : '/Videos/$itemId/$sourceId/Attachments/${stream.index}/Stream';

String fontFileName(MediaStream stream) {
  final raw = stream.path ?? stream.title ?? '';
  final base = raw.split(RegExp(r'[\\/]')).last.trim();
  final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  if (safe.isNotEmpty && safe.contains('.')) return '${stream.index}_$safe';
  final ext = _fontCodecs.contains(stream.codecLower) ? stream.codecLower : 'ttf';
  return '${stream.index}_${safe.isEmpty ? 'font' : safe}.$ext';
}

List<T> capFontBytes<T>(List<T> items, int Function(T) size, {int limit = maxFontBytes}) {
  final kept = <T>[];
  var total = 0;
  for (final item in items) {
    final n = size(item);
    if (total + n > limit) continue;
    total += n;
    kept.add(item);
  }
  return kept;
}

Future<List<String>> downloadFontAttachments(
  String itemId,
  MediaSourceInfo source,
  Uri Function(String path) resolve, {
  required bool jellyfin,
  Future<Directory> Function()? cacheRoot,
  Duration timeout = const Duration(minutes: 20),
}) async {
  final fonts = fontAttachments(source);
  if (fonts.isEmpty) return const [];
  final root = await (cacheRoot ?? _defaultRoot)();
  final safeId = '${itemId}_${source.id}'.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  final dir = Directory(p.join(root.path, safeId));
  await dir.create(recursive: true);
  unawaited(_prune(root, dir));
  final files = await Future.wait([
    for (final font in fonts) _fetch(font, dir, resolve(fontAttachmentPath(itemId, source.id, font, jellyfin: jellyfin)), timeout),
  ]);
  final ok = [for (final f in files) ?f];
  final kept = capFontBytes(ok, (f) => f.lengthSync());
  for (final f in ok) {
    if (!kept.contains(f)) f.deleteSync();
  }
  debugPrint('[fonts] ${kept.length} of ${fonts.length} attachments ready');
  return [for (final f in kept) f.path];
}

Future<Directory> _defaultRoot() async =>
    Directory(p.join((await getApplicationCacheDirectory()).path, 'fonts'));

Future<File?> _fetch(MediaStream font, Directory dir, Uri url, Duration timeout) async {
  final file = File(p.join(dir.path, fontFileName(font)));
  try {
    if (await file.exists() && await file.length() > 0) return file;
    final response = await http.get(url).timeout(timeout);
    debugPrint('[fonts] GET ${url.path} -> ${response.statusCode}, ${response.bodyBytes.length} B');
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    await file.writeAsBytes(response.bodyBytes, flush: true);
    return file;
  } catch (e) {
    debugPrint('[fonts] ${url.path} failed: $e');
    return null;
  }
}

Future<void> _prune(Directory root, Directory keep) async {
  try {
    final dirs = <MapEntry<Directory, DateTime>>[];
    await for (final e in root.list()) {
      if (e is Directory && e.path != keep.path) dirs.add(MapEntry(e, (await e.stat()).modified));
    }
    dirs.sort((a, b) => b.value.compareTo(a.value));
    for (final old in dirs.skip(_keptSources - 1)) {
      await old.key.delete(recursive: true);
    }
  } catch (_) {}
}
