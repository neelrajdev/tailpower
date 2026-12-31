import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/tailpower_models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class HealthProbeResult {
  const HealthProbeResult({
    required this.kind,
    required this.up,
    this.latencyMs,
    this.deviceName,
    this.endpoints,
  });

  final ConnectionPathKind kind;
  final bool up;
  final int? latencyMs;
  final String? deviceName;
  final ConnectionEndpoints? endpoints;
}

/// Stateless native HTTP client communicating directly over Tailscale, Wi-Fi, or Hotspot.
class ApiService {
  ApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  String normalizeUrl(String raw) {
    var trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    return trimmed;
  }

  Map<String, String> _headers(String token) => {
    HttpHeaders.contentTypeHeader: 'application/json; charset=UTF-8',
    HttpHeaders.acceptHeader: 'application/json',
    if (token.isNotEmpty) HttpHeaders.authorizationHeader: 'Bearer $token',
  };

  Future<HealthProbeResult> probeHealth(
    ConnectionPathKind kind,
    String baseUrl, {
    Duration timeout = const Duration(milliseconds: 1100),
  }) async {
    final normalized = normalizeUrl(baseUrl);
    if (normalized.isEmpty) {
      return HealthProbeResult(kind: kind, up: false);
    }
    final sw = Stopwatch()..start();
    try {
      final res = await _client
          .get(Uri.parse('$normalized/api/health'))
          .timeout(timeout);
      sw.stop();
      if (res.statusCode != 200) {
        return HealthProbeResult(kind: kind, up: false);
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return HealthProbeResult(
        kind: kind,
        up: true,
        latencyMs: sw.elapsedMilliseconds < 1 ? 1 : sw.elapsedMilliseconds,
        deviceName: body['device_name'] as String?,
        endpoints: body['endpoints'] is Map<String, dynamic>
            ? ConnectionEndpoints.fromJson(
                body['endpoints'] as Map<String, dynamic>,
              )
            : null,
      );
    } catch (_) {
      return HealthProbeResult(kind: kind, up: false);
    }
  }

  Future<({String token, ConnectionEndpoints? endpoints})> login(
    String baseUrl,
    String pin,
  ) async {
    final normalized = normalizeUrl(baseUrl);
    final res = await _client
        .post(
          Uri.parse('$normalized/api/login'),
          headers: _headers(''),
          body: jsonEncode({'pin': pin}),
        )
        .timeout(const Duration(seconds: 4));

    final body = _decodeMap(res.body);
    if (res.statusCode != 200) {
      throw ApiException(
        body['error'] as String? ?? 'Login failed (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    final token = body['session_token'] as String? ?? '';
    if (token.isEmpty) {
      throw ApiException('Server did not return a session token');
    }
    return (
      token: token,
      endpoints: body['endpoints'] is Map<String, dynamic>
          ? ConnectionEndpoints.fromJson(
              body['endpoints'] as Map<String, dynamic>,
            )
          : null,
    );
  }

  Future<LaptopSnapshot> fetchStatus(String baseUrl, String token) async {
    final res = await _client
        .get(
          Uri.parse('${normalizeUrl(baseUrl)}/api/status'),
          headers: _headers(token),
        )
        .timeout(const Duration(seconds: 3));
    final body = _decodeMap(res.body);
    if (res.statusCode == 401) {
      throw ApiException('Session expired — enter PIN again', statusCode: 401);
    }
    if (res.statusCode != 200) {
      throw ApiException(
        body['error'] as String? ?? 'Status error (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    return LaptopSnapshot.fromJson(body);
  }

  Future<({String message, ScheduledAction? pending})> sendPowerAction(
    String baseUrl,
    String token, {
    required String action,
    int delaySeconds = 0,
    bool force = false,
  }) async {
    final res = await _client
        .post(
          Uri.parse('${normalizeUrl(baseUrl)}/api/power'),
          headers: _headers(token),
          body: jsonEncode({
            'action': action,
            'delay_seconds': delaySeconds,
            'force': force,
          }),
        )
        .timeout(const Duration(seconds: 3));
    final body = _decodeMap(res.body);
    if (res.statusCode != 200) {
      throw ApiException(
        body['error'] as String? ?? 'Power action failed (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    final pendingRaw = body['pending_action'];
    return (
      message: body['message'] as String? ?? '$action sent',
      pending: pendingRaw is Map<String, dynamic>
          ? ScheduledAction.fromJson(pendingRaw)
          : null,
    );
  }

  Future<String> cancelScheduled(String baseUrl, String token) async {
    final res = await _client
        .post(
          Uri.parse('${normalizeUrl(baseUrl)}/api/power/cancel'),
          headers: _headers(token),
          body: '{}',
        )
        .timeout(const Duration(seconds: 3));
    final body = _decodeMap(res.body);
    if (res.statusCode != 200) {
      throw ApiException(
        body['error'] as String? ?? 'Cancel failed (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    return body['message'] as String? ?? 'Scheduled action cancelled';
  }

  Future<String> sendRelayWake(
    String relayUrl,
    String token, {
    required String mac,
    required String broadcast,
    int port = 9,
  }) async {
    final res = await _client
        .post(
          Uri.parse('${normalizeUrl(relayUrl)}/api/wol/wake'),
          headers: _headers(token),
          body: jsonEncode({'mac': mac, 'broadcast': broadcast, 'port': port}),
        )
        .timeout(const Duration(seconds: 4));
    final body = _decodeMap(res.body);
    if (res.statusCode != 200) {
      throw ApiException(
        body['error'] as String? ?? 'Relay wake failed (${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
    return body['message'] as String? ?? 'Magic packet sent via relay';
  }

  Map<String, dynamic> _decodeMap(String raw) {
    if (raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}
