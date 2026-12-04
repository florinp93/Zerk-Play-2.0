import 'dart:async';

import 'package:flutter/foundation.dart';

import '../player_backend.dart';
import '../trickplay.dart';

final class OsdChoice {
  const OsdChoice({required this.id, required this.label, this.detail, this.selected = false});

  final String id;
  final String label;
  final String? detail;
  final bool selected;

  static List<OsdChoice> list(Object? raw) => [
        for (final e in (raw as List? ?? const []).cast<Map<Object?, Object?>>())
          OsdChoice(
            id: '${e['id']}',
            label: e['label'] as String? ?? '',
            detail: e['detail'] as String?,
            selected: e['selected'] == true,
          ),
      ];
}

final class OsdChapter {
  const OsdChapter({required this.start, this.title, this.image});

  final Duration start;
  final String? title;
  final Uri? image;

  static List<OsdChapter> list(Object? raw) => [
        for (final e in (raw is List ? raw : const []).whereType<Map<Object?, Object?>>())
          if (e['time'] case final num time)
            OsdChapter(
              start: Duration(milliseconds: (time * 1000).round()),
              title: e['title'] as String?,
              image: switch (Uri.tryParse(e['image'] as String? ?? '')) { final u? when u.hasScheme => u, _ => null },
            ),
      ];
}

final class NextUp {
  const NextUp({required this.title, this.subtitle, this.image, this.autoplay = false, this.countdown = 10});

  final String title;
  final String? subtitle;

  final Uri? image;
  final bool autoplay;
  final int countdown;
}

final class OsdModel extends ChangeNotifier {
  OsdModel({
    required this.state,
    required this.send,
    required this.togglePause,
    required this.seekTo,
    this.setVolume,
    this.toggleMute,
    this.setSpeed,
    this.setAspect,
    this.stats,
    this.setDownmix,
    this.setSubtitleDelay,
  });

  final ValueListenable<PlayerState> state;

  final void Function(String name, [String? arg]) send;
  final VoidCallback togglePause;
  final void Function(Duration position) seekTo;

  final void Function(double volume)? setVolume;
  final VoidCallback? toggleMute;

  final void Function(double speed)? setSpeed;
  final void Function(String mode)? setAspect;
  final Future<Map<String, Object?>> Function()? stats;
  final void Function(bool enabled)? setDownmix;
  final void Function(double seconds)? setSubtitleDelay;

  double speed = 1;
  String aspect = 'fit';
  bool downmix = false;
  double subtitleDelay = 0;

  String phase = 'loading';
  String title = '';
  String subtitle = '';
  String? message;

  Uri? backdrop;
  Uri? logo;
  List<OsdChoice> audio = const [];
  List<OsdChoice> subs = const [];
  List<OsdChoice> versions = const [];
  List<OsdChoice> quality = const [];
  List<OsdChoice> info = const [];
  bool infoTranscoding = false;
  String? qualityLabel;
  String? qualityHint;
  Duration? introStart;
  Duration? introEnd;
  Duration? creditsStart;
  List<OsdChapter> chapters = const [];
  Trickplay? trickplay;
  bool filmstrip = false;
  int trickplaySize = 17;
  int trickplayDistance = 10;
  bool trickplayFollow = true;
  bool pauseWhileScrubbing = false;
  NextUp? next;
  double scope = 0;

  int seekForward = 10;
  int seekBack = 10;
  bool timeRemaining = false;

  String? versionsTitle;

  bool zap = false;

  Uri? cover;
  String skipIntro = 'button';
  String skipCredits = 'button';

  double subtitleScale = 1;

  bool subtitleSearch = false;
  List<OsdChoice> subtitleLanguages = const [];
  Completer<({List<OsdChoice> results, String? error, String? file})>? _search;

  Future<({List<OsdChoice> results, String? error, String? file})> searchSubtitles(String language) {
    _search = Completer();
    send('subsearch', language);
    return _search!.future;
  }

  String? videoFormat;
  String? videoOutput;

  void Function(String text, {Uri? image, String? name})? onToast;

  final subtitleLift = ValueNotifier<double>(0);

  @override
  void dispose() {
    subtitleLift.dispose();
    super.dispose();
  }

  void handle(String command, Object? data) {
    final m = data is Map ? data : const {};
    Duration? secs(Object? v) => v is num ? Duration(milliseconds: (v * 1000).round()) : null;
    switch (command) {
      case 'state':
        phase = m['phase'] as String? ?? phase;
        if (phase == 'loading') cover = null;
        title = m['title'] as String? ?? '';
        subtitle = m['subtitle'] as String? ?? '';
        message = m['message'] as String?;
        backdrop = Uri.tryParse(m['backdrop'] as String? ?? '');
        logo = Uri.tryParse(m['logo'] as String? ?? '');
        if (backdrop?.hasScheme != true) backdrop = null;
        if (logo?.hasScheme != true) logo = null;
      case 'tracks':
        audio = OsdChoice.list(m['audio']);
        subs = OsdChoice.list(m['subs']);
      case 'info':
        info = OsdChoice.list(m['rows']);
        infoTranscoding = m['transcoding'] == true;
      case 'versions':
        versions = OsdChoice.list(data);
      case 'quality':
        quality = OsdChoice.list(m['options']);
        qualityLabel = m['label'] as String?;
        qualityHint = m['hint'] as String?;
      case 'segments':
        introStart = secs(m['introStart']);
        introEnd = secs(m['introEnd']);
        creditsStart = secs(m['creditsStart']);
      case 'chapters':
        chapters = OsdChapter.list(data);
      case 'cover':
        cover = switch (Uri.tryParse(data as String? ?? '')) { final u? when u.hasScheme => u, _ => null };
      case 'trickplay':
        trickplay = data is Trickplay ? data : null;
      case 'next':
        next = data is Map
            ? NextUp(
                title: data['title'] as String? ?? '',
                subtitle: data['subtitle'] as String?,
                image: switch (Uri.tryParse(data['image'] as String? ?? '')) { final u? when u.hasScheme => u, _ => null },
                autoplay: data['autoplay'] == true,
                countdown: (data['countdown'] as num?)?.toInt() ?? 10,
              )
            : null;
      case 'config':
        seekForward = (m['seekForward'] as num?)?.toInt() ?? seekForward;
        seekBack = (m['seekBack'] as num?)?.toInt() ?? seekBack;
        scope = (m['scope'] as num?)?.toDouble() ?? 0;
        filmstrip = m['trickplayMode'] == 'filmstrip';
        trickplaySize = (m['trickplaySize'] as num?)?.toInt() ?? 17;
        trickplayDistance = (m['trickplayDistance'] as num?)?.toInt() ?? 10;
        trickplayFollow = m['trickplayFollow'] != false;
        pauseWhileScrubbing = m['trickplayPause'] == true;
        timeRemaining = m['timeRemaining'] == true;
        final aspectMode = switch (m['defaultAspect']) { 'zoom' => 'zoom', 'stretch' => 'fill', _ => 'fit' };
        if (aspectMode != aspect) {
          aspect = aspectMode;
          setAspect?.call(aspectMode);
        }
        versionsTitle = m['versionsTitle'] as String?;
        skipIntro = m['skipIntro'] as String? ?? 'button';
        skipCredits = m['skipCredits'] as String? ?? 'button';
        zap = m['zap'] == true;
        subtitleSearch = m['subtitleSearch'] == true;
        subtitleLanguages = OsdChoice.list(m['subLanguages']);
      case 'video':
        videoFormat = m['format'] as String?;
        videoOutput = m['output'] as String?;
      case 'subsearch':
        final search = _search;
        _search = null;
        if (search != null && !search.isCompleted) {
          search.complete((results: OsdChoice.list(m['results']), error: m['error'] as String?, file: m['file'] as String?));
        }
        return;
      case 'toast':
        if (data is String) onToast?.call(data);
        if (data is Map && data['text'] is String) {
          onToast?.call(data['text'] as String,
              image: Uri.tryParse(data['image'] as String? ?? ''), name: data['name'] as String?);
        }
        return;
      default:
        return;
    }
    notifyListeners();
  }

  void toggleTimeRemaining() {
    timeRemaining = !timeRemaining;
    send('time-remaining', timeRemaining ? '1' : '0');
    notifyListeners();
  }
}
