/// Status koneksi telemetri chamber ke broker MQTT
enum ChamberConnectionStatus {
  online,
  offline,
  unknown,
  inactive;

  static ChamberConnectionStatus fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'online':
        return ChamberConnectionStatus.online;
      case 'offline':
        return ChamberConnectionStatus.offline;
      case 'inactive':
        return ChamberConnectionStatus.inactive;
      case 'unknown':
      default:
        return ChamberConnectionStatus.unknown;
    }
  }

  String toDisplayString() {
    switch (this) {
      case ChamberConnectionStatus.online:
        return 'Online';
      case ChamberConnectionStatus.offline:
        return 'Offline';
      case ChamberConnectionStatus.inactive:
        return 'Inactive';
      case ChamberConnectionStatus.unknown:
        return 'Unknown';
    }
  }
}

/// Model data Chamber dari REST API backend NestJS
class ChamberItem {
  final String slaveKey;
  final String displayName;
  final bool isActive;
  final ChamberConnectionStatus connectionStatus;
  final DateTime? lastSeenAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ChamberItem({
    required this.slaveKey,
    required this.displayName,
    this.isActive = true,
    this.connectionStatus = ChamberConnectionStatus.unknown,
    this.lastSeenAt,
    this.createdAt,
    this.updatedAt,
  });

  factory ChamberItem.fromJson(Map<String, dynamic> json) {
    return ChamberItem(
      slaveKey: json['slaveKey'] as String,
      displayName: json['displayName'] as String,
      isActive: json['isActive'] as bool? ?? true,
      connectionStatus: json['connectionStatus'] != null
          ? ChamberConnectionStatus.fromString(
              json['connectionStatus'] as String?,
            )
          : (json['isActive'] == false
              ? ChamberConnectionStatus.inactive
              : ChamberConnectionStatus.unknown),
      lastSeenAt: json['lastSeenAt'] != null
          ? DateTime.tryParse(json['lastSeenAt'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'slaveKey': slaveKey,
    'displayName': displayName,
    'isActive': isActive,
    'connectionStatus': connectionStatus.name,
    if (lastSeenAt != null) 'lastSeenAt': lastSeenAt!.toIso8601String(),
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
  };

  ChamberItem copyWith({
    String? slaveKey,
    String? displayName,
    bool? isActive,
    ChamberConnectionStatus? connectionStatus,
    DateTime? lastSeenAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ChamberItem(
      slaveKey: slaveKey ?? this.slaveKey,
      displayName: displayName ?? this.displayName,
      isActive: isActive ?? this.isActive,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChamberItem &&
          runtimeType == other.runtimeType &&
          slaveKey == other.slaveKey &&
          displayName == other.displayName &&
          isActive == other.isActive &&
          connectionStatus == other.connectionStatus &&
          lastSeenAt == other.lastSeenAt;

  @override
  int get hashCode =>
      slaveKey.hashCode ^
      displayName.hashCode ^
      isActive.hashCode ^
      connectionStatus.hashCode ^
      (lastSeenAt?.hashCode ?? 0);
}

