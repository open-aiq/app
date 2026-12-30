import 'dart:convert';

import 'ble/ble_wire.dart';

/// The longest address the backend and the monitor take, in characters
/// (`max=200` in backend/internal/devicelocation/model.go, `ADDRESS_LIMIT` in
/// device/src/config/mod.rs).
const maxAddressLength = 200;

/// Where a monitor is, and when the phone took that location.
class MonitorLocation {
  MonitorLocation({
    required double lat,
    required double lon,
    this.address = '',
    required this.takenAt,
  }) : lat = _round(lat),
       lon = _round(lon);

  final double lat;
  final double lon;

  /// Empty when only the coordinates are known.
  final String address;
  final DateTime takenAt;

  /// Unix seconds, as the backend and the monitor take it.
  int get timestamp => takenAt.millisecondsSinceEpoch ~/ 1000;

  /// Six decimal places (about 10 cm), what the monitor keeps, so both ways
  /// of saving store the same place.
  static double _round(double degrees) =>
      double.parse(degrees.toStringAsFixed(6));
}

/// The parts of a postal address, as the form asks for them.
class PostalAddress {
  const PostalAddress({
    this.street = '',
    this.city = '',
    this.state = '',
    this.postcode = '',
    this.country = '',
  });

  final String street;
  final String city;
  final String state;
  final String postcode;
  final String country;

  /// One line, leaving out what's empty:
  /// `1 Example Street, Karachi, Sindh 74000, Pakistan`.
  String get line => [
    street.trim(),
    city.trim(),
    [state.trim(), postcode.trim()].where((part) => part.isNotEmpty).join(' '),
    country.trim(),
  ].where((part) => part.isNotEmpty).join(', ');

  /// Why this address can't be saved, or null if it can.
  String? get problem {
    // The monitor also limits a whole command line, in bytes.
    final bytes = utf8.encode('${Setter.address}$separator$line').length;
    return line.runes.length > maxAddressLength || bytes >= maxCommandBytes
        ? 'That address is too long. Use $maxAddressLength characters or fewer.'
        : null;
  }
}
