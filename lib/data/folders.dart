import '../core/emby/models/emby_item.dart';

enum FolderSort {
  added,
  name,
  released,
  unwatched;

  static FolderSort? parse(String? name) => FolderSort.values.asNameMap()[name];
}

const _extrasNames = {
  'extras',
  'extra',
  'behind the scenes',
  'behindthescenes',
  'deleted scenes',
  'deletedscenes',
  'featurettes',
  'featurette',
  'interviews',
  'interview',
  'scenes',
  'shorts',
  'short',
  'trailers',
  'trailer',
  'samples',
  'sample',
  'other',
  'bonus',
  'making of',
  'specials features',
  'special features',
};

bool isExtrasFolderName(String name) => _extrasNames.contains(name.trim().toLowerCase());

const _videoTypes = {'Movie', 'Video', 'Episode', 'MusicVideo'};

bool isVideoItem(EmbyItem item) => !item.isFolder && _videoTypes.contains(item.type);

const _hiddenTypes = {'Audio', 'MusicAlbum', 'MusicArtist', 'Photo', 'PhotoAlbum', 'Book', 'AudioBook', 'Playlist'};

bool isFolderBrowsable(EmbyItem item) => !_hiddenTypes.contains(item.type);

bool opensAsSubfolder(EmbyItem item) => item.isFolder && !item.isSeries && !item.isSeason && !item.isCollection;

List<EmbyItem> withoutExtras(List<EmbyItem> children) =>
    [for (final c in children) if (!(c.isFolder && isExtrasFolderName(c.name))) c];

EmbyItem? singleMovie(List<EmbyItem> children) {
  final real = withoutExtras(children);
  if (real.length != 1) return null;
  final only = real.first;
  return isVideoItem(only) ? only : null;
}

bool couldBeMovieFolder(EmbyItem folder) {
  if (!opensAsSubfolder(folder)) return false;
  final count = folder.recursiveItemCount ?? folder.childCount;
  return count == null || (count >= 1 && count <= 8);
}

String fileNameOf(String? path) {
  if (path == null) return '';
  final trimmed = path.trim();
  final cut = trimmed.lastIndexOf(RegExp(r'[\\/]'));
  return cut < 0 ? trimmed : trimmed.substring(cut + 1);
}

bool isUnidentified(EmbyItem item) =>
    !item.isFolder && isVideoItem(item) && item.providerIds.isEmpty && item.primaryImageTag == null;

String displayName(EmbyItem item) {
  if (isUnidentified(item)) {
    final file = fileNameOf(item.path);
    if (file.isNotEmpty) return file;
  }
  return item.name;
}

class FolderStatus {
  const FolderStatus({this.unwatched = 0, this.allWatched = false, this.progress});

  final int unwatched;
  final bool allWatched;
  final double? progress;
}

FolderStatus statusOf(EmbyItem folder, {EmbyItem? movie}) {
  if (movie != null) {
    return FolderStatus(allWatched: movie.isPlayed, progress: movie.isPlayed ? null : movie.progress);
  }
  if (!folder.isFolder) return FolderStatus(allWatched: folder.isPlayed, progress: folder.isPlayed ? null : folder.progress);
  final unplayed = folder.unplayedItemCount;
  final total = folder.recursiveItemCount ?? 0;
  if (folder.isPlayed || (unplayed != null && unplayed == 0 && total > 0)) return const FolderStatus(allWatched: true);
  return FolderStatus(unwatched: unplayed ?? 0);
}

({EmbyItem item, Duration? start})? nextToPlay(List<EmbyItem> videos) {
  final playable = [for (final v in videos) if (isVideoItem(v) && !v.isVirtual) v];
  if (playable.isEmpty) return null;
  EmbyItem? resuming;
  for (final v in playable) {
    if (v.isPlayed || v.resumePosition == null) continue;
    final at = v.lastPlayedDate;
    if (resuming == null) {
      resuming = v;
    } else if (at != null && (resuming.lastPlayedDate == null || at.isAfter(resuming.lastPlayedDate!))) {
      resuming = v;
    }
  }
  if (resuming != null) return (item: resuming, start: resuming.resumePosition);
  final next = playable.where((v) => !v.isPlayed).firstOrNull;
  return (item: next ?? playable.first, start: null);
}

int _newest(DateTime? a, DateTime? b) => (b ?? DateTime(1900)).compareTo(a ?? DateTime(1900));

String _nameKey(String name) => name.toLowerCase().replaceFirst(RegExp(r'^(the|a|an)\s+'), '');

int _byName(EmbyItem a, EmbyItem b) => _nameKey(displayName(a)).compareTo(_nameKey(displayName(b)));

bool _hasUnwatched(EmbyItem i) => i.isFolder ? statusOf(i).allWatched == false : !i.isPlayed;

List<EmbyItem> sortFolderItems(Iterable<EmbyItem> items, FolderSort sort) {
  final folders = [for (final i in items) if (i.isFolder) i];
  final files = [for (final i in items) if (!i.isFolder) i];
  int compare(EmbyItem a, EmbyItem b) {
    switch (sort) {
      case FolderSort.name:
        return _byName(a, b);
      case FolderSort.added:
        final c = _newest(a.dateCreated, b.dateCreated);
        return c != 0 ? c : _byName(a, b);
      case FolderSort.released:
        final c = _newest(a.premiereDate ?? (a.productionYear == null ? null : DateTime(a.productionYear!)),
            b.premiereDate ?? (b.productionYear == null ? null : DateTime(b.productionYear!)));
        return c != 0 ? c : _byName(a, b);
      case FolderSort.unwatched:
        final ua = _hasUnwatched(a) ? 0 : 1;
        final ub = _hasUnwatched(b) ? 0 : 1;
        return ua != ub ? ua - ub : _byName(a, b);
    }
  }

  folders.sort(compare);
  files.sort(compare);
  return [...folders, ...files];
}

EmbyItem? coverFrom(List<EmbyItem> children) {
  for (final c in sortFolderItems(withoutExtras(children), FolderSort.name)) {
    if (c.primaryImageTag != null) return c;
  }
  return null;
}

class FolderPrefs {
  const FolderPrefs._();

  static const _cap = 400;

  static String key(String userId, String folderId) => '$userId/$folderId';

  static FolderSort sortOf(Map<String, String> stored, String userId, String folderId, {FolderSort fallback = FolderSort.name}) =>
      FolderSort.parse(stored[key(userId, folderId)]) ?? fallback;

  static Map<String, String> withSort(Map<String, String> stored, String userId, String folderId, FolderSort sort) {
    final next = {...stored}
      ..remove(key(userId, folderId))
      ..[key(userId, folderId)] = sort.name;
    while (next.length > _cap) {
      next.remove(next.keys.first);
    }
    return next;
  }

  static bool isDefault(List<String> stored, String userId, String libraryId) => stored.contains(key(userId, libraryId));

  static List<String> withDefault(List<String> stored, String userId, String libraryId, bool on) {
    final k = key(userId, libraryId);
    final rest = [for (final s in stored) if (s != k) s];
    return on ? [...rest, k] : rest;
  }
}

String letterOf(String name) {
  final key = _nameKey(name).trimLeft();
  if (key.isEmpty) return '#';
  final c = key.substring(0, 1).toUpperCase();
  final base = _stripAccent(c);
  return RegExp(r'^[A-Z]$').hasMatch(base) ? base : '#';
}

String _stripAccent(String c) {
  const from = 'ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜÝŞȘŢȚĂ';
  const to = 'AAAAAACEEEEIIIINOOOOOOUUUUYSSTTA';
  final at = from.indexOf(c);
  return at < 0 ? c : to[at];
}

List<String> alphabetOf(Iterable<String> names) {
  final letters = {for (final n in names) letterOf(n)};
  final sorted = letters.toList()
    ..sort((a, b) => a == '#' ? -1 : b == '#' ? 1 : a.compareTo(b));
  return sorted;
}

int indexOfLetter(List<String> names, String letter) {
  for (var i = 0; i < names.length; i++) {
    if (letterOf(names[i]) == letter) return i;
  }
  return -1;
}

const alphabetMinItems = 40;

bool wantsAlphabet(int count, FolderSort sort) => sort == FolderSort.name && count >= alphabetMinItems;
