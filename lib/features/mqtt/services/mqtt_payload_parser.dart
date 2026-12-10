import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../devices/models/chamber_slave_data.dart';
import '../../devices/services/device_controller.dart';

/// Parser aman untuk payload MQTT Germination Chamber.
/// Mendukung 2 format payload:
/// 1. Nested JSON: {"GerminationChamber": {"slave1": {"sensor": {...}, "aktuator": {...}}}}
/// 2. Flat JSON (R6.16): {"suhu1": 25.4, "suhu2": 25.8, "suhu_avg": 25.6, "kelembaban1": 82.1, ...}
class MqttPayloadParser {
  MqttPayloadParser._();

  /// Tanda tangan kunci sensor numerik telemetri flat JSON
  static const _flatSensorSignatureKeys = {
    'suhu1',
    'suhu2',
    'suhu_avg',
    'kelembaban1',
    'kelembaban2',
    'kelembaban_avg',
    'water_level',
    'clear',
    'nir',
    'F1_415nm',
    'F2_445nm',
    'F3_480nm',
    'F4_515nm',
    'F5_555nm',
    'F6_590nm',
    'F7_630nm',
    'F8_680nm',
  };

  /// Memeriksa apakah map memiliki tanda tangan telemetri flat yang valid
  static bool _isFlatTelemetry(Map<String, dynamic> map) {
    for (final key in _flatSensorSignatureKeys) {
      if (map.containsKey(key) && map[key] is num) {
        return true;
      }
    }
    return false;
  }

  /// Memvalidasi dan mem-parse raw JSON string menjadi [GerminationChamberRoot].
  /// Jika format tidak valid atau rusak, mengembalikan `null` dan mencatat debug log.
  static GerminationChamberRoot? parse(
    String rawPayload, {
    Map<String, String>? displayNames,
    Map<String, bool>? onlineStatuses,
    Map<String, ChamberSlaveData>? existingSlaves,
    String defaultSlaveKey = 'slave1',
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

      // Format 0: Telemetry Schema v2 (Firmware Prototype Hardware v2)
      if (decoded['schema_version'] == 2 && decoded['sensor'] is Map<String, dynamic>) {
        final rawSlaveKey = (decoded['slaveKey'] as String?)?.trim();
        final targetKey =
            (rawSlaveKey != null && rawSlaveKey.isNotEmpty) ? rawSlaveKey : defaultSlaveKey;
        final slaveData = ChamberSlaveData.fromSchemaV2(
          targetKey,
          decoded,
          displayName: displayNames?[targetKey],
          isOnline: onlineStatuses?[targetKey] ?? true,
        );
        return GerminationChamberRoot(slaves: {targetKey: slaveData});
      }

      // Format 1: Nested JSON dengan key "GerminationChamber"
      if (decoded.containsKey('GerminationChamber')) {
        return _parseNestedFormat(
          decoded,
          displayNames: displayNames,
          onlineStatuses: onlineStatuses,
        );
      }

      // Format 2: Flat JSON dari firmware referensi R6.16 (auto map ke target slave, default: slave1)
      if (_isFlatTelemetry(decoded)) {
        return _parseFlatFormat(
          decoded,
          displayNames: displayNames,
          onlineStatuses: onlineStatuses,
          existingSlaves: existingSlaves,
          targetSlaveKey: defaultSlaveKey,
        );
      }

      debugPrint(
        '[MqttPayloadParser] Payload tidak mengandung key "GerminationChamber" '
        'dan tidak memiliki tanda tangan telemetri flat sensor yang valid.',
      );
      return null;
    } catch (e, stack) {
      debugPrint('[MqttPayloadParser] Gagal mendecode JSON: $e\n$stack');
      return null;
    }
  }

  /// Parse format nested {"GerminationChamber": {...}}
  static GerminationChamberRoot? _parseNestedFormat(
    Map<String, dynamic> decoded, {
    Map<String, String>? displayNames,
    Map<String, bool>? onlineStatuses,
  }) {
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
  }

  /// Parse format flat JSON (firmware R6.16) dengan pemetaan ke [targetSlaveKey]
  static GerminationChamberRoot? _parseFlatFormat(
    Map<String, dynamic> decoded, {
    Map<String, String>? displayNames,
    Map<String, bool>? onlineStatuses,
    Map<String, ChamberSlaveData>? existingSlaves,
    String targetSlaveKey = 'slave1',
  }) {
    ChamberSlaveData? existing;
    if (existingSlaves != null) {
      existing = existingSlaves[targetSlaveKey];
    } else {
      try {
        final ctrlSlave = DeviceController.instance.rootData.slaves[targetSlaveKey];
        if (ctrlSlave != null && ctrlSlave.hasSensorData) {
          existing = ctrlSlave;
        }
      } catch (_) {
        existing = null;
      }
    }

    try {
      final slaveData = ChamberSlaveData.fromFlatEntry(
        targetSlaveKey,
        decoded,
        displayName: displayNames?[targetSlaveKey],
        isOnline: onlineStatuses?[targetSlaveKey] ?? true,
        existing: existing,
      );

      return GerminationChamberRoot(
        slaves: {targetSlaveKey: slaveData},
      );
    } catch (e, stack) {
      debugPrint(
        '[MqttPayloadParser] Gagal mem-parse flat format untuk slave "$targetSlaveKey": $e\n$stack',
      );
      return null;
    }
  }

  /// Memeriksa apakah string payload merupakan JSON valid (baik format nested maupun flat telemetry)
  static bool isValid(String rawPayload) {
    return parse(rawPayload) != null;
  }
}
