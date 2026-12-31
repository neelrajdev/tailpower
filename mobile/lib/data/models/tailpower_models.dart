import 'dart:convert';

enum ConnectionPathKind { tailscale, wifi, hotspot }

extension ConnectionPathKindExt on ConnectionPathKind {
  String get label => switch (this) {
    ConnectionPathKind.tailscale => 'Tailscale',
    ConnectionPathKind.wifi => 'Wi-Fi',
    ConnectionPathKind.hotspot => 'Hotspot',
  };

  String get key => switch (this) {
    ConnectionPathKind.tailscale => 'tailscale',
    ConnectionPathKind.wifi => 'wifi',
    ConnectionPathKind.hotspot => 'hotspot',
  };
}

class PathHealth {
  const PathHealth({
    required this.kind,
    this.url = '',
    this.up = false,
    this.latencyMs,
  });

  final ConnectionPathKind kind;
  final String url;
  final bool up;
  final int? latencyMs;

  PathHealth copyWith({
    String? url,
    bool? up,
    int? latencyMs,
    bool clearLatency = false,
  }) {
    return PathHealth(
      kind: kind,
      url: url ?? this.url,
      up: up ?? this.up,
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
    );
  }
}

class ConnectionEndpoints {
  const ConnectionEndpoints({
    this.tailscale = '',
    this.wifi = '',
    this.hotspot = '',
    this.hostname = '',
  });

  final String tailscale;
  final String wifi;
  final String hotspot;
  final String hostname;

  factory ConnectionEndpoints.fromJson(Map<String, dynamic> json) {
    return ConnectionEndpoints(
      tailscale: (json['tailscale'] as String?)?.trim() ?? '',
      wifi: (json['wifi'] as String?)?.trim() ?? '',
      hotspot: (json['hotspot'] as String?)?.trim() ?? '',
      hostname: (json['hostname'] as String?)?.trim() ?? '',
    );
  }

  String forKind(ConnectionPathKind kind) => switch (kind) {
    ConnectionPathKind.tailscale => tailscale,
    ConnectionPathKind.wifi => wifi,
    ConnectionPathKind.hotspot => hotspot,
  };
}

class BatteryInfo {
  const BatteryInfo({
    required this.present,
    required this.percent,
    required this.charging,
    required this.onAc,
    required this.status,
  });

  final bool present;
  final int percent;
  final bool charging;
  final bool onAc;
  final String status;

  factory BatteryInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const BatteryInfo(
        present: false,
        percent: -1,
        charging: false,
        onAc: true,
        status: 'Unknown',
      );
    }
    return BatteryInfo(
      present: json['present'] as bool? ?? false,
      percent: (json['percent'] as num?)?.toInt() ?? -1,
      charging: json['charging'] as bool? ?? false,
      onAc: json['on_ac'] as bool? ?? false,
      status: json['status'] as String? ?? 'Unknown',
    );
  }
}

class MemoryInfo {
  const MemoryInfo({
    required this.totalMb,
    required this.usedMb,
    required this.percent,
  });

  final int totalMb;
  final int usedMb;
  final double percent;

  factory MemoryInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const MemoryInfo(totalMb: 0, usedMb: 0, percent: 0);
    }
    return MemoryInfo(
      totalMb: (json['total_mb'] as num?)?.toInt() ?? 0,
      usedMb: (json['used_mb'] as num?)?.toInt() ?? 0,
      percent: (json['percent'] as num?)?.toDouble() ?? 0,
    );
  }
}

class ScheduledAction {
  const ScheduledAction({
    required this.action,
    required this.force,
    required this.executeAt,
    required this.remainingSeconds,
  });

  final String action;
  final bool force;
  final DateTime executeAt;
  final int remainingSeconds;

  factory ScheduledAction.fromJson(Map<String, dynamic> json) {
    return ScheduledAction(
      action: json['action'] as String? ?? 'shutdown',
      force: json['force'] as bool? ?? false,
      executeAt: DateTime.tryParse(json['execute_at'] as String? ?? '') ??
          DateTime.now(),
      remainingSeconds: (json['remaining_seconds'] as num?)?.toInt() ?? 0,
    );
  }
}

class LanInfo {
  const LanInfo({
    this.interfaceName = '',
    this.ip = '',
    this.mac = '',
    this.broadcast = '255.255.255.255',
  });

  final String interfaceName;
  final String ip;
  final String mac;
  final String broadcast;

  factory LanInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const LanInfo();
    return LanInfo(
      interfaceName: json['interface_name'] as String? ?? '',
      ip: json['ip'] as String? ?? '',
      mac: json['mac'] as String? ?? '',
      broadcast: (json['broadcast'] as String?)?.isNotEmpty == true
          ? json['broadcast'] as String
          : '255.255.255.255',
    );
  }
}

class LaptopSnapshot {
  const LaptopSnapshot({
    required this.deviceName,
    required this.mode,
    required this.os,
    required this.activeUser,
    required this.uptimeSeconds,
    required this.cpuPercent,
    required this.memory,
    required this.battery,
    required this.lan,
    required this.endpoints,
    required this.dryRun,
    this.pendingAction,
    this.lastMessage = '',
    this.relayUrl = '',
  });

  final String deviceName;
  final String mode;
  final String os;
  final String activeUser;
  final int uptimeSeconds;
  final double cpuPercent;
  final MemoryInfo memory;
  final BatteryInfo battery;
  final LanInfo lan;
  final ConnectionEndpoints endpoints;
  final bool dryRun;
  final ScheduledAction? pendingAction;
  final String lastMessage;
  final String relayUrl;

  factory LaptopSnapshot.fromJson(Map<String, dynamic> json) {
    final pendingRaw = json['pending_action'];
    return LaptopSnapshot(
      deviceName: json['device_name'] as String? ?? 'My Laptop',
      mode: json['mode'] as String? ?? 'laptop',
      os: json['os'] as String? ?? 'windows',
      activeUser: json['active_user'] as String? ?? '',
      uptimeSeconds: (json['uptime_seconds'] as num?)?.toInt() ?? 0,
      cpuPercent: (json['cpu_percent'] as num?)?.toDouble() ?? 0,
      memory: MemoryInfo.fromJson(json['memory'] as Map<String, dynamic>?),
      battery: BatteryInfo.fromJson(json['battery'] as Map<String, dynamic>?),
      lan: LanInfo.fromJson(json['lan'] as Map<String, dynamic>?),
      endpoints: json['endpoints'] is Map<String, dynamic>
          ? ConnectionEndpoints.fromJson(
              json['endpoints'] as Map<String, dynamic>,
            )
          : const ConnectionEndpoints(),
      dryRun: json['dry_run'] as bool? ?? false,
      pendingAction: pendingRaw is Map<String, dynamic>
          ? ScheduledAction.fromJson(pendingRaw)
          : null,
      lastMessage: json['last_message'] as String? ?? '',
      relayUrl: json['relay_url'] as String? ?? '',
    );
  }
}

class WolTarget {
  const WolTarget({
    required this.id,
    required this.name,
    required this.mac,
    required this.broadcast,
    this.port = 9,
    this.hostUrl = '',
    this.online = false,
  });

  final String id;
  final String name;
  final String mac;
  final String broadcast;
  final int port;
  final String hostUrl;
  final bool online;

  factory WolTarget.fromJson(Map<String, dynamic> json) {
    return WolTarget(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Device',
      mac: json['mac'] as String? ?? '',
      broadcast: (json['broadcast'] as String?)?.isNotEmpty == true
          ? json['broadcast'] as String
          : '255.255.255.255',
      port: (json['port'] as num?)?.toInt() ?? 9,
      hostUrl: json['host_url'] as String? ?? '',
      online: json['online'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mac': mac,
    'broadcast': broadcast,
    'port': port,
    'host_url': hostUrl,
  };
}

class PairPayload {
  const PairPayload({
    required this.name,
    required this.token,
    this.tailscale = '',
    this.wifi = '',
    this.hotspot = '',
    this.relay = '',
    this.mac = '',
    this.broadcast = '255.255.255.255',
  });

  final String name;
  final String token;
  final String tailscale;
  final String wifi;
  final String hotspot;
  final String relay;
  final String mac;
  final String broadcast;

  /// Parses either a `tailpower://pair?d=<base64url>` URI or raw JSON string.
  static PairPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      String jsonText;
      if (trimmed.startsWith('tailpower://')) {
        final uri = Uri.parse(trimmed);
        final data = uri.queryParameters['d'];
        if (data == null || data.isEmpty) return null;
        final normalized = base64Url.normalize(data);
        jsonText = utf8.decode(base64Url.decode(normalized));
      } else {
        jsonText = trimmed;
      }
      final map = jsonDecode(jsonText) as Map<String, dynamic>;
      final token = (map['k'] as String?)?.trim() ?? '';
      if (token.isEmpty) return null;
      return PairPayload(
        name: (map['n'] as String?)?.trim() ?? 'My Laptop',
        tailscale: (map['t'] as String?)?.trim() ?? '',
        wifi: (map['w'] as String?)?.trim() ?? '',
        hotspot: (map['h'] as String?)?.trim() ?? '',
        relay: (map['r'] as String?)?.trim() ?? '',
        mac: (map['m'] as String?)?.trim() ?? '',
        broadcast: (map['b'] as String?)?.trim().isNotEmpty == true
            ? (map['b'] as String).trim()
            : '255.255.255.255',
        token: token,
      );
    } catch (_) {
      return null;
    }
  }
}

class StoredConfig {
  const StoredConfig({
    this.deviceName = 'My Laptop',
    this.tailscaleUrl = '',
    this.wifiUrl = '',
    this.hotspotUrl = '',
    this.relayUrl = '',
    this.token = '',
    this.savedPin = '',
    this.biometricEnabled = false,
    this.wolMac = '',
    this.wolBroadcast = '255.255.255.255',
    this.themeMode = 'system',
    this.localWolDevices = const [],
  });

  final String deviceName;
  final String tailscaleUrl;
  final String wifiUrl;
  final String hotspotUrl;
  final String relayUrl;
  final String token;
  final String savedPin;
  final bool biometricEnabled;
  final String wolMac;
  final String wolBroadcast;
  final String themeMode;
  final List<WolTarget> localWolDevices;

  bool get hasAnyEndpoint =>
      tailscaleUrl.isNotEmpty || wifiUrl.isNotEmpty || hotspotUrl.isNotEmpty;

  StoredConfig copyWith({
    String? deviceName,
    String? tailscaleUrl,
    String? wifiUrl,
    String? hotspotUrl,
    String? relayUrl,
    String? token,
    String? savedPin,
    bool? biometricEnabled,
    String? wolMac,
    String? wolBroadcast,
    String? themeMode,
    List<WolTarget>? localWolDevices,
  }) {
    return StoredConfig(
      deviceName: deviceName ?? this.deviceName,
      tailscaleUrl: tailscaleUrl ?? this.tailscaleUrl,
      wifiUrl: wifiUrl ?? this.wifiUrl,
      hotspotUrl: hotspotUrl ?? this.hotspotUrl,
      relayUrl: relayUrl ?? this.relayUrl,
      token: token ?? this.token,
      savedPin: savedPin ?? this.savedPin,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      wolMac: wolMac ?? this.wolMac,
      wolBroadcast: wolBroadcast ?? this.wolBroadcast,
      themeMode: themeMode ?? this.themeMode,
      localWolDevices: localWolDevices ?? this.localWolDevices,
    );
  }
}
