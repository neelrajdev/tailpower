import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../data/models/tailpower_models.dart';
import '../../../data/repositories/laptop_repository.dart';

enum AppStage { loading, login, control }

class ControlViewModel extends ChangeNotifier {
  ControlViewModel({required LaptopRepository repository})
    : _repo = repository;

  final LaptopRepository _repo;

  AppStage _stage = AppStage.loading;
  AppStage get stage => _stage;

  StoredConfig _config = const StoredConfig();
  StoredConfig get config => _config;

  bool _biometricsSupported = false;
  bool get biometricsSupported => _biometricsSupported;

  bool _busy = false;
  bool get busy => _busy;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _toastMessage;
  bool _toastIsError = false;
  int _toastSeq = 0;
  String? get toastMessage => _toastMessage;
  bool get toastIsError => _toastIsError;
  int get toastSeq => _toastSeq;

  bool _online = false;
  bool get online => _online;

  LaptopSnapshot? _snapshot;
  LaptopSnapshot? get snapshot => _snapshot;

  ScheduledAction? _pendingAction;
  ScheduledAction? get pendingAction => _pendingAction;

  int _delaySeconds = 0;
  int get delaySeconds => _delaySeconds;

  bool _forceClose = false;
  bool get forceClose => _forceClose;

  ConnectionPathKind _activePath = ConnectionPathKind.tailscale;
  ConnectionPathKind get activePath => _activePath;
  ConnectionPathKind? _manualPath;

  Map<ConnectionPathKind, PathHealth> _pathHealth = {
    ConnectionPathKind.tailscale: const PathHealth(
      kind: ConnectionPathKind.tailscale,
    ),
    ConnectionPathKind.wifi: const PathHealth(kind: ConnectionPathKind.wifi),
    ConnectionPathKind.hotspot: const PathHealth(
      kind: ConnectionPathKind.hotspot,
    ),
  };
  Map<ConnectionPathKind, PathHealth> get pathHealth => _pathHealth;

  Color? _dragTintColor;
  double _dragTintOpacity = 0;
  Alignment _dragTintAlignment = Alignment.center;
  Color? get dragTintColor => _dragTintColor;
  double get dragTintOpacity => _dragTintOpacity;
  Alignment get dragTintAlignment => _dragTintAlignment;

  Timer? _pollTimer;
  Timer? _countdownTimer;
  Timer? _probeTimer;
  bool _disposed = false;

  ThemeMode get flutterThemeMode => switch (_config.themeMode) {
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => ThemeMode.system,
  };

  void setDragTint({
    Color? color,
    double opacity = 0,
    Alignment alignment = Alignment.center,
  }) {
    if (_dragTintColor == color &&
        (_dragTintOpacity - opacity).abs() < 0.02 &&
        _dragTintAlignment == alignment) {
      return;
    }
    _dragTintColor = color;
    _dragTintOpacity = opacity;
    _dragTintAlignment = alignment;
    _safeNotify();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _safeNotify();
  }

  void setDelaySeconds(int seconds) {
    _delaySeconds = seconds.clamp(0, 604800);
    _safeNotify();
  }

  void setForceClose(bool value) {
    _forceClose = value;
    _safeNotify();
  }

  void _emitToast(String message, {bool isError = false}) {
    _toastMessage = message;
    _toastIsError = isError;
    _toastSeq++;
    _safeNotify();
  }

  void consumeToast() {
    _toastMessage = null;
  }

  Future<void> initialize() async {
    _config = await _repo.loadConfig();
    _biometricsSupported = await _repo.biometricsAvailable();
    _syncPathUrlsFromConfig();

    if (!_config.hasAnyEndpoint) {
      _stage = AppStage.login;
      _safeNotify();
      return;
    }

    // Attempt biometric gate if enabled and we already hold a token/saved PIN.
    if (_config.biometricEnabled &&
        _biometricsSupported &&
        (_config.token.isNotEmpty || _config.savedPin.isNotEmpty)) {
      _stage = AppStage.login;
      _safeNotify();
      await probePaths();
      return;
    }

    if (_config.token.isNotEmpty) {
      _stage = AppStage.control;
      _safeNotify();
      await _repo.saveConfig(_config); // Sync widget prefs on boot
      _startLoops();
      return;
    }

    _stage = AppStage.login;
    _safeNotify();
    unawaited(probePaths());
  }

  void _syncPathUrlsFromConfig() {
    _pathHealth = {
      ConnectionPathKind.tailscale: _pathHealth[ConnectionPathKind.tailscale]!
          .copyWith(url: _config.tailscaleUrl),
      ConnectionPathKind.wifi: _pathHealth[ConnectionPathKind.wifi]!.copyWith(
        url: _config.wifiUrl,
      ),
      ConnectionPathKind.hotspot: _pathHealth[ConnectionPathKind.hotspot]!
          .copyWith(url: _config.hotspotUrl),
    };
  }

  Future<void> applyPairingPayload(PairPayload payload) async {
    _config = _config.copyWith(
      deviceName: payload.name.isNotEmpty ? payload.name : _config.deviceName,
      tailscaleUrl: payload.tailscale.isNotEmpty
          ? _repo.normalizeUrl(payload.tailscale)
          : _config.tailscaleUrl,
      wifiUrl: payload.wifi.isNotEmpty
          ? _repo.normalizeUrl(payload.wifi)
          : _config.wifiUrl,
      hotspotUrl: payload.hotspot.isNotEmpty
          ? _repo.normalizeUrl(payload.hotspot)
          : _config.hotspotUrl,
      relayUrl: payload.relay.isNotEmpty
          ? _repo.normalizeUrl(payload.relay)
          : _config.relayUrl,
      wolMac: payload.mac.isNotEmpty ? payload.mac : _config.wolMac,
      wolBroadcast: payload.broadcast.isNotEmpty
          ? payload.broadcast
          : _config.wolBroadcast,
      token: payload.token,
    );
    _syncPathUrlsFromConfig();
    await _repo.saveConfig(_config);
    _errorMessage = null;
    _stage = AppStage.control;
    _emitToast('Paired with ${_config.deviceName}');
    _startLoops();
  }

  Future<void> saveConnectionPaths({
    String? deviceName,
    required String tailscaleUrl,
    required String wifiUrl,
    required String hotspotUrl,
    String? relayUrl,
    String? wolMac,
    String? wolBroadcast,
  }) async {
    _config = _config.copyWith(
      deviceName: deviceName != null && deviceName.trim().isNotEmpty
          ? deviceName.trim()
          : _config.deviceName,
      tailscaleUrl: _repo.normalizeUrl(tailscaleUrl),
      wifiUrl: _repo.normalizeUrl(wifiUrl),
      hotspotUrl: _repo.normalizeUrl(hotspotUrl),
      relayUrl: relayUrl != null ? _repo.normalizeUrl(relayUrl) : _config.relayUrl,
      wolMac: wolMac != null ? wolMac.trim().toUpperCase() : _config.wolMac,
      wolBroadcast: wolBroadcast != null && wolBroadcast.trim().isNotEmpty
          ? wolBroadcast.trim()
          : _config.wolBroadcast,
    );
    _syncPathUrlsFromConfig();
    await _repo.saveConfig(_config);
    await probePaths();
    _emitToast('Saved connection paths');
  }

  Future<bool> loginWithPin(String pin, {bool rememberPin = true}) async {
    if (!_config.hasAnyEndpoint) {
      _errorMessage = 'Add your laptop URL or scan the QR code first.';
      _safeNotify();
      return false;
    }
    if (pin.trim().length < 4) {
      _errorMessage = 'Enter your PIN (4+ characters).';
      _safeNotify();
      return false;
    }
    _busy = true;
    _errorMessage = null;
    _safeNotify();
    try {
      final res = await _repo.loginWithFailover(
        _config,
        pin.trim(),
        _manualPath ?? _activePath,
      );
      _activePath = res.path;
      _config = _config.copyWith(
        token: res.token,
        savedPin: rememberPin ? pin.trim() : '',
        tailscaleUrl: res.endpoints?.tailscale.isNotEmpty == true
            ? res.endpoints!.tailscale
            : _config.tailscaleUrl,
        wifiUrl: res.endpoints?.wifi.isNotEmpty == true
            ? res.endpoints!.wifi
            : _config.wifiUrl,
        hotspotUrl: res.endpoints?.hotspot.isNotEmpty == true
            ? res.endpoints!.hotspot
            : _config.hotspotUrl,
      );
      _syncPathUrlsFromConfig();
      await _repo.saveConfig(_config);
      _stage = AppStage.control;
      _startLoops();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  Future<void> unlockWithBiometrics() async {
    final ok = await _repo.authenticateBiometric();
    if (!ok) {
      _errorMessage = 'Biometric unlock cancelled.';
      _safeNotify();
      return;
    }
    if (_config.token.isNotEmpty) {
      _stage = AppStage.control;
      _safeNotify();
      _startLoops();
      return;
    }
    if (_config.savedPin.isNotEmpty) {
      await loginWithPin(_config.savedPin, rememberPin: true);
    }
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    if (enabled) {
      final ok = await _repo.authenticateBiometric();
      if (!ok) {
        _emitToast('Biometric verification failed', isError: true);
        return;
      }
    }
    _config = _config.copyWith(biometricEnabled: enabled);
    await _repo.saveConfig(_config);
    _emitToast(
      enabled ? 'Biometric unlock enabled' : 'Biometric unlock disabled',
    );
  }

  Future<void> cycleTheme() async {
    final next = switch (_config.themeMode) {
      'dark' => 'light',
      'light' => 'dark',
      _ => 'light',
    };
    _config = _config.copyWith(themeMode: next);
    await _repo.saveConfig(_config);
    _emitToast('Switched to $next theme');
  }

  Future<void> selectPath(ConnectionPathKind kind) async {
    final info = _pathHealth[kind]!;
    if (info.url.isEmpty) {
      _emitToast('Set your laptop ${kind.label} URL in Paths first', isError: true);
      return;
    }
    await probePaths();
    if (_pathHealth[kind]!.up) {
      _manualPath = kind;
      _activePath = kind;
      _emitToast('Using ${kind.label} (${_pathHealth[kind]!.latencyMs}ms)');
      await refreshStatus();
    } else {
      _emitToast('${kind.label} is unreachable right now', isError: true);
    }
  }

  Future<void> probePaths() async {
    final results = await _repo.probeAll(_config);
    var changedConfig = false;
    var nextCfg = _config;

    for (final r in results) {
      final currentUrl = nextCfg.hasAnyEndpoint
          ? switch (r.kind) {
              ConnectionPathKind.tailscale => nextCfg.tailscaleUrl,
              ConnectionPathKind.wifi => nextCfg.wifiUrl,
              ConnectionPathKind.hotspot => nextCfg.hotspotUrl,
            }
          : '';
      _pathHealth[r.kind] = PathHealth(
        kind: r.kind,
        url: currentUrl,
        up: r.up,
        latencyMs: r.latencyMs,
      );
      if (r.up && r.endpoints != null) {
        if (r.endpoints!.tailscale.isNotEmpty && nextCfg.tailscaleUrl.isEmpty) {
          nextCfg = nextCfg.copyWith(tailscaleUrl: r.endpoints!.tailscale);
          changedConfig = true;
        }
        if (r.endpoints!.wifi.isNotEmpty && nextCfg.wifiUrl.isEmpty) {
          nextCfg = nextCfg.copyWith(wifiUrl: r.endpoints!.wifi);
          changedConfig = true;
        }
        if (r.endpoints!.hotspot.isNotEmpty && nextCfg.hotspotUrl.isEmpty) {
          nextCfg = nextCfg.copyWith(hotspotUrl: r.endpoints!.hotspot);
          changedConfig = true;
        }
      }
      if (r.up &&
          r.deviceName != null &&
          r.deviceName!.isNotEmpty &&
          r.deviceName != nextCfg.deviceName) {
        nextCfg = nextCfg.copyWith(deviceName: r.deviceName);
        changedConfig = true;
      }
    }

    if (changedConfig) {
      _config = nextCfg;
      _syncPathUrlsFromConfig();
      await _repo.saveConfig(_config);
    }

    if (_manualPath != null && _pathHealth[_manualPath!]!.up) {
      _activePath = _manualPath!;
    } else {
      final firstUp = LaptopRepository.priorityOrder.firstWhere(
        (k) => _pathHealth[k]!.up,
        orElse: () => _activePath,
      );
      _activePath = firstUp;
    }
    _safeNotify();
  }

  Future<void> refreshStatus() async {
    if (_stage != AppStage.control || _config.token.isEmpty) return;
    try {
      final res = await _repo.fetchStatusWithFailover(
        _config,
        _manualPath ?? _activePath,
      );
      _activePath = res.path;
      _snapshot = res.snapshot;
      _pendingAction = res.snapshot.pendingAction;
      _online = true;

      // Keep discovered LAN/WoL MAC + sibling paths automatically synced.
      var updated = _config;
      var changed = false;
      if (res.snapshot.lan.mac.isNotEmpty &&
          res.snapshot.lan.mac != updated.wolMac) {
        updated = updated.copyWith(
          wolMac: res.snapshot.lan.mac,
          wolBroadcast: res.snapshot.lan.broadcast,
        );
        changed = true;
      }
      if (res.snapshot.endpoints.tailscale.isNotEmpty &&
          res.snapshot.endpoints.tailscale != updated.tailscaleUrl) {
        updated = updated.copyWith(tailscaleUrl: res.snapshot.endpoints.tailscale);
        changed = true;
      }
      if (res.snapshot.endpoints.wifi.isNotEmpty &&
          res.snapshot.endpoints.wifi != updated.wifiUrl) {
        updated = updated.copyWith(wifiUrl: res.snapshot.endpoints.wifi);
        changed = true;
      }
      if (res.snapshot.endpoints.hotspot.isNotEmpty &&
          res.snapshot.endpoints.hotspot != updated.hotspotUrl) {
        updated = updated.copyWith(hotspotUrl: res.snapshot.endpoints.hotspot);
        changed = true;
      }
      if (res.snapshot.relayUrl.isNotEmpty &&
          res.snapshot.relayUrl != updated.relayUrl) {
        updated = updated.copyWith(relayUrl: res.snapshot.relayUrl);
        changed = true;
      }
      if (changed) {
        _config = updated;
        _syncPathUrlsFromConfig();
        await _repo.saveConfig(_config);
      }
    } catch (e) {
      if (e.toString().contains('Session expired')) {
        await signOut(message: 'Session expired — enter PIN again');
        return;
      }
      _online = false;
    }
    _safeNotify();
  }

  Future<void> triggerPowerAction(String action) async {
    try {
      final res = await _repo.sendPowerWithFailover(
        _config,
        preferred: _manualPath ?? _activePath,
        action: action,
        delaySeconds: action == 'sleep' ? _delaySeconds : _delaySeconds,
        force: (action == 'shutdown' || action == 'restart') && _forceClose,
      );
      _activePath = res.path;
      _pendingAction = res.pending;
      _emitToast('${res.message} · ${res.path.label}');
      if (_delaySeconds > 0 || action == 'lock' || (_snapshot?.dryRun ?? false)) {
        unawaited(refreshStatus());
      }
    } catch (e) {
      _emitToast(e.toString(), isError: true);
    }
  }

  Future<void> cancelScheduled() async {
    try {
      final msg = await _repo.cancelScheduledWithFailover(
        _config,
        _manualPath ?? _activePath,
      );
      _pendingAction = null;
      _emitToast(msg);
      unawaited(refreshStatus());
    } catch (e) {
      _emitToast(e.toString(), isError: true);
    }
  }

  Future<void> wakeLaptop({bool preferRelay = false}) async {
    final mac = _config.wolMac.isNotEmpty
        ? _config.wolMac
        : (_snapshot?.lan.mac ?? '');
    if (mac.isEmpty) {
      _emitToast('Set your laptop MAC address in Wake-on-LAN first', isError: true);
      return;
    }
    final bcast = _config.wolBroadcast.isNotEmpty
        ? _config.wolBroadcast
        : (_snapshot?.lan.broadcast ?? '255.255.255.255');
    try {
      final msg = await _repo.wakeDevice(
        mac: mac,
        broadcast: bcast,
        relayUrl: _config.relayUrl,
        relayToken: _config.token,
        preferRelay: preferRelay,
      );
      _emitToast(msg);
    } catch (e) {
      _emitToast(e.toString(), isError: true);
    }
  }

  Future<void> wakeCustomTarget(WolTarget target, {bool preferRelay = false}) async {
    try {
      final msg = await _repo.wakeDevice(
        mac: target.mac,
        broadcast: target.broadcast,
        relayUrl: _config.relayUrl,
        relayToken: _config.token,
        preferRelay: preferRelay,
      );
      _emitToast(msg);
    } catch (e) {
      _emitToast(e.toString(), isError: true);
    }
  }

  Future<void> addLocalWolDevice({
    required String name,
    required String mac,
    required String broadcast,
  }) async {
    final next = [
      ..._config.localWolDevices,
      WolTarget(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.trim(),
        mac: mac.trim().toUpperCase(),
        broadcast: broadcast.trim().isEmpty ? '255.255.255.255' : broadcast.trim(),
      ),
    ];
    _config = _config.copyWith(localWolDevices: next);
    await _repo.saveConfig(_config);
    _emitToast('Saved $name for direct phone WoL');
  }

  Future<void> removeLocalWolDevice(String id) async {
    final next = _config.localWolDevices.where((d) => d.id != id).toList();
    _config = _config.copyWith(localWolDevices: next);
    await _repo.saveConfig(_config);
    _safeNotify();
  }

  Future<void> signOut({String? message}) async {
    _stopLoops();
    _online = false;
    _pendingAction = null;
    _config = _config.copyWith(token: '');
    await _repo.saveConfig(_config);
    await _repo.clearWidgetAuth();
    _stage = AppStage.login;
    if (message != null) _errorMessage = message;
    _safeNotify();
  }

  void _startLoops() {
    _stopLoops();
    unawaited(probePaths());
    unawaited(refreshStatus());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => unawaited(refreshStatus()),
    );
    _probeTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(probePaths()),
    );
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_pendingAction != null) _safeNotify();
    });
  }

  void _stopLoops() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _probeTimer?.cancel();
    _probeTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  void pausePolling() => _stopLoops();
  void resumePolling() {
    if (_stage == AppStage.control) _startLoops();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopLoops();
    super.dispose();
  }
}
