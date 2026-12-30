import 'package:material_ui/material_ui.dart';

import '../../errors.dart';
import '../../widgets/sections.dart';
import '../../widgets/states.dart';
import 'address_lookup.dart';
import '../../monitor_location.dart';

/// Asks where a monitor is: an address, this phone's location, or plain
/// coordinates. Used by the add-monitor wizard and by Settings.
///
/// An address is looked up first and the match shown, so what gets saved is
/// never a surprise. Editing the address drops the match.
class LocationForm extends StatefulWidget {
  const LocationForm({
    super.key,
    required this.submitLabel,
    required this.onSubmit,
    this.busy = false,
    this.error,
    this.lookup = const PhoneAddressLookup(),
  });

  final String submitLabel;
  final ValueChanged<MonitorLocation> onSubmit;

  /// Saving: the buttons wait.
  final bool busy;

  /// Why the last save failed.
  final String? error;
  final AddressLookup lookup;

  @override
  State<LocationForm> createState() => _LocationFormState();
}

class _LocationFormState extends State<LocationForm> {
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _postcode = TextEditingController();
  final _country = TextEditingController();
  final _lat = TextEditingController();
  final _lon = TextEditingController();

  /// The coordinates to save, once the phone or a search has found them.
  FoundPlace? _match;
  DateTime? _matchedAt;
  bool _byCoordinates = false;
  bool _searching = false;
  String? _searchError;

  @override
  void dispose() {
    for (final field in [
      _street,
      _city,
      _state,
      _postcode,
      _country,
      _lat,
      _lon,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  PostalAddress get _address => PostalAddress(
    street: _street.text,
    city: _city.text,
    state: _state.text,
    postcode: _postcode.text,
    country: _country.text,
  );

  /// What the coordinate fields hold, or null if that isn't a place.
  ({double lat, double lon})? get _typedCoordinates {
    final lat = double.tryParse(_lat.text.trim());
    final lon = double.tryParse(_lon.text.trim());
    final valid =
        lat != null && lon != null && lat.abs() <= 90 && lon.abs() <= 180;
    return valid ? (lat: lat, lon: lon) : null;
  }

  Future<void> _search(
    Future<FoundPlace?> Function() search, {
    required bool fill,
    required String fallback,
  }) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
      _match = null;
    });
    try {
      final match = await search();
      if (!mounted) return;
      setState(() {
        _match = match;
        _matchedAt = DateTime.now();
        if (match == null) {
          _searchError = fallback;
        } else if (fill) {
          _street.text = match.address.street;
          _city.text = match.address.city;
          _state.text = match.address.state;
          _postcode.text = match.address.postcode;
          _country.text = match.address.country;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _searchError = friendlyError(e, fallback: fallback));
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _useThisPhone() => _search(
    widget.lookup.here,
    fill: true,
    fallback: "Couldn't get this phone's location. Enter the address instead.",
  );

  Future<void> _findAddress() => _search(
    () => widget.lookup.find(_address.line),
    fill: false,
    fallback: "Couldn't find that address. Check it, or enter the coordinates instead.",
  );

  void _submit(double lat, double lon, DateTime takenAt) => widget.onSubmit(
    MonitorLocation(
      lat: lat,
      lon: lon,
      address: _address.line,
      takenAt: takenAt,
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    String hint, {
    TextInputType? keyboardType,
  }) => TextField(
    controller: controller,
    enabled: !widget.busy,
    keyboardType: keyboardType,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.next,
    autofillHints: [hint],
    decoration: InputDecoration(labelText: label),
    // The match belonged to the address before this edit.
    onChanged: (_) => setState(() => _match = null),
  );

  Widget _coordinate(TextEditingController controller, String label) =>
      TextField(
        controller: controller,
        enabled: !widget.busy,
        keyboardType: const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
      );

  static Widget _pair(Widget left, Widget right) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: left),
      const SizedBox(width: 12),
      Expanded(child: right),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final address = _address;
    final waiting = widget.busy || _searching;
    final match = _match;
    final typed = _typedCoordinates;
    final problem = address.problem;

    final VoidCallback? action;
    final String label;
    if (_byCoordinates) {
      label = widget.submitLabel;
      action = typed == null
          ? null
          : () => _submit(typed.lat, typed.lon, DateTime.now());
    } else if (match != null) {
      label = widget.submitLabel;
      action = () => _submit(match.lat, match.lon, _matchedAt!);
    } else {
      label = _searching ? 'Looking…' : 'Find address';
      action = address.line.isEmpty ? null : _findAddress;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          children: [
            SectionRow(
              icon: const Icon(Icons.my_location),
              title: _searching ? 'Looking…' : "Use this phone's location",
              onTap: _useThisPhone,
              enabled: !waiting && !_byCoordinates,
            ),
            SectionField(
              child: AutofillGroup(
                child: Column(
                  children: [
                    _field(
                      _street,
                      'Street address',
                      AutofillHints.fullStreetAddress,
                    ),
                    const SizedBox(height: 12),
                    _field(_city, 'Suburb or city', AutofillHints.addressCity),
                    const SizedBox(height: 12),
                    _pair(
                      _field(_state, 'State', AutofillHints.addressState),
                      _field(_postcode, 'Postcode', AutofillHints.postalCode),
                    ),
                    const SizedBox(height: 12),
                    _field(_country, 'Country', AutofillHints.countryName),
                  ],
                ),
              ),
            ),
            if (_byCoordinates)
              SectionField(
                child: _pair(
                  _coordinate(_lat, 'Latitude'),
                  _coordinate(_lon, 'Longitude'),
                ),
              ),
            if (!_byCoordinates && match != null)
              Semantics(
                liveRegion: true,
                child: SectionRow(
                  icon: const Icon(Icons.place_outlined),
                  title: match.address.line.isEmpty
                      ? 'Location found'
                      : match.address.line,
                  subtitle:
                      '${match.lat.toStringAsFixed(5)}, ${match.lon.toStringAsFixed(5)}',
                ),
              ),
          ],
        ),
        InlineError(problem ?? _searchError),
        InlineError(widget.error),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: waiting || problem != null ? null : action,
          child: Text(label),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: waiting
              ? null
              : () => setState(() {
                  _byCoordinates = !_byCoordinates;
                  _searchError = null;
                }),
          child: Text(
            _byCoordinates
                ? 'Find it by address instead'
                : 'Enter coordinates instead',
          ),
        ),
      ],
    );
  }
}
