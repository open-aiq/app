import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../api/api_client.dart';
import '../api/endpoints.dart';
import 'fixtures.dart';

/// An in-memory backend for the gallery and the hosted prototype. It answers
/// the same routes as the real API with the mock monitors in `fixtures.dart`,
/// after a short pause so loading states show. Changes (rename, delete,
/// approve an update) last until the page reloads.
class MockApi {
  MockApi({this.delay = const Duration(milliseconds: 300)});

  /// How long each request takes, so skeletons and pending states show.
  final Duration delay;

  static const _baseUrl = 'https://prototype.invalid/api/v1';

  late final ApiClient client = ApiClient(
    baseUrl: _baseUrl,
    tokenProvider: () async => null,
    httpClient: MockClient(_handle),
  );

  final List<Map<String, dynamic>> _devices = devicesJson();
  final Map<String, Map<String, dynamic>> _jobs = {};
  final Map<String, List<Map<String, dynamic>>> _locations = {};

  Future<http.Response> _handle(http.Request request) async {
    await Future<void>.delayed(delay);
    final path = request.url.path.replaceFirst(Uri.parse(_baseUrl).path, '');
    final method = request.method;

    if (path == ApiPath.account && method == 'DELETE') return _empty();
    if (path == ApiPath.devices && method == 'GET') {
      return _json({'data': _devices});
    }
    if (!path.startsWith('${ApiPath.devices}/')) return _notFound();

    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    final device = _devices.where((d) => d['id'] == segments[1]).firstOrNull;
    if (device == null) return _notFound();
    final id = device['id'] as String;

    switch ((method, path)) {
      case ('PATCH', final p) when p == ApiPath.device(id):
        final patch = (jsonDecode(request.body) as Map).cast<String, Object?>();
        device.addAll(patch);
        return _json({'data': device});
      case ('DELETE', final p) when p == ApiPath.device(id):
        _devices.remove(device);
        return _empty();
      case ('GET', final p) when p == ApiPath.current(id):
        final current = currentJson(id);
        if (current == null) {
          return _problem(
            404,
            'No readings yet',
            type:
                'https://docs.air-iq.net/reference/errors/${ProblemType.noReadings}',
          );
        }
        return _json({'data': current});
      case ('GET', final p) when p == ApiPath.historical(id):
        final timeline = request.url.queryParameters['timeline'] ?? 'daily';
        return _json({'data': historyJson(id, timeline)});
      case ('GET', final p) when p == ApiPath.ota(id):
        return _json({
          'data': {...otaJson(id), 'job': _jobs[id]},
        });
      case ('POST', final p) when p == ApiPath.otaApprove(id):
        final job = _jobs[id] = otaJobJson('approved');
        device['ota'] = {
          'status': 'approved',
          'version': job['version'],
          'progress': 0,
        };
        return _json({'data': job});
      case ('POST', final p) when p == ApiPath.otaCancel(id):
        final job = _jobs.remove(id);
        if (job == null) return _problem(409, 'No update to cancel');
        device['ota'] = {
          'status': 'update_available',
          'version': job['version'],
        };
        return _json({
          'data': {...job, 'status': 'cancelled'},
        });
      case ('GET', final p) when p == ApiPath.locations(id):
        return _json({'data': _locations[id] ?? locationsJson(id)});
      case ('POST', final p) when p == ApiPath.locations(id):
        final sent = (jsonDecode(request.body) as Map).cast<String, Object?>();
        final entry = {
          'lat': sent['lat'],
          'lon': sent['lon'],
          'address': sent['address'],
          'source': 'app',
          'taken_at': DateTime.now().toUtc().toIso8601String(),
        };
        _locations[id] = [entry, ...(_locations[id] ?? locationsJson(id))];
        return _json({'data': entry}, 201);
      case ('GET', final p) when p == ApiPath.logs(id):
        return _json({
          'data': _filterLogs(logsJson(id), request.url.queryParameters),
          'next_before': null,
        });
    }
    return _notFound();
  }

  static const _levels = ['debug', 'info', 'warn', 'error'];

  /// Applies the `level` filter (that level and above), like the backend.
  List<Map<String, dynamic>> _filterLogs(
    List<Map<String, dynamic>> entries,
    Map<String, String> query,
  ) {
    final min = _levels.indexOf(query['level'] ?? 'debug');
    return [
      for (final entry in entries)
        if (_levels.indexOf(entry['level'] as String) >= min) entry,
    ];
  }

  static const _headers = {'content-type': 'application/json; charset=utf-8'};

  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: _headers);

  http.Response _empty() => http.Response('', 204);

  http.Response _notFound() => _problem(404, 'Not found');

  http.Response _problem(int status, String title, {String? type}) => _json({
    'type': type ?? 'about:blank',
    'title': title,
    'status': status,
  }, status);
}
