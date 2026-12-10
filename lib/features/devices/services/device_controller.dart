import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/network/api_result.dart';
import '../models/chamber_item.dart';
import '../models/chamber_slave_data.dart';
import 'chamber_api_service.dart';
import 'slave_configuration_repository.dart';
import '../../device_control/services/device_control_controller.dart';

/// Controller terpusat untuk manajemen Germination Chamber Slaves berbasis ChangeNotifier.
/// Mengelola daftar slave dinamis (slave1, slave2, ...) di bawah 1 Mini PC controller.
class DeviceController extends ChangeNotifier {
  DeviceController._({
    SlaveConfigurationRepository? repository,
    ChamberApiService? apiService,
  })  : _repository = repository ?? InMemorySlaveConfigurationRepository(),
        _apiService = apiService ?? ChamberApiService() {
    _initSlaves();
  }

  /// Singleton shared instance
  static final DeviceController instance = DeviceController._();

  final SlaveConfigurationRepository _repository;
  ChamberApiService _apiService;

  /// Mengizinkan override ChamberApiService (misal untuk testing/mocking)
  void setApiService(ChamberApiService apiService) {
    _apiService = apiService;
  }

  late Map<String, ChamberSlaveData> _slaves;
  late String _selectedSlaveKey;

  Timer? _periodicSyncTimer;
  bool _isSyncing = false;
  bool _isLoadingChambers = false;
  String? _syncError;

  bool get isSyncing => _isSyncing;
  bool get isLoadingChambers => _isLoadingChambers;
  String? get syncError => _syncError;
  bool get isPeriodicSyncRunning =>
      _periodicSyncTimer != null && _periodicSyncTimer!.isActive;

  /// Default mock slaves untuk inisialisasi awal.
  /// Dimulai dengan isOnline: false dan connectionStatus: 'unknown' sampai backend disinkronkan.
  static final Map<String, ChamberSlaveData> initialSlaves = {
    'slave1': const ChamberSlaveData(
      slaveKey: 'slave1',
      displayName: 'Chamber 1',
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
        intakeFan: 0,
        exhaustFan: 0,
        lampu: false,
      ),
      isOnline: false,
      connectionStatus: 'unknown',
      hasSensorData: false,
    ),
    'slave2': const ChamberSlaveData(
      slaveKey: 'slave2',
      displayName: 'Chamber 2',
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
        intakeFan: 0,
        exhaustFan: 0,
        lampu: false,
      ),
      isOnline: false,
      connectionStatus: 'unknown',
      hasSensorData: false,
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
        intakeFan: 0,
        exhaustFan: 0,
        lampu: false,
      ),
      isOnline: false,
      connectionStatus: 'unknown',
      hasSensorData: false,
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

  /// Memulai pembaruan status berkala setiap 10-15 detik (default 12 detik)
  void startPeriodicSync({
    Duration interval = const Duration(seconds: 12),
    bool includeInactive = true,
  }) {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = Timer.periodic(interval, (_) {
      syncChambersWithBackend(includeInactive: includeInactive);
    });
  }

  /// Menghentikan pembaruan status berkala
  void stopPeriodicSync() {
    _periodicSyncTimer?.cancel();
    _periodicSyncTimer = null;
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

      // Proteksi chamber nonaktif: chamber tidak aktif tidak boleh ditampilkan sebagai Online
      final backendChamber = _backendChambers.firstWhere(
        (c) => c.slaveKey == key,
        orElse: () => ChamberItem(
          slaveKey: key,
          displayName: incomingSlave.displayName,
          isActive: true,
        ),
      );
      if (!backendChamber.isActive) {
        continue;
      }

      // Isolasi Firmware v2: jangan izinkan payload legacy (schema v1)
      // menimpa chamber yang sudah aktif menggunakan Firmware v2.
      if (existing != null &&
          existing.schemaVersion >= 2 &&
          incomingSlave.schemaVersion < 2) {
        continue;
      }

      if (existing != null) {
        _slaves[key] = incomingSlave.copyWith(
          displayName: existing.displayName,
          isOnline: true,
          connectionStatus: 'online',
          lastSeenAt: DateTime.now(),
          hasSensorData: true,
        );
      } else {
        _slaves[key] = incomingSlave.copyWith(
          isOnline: true,
          connectionStatus: 'online',
          lastSeenAt: DateTime.now(),
          hasSensorData: true,
        );
      }
      changed = true;

      // Sinkronisasi status aktuator & controller v2 ke DeviceControlController
      DeviceControlController.instance.updateFromActuator(
        key,
        incomingSlave.actuator,
        controller: incomingSlave.controller,
        requestedActuator: incomingSlave.requestedActuator,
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
      connectionStatus: 'online',
      lastSeenAt: DateTime.now(),
      hasSensorData: true,
    );
    DeviceControlController.instance.updateFromActuator(
      slaveKey,
      slaveData.actuator,
      controller: slaveData.controller,
      requestedActuator: slaveData.requestedActuator,
    );
    notifyListeners();
  }

  /// Memperbarui atau menambahkan data slave langsung dari model ChamberItem
  void updateFromEntry(ChamberItem entry) {
    _backendChambers.removeWhere((c) => c.slaveKey == entry.slaveKey);
    _backendChambers.add(entry);
    if (entry.isActive) {
      final existing = _slaves[entry.slaveKey];
      final isOnline = entry.connectionStatus == ChamberConnectionStatus.online;
      if (existing != null) {
        _slaves[entry.slaveKey] = existing.copyWith(
          displayName: entry.displayName,
          connectionStatus: entry.connectionStatus.name,
          lastSeenAt: entry.lastSeenAt,
          isOnline: isOnline,
        );
      } else {
        _slaves[entry.slaveKey] = ChamberSlaveData.fromChamberItem(entry);
      }
    } else {
      _slaves.remove(entry.slaveKey);
    }
    notifyListeners();
  }

  /// Memperbarui pembacaan sensor satu slave dari data telemetri REST API terbaru.
  /// Menandai hasSensorData: true tanpa memaksakan status koneksi menjadi online.
  void updateSlaveSensorFromLatestTelemetry({
    required String slaveKey,
    required double? suhu1,
    required double? suhu2,
    required double? kelembaban1,
    required double? kelembaban2,
    required int? waterLevel,
    required int? cahaya,
    double? lightLux,
    int? soilMoistureRaw,
    double? soilMoisturePercent,
    bool? aht20Valid,
    bool? bh1750Valid,
    bool? soilValid,
    int? schemaVersion,
    bool? isOnline,
  }) {
    final existing = _slaves[slaveKey];
    if (existing != null) {
      // Jangan izinkan data REST API legacy menimpa state live v2
      final incomingSchema = schemaVersion ?? 1;
      if (existing.schemaVersion >= 2 && incomingSchema < 2) {
        return;
      }

      final hasTemp1 = suhu1 != null && (aht20Valid ?? true);
      final hasTemp2 = suhu2 != null && incomingSchema < 2;
      final hasHum1 = kelembaban1 != null && (aht20Valid ?? true);
      final hasHum2 = kelembaban2 != null && incomingSchema < 2;
      final hasLux = (lightLux != null || cahaya != null) && (bh1750Valid ?? true);
      final hasSoil = soilMoistureRaw != null && (soilValid ?? true);
      final hasWl = waterLevel != null && incomingSchema < 2;

      _slaves[slaveKey] = existing.copyWith(
        schemaVersion: incomingSchema,
        sensor: existing.sensor.copyWith(
          suhu1: suhu1 ?? 0.0,
          suhu2: suhu2 ?? 0.0,
          kelembaban1: kelembaban1 ?? 0.0,
          kelembaban2: kelembaban2 ?? 0.0,
          waterLevel: waterLevel ?? 0,
          cahaya: cahaya ?? lightLux?.round() ?? 0,
          lightLux: lightLux,
          soilMoistureRaw: soilMoistureRaw,
          soilMoisturePercent: soilMoisturePercent,
          hasSuhu1: hasTemp1,
          hasSuhu2: hasTemp2,
          hasKelembaban1: hasHum1,
          hasKelembaban2: hasHum2,
          hasWaterLevel: hasWl,
          hasLight: hasLux,
          hasSoilMoisture: hasSoil,
          validity: (aht20Valid != null || bh1750Valid != null || soilValid != null)
              ? SlaveSensorValidity(
                  aht20: aht20Valid ?? hasTemp1,
                  bh1750: bh1750Valid ?? hasLux,
                  soilMoisture: soilValid ?? hasSoil,
                )
              : existing.sensor.validity,
        ),
        hasSensorData: true,
        // Pertahankan status koneksi backend jika isOnline tidak ditentukan eksplisit
        isOnline: isOnline ?? existing.isOnline,
        connectionStatus: existing.connectionStatus,
        lastSeenAt: existing.lastSeenAt,
      );
      notifyListeners();
    }
  }

  List<ChamberItem> _backendChambers = [];

  /// Daftar lengkap chamber dari backend (termasuk status aktif/nonaktif dan koneksi)
  List<ChamberItem> get backendChambers =>
      List.unmodifiable(_backendChambers);

  /// Sinkronisasi daftar chamber dari REST API NestJS ke controller.
  /// Hanya chamber aktif yang dimasukkan ke daftar kontrol (rule 8).
  /// Status online/offline/unknown/inactive ditentukan murni oleh backend.
  Future<ApiResult<List<ChamberItem>>> syncChambersWithBackend({
    bool includeInactive = true,
  }) async {
    // Concurrency guard: hindari request bertumpuk jika panggilan sebelumnya masih berlangsung
    if (_isSyncing) {
      return ApiSuccess(_backendChambers);
    }
    _isSyncing = true;
    _isLoadingChambers = true;

    try {
      final result = await _apiService.fetchChambers(
        includeInactive: includeInactive,
      );

      if (result is ApiSuccess<List<ChamberItem>>) {
        _syncError = null;
        _backendChambers = result.data;
        final activeChambers = result.data.where((c) => c.isActive).toList();
        final serverKeys = activeChambers.map((c) => c.slaveKey).toSet();

        // Update chamber yang ada atau tambahkan chamber baru
        for (final chamber in activeChambers) {
          final existing = _slaves[chamber.slaveKey];
          final isOnline =
              chamber.connectionStatus == ChamberConnectionStatus.online;
          if (existing != null) {
            _slaves[chamber.slaveKey] = existing.copyWith(
              displayName: chamber.displayName,
              connectionStatus: chamber.connectionStatus.name,
              lastSeenAt: chamber.lastSeenAt,
              isOnline: isOnline,
            );
          } else {
            // Chamber baru dari database
            _slaves[chamber.slaveKey] = ChamberSlaveData(
              slaveKey: chamber.slaveKey,
              displayName: chamber.displayName,
              sensor: const SlaveSensorData(
                suhu1: 0.0,
                suhu2: 0.0,
                kelembaban1: 0.0,
                kelembaban2: 0.0,
                waterLevel: 0,
                cahaya: 0,
              ),
              actuator: const SlaveActuatorData(
                mistMaker: false,
                blower: false,
                intakeFan: 0,
                exhaustFan: 0,
                lampu: false,
              ),
              isOnline: isOnline,
              connectionStatus: chamber.connectionStatus.name,
              lastSeenAt: chamber.lastSeenAt,
              hasSensorData: false,
            );
          }
        }

        // Hapus slave lokal yang dinonaktifkan di database
        _slaves.removeWhere((key, _) => !serverKeys.contains(key));

        // Jika selected slave tidak lagi valid, beralih ke slave pertama yang ada
        if (!_slaves.containsKey(_selectedSlaveKey)) {
          if (_slaves.isNotEmpty) {
            _selectedSlaveKey = _slaves.keys.first;
          }
        }

        _persistConfigurations();
        notifyListeners();
      } else if (result is ApiFailure<List<ChamberItem>>) {
        _syncError = result.message;
        notifyListeners();
      }

      return result;
    } finally {
      _isSyncing = false;
      _isLoadingChambers = false;
    }
  }

  /// Menambah chamber baru via REST API NestJS
  Future<ApiResult<ChamberItem>> createChamberViaApi({
    required String slaveKey,
    required String displayName,
  }) async {
    final result = await _apiService.createChamber(
      slaveKey: slaveKey,
      displayName: displayName,
      isActive: true,
    );

    if (result is ApiSuccess<ChamberItem>) {
      // Muat ulang daftar chamber dari server setelah berhasil
      await syncChambersWithBackend();
    }

    return result;
  }

  /// Mengubah display name chamber via REST API NestJS
  Future<ApiResult<ChamberItem>> renameChamberViaApi(
    String slaveKey,
    String newDisplayName,
  ) async {
    final result = await _apiService.updateChamber(
      slaveKey,
      displayName: newDisplayName,
    );

    if (result is ApiSuccess<ChamberItem>) {
      await syncChambersWithBackend();
    }

    return result;
  }

  /// Menonaktifkan chamber (soft delete) via REST API NestJS
  Future<ApiResult<ChamberItem>> deactivateChamberViaApi(
    String slaveKey,
  ) async {
    if (_slaves.length <= 1) {
      return const ApiFailure(
        message: 'Sistem membutuhkan minimal 1 Chamber yang aktif.',
        statusCode: 400,
      );
    }

    final result = await _apiService.deactivateChamber(slaveKey);

    if (result is ApiSuccess<ChamberItem>) {
      await syncChambersWithBackend();
    }

    return result;
  }

  /// Reset ke state default
  void resetToDefault() {
    stopPeriodicSync();
    InMemorySlaveConfigurationRepository.resetToDefault();
    _initSlaves();
    notifyListeners();
  }

  @override
  void dispose() {
    stopPeriodicSync();
    super.dispose();
  }
}
