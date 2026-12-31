import 'dart:io';

/// Sends IEEE 802 Wake-on-LAN magic packets directly from the phone over Wi-Fi UDP.
class WolService {
  const WolService();

  static List<int> parseMac(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[:\-.]'), '');
    if (cleaned.length != 12 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(cleaned)) {
      throw const FormatException('Enter a valid 6-byte MAC (e.g. AA:BB:CC:DD:EE:FF)');
    }
    return [
      for (var i = 0; i < 12; i += 2)
        int.parse(cleaned.substring(i, i + 2), radix: 16),
    ];
  }

  static List<int> buildMagicPacket(String macStr) {
    final mac = parseMac(macStr);
    final packet = List<int>.filled(102, 0);
    for (var i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (var r = 0; r < 16; r++) {
      final offset = 6 + r * 6;
      for (var b = 0; b < 6; b++) {
        packet[offset + b] = mac[b];
      }
    }
    return packet;
  }

  /// Sends 3 UDP magic packets to directed subnet broadcast + 255.255.255.255.
  Future<void> sendDirect({
    required String mac,
    String broadcast = '255.255.255.255',
    int port = 9,
  }) async {
    final packet = buildMagicPacket(mac);
    final targets = <String>{
      broadcast.trim().isEmpty ? '255.255.255.255' : broadcast.trim(),
      '255.255.255.255',
    };

    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      var sentCount = 0;
      for (final target in targets) {
        final addr = InternetAddress.tryParse(target);
        if (addr == null) continue;
        for (var i = 0; i < 3; i++) {
          final bytesSent = socket.send(packet, addr, port);
          if (bytesSent > 0) sentCount++;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
      if (sentCount == 0) {
        throw const SocketException('Could not send Wake-on-LAN packet');
      }
    } finally {
      socket.close();
    }
  }
}
