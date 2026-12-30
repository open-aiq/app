import 'package:app/api/endpoints.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The one place the backend paths are spelled out. If this fails, the
  // backend routes (backend/internal/*/routes.go) need the same change.
  test('API paths are unchanged', () {
    const id = 'abc';
    final paths = {
      ApiPath.account: '/account',
      ApiPath.devices: '/devices',
      ApiPath.device(id): '/devices/abc',
      ApiPath.rotateKey(id): '/devices/abc/rotate-key',
      ApiPath.current(id): '/devices/abc/current',
      ApiPath.historical(id): '/devices/abc/historical',
      ApiPath.ota(id): '/devices/abc/ota',
      ApiPath.otaApprove(id): '/devices/abc/ota/approve',
      ApiPath.otaCancel(id): '/devices/abc/ota/cancel',
      ApiPath.logs(id): '/devices/abc/logs',
      ApiPath.locations(id): '/devices/abc/locations',
    };
    paths.forEach((actual, expected) => expect(actual, expected));
    expect(ProblemType.noReadings, '#no-readings');
  });
}
