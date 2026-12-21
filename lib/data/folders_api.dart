import '../app/app_services.dart';
import '../core/emby/models/emby_item.dart';
import 'catalog_api.dart';
import 'folders.dart';

const folderFields = '${CatalogApi.cardFields},Path,DateCreated';

Future<List<EmbyItem>> folderChildren(AppServices s, String folderId) async {
  final page = await s.catalog.query(
    parentId: folderId,
    recursive: false,
    sortBy: 'SortName',
    limit: 5000,
    fields: folderFields,
    localize: false,
  );
  return [for (final i in page.items) if (isFolderBrowsable(i)) i];
}

Future<List<EmbyItem>> folderVideos(AppServices s, String folderId, {bool recursive = false}) async {
  final page = await s.catalog.query(
    parentId: folderId,
    recursive: recursive,
    types: const ['Movie', 'Video', 'Episode', 'MusicVideo'],
    sortBy: 'SortName',
    limit: 5000,
    fields: folderFields,
    localize: false,
  );
  return page.items;
}

Future<List<EmbyItem>> specialFeatures(AppServices s, String itemId) async {
  final userId = s.janus.session.userId;
  final json = await s.janus.client.getJsonList('/Users/$userId/Items/$itemId/SpecialFeatures', queryParameters: {
    'Fields': CatalogApi.cardFields,
    'EnableUserData': 'true',
    'EnableImageTypes': 'Primary,Backdrop,Thumb',
    'ImageTypeLimit': '1',
  });
  return [for (final raw in json) if (raw is Map) EmbyItem.fromJson(raw.cast<String, dynamic>())];
}

Future<EmbyItem?> folderCover(AppServices s, String folderId) async {
  final page = await s.catalog.query(
    parentId: folderId,
    recursive: true,
    types: const ['Movie', 'Series', 'Video', 'MusicVideo'],
    sortBy: 'SortName',
    limit: 1,
    imageTypes: 'Primary',
    fields: folderFields,
    localize: false,
  );
  return page.items.firstOrNull;
}

Future<Map<String, EmbyItem>> folderCovers(AppServices s, List<EmbyItem> folders,
    {Map<String, List<EmbyItem>> known = const {}}) async {
  final out = <String, EmbyItem>{};
  final todo = <EmbyItem>[];
  for (final f in folders) {
    if (!opensAsSubfolder(f) || f.primaryImageTag != null) continue;
    final children = known[f.id];
    final cover = children == null ? null : coverFrom(children);
    if (cover != null) {
      out[f.id] = cover;
    } else {
      todo.add(f);
    }
  }
  for (var i = 0; i < todo.length; i += 6) {
    await Future.wait([
      for (final f in todo.skip(i).take(6))
        folderCover(s, f.id).then((c) {
          if (c != null) out[f.id] = c;
        }, onError: (Object _) {}),
    ]);
  }
  return out;
}

Future<Map<String, List<EmbyItem>>> prefetchMovieFolders(AppServices s, List<EmbyItem> folders) async {
  final out = <String, List<EmbyItem>>{};
  final todo = [for (final f in folders) if (couldBeMovieFolder(f)) f];
  for (var i = 0; i < todo.length; i += 6) {
    final batch = todo.skip(i).take(6);
    await Future.wait([
      for (final f in batch)
        folderChildren(s, f.id).then((c) => out[f.id] = c, onError: (Object _) => const <EmbyItem>[]),
    ]);
  }
  return out;
}
