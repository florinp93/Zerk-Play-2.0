abstract final class SteadyFrames {
  static void setEnabled(bool on) {}

  static void pause() {}

  static void resume() {}
}

abstract final class VrrPreference {
  static void apply(bool off) {}

  static String? read() => null;
}
