// Every backend path and problem type the app uses, relative to API_URL
// (…/api/v1). Reference: https://docs.air-iq.net/reference/api/ and
// https://docs.air-iq.net/reference/errors/

/// Backend routes.
abstract final class ApiPath {
  static const account = '/account';
  static const devices = '/devices';

  static String device(String id) => '$devices/$id';
  static String rotateKey(String id) => '${device(id)}/rotate-key';
  static String current(String id) => '${device(id)}/current';
  static String historical(String id) => '${device(id)}/historical';
  static String ota(String id) => '${device(id)}/ota';
  static String otaApprove(String id) => '${ota(id)}/approve';
  static String otaCancel(String id) => '${ota(id)}/cancel';
  static String logs(String id) => '${device(id)}/logs';
  static String locations(String id) => '${device(id)}/locations';
}

/// The `type` fragments of problem documents (RFC 9457) the app reacts to.
abstract final class ProblemType {
  /// The monitor has no readings yet; not an error to the user.
  static const noReadings = '#no-readings';
}
