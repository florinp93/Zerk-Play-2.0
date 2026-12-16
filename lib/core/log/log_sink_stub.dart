final class LogSink {
  LogSink._();

  static Future<LogSink> open() async => throw UnsupportedError('no log file on the web');

  static Future<List<String>> systemInfo() async => const [];

  String get directory => '';
  String get file => '';

  void add(String line) {}
  Future<void> flush() async {}
  Future<void> reveal() async {}
  String? sidePath(String prefix) => null;
}
