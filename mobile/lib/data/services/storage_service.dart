import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/tailpower_models.dart';

class StorageService {
  StorageService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _kDeviceName = 'tp_device_name';
  static const _kTailscale = 'tp_tailscale_url';
  static const _kWifi = 'tp_wifi_url';
  static const _kHotspot = 'tp_hotspot_url';
  static const _kRelay = 'tp_relay_url';
  static const _kToken = 'tp_token';
  static const _kPin = 'tp_saved_pin';
  static const _kBio = 'tp_biometric_enabled';
  static const _kWolMac = 'tp_wol_mac';
  static const _kWolBcast = 'tp_wol_bcast';
  static const _kTheme = 'tp_theme_mode';
  static const _kWolDevices = 'tp_wol_devices';

  Future<StoredConfig> load() async {
    final all = await _storage.readAll();
    List<WolTarget> devices = const [];
    final rawDevices = all[_kWolDevices];
    if (rawDevices != null && rawDevices.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawDevices) as List<dynamic>;
        devices = decoded
            .whereType<Map<String, dynamic>>()
            .map(WolTarget.fromJson)
            .toList();
      } catch (_) {}
    }

    return StoredConfig(
      deviceName: all[_kDeviceName] ?? 'My Laptop',
      tailscaleUrl: all[_kTailscale] ?? '',
      wifiUrl: all[_kWifi] ?? '',
      hotspotUrl: all[_kHotspot] ?? '',
      relayUrl: all[_kRelay] ?? '',
      token: all[_kToken] ?? '',
      savedPin: all[_kPin] ?? '',
      biometricEnabled: all[_kBio] == 'true',
      wolMac: all[_kWolMac] ?? '',
      wolBroadcast: all[_kWolBcast] ?? '255.255.255.255',
      themeMode: all[_kTheme] ?? 'system',
      localWolDevices: devices,
    );
  }

  Future<void> save(StoredConfig cfg) async {
    await Future.wait([
      _storage.write(key: _kDeviceName, value: cfg.deviceName),
      _storage.write(key: _kTailscale, value: cfg.tailscaleUrl),
      _storage.write(key: _kWifi, value: cfg.wifiUrl),
      _storage.write(key: _kHotspot, value: cfg.hotspotUrl),
      _storage.write(key: _kRelay, value: cfg.relayUrl),
      _storage.write(key: _kToken, value: cfg.token),
      _storage.write(key: _kPin, value: cfg.savedPin),
      _storage.write(key: _kBio, value: cfg.biometricEnabled ? 'true' : 'false'),
      _storage.write(key: _kWolMac, value: cfg.wolMac),
      _storage.write(key: _kWolBcast, value: cfg.wolBroadcast),
      _storage.write(key: _kTheme, value: cfg.themeMode),
      _storage.write(
        key: _kWolDevices,
        value: jsonEncode(cfg.localWolDevices.map((e) => e.toJson()).toList()),
      ),
    ]);
  }
}
