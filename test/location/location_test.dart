import 'dart:convert';

import 'package:app/api/api_client.dart';
import 'package:app/api/models.dart';
import 'package:app/ble/connection_manager.dart';
import 'package:app/errors.dart';
import 'package:app/features/location/address_lookup.dart';
import 'package:app/features/location/location_form.dart';
import 'package:app/features/location/location_screen.dart';
import 'package:app/monitor_location.dart';
import 'package:app/services.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const _karachi = (
  lat: 24.8607,
  lon: 67.0011,
  address: PostalAddress(
    street: '1 Example Street',
    city: 'Karachi',
    state: 'Sindh',
    postcode: '74000',
    country: 'Pakistan',
  ),
);

class _Lookup implements AddressLookup {
  _Lookup({this.found = _karachi, this.fails = false});

  final FoundPlace? found;
  final bool fails;
  final List<String> searches = [];

  @override
  Future<FoundPlace?> find(String address) async {
    searches.add(address);
    if (fails) throw StateError('no geocoder');
    return found;
  }

  @override
  Future<FoundPlace> here() async => _karachi;
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: buildTheme(Brightness.light), home: child),
  );
}

Finder _field(String label) => find.widgetWithText(TextField, label);

bool _enabled(WidgetTester tester, String label) =>
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, label))
        .onPressed !=
    null;

void main() {
  group('PostalAddress', () {
    test('is one line without the empty parts', () {
      expect(
        _karachi.address.line,
        '1 Example Street, Karachi, Sindh 74000, Pakistan',
      );
      expect(
        const PostalAddress(city: ' Karachi ', country: 'Pakistan').line,
        'Karachi, Pakistan',
      );
      expect(const PostalAddress().line, '');
    });

    test('has to fit the backend and the monitor', () {
      expect(PostalAddress(street: 'ا' * 200).problem, isNull);
      expect(PostalAddress(street: 'a' * 201).problem, isNotNull);
      // 200 characters, but too many bytes for one Bluetooth command.
      expect(PostalAddress(street: '😀' * 200).problem, isNotNull);
    });
  });

  group('LocationForm', () {
    late List<MonitorLocation> submitted;

    Future<void> pumpForm(WidgetTester tester, _Lookup lookup) {
      submitted = [];
      return _pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: LocationForm(
              submitLabel: 'Save',
              onSubmit: submitted.add,
              lookup: lookup,
            ),
          ),
        ),
      );
    }

    testWidgets('shows the match before an address can be saved', (
      tester,
    ) async {
      final lookup = _Lookup();
      await pumpForm(tester, lookup);
      expect(_enabled(tester, 'Find address'), isFalse);

      await tester.enterText(_field('Suburb or city'), 'Karachi');
      await tester.pump();
      await tester.tap(find.text('Find address'));
      await tester.pumpAndSettle();
      expect(lookup.searches, ['Karachi']);
      expect(find.text('24.86070, 67.00110'), findsOneWidget);
      expect(submitted, isEmpty);

      await tester.tap(find.text('Save'));
      expect(submitted.single.lat, 24.8607);
      expect(submitted.single.address, 'Karachi', reason: 'kept as typed');
    });

    testWidgets('an edit after a match needs a new search', (tester) async {
      await pumpForm(tester, _Lookup());
      await tester.enterText(_field('Suburb or city'), 'Karachi');
      await tester.pump();
      await tester.tap(find.text('Find address'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Suburb or city'), 'Lahore');
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsNothing);
      expect(find.text('Find address'), findsOneWidget);
    });

    testWidgets("this phone's location fills the address in", (tester) async {
      await pumpForm(tester, _Lookup());
      await tester.tap(find.text("Use this phone's location"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      expect(submitted.single.address, _karachi.address.line);
    });

    testWidgets('coordinates still work when an address is not found', (
      tester,
    ) async {
      for (final lookup in [_Lookup(found: null), _Lookup(fails: true)]) {
        await tester.pumpWidget(const SizedBox());
        await pumpForm(tester, lookup);
        await tester.enterText(_field('Street address'), 'Nowhere 1');
        await tester.pump();
        await tester.tap(find.text('Find address'));
        await tester.pumpAndSettle();
        expect(find.textContaining("Couldn't find that"), findsOneWidget);

        await tester.tap(find.text('Enter coordinates instead'));
        await tester.pumpAndSettle();
        await tester.enterText(_field('Latitude'), '91');
        await tester.enterText(_field('Longitude'), '67');
        await tester.pump();
        expect(_enabled(tester, 'Save'), isFalse, reason: 'out of range');
        await tester.enterText(_field('Latitude'), '24.5');
        await tester.pump();
        await tester.tap(find.text('Save'));
        expect(submitted.single.lat, 24.5);
        expect(submitted.single.address, 'Nowhere 1');
      }
    });
  });

  group('LocationScreen', () {
    Future<(BleConnectionManager, List<http.Request>)> pumpScreen(
      WidgetTester tester, {
      bool offline = false,
    }) async {
      final requests = <http.Request>[];
      final ble = BleConnectionManager();
      await _pump(
        tester,
        AppServices(
          ble: ble,
          api: ApiClient(
            baseUrl: 'https://api.test/api/v1',
            tokenProvider: () async => 'jwt',
            httpClient: MockClient((request) async {
              requests.add(request);
              if (offline) throw http.ClientException('offline');
              return http.Response(
                jsonEncode({
                  'data': {'lat': 24.8607, 'lon': 67.0011, 'address': 'Saved'},
                }),
                201,
              );
            }),
          ),
          child: LocationScreen(deviceId: 'abc', lookup: _Lookup()),
        ),
      );
      await tester.tap(find.text("Use this phone's location"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save location'));
      await tester.pumpAndSettle();
      return (ble, requests);
    }

    testWidgets('saves to the backend with no Bluetooth connection', (
      tester,
    ) async {
      final (ble, requests) = await pumpScreen(tester);
      expect(ble.session, isNull);
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/api/v1/devices/abc/locations');
      final body = jsonDecode(requests.single.body) as Map;
      expect(body.keys, unorderedEquals(['lat', 'lon', 'address', 'ts']));
      await tester.pumpWidget(const SizedBox());
      ble.dispose();
    });

    testWidgets('says so when the server is out of reach', (tester) async {
      final (ble, _) = await pumpScreen(tester, offline: true);
      expect(find.text(unreachableMessage), findsOneWidget);
      expect(_enabled(tester, 'Save location'), isTrue);
      await tester.pumpWidget(const SizedBox());
      ble.dispose();
    });
  });

  test('a logged location without an address shows its coordinates', () {
    expect(
      LoggedLocation.fromJson({'lat': 24.8607, 'lon': 67}).label,
      '24.86070, 67.00000',
    );
  });
}
