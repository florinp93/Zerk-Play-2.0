final class AppUpdate {
  const AppUpdate({required this.tag, required this.name, required this.download, required this.size});

  final String tag;
  final String name;
  final Uri download;
  final int size;
}

final class UpdateNotAllowed implements Exception {
  const UpdateNotAllowed();
}

abstract final class Updater {
  static const playStore = false;

  static const msStore = false;

  static const fireTv = false;

  static const store = true;

  static bool get supported => false;

  static Future<AppUpdate?> check() async => null;
}
