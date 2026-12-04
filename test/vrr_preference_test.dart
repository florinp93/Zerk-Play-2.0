import 'package:flutter_test/flutter_test.dart';
import 'package:zerk_play/core/windows/vrr_preference.dart';

void main() {
  test('turning variable refresh off keeps the other preferences', () {
    expect(withVrrOff(''), 'VRROptimizeEnable=0;');
    expect(withVrrOff('GpuPreference=2;'), 'GpuPreference=2;VRROptimizeEnable=0;');
    expect(withVrrOff('AutoHDREnable=2097;VRROptimizeEnable=1;'), 'AutoHDREnable=2097;VRROptimizeEnable=0;');
  });

  test('turning it back on removes only the variable refresh token', () {
    expect(withoutVrrToken('GpuPreference=2;VRROptimizeEnable=0;'), 'GpuPreference=2;');
    expect(withoutVrrToken('VRROptimizeEnable=0;'), '');
    expect(withoutVrrToken('AppStatus=4096'), 'AppStatus=4096;');
  });

  test('reads whether variable refresh is off', () {
    expect(hasVrrOff('GpuPreference=2;VRROptimizeEnable=0;'), isTrue);
    expect(hasVrrOff('VRROptimizeEnable=1;'), isFalse);
    expect(hasVrrOff(''), isFalse);
  });
}
