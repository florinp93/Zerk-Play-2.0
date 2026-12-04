import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/windows/display_choice.dart';
import 'package:zerk_play/core/windows/native_window.dart';

void main() {
  const lg = MonitorInfo(device: 'DISPLAY1', name: 'LG ULTRAGEAR', width: 3840, height: 2160, hz: 240);
  const dell = MonitorInfo(device: 'DISPLAY2', name: 'DELL U2720Q', width: 3840, height: 2160, hz: 60);

  group('pickMonitor', () {
    test('matches device and name', () {
      expect(pickMonitor([lg, dell], lg.id), lg);
    });

    test('follows the monitor by name when its device number changes', () {
      expect(pickMonitor([lg, dell], 'DISPLAY3|DELL U2720Q'), dell);
    });

    test('uses the device number to tell identical monitors apart', () {
      const a = MonitorInfo(device: 'DISPLAY1', name: 'Same');
      const b = MonitorInfo(device: 'DISPLAY2', name: 'Same');
      expect(pickMonitor([a, b], 'DISPLAY2|Same'), b);
    });

    test('returns null when the monitor is gone or nothing is chosen', () {
      expect(pickMonitor([lg], 'DISPLAY2|DELL U2720Q'), isNull);
      expect(pickMonitor([lg, dell], ''), isNull);
    });

    test('falls back to the device when the name is unknown', () {
      const unnamed = MonitorInfo(device: 'DISPLAY4');
      expect(pickMonitor([lg, unnamed], 'DISPLAY4|'), unnamed);
    });
  });

  test('monitorLabel names unnamed and duplicate monitors', () {
    const a = MonitorInfo(device: 'DISPLAY1', name: 'Same', width: 1920, height: 1080, hz: 144);
    const b = MonitorInfo(device: 'DISPLAY2', name: 'Same', width: 1920, height: 1080, hz: 60);
    const c = MonitorInfo(device: 'DISPLAY3', width: 1280, height: 720, hz: 60);
    String unnamed(String n) => 'Display $n';
    expect(monitorLabel(a, [a, b, c], unnamed), 'Same (1) · 1920 × 1080 · 144 Hz');
    expect(monitorLabel(c, [a, b, c], unnamed), 'Display 3 · 1280 × 720 · 60 Hz');
    expect(monitorLabel(lg, [lg, dell], unnamed), 'LG ULTRAGEAR · 3840 × 2160 · 240 Hz');
  });

  group('interfaceRateOptions', () {
    test('lists supported rates below the panel default, highest first', () {
      expect(interfaceRateOptions([240, 165, 144, 120, 119, 100, 60, 59, 50, 24], 240), [165, 144, 120, 100, 60]);
    });

    test('keeps a rate that only exists in its NTSC form', () {
      expect(interfaceRateOptions([144, 119, 60], 144), [119, 60]);
    });

    test('offers nothing on a 60 Hz panel', () {
      expect(interfaceRateOptions([60, 59, 50, 30], 60), isEmpty);
    });
  });

  group('interfaceModeFor', () {
    test('picks the exact rate', () {
      expect(interfaceModeFor([240, 144, 120, 60], 240, 120), 120);
    });

    test('accepts the NTSC twin', () {
      expect(interfaceModeFor([240, 119, 60], 240, 120), 119);
    });

    test('does nothing when the panel default is already at or below the target', () {
      expect(interfaceModeFor([120, 60], 120, 120), isNull);
      expect(interfaceModeFor([240, 120], 240, 0), isNull);
    });

    test('does nothing when the rate is not supported', () {
      expect(interfaceModeFor([240, 144, 60], 240, 120), isNull);
    });
  });
}
