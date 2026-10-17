/// Status koneksi perangkat chamber
enum DeviceStatus {
  online,
  offline;

  String get label {
    switch (this) {
      case DeviceStatus.online:
        return 'Online';
      case DeviceStatus.offline:
        return 'Offline';
    }
  }

  bool get isOnline => this == DeviceStatus.online;
}

/// Model data entitas Device (1 Device = 1 Chamber = 1 Controller)
class Device {
  final String id;
  final String name;
  final String chamberName;
  final String controllerName;
  final DeviceStatus status;
  final double temperature;
  final int humidity;
  final String lastSeen;

  const Device({
    required this.id,
    required this.name,
    required this.chamberName,
    required this.controllerName,
    required this.status,
    required this.temperature,
    required this.humidity,
    required this.lastSeen,
  });

  bool get isOnline => status == DeviceStatus.online;

  Device copyWith({
    String? id,
    String? name,
    String? chamberName,
    String? controllerName,
    DeviceStatus? status,
    double? temperature,
    int? humidity,
    String? lastSeen,
  }) {
    return Device(
      id: id ?? this.id,
      name: name ?? this.name,
      chamberName: chamberName ?? this.chamberName,
      controllerName: controllerName ?? this.controllerName,
      status: status ?? this.status,
      temperature: temperature ?? this.temperature,
      humidity: humidity ?? this.humidity,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Device && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  /// Mock data awal minimal 3 devices sesuai spesifikasi
  static const List<Device> initialDevices = [
    Device(
      id: 'chamber-a',
      name: 'Germination Chamber A',
      chamberName: 'Chamber A',
      controllerName: 'Mini PC Controller A',
      status: DeviceStatus.online,
      temperature: 28.1,
      humidity: 83,
      lastSeen: '--',
    ),
    Device(
      id: 'chamber-b',
      name: 'Germination Chamber B',
      chamberName: 'Chamber B',
      controllerName: 'Mini PC Controller B',
      status: DeviceStatus.online,
      temperature: 27.8,
      humidity: 81,
      lastSeen: '--',
    ),
    Device(
      id: 'chamber-c',
      name: 'Germination Chamber C',
      chamberName: 'Chamber C',
      controllerName: 'Mini PC Controller C',
      status: DeviceStatus.offline,
      temperature: 0.0,
      humidity: 0,
      lastSeen: '10 minutes ago',
    ),
  ];
}
