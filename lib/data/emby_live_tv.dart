import 'package:flutter/foundation.dart';

import '../core/emby/models/emby_item.dart';
import '../services/janus/janus_service.dart';

final class TvProgram {
  const TvProgram({
    required this.id,
    required this.channelId,
    required this.title,
    required this.start,
    required this.end,
    this.episodeTitle,
    this.overview,
    this.imageTag,
    this.thumbTag,
    this.backdropTag,
    this.isSeries = false,
    this.timerId,
    this.seriesTimerId,
  });

  final String id;
  final String channelId;
  final String title;
  final String? episodeTitle;
  final String? overview;
  final DateTime start;
  final DateTime end;
  final String? imageTag;
  final String? thumbTag;
  final String? backdropTag;
  final bool isSeries;
  final String? timerId;
  final String? seriesTimerId;

  bool get isRecording => timerId != null;

  bool get isSeriesRecording => seriesTimerId != null;

  TvProgram withTimers({String? timerId, String? seriesTimerId}) => TvProgram(
        id: id,
        channelId: channelId,
        title: title,
        start: start,
        end: end,
        episodeTitle: episodeTitle,
        overview: overview,
        imageTag: imageTag,
        thumbTag: thumbTag,
        backdropTag: backdropTag,
        isSeries: isSeries,
        timerId: timerId,
        seriesTimerId: seriesTimerId,
      );

  bool isOn(DateTime now) => !now.isBefore(start) && now.isBefore(end);

  double progress(DateTime now) =>
      (now.difference(start).inSeconds / end.difference(start).inSeconds.clamp(1, 1 << 30)).clamp(0.0, 1.0);

  static TvProgram? fromJson(Map<String, dynamic> j, {String? channelId}) {
    final start = DateTime.tryParse('${j['StartDate']}')?.toLocal();
    final end = DateTime.tryParse('${j['EndDate']}')?.toLocal();
    final id = j['Id'];
    if (start == null || end == null || id is! String) return null;
    final episode = j['EpisodeTitle'];
    final overview = j['Overview'];
    final tags = j['ImageTags'];
    final backdrops = j['BackdropImageTags'];
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    return TvProgram(
      id: id,
      channelId: (j['ChannelId'] as String?) ?? channelId ?? '',
      title: (j['Name'] as String?) ?? '',
      episodeTitle: episode is String && episode.isNotEmpty ? episode : null,
      overview: overview is String && overview.isNotEmpty ? overview : null,
      start: start,
      end: end,
      imageTag: tags is Map ? text(tags['Primary']) : null,
      thumbTag: tags is Map ? text(tags['Thumb']) : null,
      backdropTag: backdrops is List && backdrops.isNotEmpty ? text(backdrops.first) : null,
      isSeries: j['IsSeries'] == true,
      timerId: text(j['TimerId']),
      seriesTimerId: text(j['SeriesTimerId']),
    );
  }
}

final class TvChannel {
  const TvChannel({required this.id, required this.name, this.number, this.imageTag, this.current, this.isFavorite = false});

  final String id;
  final String name;
  final String? number;
  final String? imageTag;
  final TvProgram? current;
  final bool isFavorite;

  EmbyItem asItem() => EmbyItem(
        id: id,
        name: name,
        type: 'TvChannel',
        overview: current?.title,
        primaryImageTag: imageTag,
      );

  static TvChannel? fromJson(Map<String, dynamic> j) {
    final id = j['Id'];
    if (id is! String) return null;
    final tags = j['ImageTags'];
    final number = j['ChannelNumber'] ?? j['Number'];
    final current = j['CurrentProgram'];
    return TvChannel(
      id: id,
      name: (j['Name'] as String?) ?? '',
      number: number == null || '$number'.isEmpty ? null : '$number',
      imageTag: tags is Map ? tags['Primary'] as String? : null,
      current: current is Map ? TvProgram.fromJson(current.cast<String, dynamic>(), channelId: id) : null,
      isFavorite: j['UserData'] is Map && (j['UserData'] as Map)['IsFavorite'] == true,
    );
  }
}

final class EmbyLiveTv {
  EmbyLiveTv(this._janus);

  final JanusService _janus;

  String get _userId => _janus.session.userId;

  Future<bool> available() async {
    try {
      final json = await _janus.client.getJson('/LiveTv/Channels', queryParameters: {
        'UserId': _userId,
        'Limit': '1',
        'EnableImages': 'false',
        'EnableUserData': 'false',
        'EnableTotalRecordCount': 'true',
      });
      final total = (json['TotalRecordCount'] as num?)?.toInt() ?? (json['Items'] as List?)?.length ?? 0;
      debugPrint('[livetv] Emby Live TV: $total channel(s)');
      return total > 0;
    } catch (e) {
      debugPrint('[livetv] Emby Live TV not available: $e');
      return false;
    }
  }

  Future<({List<TvChannel> channels, int total})> channels({int start = 0, int limit = 300, bool favoritesFirst = false}) async {
    final json = await _janus.client.getJson('/LiveTv/Channels', queryParameters: {
      'UserId': _userId,
      'StartIndex': '$start',
      'Limit': '$limit',
      'AddCurrentProgram': 'true',
      'EnableImageTypes': 'Primary,Thumb,Backdrop',
      'ImageTypeLimit': '1',
      'EnableUserData': favoritesFirst ? 'true' : 'false',
      if (favoritesFirst) 'EnableFavoriteSorting': 'true',
      'EnableTotalRecordCount': 'true',
    });
    final items = json['Items'] as List? ?? const [];
    final channels = [for (final raw in items) if (raw is Map) ?TvChannel.fromJson(raw.cast<String, dynamic>())];
    final total = (json['TotalRecordCount'] as num?)?.toInt() ?? start + channels.length;
    debugPrint('[livetv] channels $start-${start + channels.length} of $total, '
        '${channels.where((c) => c.current != null).length} with guide data');
    return (channels: channels, total: total);
  }

  Future<List<TvProgram>> guide(String channelId, {DateTime? from, Duration span = const Duration(hours: 24)}) async {
    final start = (from ?? DateTime.now()).toUtc();
    final json = await _janus.client.getJson('/LiveTv/Programs', queryParameters: {
      'UserId': _userId,
      'ChannelIds': channelId,
      'MinEndDate': start.toIso8601String(),
      'MaxStartDate': start.add(span).toIso8601String(),
      'SortBy': 'StartDate',
      'Fields': 'Overview',
      'EnableImageTypes': 'Primary,Thumb,Backdrop',
      'ImageTypeLimit': '1',
      'EnableUserData': 'false',
      'Limit': '60',
    });
    final items = json['Items'] as List? ?? const [];
    return [for (final raw in items) if (raw is Map) ?TvProgram.fromJson(raw.cast<String, dynamic>(), channelId: channelId)];
  }

  Future<Map<String, List<TvProgram>>> programs(List<String> channelIds, {required DateTime from, required Duration span}) async {
    final start = from.toUtc();
    final json = await _janus.client.getJson('/LiveTv/Programs', queryParameters: {
      'UserId': _userId,
      'ChannelIds': channelIds.join(','),
      'MinEndDate': start.toIso8601String(),
      'MaxStartDate': start.add(span).toIso8601String(),
      'SortBy': 'StartDate',
      'Fields': 'Overview',
      'EnableImageTypes': 'Primary,Thumb,Backdrop',
      'ImageTypeLimit': '1',
      'EnableUserData': 'false',
    });
    final out = {for (final id in channelIds) id: <TvProgram>[]};
    for (final raw in json['Items'] as List? ?? const []) {
      if (raw is! Map) continue;
      final p = TvProgram.fromJson(raw.cast<String, dynamic>());
      if (p != null) out[p.channelId]?.add(p);
    }
    return out;
  }

  Future<TvChannel?> channel(String channelId) async {
    final json = await _janus.client.getJson('/LiveTv/Channels/$channelId', queryParameters: {'UserId': _userId});
    return TvChannel.fromJson(json);
  }

  Future<String> record(TvProgram program) async {
    final defaults = await _janus.client.getJson('/LiveTv/Timers/Defaults', queryParameters: {'ProgramId': program.id});
    await _janus.client.postNoContent('/LiveTv/Timers', body: defaults);
    return _timerIdOf(program, series: false);
  }

  Future<String> recordSeries(TvProgram program) async {
    final defaults = await _janus.client.getJson('/LiveTv/Timers/Defaults', queryParameters: {'ProgramId': program.id});
    await _janus.client.postNoContent('/LiveTv/SeriesTimers', body: defaults);
    return _timerIdOf(program, series: true);
  }

  Future<void> cancelRecording(String timerId) => _janus.client.deleteNoContent('/LiveTv/Timers/$timerId');

  Future<void> cancelSeriesRecording(String seriesTimerId) => _janus.client.deleteNoContent('/LiveTv/SeriesTimers/$seriesTimerId');

  Future<String> _timerIdOf(TvProgram program, {required bool series}) async {
    final json = await _janus.client.getJson('/LiveTv/Programs/${program.id}', queryParameters: {'UserId': _userId});
    final id = json[series ? 'SeriesTimerId' : 'TimerId'];
    if (id is String && id.isNotEmpty) return id;
    throw StateError('The server did not schedule the recording');
  }

  Uri? programArt(TvProgram p, {int width = 1280, bool wide = true}) {
    final (type, tag) = switch ((wide, p)) {
      (true, TvProgram(:final backdropTag?)) => ('Backdrop', backdropTag),
      (true, TvProgram(:final thumbTag?)) => ('Thumb', thumbTag),
      (_, TvProgram(:final imageTag?)) => ('Primary', imageTag),
      (false, TvProgram(:final thumbTag?)) => ('Thumb', thumbTag),
      _ => (null, null),
    };
    if (type == null) return null;
    return _janus.client.buildUri('/Items/${p.id}/Images/$type', queryParameters: {'maxWidth': '$width', 'tag': tag});
  }

  Uri? logo(TvChannel c, {int width = 240}) =>
      c.imageTag == null ? null : _janus.client.buildPrimaryImageUri(c.id, maxWidth: width, tag: c.imageTag);
}
