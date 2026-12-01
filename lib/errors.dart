import 'dart:async';

import 'package:http/http.dart' as http;

import 'api/api_client.dart';
import 'ble/protocol.dart';

/// What to show when the backend can't be reached at all.
const unreachableMessage =
    "Can't reach the server. Check your connection and try again.";

/// The one place an error becomes words on screen.
///
/// The backend's own wording for an [ApiException], the protocol's sentence
/// for a [BleProtocolException], [unreachableMessage] when a request never
/// got an answer (no connection, timed out), and [fallback] for anything
/// else, so a raw exception never reaches the screen.
String friendlyError(
  Object error, {
  String fallback = 'Something went wrong. Try again.',
}) => switch (error) {
  ApiException() => error.message,
  BleProtocolException() => error.message,
  http.ClientException() || TimeoutException() => unreachableMessage,
  _ => fallback,
};
