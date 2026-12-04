import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:zerk_play/app/app_settings.dart';
import 'package:zerk_play/core/emby/models/media_source.dart';
import 'package:zerk_play/playback/versions.dart';
import 'package:zerk_play/ui/core/clock_format.dart';

MediaSourceInfo _source(String id, int? minutes) => MediaSourceInfo(
      id: id,
      streams: const [],
      chapters: const [],
      runTimeTicks: minutes == null ? null : minutes * 60 * 10000000,
    );

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  tearDown(() => ClockFormat.style = ClockStyle.auto);

  test('clock style picks 12 or 24 hour', () {
    final t = DateTime(2026, 12, 4, 15, 7);
    ClockFormat.style = ClockStyle.h24;
    expect(ClockFormat.time('en', t), '15:07');
    ClockFormat.style = ClockStyle.h12;
    expect(ClockFormat.time('en', t), '3:07 PM');
  });

  test('source runtime comes from its ticks', () {
    expect(_source('a', 125).runtime, const Duration(minutes: 125));
    expect(_source('a', null).runtime, isNull);
  });

  test('version detail shows the runtime only when versions differ', () {
    final theatrical = _source('a', 120), extended = _source('b', 150), copy = _source('c', 120);
    String runtime(Duration? d) => '${d!.inMinutes}m';
    expect(runtimesDiffer([theatrical, extended]), isTrue);
    expect(runtimesDiffer([theatrical, copy]), isFalse);
    expect(versionDetail(extended, [theatrical, extended], runtime), startsWith('150m'));
    expect(versionDetail(copy, [theatrical, copy], runtime), isNot(contains('120m')));
  });
}
