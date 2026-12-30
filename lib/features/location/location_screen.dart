import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../errors.dart';
import '../../services.dart';
import '../../theme.dart';
import '../../widgets/aiq_app_bar.dart';
import '../../widgets/sections.dart';
import 'address_lookup.dart';
import 'location_form.dart';
import '../../monitor_location.dart';

/// Changes a monitor's location from Settings. It goes straight to the
/// backend, so the monitor can be anywhere, even switched off. Pops with the
/// saved entry.
class LocationScreen extends StatefulWidget {
  const LocationScreen({
    super.key,
    required this.deviceId,
    this.lookup = const PhoneAddressLookup(),
  });

  /// The monitor's internal id, as API paths use it.
  final String deviceId;
  final AddressLookup lookup;

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  bool _saving = false;
  String? _error;

  Future<void> _save(MonitorLocation location) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await AppServices.of(context).api
          .addLocation(widget.deviceId, location);
      if (mounted) Navigator.of(context).pop<LoggedLocation>(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const AiqAppBar(title: 'Location'),
    body: SafeArea(
      child: ListView(
        padding: pagePadding,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Text(
              'New readings use this location. Past ones keep the place they were taken. Only you can see the address.',
              style: Theme.of(context).mutedSmall,
            ),
          ),
          LocationForm(
            submitLabel: _saving ? 'Saving…' : 'Save location',
            onSubmit: _save,
            busy: _saving,
            error: _error,
            lookup: widget.lookup,
          ),
        ],
      ),
    ),
  );
}
