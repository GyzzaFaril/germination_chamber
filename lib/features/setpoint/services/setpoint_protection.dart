import 'package:flutter/material.dart';
import '../models/setpoint_data.dart';
import '../widgets/unsaved_changes_dialog.dart';
import '../../devices/services/device_controller.dart';
import 'setpoint_api_service.dart';

/// Service singleton / registry untuk Navigation Guard dan manajemen cache/persistensi Setpoint
class SetpointProtection {
  SetpointProtection._();

  static SetpointApiService apiService = SetpointApiService();

  // Saved data persisten per slaveKey (cache memori tersinkron dengan database MySQL)
  static final Map<String, SetpointData> _slaveSavedData = {
    'slave1': SetpointData.initial(),
    'slave2': SetpointData.initial().copyWith(tempSetpoint: 27.0),
    'slave3': SetpointData.initial().copyWith(tempSetpoint: 26.0),
  };

  /// Saved data sesuai selectedSlaveKey aktif
  static SetpointData get savedData {
    final key = DeviceController.instance.selectedSlaveKey;
    return _slaveSavedData[key] ?? SetpointData.initial();
  }

  static set savedData(SetpointData data) {
    final key = DeviceController.instance.selectedSlaveKey;
    _slaveSavedData[key] = data;
  }

  /// Memperbarui cache data tersimpan untuk slaveKey tertentu
  static void updateCacheForSlave(String slaveKey, SetpointData data) {
    _slaveSavedData[slaveKey] = data;
  }

  /// Mengambil cache data tersimpan untuk slaveKey tertentu
  static SetpointData getCacheForSlave(String slaveKey) {
    return _slaveSavedData[slaveKey] ?? SetpointData.initial();
  }

  /// Reset semua setpoint slave ke default
  static void resetToDefault() {
    _slaveSavedData['slave1'] = SetpointData.initial();
    _slaveSavedData['slave2'] =
        SetpointData.initial().copyWith(tempSetpoint: 27.0);
    _slaveSavedData['slave3'] =
        SetpointData.initial().copyWith(tempSetpoint: 26.0);
  }

  // Active screen callbacks
  static bool Function()? _checkHasUnsavedChanges;
  static VoidCallback? _onDiscard;
  static VoidCallback? _onSave;

  /// Registrasi screen Setpoint saat aktif
  static void register({
    required bool Function() hasUnsavedChanges,
    required VoidCallback onDiscard,
    required VoidCallback onSave,
  }) {
    _checkHasUnsavedChanges = hasUnsavedChanges;
    _onDiscard = onDiscard;
    _onSave = onSave;
  }

  /// Deregistrasi saat screen Setpoint di-dispose
  static void unregister() {
    _checkHasUnsavedChanges = null;
    _onDiscard = null;
    _onSave = null;
  }

  /// Apakah terdapat perubahan yang belum disimpan di halaman Setpoint
  static bool get hasUnsavedChanges => _checkHasUnsavedChanges?.call() ?? false;

  /// Membatalkan perubahan form Setpoint
  static void discardChanges() {
    _onDiscard?.call();
  }

  /// Menyimpan perubahan form Setpoint
  static void saveChanges() {
    _onSave?.call();
  }

  /// Menampilkan dialog konfirmasi sebelum berpindah rute
  /// Mengembalikan `true` jika user memilih untuk berpindah (Discard),
  /// atau `false` jika user membatalkan (Keep Editing).
  static Future<bool> confirmNavigation(BuildContext context) async {
    if (!hasUnsavedChanges) return true;

    final action = await showDialog<UnsavedChangesAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const UnsavedChangesDialog(),
    );

    switch (action) {
      case UnsavedChangesAction.discard:
        discardChanges();
        return true;
      case UnsavedChangesAction.save:
        saveChanges();
        return true;
      case UnsavedChangesAction.stay:
      case null:
        return false;
    }
  }
}

