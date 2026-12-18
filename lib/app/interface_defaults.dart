import '../data/catalog_api.dart' show CollectionsSource;
import 'app_settings.dart';

final class InterfaceField {
  const InterfaceField(this.read, this.write);

  final Object Function(AppSettings s) read;
  final AppSettings? Function(AppSettings s, Object? value) write;
}

InterfaceField _flag(bool Function(AppSettings) read, AppSettings Function(AppSettings, bool) write) =>
    InterfaceField(read, (s, v) => v is bool ? write(s, v) : null);

InterfaceField _choice<T extends Enum>(
        List<T> values, T Function(AppSettings) read, AppSettings Function(AppSettings, T) write) =>
    InterfaceField((s) => read(s).name, (s, v) {
      final picked = values.asNameMap()[v];
      return picked == null ? null : write(s, picked);
    });

InterfaceField _number(List<int> choices, int Function(AppSettings) read, AppSettings Function(AppSettings, int) write) =>
    InterfaceField(read, (s, v) => v is num && choices.contains(v) ? write(s, v.toInt()) : null);

abstract final class InterfaceDefaults {
  static final fields = <String, InterfaceField>{
    'sounds': _flag((s) => s.sounds, (s, v) => s.copyWith(sounds: v)),
    'reduceEffects': _choice(ReduceEffects.values, (s) => s.reduceEffects, (s, v) => s.copyWith(reduceEffects: v)),
    'screensaverMinutes':
        _number(screensaverChoices, (s) => s.screensaverMinutes, (s, v) => s.copyWith(screensaverMinutes: v)),
    'textSize': _choice(TextSize.values, (s) => s.textSize, (s, v) => s.copyWith(textSize: v)),
    'menuLayout': _choice(MenuLayout.values, (s) => s.menuLayout, (s, v) => s.copyWith(menuLayout: v)),
    'libraryView': _choice(LibraryView.values, (s) => s.libraryView, (s, v) => s.copyWith(libraryView: v)),
    'posterSize': _choice(PosterSize.values, (s) => s.posterSize, (s, v) => s.copyWith(posterSize: v)),
    'coverTitles': _flag((s) => s.coverTitles, (s, v) => s.copyWith(coverTitles: v)),
    'favoriteBadge': _flag((s) => s.favoriteBadge, (s, v) => s.copyWith(favoriteBadge: v)),
    'coverYears': _flag((s) => s.coverYears, (s, v) => s.copyWith(coverYears: v)),
    'heroSize': _choice(HeroSize.values, (s) => s.heroSize, (s, v) => s.copyWith(heroSize: v)),
    'spotlightSeconds': _number(spotlightChoices, (s) => s.spotlightSeconds, (s, v) => s.copyWith(spotlightSeconds: v)),
    'rowScrolling': _choice(RowScrolling.values, (s) => s.rowScrolling, (s, v) => s.copyWith(rowScrolling: v)),
    'collectionsSource':
        _choice(CollectionsSource.values, (s) => s.collectionsSource, (s, v) => s.copyWith(collectionsSource: v)),
    'collectionsView': _choice(CollectionsView.values, (s) => s.collectionsView, (s, v) => s.copyWith(collectionsView: v)),
    'collectionsOrder':
        _choice(CollectionsOrder.values, (s) => s.collectionsOrder, (s, v) => s.copyWith(collectionsOrder: v)),
    'collectionFrame': _flag((s) => s.collectionFrame, (s, v) => s.copyWith(collectionFrame: v)),
    'roundedCorners': _flag((s) => s.roundedCorners, (s, v) => s.copyWith(roundedCorners: v)),
    'roundCast': _flag((s) => s.roundCast, (s, v) => s.copyWith(roundCast: v)),
    'seasonPosters': _flag((s) => s.seasonPosters, (s, v) => s.copyWith(seasonPosters: v)),
    'groupCollections': _flag((s) => s.groupCollections, (s, v) => s.copyWith(groupCollections: v)),
    'homeClock': _flag((s) => s.homeClock, (s, v) => s.copyWith(homeClock: v)),
    'clockStyle': _choice(ClockStyle.values, (s) => s.clockStyle, (s, v) => s.copyWith(clockStyle: v)),
  };

  static const _builtIn = AppSettings();

  static AppSettings apply(AppSettings s, Map<Object?, Object?> wanted) {
    final applied = {...s.hubInterface};
    var out = s;
    for (final MapEntry(:key, value: field) in fields.entries) {
      final current = field.read(s);
      final following = current == (applied.containsKey(key) ? applied[key] : field.read(_builtIn));
      if (!following) {
        applied.remove(key);
        continue;
      }
      final next = field.write(out, wanted[key]);
      if (next != null) {
        out = next;
        applied[key] = field.read(next);
      } else if (applied.remove(key) != null) {
        out = field.write(out, field.read(_builtIn)) ?? out;
      }
    }
    return out.copyWith(hubInterface: applied);
  }
}
