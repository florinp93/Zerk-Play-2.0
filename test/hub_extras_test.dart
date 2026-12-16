import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/app/home_rows.dart';
import 'package:zerk_play/app/hub_link.dart';
import 'package:zerk_play/playback/player_settings.dart';

void main() {
  group('server player defaults', () {
    test('apply to untouched settings and follow later owner changes', () {
      final applied = <String, dynamic>{};
      var stored = PlayerSettings.withServerDefaults(
          {'audioLang': '', 'subMode': 'smart'}, {'audioLanguage': 'ro', 'subtitleMode': 'always'}, applied);
      expect(stored['audioLang'], 'ro');
      expect(stored['subMode'], 'always');
      expect(applied, {'audioLang': 'ro', 'subMode': 'always'});

      stored = PlayerSettings.withServerDefaults(stored, {'audioLanguage': 'en', 'subtitleMode': 'always'}, applied);
      expect(stored['audioLang'], 'en');
    });

    test('never override what the user picked', () {
      final applied = <String, dynamic>{'audioLang': 'ro'};
      final stored = PlayerSettings.withServerDefaults({'audioLang': 'fr'}, {'audioLanguage': 'en'}, applied);
      expect(stored['audioLang'], 'fr');
      expect(applied, isEmpty);
      final again = PlayerSettings.withServerDefaults(stored, {'audioLanguage': 'de'}, applied);
      expect(again['audioLang'], 'fr');
    });

    test('an owner clearing a default restores the built-in value', () {
      final applied = <String, dynamic>{'maxBitrate': 8000000};
      final stored = PlayerSettings.withServerDefaults({'maxBitrate': 8000000}, const {}, applied);
      expect(stored['maxBitrate'], 0);
      expect(applied, isEmpty);
    });
  });

  test('owner collection order puts listed keys first and keeps the rest', () {
    const owner = OwnerCollections(order: ['tmdb:2', 'emby:abc']);
    final sorted = owner.sorted(['tmdb:1', 'emby:abc', 'tmdb:3', 'tmdb:2'], (k) => k, owner.order);
    expect(sorted, ['tmdb:2', 'emby:abc', 'tmdb:1', 'tmdb:3']);
    expect(OwnerCollections.key(tmdbId: null, id: 'AB-CD'), 'emby:abcd');
    expect(OwnerCollections.key(tmdbId: 5, id: 'x'), 'tmdb:5');
  });

  test('hub config parses branding, home, collections and status', () {
    final c = HubConfig({
      'server': {'name': 'Box', 'url': 'https://x', 'kind': 'emby'},
      'branding': {'name': 'Cinema Zed', 'logo': 'http://insecure/logo.png', 'accent': '#ff0066'},
      'home': {
        'order': ['custom:abc123', 'continueWatching'],
        'hidden': ['trending'],
        'rows': [
          {'id': 'abc123', 'title': 'Staff picks', 'source': 'genre', 'names': ['Drama']},
          {'title': 'no id', 'source': 'genre'},
        ],
      },
      'collections': {
        'order': ['tmdb:1'],
        'films': {'tmdb:1': ['tmdb:9', 'tmdb:8']},
      },
      'status': {'up': false, 'message': 'Back soon'},
      'fixes': [
        {'id': 'f1', 'setting': 'hwdec', 'value': 'no'},
        {'setting': 'broken'},
      ],
    });
    expect(c.displayName, 'Cinema Zed');
    expect(c.branding.logo, isNull);
    final hub = Uri.parse('https://zerk.digital/s/abc123/');
    expect(HubBranding.fromJson({'logo': 'https://zerk.digital/b/abc123/0123456789abcdef.png'}, hub: hub).logo, isNotNull);
    expect(HubBranding.fromJson({'logo': 'https://evil.example/b/abc123/0123456789abcdef.png'}, hub: hub).logo, isNull);
    expect(HubBranding.fromJson({'logo': 'https://zerk.digital/logo.svg'}, hub: hub).logo, isNull);
    expect(HubBranding.fromJson({'logo': 'ftp://zerk.digital/b/abc123/0123456789abcdef.png'}, hub: hub).logo, isNull);
    expect(c.branding.accent, 0xffff0066);
    expect(c.home.rows.single.id, 'abc123');
    expect(c.home.hidden, {'trending'});
    expect(HomeRowIds.customOf(c.home.order.first), 'abc123');
    expect(c.collections.films['tmdb:1'], ['tmdb:9', 'tmdb:8']);
    expect(c.status.up, isFalse);
    expect(c.status.message, 'Back soon');
    expect(c.fixes.single['id'], 'f1');
  });
}
