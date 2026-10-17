import 'package:flutter/material.dart';
import '../models/alarm_event.dart';

/// Controller terpusat untuk manajemen notifikasi dan event alarm.
/// Mengikuti arsitektur singleton ChangeNotifier.
class NotificationController extends ChangeNotifier {
  NotificationController._() {
    _initEvents();
  }

  static final NotificationController instance = NotificationController._();

  late Map<String, List<AlarmEvent>> _slaveEvents;

  void _initEvents() {
    _slaveEvents = {
      'slave1': List<AlarmEvent>.from(
          AlarmEvent.slaveEvents['slave1'] ?? AlarmEvent.initialEvents),
      'slave2': List<AlarmEvent>.from(AlarmEvent.slaveEvents['slave2'] ?? []),
      'slave3': List<AlarmEvent>.from(AlarmEvent.slaveEvents['slave3'] ?? []),
    };
  }

  static String _effectiveKey(String key) {
    if (key == 'chamber-a') return 'slave1';
    if (key == 'chamber-b') return 'slave2';
    if (key == 'chamber-c') return 'slave3';
    return key;
  }

  /// Mengambil daftar alarm berdasarkan slaveKey tertentu
  List<AlarmEvent> getEventsForSlave(String slaveKey) {
    final eff = _effectiveKey(slaveKey);
    return List.unmodifiable(_slaveEvents[eff] ?? []);
  }

  /// Kompatibilitas alias untuk pemanggil lama
  List<AlarmEvent> getEventsForDevice(String deviceId) {
    return getEventsForSlave(deviceId);
  }

  /// Mengambil seluruh notifikasi dari seluruh slave untuk panel notifikasi header
  List<AlarmEvent> get allEvents {
    final list = <AlarmEvent>[];
    for (final events in _slaveEvents.values) {
      list.addAll(events);
    }
    return List.unmodifiable(list);
  }

  /// Jumlah notifikasi yang belum dibaca untuk slave tertentu
  int getUnreadCount(String slaveKey) {
    final eff = _effectiveKey(slaveKey);
    final events = _slaveEvents[eff];
    if (events == null) return 0;
    return events.where((e) => !e.isRead).length;
  }

  /// Total notifikasi yang belum dibaca dari semua slave
  int get totalUnreadCount {
    int total = 0;
    for (final events in _slaveEvents.values) {
      total += events.where((e) => !e.isRead).length;
    }
    return total;
  }

  /// Menandai satu notifikasi tertentu sebagai telah dibaca
  void markAsRead(String eventId) {
    bool changed = false;
    for (final entry in _slaveEvents.entries) {
      final index = entry.value.indexWhere((e) => e.id == eventId);
      if (index != -1 && !entry.value[index].isRead) {
        entry.value[index] = entry.value[index].copyWith(isRead: true);
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Menandai seluruh notifikasi sebagai telah dibaca
  void markAllAsRead({String? slaveKey}) {
    bool changed = false;
    if (slaveKey != null) {
      final eff = _effectiveKey(slaveKey);
      final events = _slaveEvents[eff];
      if (events != null) {
        for (int i = 0; i < events.length; i++) {
          if (!events[i].isRead) {
            events[i] = events[i].copyWith(isRead: true);
            changed = true;
          }
        }
      }
    } else {
      for (final events in _slaveEvents.values) {
        for (int i = 0; i < events.length; i++) {
          if (!events[i].isRead) {
            events[i] = events[i].copyWith(isRead: true);
            changed = true;
          }
        }
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Reset ke konfigurasi awal
  void resetToDefault() {
    _initEvents();
    notifyListeners();
  }
}
