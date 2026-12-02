import 'package:app/ble/protocol.dart';
import 'package:app/theme.dart';
import 'package:app/widgets/wifi_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tapping a network fills in its name', (tester) async {
    final ssid = TextEditingController();
    final password = TextEditingController();
    addTearDown(ssid.dispose);
    addTearDown(password.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ListView(
            children: [
              WifiPicker(
                networks: const [
                  WifiNetwork(ssid: 'Home', rssi: -50, secured: true),
                  WifiNetwork(ssid: 'Cafe', rssi: -80, secured: false),
                ],
                ssid: ssid,
                password: password,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('Cafe'));
    await tester.pumpAndSettle();
    expect(ssid.text, 'Cafe');
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });
}
