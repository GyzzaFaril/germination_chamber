/// Model item konfigurasi slave tersimpan
class SlaveConfigItem {
  final String slaveKey;
  final String displayName;
  final bool isOnline;

  const SlaveConfigItem({
    required this.slaveKey,
    required this.displayName,
    this.isOnline = true,
  });

  Map<String, dynamic> toJson() => {
    'slaveKey': slaveKey,
    'displayName': displayName,
    'isOnline': isOnline,
  };

  factory SlaveConfigItem.fromJson(Map<String, dynamic> json) => SlaveConfigItem(
    slaveKey: json['slaveKey'] as String,
    displayName: json['displayName'] as String,
    isOnline: json['isOnline'] as bool? ?? true,
  );
}

/// Abstraksi repositori untuk persistensi konfigurasi slave
abstract class SlaveConfigurationRepository {
  Future<Map<String, SlaveConfigItem>> loadConfigurations();
  Future<void> saveConfigurations(Map<String, SlaveConfigItem> configs);
}

/// Implementasi in-memory persistensi lokal sederhana (mock persistence)
/// Menjaga konfigurasi selama siklus hidup aplikasi dan mudah digantikan
/// dengan SQLite / Local Storage / Backend nantinya tanpa merusak UI.
class InMemorySlaveConfigurationRepository implements SlaveConfigurationRepository {
  static final Map<String, SlaveConfigItem> _storage = {
    'slave1': const SlaveConfigItem(
      slaveKey: 'slave1',
      displayName: 'Chamber 1',
      isOnline: true,
    ),
    'slave2': const SlaveConfigItem(
      slaveKey: 'slave2',
      displayName: 'Chamber 2',
      isOnline: true,
    ),
    'slave3': const SlaveConfigItem(
      slaveKey: 'slave3',
      displayName: 'Chamber 3',
      isOnline: false,
    ),
  };

  @override
  Future<Map<String, SlaveConfigItem>> loadConfigurations() async {
    return Map<String, SlaveConfigItem>.from(_storage);
  }

  @override
  Future<void> saveConfigurations(Map<String, SlaveConfigItem> configs) async {
    _storage.clear();
    _storage.addAll(configs);
  }

  static void resetToDefault() {
    _storage.clear();
    _storage.addAll({
      'slave1': const SlaveConfigItem(
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        isOnline: true,
      ),
      'slave2': const SlaveConfigItem(
        slaveKey: 'slave2',
        displayName: 'Chamber 2',
        isOnline: true,
      ),
      'slave3': const SlaveConfigItem(
        slaveKey: 'slave3',
        displayName: 'Chamber 3',
        isOnline: false,
      ),
    });
  }
}

/// Implementasi repository berbasis HTTP REST API NestJS
class HttpSlaveConfigurationRepository implements SlaveConfigurationRepository {
  final Future<Map<String, SlaveConfigItem>> Function()? _customLoader;

  HttpSlaveConfigurationRepository({
    Future<Map<String, SlaveConfigItem>> Function()? customLoader,
  }) : _customLoader = customLoader;

  @override
  Future<Map<String, SlaveConfigItem>> loadConfigurations() async {
    if (_customLoader != null) {
      return _customLoader();
    }
    return {};
  }

  @override
  Future<void> saveConfigurations(Map<String, SlaveConfigItem> configs) async {
    // REST API melakukan persistensi mutasi secara granular via ChamberApiService
  }
}

