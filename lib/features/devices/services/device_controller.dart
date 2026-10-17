import 'package:flutter/material.dart';
import '../models/chamber_slave_data.dart';
import 'slave_configuration_repository.dart';
import '../../device_control/services/device_control_controller.dart';

/// Controller terpusat untuk manajemen Germination Chamber Slaves berbasis ChangeNotifier.
/// Mengelola daftar slave dinamis (slave1, slave2, ...) di bawah 1 Mini PC controller.
class DeviceController extends ChangeNotifier {
  DeviceController._({SlaveConfigurationRepository? repository})
      : _repository = repository ?? InMemorySlaveConfigurationRepository() {
    _initSlaves();
  }

  /// Singleton shared instance
  static final DeviceController instance = DeviceController._();

  final SlaveConfigurationRepository _repository;

  late Map<String, ChamberSlaveData> _slaves;
  late String _selectedSlaveKey;

  /// Default mock slaves untuk inisialisasi awal
  static final Map<String, ChamberSlaveData> initialSlaves = {
    'slave1': const ChamberSlaveData(
      slaveKey: 'slave1',
      displayName: 'Chamber 1',
      sensor: SlaveSensorData(
        suhu1: 27.8,
        suhu2: 28.3,
        kelembaban1: 85.0,
        kelembaban2: 82.0,
        waterLevel: 80,
        cahaya: 7420,
      ),
      actuator: SlaveActuatorData(
        mistMaker: false,
        blower: true,
        intakeFan: 60,
        exhaustFan: 50,
        lampu: false,
      ),
      isOnline: true,
    ),
    'slave2': const ChamberSlaveData(
      slaveKey: 'slave2',
      displayName: 'Chamber 2',
      sensor: SlaveSensorData(
        suhu1: 27.5,
        suhu2: 28.0,
        kelembaban1: 82.0,
        kelembaban2: 80.0,
        waterLevel: 75,
        cahaya: 6850,
      ),
      actuator: SlaveActuatorData(
        mistMaker: true,
        blower: false,
        intakeFan: 30,
        exhaustFan: 40,
        lampu: true,
      ),
      isOnline: true,
    ),
    'slave3': const ChamberSlaveData(
      slaveKey: 'slave3',
      displayName: 'Chamber 3',
      sensor: SlaveSensorData(
        suhu1: 0.0,
        suhu2: 0.0,
        kelembaban1: 0.0,
        kelembaban2: 0.0,
        waterLevel: 0,
        cahaya: 0,
      ),
      actuator: SlaveActuatorData(
        mistMaker: false,
        blower: false,
        intakeFan: 20,
        exhaustFan: 20,
        lampu: false,
      ),
      isOnline: false,
    ),
  };

  void _initSlaves() {
    _slaves = Map<String, ChamberSlaveData>.from(initialSlaves);
    _selectedSlaveKey = 'slave1';
  }

  /// Key dari slave yang sedang aktif (contoh: 'slave1')
  String get selectedSlaveKey => _selectedSlaveKey;

  /// Daftar seluruh slave keys yang tersedia
  List<String> get availableSlaveKeys => List.unmodifiable(_slaves.keys);

  /// Daftar seluruh slave data yang terdaftar
  List<ChamberSlaveData> get slaves => List.unmodifiable(_slaves.values);

  /// Data slave yang sedang aktif
  ChamberSlaveData get selectedSlave =>
      _slaves[_selectedSlaveKey] ?? _slaves.values.first;

  /// Kompatibilitas alias untuk widget yang memanggil selectedDevice
  ChamberSlaveData get selectedDevice => selectedSlave;
  String get selectedDeviceId => selectedSlaveKey;
  List<ChamberSlaveData> get devices => slaves;
  void selectDevice(ChamberSlaveData device) => selectSlave(device.slaveKey);
  void selectDeviceById(String id) {
    if (id == 'chamber-a') {
      selectSlave('slave1');
    } else if (id == 'chamber-b') {
      selectSlave('slave2');
    } else if (id == 'chamber-c') {
      selectSlave('slave3');
    } else {
      selectSlave(id);
    }
  }

  ChamberSlaveData? getDeviceById(String id) {
    if (id == 'chamber-a') return getSlave('slave1');
    if (id == 'chamber-b') return getSlave('slave2');
    if (id == 'chamber-c') return getSlave('slave3');
    return getSlave(id);
  }

  bool hasDevice(String id) {
    if (id == 'chamber-a') return hasSlave('slave1');
    if (id == 'chamber-b') return hasSlave('slave2');
    if (id == 'chamber-c') return hasSlave('slave3');
    return hasSlave(id);
  }

  /// Memeriksa apakah slave dengan key tertentu tersedia
  bool hasSlave(String slaveKey) => _slaves.containsKey(slaveKey);

  /// Mengambil data slave berdasarkan slaveKey (null jika tidak ada)
  ChamberSlaveData? getSlave(String slaveKey) => _slaves[slaveKey];

  /// Memilih slave aktif berdasarkan slaveKey
  void selectSlave(String slaveKey) {
    if (!hasSlave(slaveKey)) return;
    if (_selectedSlaveKey == slaveKey) return;
    _selectedSlaveKey = slaveKey;
    notifyListeners();
  }

  /// Menambah slave baru secara dinamis
  /// Jika [key] null/kosong, key di-generate otomatis (slave1, slave2, dst.)
  String addSlave({
    String? key,
    String? displayName,
    SlaveSensorData? initialSensor,
    SlaveActuatorData? initialActuator,
    bool isOnline = true,
  }) {
    final slaveKey = (key != null && key.trim().isNotEmpty)
        ? key.trim()
        : SlaveKeyValidator.generateNextAvailableKey(_slaves.keys);

    final validationError =
        SlaveKeyValidator.validateKey(slaveKey, _slaves.keys);
    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    final name = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName.trim()
        : ChamberSlaveData.defaultDisplayName(slaveKey);

    final newSlave = ChamberSlaveData(
      slaveKey: slaveKey,
      displayName: name,
      sensor: initialSensor ??
          const SlaveSensorData(
            suhu1: 25.0,
            suhu2: 25.0,
            kelembaban1: 75.0,
            kelembaban2: 75.0,
            waterLevel: 80,
            cahaya: 500,
          ),
      actuator: initialActuator ??
          const SlaveActuatorData(
            mistMaker: false,
            blower: false,
            intakeFan: 50,
            exhaustFan: 50,
            lampu: false,
          ),
      isOnline: isOnline,
    );

    _slaves[slaveKey] = newSlave;
    _persistConfigurations();
    notifyListeners();
    return slaveKey;
  }

  /// Menghapus slave secara aman.
  /// Jika slave yang dihapus sedang dipilih, otomatis berpindah ke slave lain yang masih tersedia.
  bool removeSlave(String slaveKey) {
    if (_slaves.length <= 1) {
      // Keamanan: minimal 1 chamber harus tetap ada dalam sistem
      return false;
    }
    if (!_slaves.containsKey(slaveKey)) {
      return false;
    }

    _slaves.remove(slaveKey);

    // Jika yang dihapus sedang dipilih, pilih slave pertama yang masih ada
    if (_selectedSlaveKey == slaveKey) {
      _selectedSlaveKey = _slaves.keys.first;
    }

    _persistConfigurations();
    notifyListeners();
    return true;
  }

  /// Mengubah display name sebuah slave
  bool renameSlave(String slaveKey, String newDisplayName) {
    final slave = _slaves[slaveKey];
    if (slave == null) return false;
    final trimmedName = newDisplayName.trim();
    if (trimmedName.isEmpty) return false;

    _slaves[slaveKey] = slave.copyWith(displayName: trimmedName);
    _persistConfigurations();
    notifyListeners();
    return true;
  }

  /// Menyimpan konfigurasi ke repository
  void _persistConfigurations() {
    final configs = <String, SlaveConfigItem>{
      for (final s in _slaves.values)
        s.slaveKey: SlaveConfigItem(
          slaveKey: s.slaveKey,
          displayName: s.displayName,
          isOnline: s.isOnline,
        ),
    };
    _repository.saveConfigurations(configs);
  }

  /// Root object model yang dapat di-serialize ke JSON GerminationChamber
  GerminationChamberRoot get rootData =>
      GerminationChamberRoot(slaves: Map.unmodifiable(_slaves));

  /// Memperbarui state realtime dari incoming GerminationChamberRoot (misal dari MQTT).
  /// Menggabungkan data slave tanpa menghapus slave yang sudah ada.
  void updateFromRoot(GerminationChamberRoot root) {
    bool changed = false;
    for (final entry in root.slaves.entries) {
      final key = entry.key;
      final incomingSlave = entry.value;
      final existing = _slaves[key];

      if (existing != null) {
        _slaves[key] = incomingSlave.copyWith(
          displayName: existing.displayName,
          isOnline: true,
        );
      } else {
        _slaves[key] = incomingSlave.copyWith(isOnline: true);
      }
      changed = true;

      // Sinkronisasi status aktuator ke DeviceControlController
      DeviceControlController.instance.updateFromActuator(
        key,
        incomingSlave.actuator,
      );
    }

    if (changed) {
      notifyListeners();
    }
  }

  /// Memperbarui satu slave secara langsung
  void updateSlaveData(String slaveKey, ChamberSlaveData slaveData) {
    final existing = _slaves[slaveKey];
    _slaves[slaveKey] = slaveData.copyWith(
      displayName: existing?.displayName ?? slaveData.displayName,
      isOnline: true,
    );
    DeviceControlController.instance.updateFromActuator(
      slaveKey,
      slaveData.actuator,
    );
    notifyListeners();
  }

  /// Reset ke state default
  void resetToDefault() {
    InMemorySlaveConfigurationRepository.resetToDefault();
    _initSlaves();
    notifyListeners();
  }
}
