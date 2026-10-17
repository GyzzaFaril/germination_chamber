import 'package:flutter/material.dart';
import '../../devices/services/device_controller.dart';
import '../services/notification_controller.dart';

/// Tingkat keparahan event alarm
enum AlarmLevel {
  critical,
  warning,
  info;

  Color get color {
    switch (this) {
      case AlarmLevel.critical:
        return const Color(0xFFDC2626);
      case AlarmLevel.warning:
        return const Color(0xFFF59E0B);
      case AlarmLevel.info:
        return const Color(0xFF3B82F6);
    }
  }

  Color get backgroundColor {
    switch (this) {
      case AlarmLevel.critical:
        return const Color(0xFFFEF2F2);
      case AlarmLevel.warning:
        return const Color(0xFFFFFBEB);
      case AlarmLevel.info:
        return const Color(0xFFEFF6FF);
    }
  }

  String get label {
    switch (this) {
      case AlarmLevel.critical:
        return 'CRITICAL';
      case AlarmLevel.warning:
        return 'WARNING';
      case AlarmLevel.info:
        return 'INFO';
    }
  }
}

/// Model data event alarm & notifikasi
class AlarmEvent {
  final String id;
  final AlarmLevel level;
  final String title;
  final String description;
  final String time;
  final String slaveKey;
  final bool isRead;

  const AlarmEvent({
    required this.id,
    required this.level,
    required this.title,
    required this.description,
    required this.time,
    this.slaveKey = 'slave1',
    this.isRead = false,
  });

  /// Kompatibilitas alias jika ada pemanggil lama
  String get deviceId => slaveKey;

  /// Nama ringkas chamber/slave untuk tampilan notifikasi
  String get deviceName {
    final slave = DeviceController.instance.getSlave(slaveKey);
    if (slave != null) return slave.displayName;
    switch (slaveKey) {
      case 'slave2':
        return 'Chamber 2';
      case 'slave3':
        return 'Chamber 3';
      case 'slave1':
      default:
        return 'Chamber 1';
    }
  }

  AlarmEvent copyWith({
    String? id,
    AlarmLevel? level,
    String? title,
    String? description,
    String? time,
    String? slaveKey,
    bool? isRead,
  }) {
    return AlarmEvent(
      id: id ?? this.id,
      level: level ?? this.level,
      title: title ?? this.title,
      description: description ?? this.description,
      time: time ?? this.time,
      slaveKey: slaveKey ?? this.slaveKey,
      isRead: isRead ?? this.isRead,
    );
  }

  /// Mock data awal sesuai desain (7 events: 2 warnings, 1 critical, 4 info)
  static const List<AlarmEvent> initialEvents = [
    AlarmEvent(
      id: 'alarm_1',
      level: AlarmLevel.critical,
      title: 'Suhu terlalu tinggi',
      description: 'Temperature exceeded upper limit',
      time: '10:15',
      slaveKey: 'slave1',
      isRead: false,
    ),
    AlarmEvent(
      id: 'alarm_2',
      level: AlarmLevel.warning,
      title: 'Water level rendah',
      description: 'Water level is below safe threshold',
      time: '11:23',
      slaveKey: 'slave1',
      isRead: false,
    ),
    AlarmEvent(
      id: 'alarm_3',
      level: AlarmLevel.warning,
      title: 'Kelembapan terlalu rendah',
      description: 'RH is below configured setpoint',
      time: '09:20',
      slaveKey: 'slave1',
      isRead: false,
    ),
    AlarmEvent(
      id: 'alarm_4',
      level: AlarmLevel.info,
      title: 'Selisih sensor normal',
      description: 'Sensor difference returned to normal',
      time: '08:45',
      slaveKey: 'slave1',
      isRead: true,
    ),
    AlarmEvent(
      id: 'alarm_5',
      level: AlarmLevel.info,
      title: 'Mist Maker OFF',
      description: 'Humidity reached target',
      time: '08:10',
      slaveKey: 'slave1',
      isRead: true,
    ),
    AlarmEvent(
      id: 'alarm_6',
      level: AlarmLevel.info,
      title: 'Blower ON',
      description: 'Air circulation routine started',
      time: '07:30',
      slaveKey: 'slave1',
      isRead: true,
    ),
    AlarmEvent(
      id: 'alarm_7',
      level: AlarmLevel.info,
      title: 'System reboot completed',
      description: 'All sensor nodes reconnected',
      time: '06:00',
      slaveKey: 'slave1',
      isRead: true,
    ),
  ];

  /// Mock data event spesifik per slaveKey
  static const Map<String, List<AlarmEvent>> slaveEvents = {
    'slave1': initialEvents,
    'slave2': [
      AlarmEvent(
        id: 'alarm_b_1',
        level: AlarmLevel.warning,
        title: 'Ventilasi Chamber 2 aktif',
        description: 'Exhaust fan speed high',
        time: '12:00',
        slaveKey: 'slave2',
        isRead: false,
      ),
      AlarmEvent(
        id: 'alarm_b_2',
        level: AlarmLevel.info,
        title: 'Chamber 2 stabil',
        description: 'Conditions optimal for germination',
        time: '11:00',
        slaveKey: 'slave2',
        isRead: true,
      ),
    ],
    'slave3': [
      AlarmEvent(
        id: 'alarm_c_1',
        level: AlarmLevel.critical,
        title: 'Chamber 3 Offline',
        description: 'Connection lost with slave3',
        time: '10 minutes ago',
        slaveKey: 'slave3',
        isRead: false,
      ),
    ],
  };

  /// Kompatibilitas alias untuk pemanggil lama
  static const Map<String, List<AlarmEvent>> deviceEvents = slaveEvents;

  /// Mendapatkan daftar alarm berdasarkan slaveKey aktif melalui controller
  static List<AlarmEvent> getEventsForSlave(String slaveKey) {
    return NotificationController.instance.getEventsForSlave(slaveKey);
  }

  /// Kompatibilitas alias untuk pemanggil lama
  static List<AlarmEvent> getEventsForDevice(String deviceId) {
    return getEventsForSlave(deviceId);
  }
}
