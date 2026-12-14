import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_distance.dart';
import 'package:miyori/ui/partner_sky.dart';

SharedDistanceSample _sample(String zone) => SharedDistanceSample({
  'lat_tenths': 105,
  'lon_tenths': 1066,
  'accuracy_km': 10,
  'time_zone': zone,
  'shared_at': DateTime.now().toUtc().toIso8601String(),
  'age_seconds': 60,
  'expires_in': 3600,
});

void main() {
  test('weather codes map to what the chibi wears', () {
    expect(skyFromCode(0), SkyWeather.clear);
    expect(skyFromCode(3), SkyWeather.cloudy);
    expect(skyFromCode(45), SkyWeather.fog);
    expect(skyFromCode(61), SkyWeather.rain);
    expect(skyFromCode(81), SkyWeather.rain);
    expect(skyFromCode(73), SkyWeather.snow);
    expect(skyFromCode(95), SkyWeather.storm);
  });

  test('night where the partner is comes from their time zone', () {
    // 18:30 UTC is 01:30 in Ho Chi Minh City and 13:30 in New York.
    final now = DateTime.utc(2026, 12, 14, 18, 30);
    expect(partnerNight(_sample('Asia/Ho_Chi_Minh'), now: now), isTrue);
    expect(partnerNight(_sample('America/New_York'), now: now), isFalse);
    expect(partnerNight(_sample('Not/AZone'), now: now), isNull);
    expect(partnerNight(null, now: now), isNull);
  });
}
