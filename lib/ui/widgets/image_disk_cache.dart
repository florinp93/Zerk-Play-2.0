import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<Directory>? _dir;

Future<Directory> _cacheDir() => _dir ??= () async {
      final base = await getApplicationCacheDirectory();
      final dir = Directory(p.join(base.path, 'images'));
      await dir.create(recursive: true);
      return dir;
    }();

Future<File> _file(Uri url) async => File(p.join((await _cacheDir()).path, _hash(url.toString())));

Future<Uint8List?> readCachedImage(Uri url) async {
  try {
    final file = await _file(url);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (looksLikeImage(bytes)) return bytes;
    await file.delete();
  } catch (_) {}
  return null;
}

Future<void> forgetCachedImage(Uri url) async {
  try {
    final file = await _file(url);
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

void writeCachedImage(Uri url, Uint8List bytes) {
  if (!looksLikeImage(bytes)) return;
  unawaited(() async {
    try {
      final file = await _file(url);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    } catch (_) {}
  }());
}

bool looksLikeImage(Uint8List b) {
  if (b.length < 12) return false;
  bool at(int offset, List<int> sig) {
    if (offset < 0 || offset + sig.length > b.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[offset + i] != sig[i]) return false;
    }
    return true;
  }

  bool endsWithin(List<int> sig, int window) {
    final from = (b.length - window).clamp(0, b.length);
    for (var i = b.length - sig.length; i >= from; i--) {
      if (at(i, sig)) return true;
    }
    return false;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return endsWithin(const [0xFF, 0xD9], 64);
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return endsWithin(const [0x49, 0x45, 0x4E, 0x44], 64);
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) {
    final size = b[4] | b[5] << 8 | b[6] << 16 | b[7] << 24;
    return size + 8 <= b.length;
  }
  if (at(0, const [0x47, 0x49, 0x46, 0x38])) return true;
  if (at(0, const [0x42, 0x4D])) return true;
  if (at(4, const [0x66, 0x74, 0x79, 0x70])) return true;
  return false;
}

String _hash(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return h.toUnsigned(64).toRadixString(16);
}
