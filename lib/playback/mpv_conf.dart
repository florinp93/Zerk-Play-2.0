import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

abstract final class MpvConf {
  static bool get supported => Platform.isWindows || Platform.isLinux;

  static Future<String> _path() async => p.join((await getApplicationSupportDirectory()).path, 'mpv.conf');

  static Future<void> edit() async {
    final file = File(await _path());
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      await file.writeAsString(_template);
    }
    debugPrint('[mpv] editing ${file.path}');
    await Process.start(Platform.isLinux ? 'xdg-open' : 'notepad.exe', [file.path]);
  }

  static Future<bool> seed(Map<String, String> options) async {
    final file = File(await _path());
    if (await file.exists()) return false;
    await file.parent.create(recursive: true);
    await file.writeAsString(seeded(options));
    debugPrint('[mpv] created ${file.path} from the current settings');
    return true;
  }

  static String seeded(Map<String, String> options) => [
        _template,
        '# Your picture and decoding settings when "mpv.conf only" was turned on:',
        for (final e in options.entries) '${e.key}=${e.value}',
        '',
      ].join('\n');

  static Future<void> openFolder() async {
    final dir = p.dirname(await _path());
    await Process.start(Platform.isLinux ? 'xdg-open' : 'explorer.exe', [dir]);
  }

  static const _template = '''# Zerk Play: your own mpv options (https://mpv.io/manual/stable/)
#
# Read by mpv when it starts, after the app's settings, so anything here wins over them,
# renderer options (vo, gpu-api, gpu-context) included. On Linux leave vo alone: the app needs vo=libmpv.
# Applied from the next playback. One option per line, without the leading --.
# [profile] sections and profile-cond work, and ~~/ points at this folder (e.g. ~~/shaders/).
# Lines starting with # are ignored. Delete this file to go back to the defaults.
#
# Examples:
# profile=high-quality
# scale=ewa_lanczossharp
# cscale=ewa_lanczos
# deband=yes
# tone-mapping=bt.2390
# hdr-compute-peak=yes
# hwdec=nvdec
# video-sync=display-resample
# interpolation=yes
# demuxer-max-bytes=1GiB
# audio-device=wasapi/{your-device-id}
''';
}
