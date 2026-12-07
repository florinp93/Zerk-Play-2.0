import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'track_policy.dart';

abstract final class TrackMemory {
  static const _prefix = 'tracks.';

  static Future<StickyLanguages?> load(String key) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('$_prefix$key');
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, Object?>;
      return StickyLanguages(
        audio: j['audio'] as String?,
        subtitle: j['subtitle'] as String?,
        subtitleForced: j['forced'] == true,
        subtitlesOff: j['off'] == true,
      );
    } catch (e) {
      debugPrint('[tracks] could not read the remembered tracks for $key: $e');
      return null;
    }
  }

  static Future<void> save(String key, StickyLanguages s) async {
    try {
      await (await SharedPreferences.getInstance()).setString('$_prefix$key', jsonEncode({
        'audio': s.audio,
        'subtitle': s.subtitle,
        'forced': s.subtitleForced,
        'off': s.subtitlesOff,
      }));
    } catch (e) {
      debugPrint('[tracks] could not remember the tracks for $key: $e');
    }
  }
}
