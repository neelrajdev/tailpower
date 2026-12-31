import '../models/tailpower_models.dart';
import '../services/api_service.dart';
import '../services/biometric_service.dart';
import '../services/native_bridge_service.dart';
import '../services/storage_service.dart';
import '../services/wol_service.dart';

class LaptopRepository {
  LaptopRepository({
    required this._api,
    required this._wol,
    required this._storage,
    required this._biometrics,
    required this._nativeBridge,
  });

  final ApiService _api;
  final WolService _wol;
  final StorageService _storage;
  final BiometricService _biometrics;
  final NativeBridgeService _nativeBridge;

  static const priorityOrder = [
    ConnectionPathKind.tailscale,
    ConnectionPathKind.wifi,
    ConnectionPathKind.hotspot,
  ];

  Future<StoredConfig> loadConfig() => _storage.load();

  Future<void> saveConfig(StoredConfig cfg) async {
    await _storage.save(cfg);
    await _nativeBridge.syncWidgetConfig(cfg);
  }

  Future<void> clearWidgetAuth() => _nativeBridge.clearWidgetConfig();

  Future<bool> biometricsAvailable() => _biometrics.isAvailable();

  Future<bool> authenticateBiometric() => _biometrics.authenticate();

  String normalizeUrl(String raw) => _api.normalizeUrl(raw);

  Future<List<HealthProbeResult>> probeAll(StoredConfig cfg) {
    return Future.wait([
      _api.probeHealth(ConnectionPathKind.tailscale, cfg.tailscaleUrl),
      _api.probeHealth(ConnectionPathKind.wifi, cfg.wifiUrl),
      _api.probeHealth(ConnectionPathKind.hotspot, cfg.hotspotUrl),
    ]);
  }

  Future<({ConnectionPathKind path, String token, ConnectionEndpoints? endpoints})>
  loginWithFailover(StoredConfig cfg, String pin, ConnectionPathKind? preferred) async {
    final candidates = _orderedEndpoints(cfg, preferred);
    if (candidates.isEmpty) {
      throw ApiException('Add a Tailscale, Wi-Fi, or Hotspot URL first (or scan QR).');
    }
    ApiException? lastErr;
    for (final entry in candidates) {
      try {
        final res = await _api.login(entry.url, pin);
        return (
          path: entry.kind,
          token: res.token,
          endpoints: res.endpoints,
        );
      } on ApiException catch (e) {
        if (e.statusCode == 401 || e.statusCode == 429 || e.statusCode == 400) {
          rethrow;
        }
        lastErr = e;
      } catch (e) {
        lastErr = ApiException(e.toString());
      }
    }
    throw lastErr ?? ApiException('Could not reach laptop on any connection path.');
  }

  Future<({ConnectionPathKind path, LaptopSnapshot snapshot})> fetchStatusWithFailover(
    StoredConfig cfg,
    ConnectionPathKind? preferred,
  ) async {
    final candidates = _orderedEndpoints(cfg, preferred);
    if (candidates.isEmpty) {
      throw ApiException('No connection paths configured');
    }
    Object? lastErr;
    for (final entry in candidates) {
      try {
        final snap = await _api.fetchStatus(entry.url, cfg.token);
        return (path: entry.kind, snapshot: snap);
      } on ApiException catch (e) {
        if (e.statusCode == 401) rethrow;
        lastErr = e;
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr is ApiException
        ? lastErr
        : ApiException('Laptop unreachable on Tailscale, Wi-Fi & Hotspot');
  }

  Future<({ConnectionPathKind path, String message, ScheduledAction? pending})>
  sendPowerWithFailover(
    StoredConfig cfg, {
    required ConnectionPathKind? preferred,
    required String action,
    int delaySeconds = 0,
    bool force = false,
  }) async {
    final candidates = _orderedEndpoints(cfg, preferred);
    if (candidates.isEmpty) {
      throw ApiException('No connection paths configured');
    }
    Object? lastErr;
    for (final entry in candidates) {
      try {
        final res = await _api.sendPowerAction(
          entry.url,
          cfg.token,
          action: action,
          delaySeconds: delaySeconds,
          force: force,
        );
        return (path: entry.kind, message: res.message, pending: res.pending);
      } on ApiException catch (e) {
        if (e.statusCode == 401 || e.statusCode == 400) rethrow;
        lastErr = e;
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr is ApiException
        ? lastErr
        : ApiException('Failed to send $action on all paths');
  }

  Future<String> cancelScheduledWithFailover(
    StoredConfig cfg,
    ConnectionPathKind? preferred,
  ) async {
    final candidates = _orderedEndpoints(cfg, preferred);
    Object? lastErr;
    for (final entry in candidates) {
      try {
        return await _api.cancelScheduled(entry.url, cfg.token);
      } on ApiException catch (e) {
        if (e.statusCode == 401) rethrow;
        lastErr = e;
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? ApiException('Failed to cancel scheduled action');
  }

  Future<String> wakeDevice({
    required String mac,
    required String broadcast,
    String relayUrl = '',
    String relayToken = '',
    bool preferRelay = false,
  }) async {
    if (preferRelay && relayUrl.isNotEmpty) {
      return _api.sendRelayWake(
        relayUrl,
        relayToken,
        mac: mac,
        broadcast: broadcast,
      );
    }
    try {
      await _wol.sendDirect(mac: mac, broadcast: broadcast);
      return 'Magic packet sent directly from phone to ${mac.toUpperCase()}';
    } catch (directErr) {
      if (relayUrl.isNotEmpty) {
        return _api.sendRelayWake(
          relayUrl,
          relayToken,
          mac: mac,
          broadcast: broadcast,
        );
      }
      rethrow;
    }
  }

  List<({ConnectionPathKind kind, String url})> _orderedEndpoints(
    StoredConfig cfg,
    ConnectionPathKind? preferred,
  ) {
    final map = {
      ConnectionPathKind.tailscale: _api.normalizeUrl(cfg.tailscaleUrl),
      ConnectionPathKind.wifi: _api.normalizeUrl(cfg.wifiUrl),
      ConnectionPathKind.hotspot: _api.normalizeUrl(cfg.hotspotUrl),
    };
    final order = <ConnectionPathKind>[
      ?preferred,
      for (final k in priorityOrder)
        if (k != preferred) k,
    ];
    return [
      for (final k in order)
        if (map[k]!.isNotEmpty) (kind: k, url: map[k]!),
    ];
  }
}
