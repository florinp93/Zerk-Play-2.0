class FrameTiming {
  Duration get totalSpan => Duration.zero;
  Duration get buildDuration => Duration.zero;
  Duration get rasterDuration => Duration.zero;
  Duration get vsyncOverhead => Duration.zero;
}

class SchedulerBinding {
  static final instance = SchedulerBinding();

  void addTimingsCallback(void Function(List<FrameTiming> timings) callback) {}
}
