import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tailpower_app/data/models/tailpower_models.dart';
import 'package:tailpower_app/data/services/wol_service.dart';

void main() {
  test('WolService parses MAC and builds exact 102-byte magic packet', () {
    final packet = WolService.buildMagicPacket('AA:BB:CC:DD:EE:FF');
    expect(packet.length, 102);
    expect(packet.sublist(0, 6), [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]);
    for (var i = 0; i < 16; i++) {
      expect(
        packet.sublist(6 + i * 6, 6 + (i + 1) * 6),
        [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF],
      );
    }
  });

  test('WolService rejects invalid MAC', () {
    expect(() => WolService.parseMac('ZZ:11:22'), throwsFormatException);
  });

  test('PairPayload parses tailpower://pair deep link URI', () {
    final raw = jsonEncode({
      'v': 2,
      'n': 'Work Laptop',
      't': 'http://100.88.1.2:9473',
      'w': 'http://192.168.1.40:9473',
      'h': 'http://172.20.10.3:9473',
      'm': 'AA:BB:CC:DD:EE:FF',
      'b': '192.168.1.255',
      'k': 'tok.sig',
    });
    final uri = 'tailpower://pair?d=${base64Url.encode(utf8.encode(raw))}';
    final parsed = PairPayload.tryParse(uri);
    expect(parsed, isNotNull);
    expect(parsed!.name, 'Work Laptop');
    expect(parsed.tailscale, 'http://100.88.1.2:9473');
    expect(parsed.wifi, 'http://192.168.1.40:9473');
    expect(parsed.hotspot, 'http://172.20.10.3:9473');
    expect(parsed.token, 'tok.sig');
    expect(parsed.mac, 'AA:BB:CC:DD:EE:FF');
  });
}
