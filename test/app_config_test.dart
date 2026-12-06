import 'package:flutter_test/flutter_test.dart';
import 'package:n76_multi_aprs/app/app_config.dart';

void main() {
  test('fresh fix per target defaults on and round-trips', () {
    const config = AppConfig();
    expect(config.freshFixPerTarget, isTrue);

    final restored = AppConfig.fromJson(
      config.copyWith(freshFixPerTarget: false).toJson(),
    );
    expect(restored.freshFixPerTarget, isFalse);
  });

  test('configs saved before the option existed default to fresh fixes', () {
    final legacy = const AppConfig().toJson()..remove('freshFixPerTarget');
    expect(AppConfig.fromJson(legacy).freshFixPerTarget, isTrue);
  });
}
