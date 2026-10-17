import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../devices/models/chamber_slave_data.dart';

/// Parser aman untuk payload MQTT Germination Chamber.
/// Mengonversi payload raw JSON ke GerminationChamberRoot tanpa risiko aplikasi crash.
class MqttPayloadParser {
  MqttPayloadParser._();

  /// Memvalidasi dan mem-parse raw JSON string menjadi GerminationChamberRoot.
  /// Jika format tidak valid atau rusak, mengembalikan `null` dan mencatat debug log.
  static GerminationChamberRoot? parse(
    String rawPayload, {
    Map<String, String>? displayNames,
    Map<String, bool>? onlineStatuses,
  }) {
    final trimmed = rawPayload.trim();
    if (trimmed.isEmpty) {
      debugPrint('[MqttPayloadParser] Payload kosong.');
      return null;
    }

    try {
      final dynamic decoded = jsonDecode(trimmed);
      if (decoded is! Map<String, dynamic>) {
        debugPrint('[MqttPayloadParser] Payload root bukan objek JSON Map.');
        return null;
      }

      if (!decoded.containsKey('GerminationChamber')) {
        debugPrint('[MqttPayloadParser] Missing key "GerminationChamber".');
        return null;
      }

      final dynamic chamberNode = decoded['GerminationChamber'];
      if (chamberNode is! Map<String, dynamic>) {
        debugPrint('[MqttPayloadParser] Node "GerminationChamber" bukan Map.');
        return null;
      }

      final slavesMap = <String, ChamberSlaveData>{};
      for (final entry in chamberNode.entries) {
        final slaveKey = entry.key;
        final slaveValue = entry.value;

        if (slaveValue is! Map<String, dynamic>) {
          debugPrint('[MqttPayloadParser] Lewati slave "$slaveKey": nilai bukan Map.');
          continue;
        }

        try {
          slavesMap[slaveKey] = ChamberSlaveData.fromEntry(
            slaveKey,
            slaveValue,
            displayName: displayNames?[slaveKey],
            isOnline: onlineStatuses?[slaveKey] ?? true,
          );
        } catch (e, stack) {
          debugPrint('[MqttPayloadParser] Gagal mem-parse slave "$slaveKey": $e\n$stack');
        }
      }

      if (slavesMap.isEmpty) {
        debugPrint('[MqttPayloadParser] Tidak ada slave valid yang ditemukan.');
        return null;
      }

      return GerminationChamberRoot(slaves: slavesMap);
    } catch (e, stack) {
      debugPrint('[MqttPayloadParser] Gagal mendecode JSON: $e\n$stack');
      return null;
    }
  }

  /// Memeriksa apakah string payload merupakan JSON valid dengan key GerminationChamber
  static bool isValid(String rawPayload) {
    return parse(rawPayload) != null;
  }
}
