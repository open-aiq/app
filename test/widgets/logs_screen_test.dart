import 'dart:convert';

import 'package:app/api/api_client.dart';
import 'package:app/api/models.dart';
import 'package:app/ble/connection_manager.dart';
import 'package:app/features/logs/logs_screen.dart';
import 'package:app/services.dart';
import 'package:app/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _device = {
  'id': 'c0ffee00-0000-4000-8000-000000000001',
  'device_id': 'dev_1',
  'name': 'Living room',
};

Map<String, Object?> _entry(int id) => {
  'id': id,
  'level': 'info',
  'tag': 'upload',
  'message': 'Uploaded 6 readings',
  'boot_count': 1,
  'device_ts': DateTime.utc(2026, 11, 30, 12).toIso8601String(),
  'created_at': DateTime.utc(2026, 11, 30, 12).toIso8601String(),
};

void main() {
  testWidgets('a failed older page waits for a tap instead of retrying', (
    tester,
  ) async {
    final requests = <Uri>[];
    final api = ApiClient(
      baseUrl: 'https://api.test/api/v1',
      tokenProvider: () async => 'jwt',
      httpClient: MockClient((request) async {
        requests.add(request.url);
        if (request.url.queryParameters.containsKey('before')) {
          return http.Response('', 500);
        }
        return http.Response(
          jsonEncode({
            'data': [for (var id = 100; id > 70; id--) _entry(id)],
            'next_before': 71,
          }),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppServices(
            api: api,
            ble: BleConnectionManager(),
            child: LogsView(device: Device.fromJson(_device)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));

    // Scroll to the end: the older page is asked for once, and fails.
    for (var i = 0; i < 5; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
    }
    expect(requests, hasLength(2));
    expect(find.textContaining("Couldn't load older entries"), findsOneWidget);

    // Tapping the note tries again.
    await tester.tap(find.textContaining("Couldn't load older entries"));
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
  });
}
