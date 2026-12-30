import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../../ble/protocol.dart';
import '../../monitor_location.dart';

/// A place an address search found.
typedef FoundPlace = ({double lat, double lon, PostalAddress address});

/// Turns addresses into coordinates and back. The form takes one, so tests
/// and the gallery can answer without a phone.
abstract interface class AddressLookup {
  /// The best match for [address], or null if there's none.
  Future<FoundPlace?> find(String address);

  /// Where the phone is, with its address when that can be looked up.
  Future<FoundPlace> here();
}

/// The phone's own services: Apple's on iOS, Google's on most Android phones.
/// They need a connection but no API key. Some Android phones have none.
class PhoneAddressLookup implements AddressLookup {
  const PhoneAddressLookup();

  @override
  Future<FoundPlace?> find(String address) async {
    final geocoding = Geocoding();
    if (!await geocoding.isPresent()) {
      throw BleProtocolException(
        "This phone can't look up addresses. Enter the coordinates instead.",
      );
    }
    final matches = await geocoding.locationFromAddress(address);
    if (matches.isEmpty) return null;
    final match = matches.first;
    return (
      lat: match.latitude,
      lon: match.longitude,
      address: await _describe(geocoding, match.latitude, match.longitude),
    );
  }

  @override
  Future<FoundPlace> here() async {
    final position = await currentPosition();
    return (
      lat: position.latitude,
      lon: position.longitude,
      address: await _describe(
        Geocoding(),
        position.latitude,
        position.longitude,
      ),
    );
  }

  /// The address at a point, or an empty one: the coordinates are what count.
  static Future<PostalAddress> _describe(
    Geocoding geocoding,
    double lat,
    double lon,
  ) async {
    try {
      final places = await geocoding.placemarkFromCoordinates(lat, lon);
      if (places.isEmpty) return const PostalAddress();
      final place = places.first;
      return PostalAddress(
        street: place.street ?? '',
        city: [
          place.locality,
          place.subLocality,
          place.subAdministrativeArea,
        ].firstWhere((name) => name?.isNotEmpty ?? false, orElse: () => '')!,
        state: place.administrativeArea ?? '',
        postcode: place.postalCode ?? '',
        country: place.country ?? '',
      );
    } catch (_) {
      return const PostalAddress();
    }
  }
}

/// The phone's current position, asking for location permission if needed.
Future<Position> currentPosition() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw BleProtocolException(
      'Turn on location services, or enter the address.',
    );
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw BleProtocolException(
      'Location permission was denied. Enter the address instead.',
    );
  }
  return Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 20),
    ),
  );
}
