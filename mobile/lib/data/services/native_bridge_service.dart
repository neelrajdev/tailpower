import 'dart:io';

import 'package:flutter/services.dart';

import '../models/tailpower_models.dart';

/// Syncs connection paths and auth token to native Android Home Screen Widget & Quick Settings Tiles.
class NativeBridgeService {
  static const _channel = MethodChannel('tailpower/native');

  Future<void> syncWidgetConfig(StoredConfig cfg) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('syncConfig', {
        'deviceName': cfg.deviceName,
        'tailscaleUrl': cfg.tailscaleUrl,
        'wifiUrl': cfg.wifiUrl,
        'hotspotUrl': cfg.hotspotUrl,
        'token': cfg.token,
      });
    } on MissingPluginException {
      // Safe no-op in widget tests or non-Android hosts.
    } on PlatformException {
      // Ignore bridge sync errors without blocking UI.
    }
  }

  Future<void> clearWidgetConfig() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('clearConfig');
    } catch (_) {}
  }
}
