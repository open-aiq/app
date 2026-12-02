import 'package:material_ui/material_ui.dart';

import '../ble/protocol.dart';
import '../theme.dart';
import 'sections.dart';
import 'states.dart';

/// The networks a monitor can see, then the network name and password.
///
/// Shared by the add-monitor wizard and Settings' "Change WiFi network".
/// Tapping a network fills in its name; the name can also be typed, for a
/// hidden network. The caller owns the two controllers.
class WifiPicker extends StatefulWidget {
  const WifiPicker({
    super.key,
    required this.networks,
    required this.ssid,
    required this.password,
    this.scanning = false,
    this.onRescan,
  });

  final List<WifiNetwork> networks;
  final TextEditingController ssid;
  final TextEditingController password;

  /// Shows placeholder rows while the monitor looks for networks.
  final bool scanning;

  /// Shows a "Scan again" button when set.
  final VoidCallback? onRescan;

  @override
  State<WifiPicker> createState() => _WifiPickerState();
}

class _WifiPickerState extends State<WifiPicker> {
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    widget.ssid.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant WifiPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ssid != widget.ssid) {
      oldWidget.ssid.removeListener(_changed);
      widget.ssid.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.ssid.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = widget.ssid.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          'Networks nearby',
          trailing: widget.onRescan == null
              ? null
              : IconButton(
                  tooltip: 'Scan again',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.scanning ? null : widget.onRescan,
                  icon: const Icon(Icons.refresh),
                ),
        ),
        SoftSwitcher(
          child: widget.scanning && widget.networks.isEmpty
              ? Skeleton(
                  key: const ValueKey('scanning'),
                  label: 'Looking for networks',
                  child: SectionCard(
                    children: [
                      for (var i = 0; i < 3; i++)
                        const SkeletonShape(
                          child: SectionRow(
                            icon: Icon(Icons.wifi),
                            title: 'Home network',
                          ),
                        ),
                    ],
                  ),
                )
              : widget.networks.isEmpty
              ? Padding(
                  key: const ValueKey('none'),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'No networks found yet. You can type the name below.',
                    style: theme.mutedSmall,
                  ),
                )
              : SectionCard(
                  key: const ValueKey('networks'),
                  children: [
                    for (final network in widget.networks)
                      Semantics(
                        selected: network.ssid == selected,
                        child: SectionRow(
                          icon: Icon(
                            network.secured ? Icons.wifi_password : Icons.wifi,
                            semanticLabel:
                                '${network.bars} of 4 bars, ${network.secured ? 'secured' : 'open'}',
                          ),
                          title: network.ssid,
                          onTap: () => widget.ssid.text = network.ssid,
                          trailing: network.ssid == selected
                              ? Icon(
                                  Icons.check_circle,
                                  color: theme.colorScheme.secondary,
                                  semanticLabel: 'Selected',
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                  ],
                ),
        ),
        const SectionLabel('Network'),
        SectionCard(
          children: [
            SectionField(
              child: TextField(
                controller: widget.ssid,
                decoration: const InputDecoration(
                  labelText: 'Network name (SSID)',
                ),
              ),
            ),
            SectionField(
              child: TextField(
                controller: widget.password,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Password',
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Show password' : 'Hide password',
                    icon: Icon(
                      _obscure ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
