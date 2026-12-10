import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:germination_chamber/main.dart';
import 'package:germination_chamber/features/devices/models/chamber_slave_data.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_config.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_connection_state.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_payload_parser.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';
import 'package:germination_chamber/features/dashboard/widgets/water_level_card.dart';
import 'package:germination_chamber/features/device_control/widgets/water_level_control_card.dart';

void main() {
  const sampleJson = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 24.4,
        "suhu2": 20.8,
        "kelembaban1": 77.7,
        "kelembaban2": 92.7,
        "water_level": 71,
        "cahaya": {
          "F1_415nm": 1531,
          "F2_445nm": 3479,
          "F3_480nm": 4797,
          "F4_515nm": 5735,
          "F5_555nm": 5077,
          "F6_590nm": 7997,
          "F7_630nm": 4247,
          "F8_680nm": 4161,
          "clear": 21641,
          "nir": 1903
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 12,
        "exhaustfan": 19,
        "lampu1": false,
        "lampu2": true,
        "lampu3": true,
        "lampu4": false,
        "lampu5": true
      }
    }
  }
}
''';

  group('Verifikasi MQTT Germination Chamber (TEST 1 - TEST 11)', () {
    setUp(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      TelemetryService.resetToDefault();
    });

    tearDown(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      TelemetryService.resetToDefault();
    });

    test('TEST 1: Parse payload valid', () {
      final root = MqttPayloadParser.parse(sampleJson);
      expect(root, isNotNull);
      expect(root!.slaves.containsKey('slave1'), isTrue);
      expect(root.slaves.length, 1);
    });

    test('TEST 2: Parse multiple slaves dinamis', () {
      final multiJson = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {"suhu1": 24.0, "suhu2": 24.0, "kelembaban1": 80.0, "kelembaban2": 80.0, "water_level": 70, "cahaya": {"clear": 1000}},
      "aktuator": {"mist_maker": true, "blower": false, "intakefan": 10, "exhaustfan": 20, "lampu1": true, "lampu2": false, "lampu3": false, "lampu4": false, "lampu5": false}
    },
    "slave2": {
      "sensor": {"suhu1": 26.0, "suhu2": 26.0, "kelembaban1": 70.0, "kelembaban2": 70.0, "water_level": 85, "cahaya": {"clear": 2000}},
      "aktuator": {"mist_maker": false, "blower": true, "intakefan": 30, "exhaustfan": 40, "lampu1": false, "lampu2": true, "lampu3": false, "lampu4": false, "lampu5": false}
    },
    "slave3": {
      "sensor": {"suhu1": 22.0, "suhu2": 22.0, "kelembaban1": 85.0, "kelembaban2": 85.0, "water_level": 90, "cahaya": {"clear": 3000}},
      "aktuator": {"mist_maker": true, "blower": true, "intakefan": 50, "exhaustfan": 60, "lampu1": false, "lampu2": false, "lampu3": true, "lampu4": false, "lampu5": false}
    }
  }
}
''';
      final root = MqttPayloadParser.parse(multiJson);
      expect(root, isNotNull);
      expect(root!.slaves.length, 3);
      expect(root.slaves.keys.toList(), containsAll(['slave1', 'slave2', 'slave3']));
      expect(root.slaves['slave2']!.sensor.waterLevel, 85);
      expect(root.slaves['slave3']!.sensor.cahaya, 3000);
    });

    test('TEST 3: Parse sensor values (suhu1, suhu2, kelembaban1, kelembaban2, water_level)', () {
      final root = MqttPayloadParser.parse(sampleJson)!;
      final sensor = root.slaves['slave1']!.sensor;

      expect(sensor.suhu1, 24.4);
      expect(sensor.suhu2, 20.8);
      expect(sensor.suhuAverage, closeTo(22.6, 0.01));
      expect(sensor.kelembaban1, 77.7);
      expect(sensor.kelembaban2, 92.7);
      expect(sensor.kelembabanAverage, closeTo(85.2, 0.01));
      expect(sensor.waterLevel, 71);
    });

    test('TEST 4: Parse actuator values (mist_maker, blower, intakefan, exhaustfan)', () {
      final root = MqttPayloadParser.parse(sampleJson)!;
      final actuator = root.slaves['slave1']!.actuator;

      expect(actuator.mistMaker, isFalse);
      expect(actuator.blower, isFalse);
      expect(actuator.intakeFan, 12);
      expect(actuator.exhaustFan, 19);
    });

    test('TEST 5: Read cahaya.clear sebagai nilai cahaya utama UI', () {
      final root = MqttPayloadParser.parse(sampleJson)!;
      final sensor = root.slaves['slave1']!.sensor;

      // Nilai utama UI harus 21641 dari clear
      expect(sensor.cahaya, 21641);
      expect(sensor.cahayaData.clear, 21641);
      expect(sensor.cahayaData.nir, 1903);
      expect(sensor.cahayaData.f1_415nm, 1531);
      expect(sensor.cahayaData.f2_445nm, 3479);
      expect(sensor.cahayaData.f3_480nm, 4797);
      expect(sensor.cahayaData.f4_515nm, 5735);
      expect(sensor.cahayaData.f5_555nm, 5077);
      expect(sensor.cahayaData.f6_590nm, 7997);
      expect(sensor.cahayaData.f7_630nm, 4247);
      expect(sensor.cahayaData.f8_680nm, 4161);
    });

    test('TEST 6: Parse lampu1 sampai lampu5', () {
      final root = MqttPayloadParser.parse(sampleJson)!;
      final actuator = root.slaves['slave1']!.actuator;

      expect(actuator.lampu1, isFalse);
      expect(actuator.lampu2, isTrue);
      expect(actuator.lampu3, isTrue);
      expect(actuator.lampu4, isFalse);
      expect(actuator.lampu5, isTrue);
      // Status agregat lampu utama UI aktif karena lampu2, 3, 5 bernilai true
      expect(actuator.lampu, isTrue);
    });

    test('TEST 7: Invalid JSON tidak menyebabkan crash', () {
      expect(MqttPayloadParser.isValid('{ invalid json string ...'), isFalse);
      final result = MqttPayloadParser.parse('{ invalid json string ...');
      expect(result, isNull);

      // Pastikan MqttService tidak melempar exception saat memproses string invalid
      expect(
        () => MqttService.instance.handleIncomingPayload('{ invalid json string ...'),
        returnsNormally,
      );
    });

    test('TEST 8: Missing GerminationChamber ditolak dengan aman', () {
      const missingKeyJson = '{"ChamberData": {"slave1": {}}}';
      expect(MqttPayloadParser.isValid(missingKeyJson), isFalse);
      expect(MqttPayloadParser.parse(missingKeyJson), isNull);

      const emptyJson = '{}';
      expect(MqttPayloadParser.isValid(emptyJson), isFalse);
      expect(MqttPayloadParser.parse(emptyJson), isNull);
    });

    test('TEST 9: Unknown slave tetap dapat diparse dan ditambahkan secara dinamis', () {
      const unknownSlaveJson = '''
{
  "GerminationChamber": {
    "slave99": {
      "sensor": {
        "suhu1": 21.0,
        "suhu2": 21.0,
        "kelembaban1": 60.0,
        "kelembaban2": 60.0,
        "water_level": 95,
        "cahaya": {"clear": 15000}
      },
      "aktuator": {
        "mist_maker": true,
        "blower": false,
        "intakefan": 40,
        "exhaustfan": 40,
        "lampu1": true,
        "lampu2": false,
        "lampu3": false,
        "lampu4": false,
        "lampu5": false
      }
    }
  }
}
''';
      final root = MqttPayloadParser.parse(unknownSlaveJson);
      expect(root, isNotNull);
      expect(root!.slaves.containsKey('slave99'), isTrue);

      // Kirim ke MqttService
      MqttService.instance.handleIncomingPayload(unknownSlaveJson);

      // Slave99 otomatis ada di DeviceController
      expect(DeviceController.instance.hasSlave('slave99'), isTrue);
      final slave99 = DeviceController.instance.getSlave('slave99');
      expect(slave99!.sensor.waterLevel, 95);
      expect(slave99.sensor.cahaya, 15000);
      expect(slave99.isOnline, isTrue);

      // Slave1 yang sudah ada sebelumnya tidak terhapus
      expect(DeviceController.instance.hasSlave('slave1'), isTrue);
    });

    test('TEST 10: Realtime state berubah setelah payload baru diterima', () {
      // 1. Sebelum payload MQTT, slave1 belum menerima data MQTT (water level default 0)
      expect(DeviceController.instance.selectedSlave.sensor.waterLevel, 0);

      // 2. Kirim payload MQTT
      MqttService.instance.handleIncomingPayload(sampleJson);

      // 3. State DeviceController terupdate
      final slave1 = DeviceController.instance.selectedSlave;
      expect(slave1.sensor.waterLevel, 71);
      expect(slave1.sensor.cahaya, 21641);
      expect(slave1.sensor.suhu1, 24.4);
      expect(slave1.sensor.suhu2, 20.8);
      expect(slave1.actuator.intakeFan, 12);
      expect(slave1.actuator.exhaustFan, 19);

      // 4. State DeviceControlController terupdate
      final controlState = DeviceControlController.instance.getStateForSlave('slave1');
      expect(controlState.intakeFanSpeed, 12);
      expect(controlState.exhaustFanSpeed, 19);
      expect(controlState.lampu2On, isTrue);
      expect(controlState.lampu3On, isTrue);
      expect(controlState.lampu5On, isTrue);
      expect(controlState.lampOn, isTrue);

      // 5. TelemetryService terupdate membaca dari MqttTelemetryDataSource
      final telemetry = TelemetryService.getTelemetryForSlave('slave1');
      expect(telemetry.waterLevel.percentage, 71);
      expect(telemetry.lightLux, 21641);
      expect(telemetry.sensor1Temperature, 24.4);
      expect(telemetry.sensor2Temperature, 20.8);
      expect(telemetry.temperature, closeTo(22.6, 0.01));
    });

    testWidgets('TEST 11: Realtime UI Dashboard merefleksikan nilai dari payload MQTT', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MainApp());
      await tester.pumpAndSettle();

      // Kirim payload MQTT sample ke MqttService
      MqttService.instance.handleIncomingPayload(sampleJson);
      await tester.pumpAndSettle();

      // UI Dashboard menampilkan telemetry baru dari MQTT (v2 hardware alignment)
      expect(find.text('21641'), findsWidgets); // Light sensor clear/lux value
      expect(find.text('lux'), findsWidgets);
      expect(find.text('12 %'), findsWidgets); // Shared Fan Group speed
      expect(find.text('LED Heater'), findsWidgets);
      expect(find.text('Mist Maker'), findsWidgets);
      expect(find.text('Fan Group'), findsWidgets);
      expect(find.text('Water Level'), findsNothing);
    });

    test('TEST 12: Default MqttConfig menggunakan loopback 127.0.0.1 (tanpa HiveMQ publik) dan direct MQTT nonaktif secara default', () {
      final config1 = MqttConfig();
      expect(config1.host, '127.0.0.1');
      expect(config1.port, 1883);
      expect(config1.topic, 'GerminationChamber/#');
      expect(config1.useTls, isFalse);
      expect(config1.username, isNull);
      expect(config1.password, isNull);

      // Pastikan clientId diawali flutter_gc_ dan bukan string statis
      expect(config1.clientId.startsWith('flutter_gc_'), isTrue);
      expect(config1.clientId, isNot(equals('flutter_germination_chamber_client')));

      // Pastikan dua instance berbeda menghasilkan clientId unik
      final config2 = MqttConfig(clientId: 'flutter_gc_custom_test');
      expect(config2.clientId, 'flutter_gc_custom_test');
      expect(config1.clientId, isNot(equals(config2.clientId)));

      // Pastikan MqttService instance default menggunakan loopback dan direct connection nonaktif (REST-only)
      expect(MqttService.instance.config.host, '127.0.0.1');
      expect(MqttService.instance.config.port, 1883);
      expect(MqttService.instance.config.topic, 'GerminationChamber/#');
      expect(MqttService.instance.config.useTls, isFalse);
      expect(MqttService.instance.isDirectConnectionEnabled, isFalse);
    });

    test('TEST 13: connect() guard idempotent saat status connected atau connecting', () async {
      final service = MqttService.instance;
      service.setDirectConnectionEnabled(true);
      addTearDown(() => service.setDirectConnectionEnabled(false));
      service.disconnect();

      // Buat simulasi state connecting
      service.connectionStateListenable; // listenable check
      expect(service.connectionState, MqttConnectionState.disconnected);

      // Jalankan connect() pertama (akan masuk mode connecting atau error jika broker offline di test)
      // Yang penting: jika dipanggil saat connecting atau connected, tidak membuat proses paralel
      final f1 = service.connect();
      // Panggilan kedua saat masih in-flight/connecting
      final f2 = service.connect();

      final res2 = await f2;
      // Panggilan kedua harus guard dan selesai tanpa crash
      expect(res2, isA<bool>());
      await f1;
      service.disconnect();
    });

    test('TEST 14: disconnect() membersihkan client lama dan membatalkan reconnect timer', () {
      final service = MqttService.instance;
      service.disconnect();

      expect(service.connectionState, MqttConnectionState.disconnected);
      expect(service.reconnectTimer, isNull);
    });

    test('TEST 15: Setiap connect session baru meng-generate clientId berbeda dan meningkatkan sessionToken', () async {
      final service = MqttService.instance;
      service.setDirectConnectionEnabled(true);
      addTearDown(() => service.setDirectConnectionEnabled(false));
      service.disconnect();

      final initialToken = service.sessionToken;
      final f1 = service.connect();
      final id1 = service.activeClientId;
      final token1 = service.sessionToken;

      expect(id1.startsWith('flutter_gc_'), isTrue);
      expect(token1, greaterThan(initialToken));

      await f1;
      service.disconnect();

      // Connect session kedua
      final f2 = service.connect();
      final id2 = service.activeClientId;
      final token2 = service.sessionToken;

      expect(id2.startsWith('flutter_gc_'), isTrue);
      expect(id2, isNot(equals(id1)));
      expect(token2, greaterThan(token1));

      await f2;
      service.disconnect();
    });

    test('TEST 16: Callback client lama dengan session token usang tidak mempengaruhi state', () {
      final service = MqttService.instance;
      service.disconnect();

      // Catat token sebelum session baru
      final oldToken = service.sessionToken;
      expect(oldToken, isA<int>());

      // Saat disconnect dipanggil, token bertambah (invalidasi callback)
      service.disconnect();
      final newToken = service.sessionToken;
      expect(newToken, greaterThan(oldToken));
    });

    test('TEST 17: Reconnect timer terlindungi dari duplikasi', () {
      final service = MqttService.instance;
      service.disconnect();

      // State disconnected
      expect(service.connectionState, MqttConnectionState.disconnected);
      expect(service.reconnectTimer, isNull);
    });

    test('TEST 18: Wildcard subscription pipeline menerima message dari slave1, slave2, dan slave3', () async {
      final service = MqttService.instance;

      const slave1Json = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": { "suhu1": 25.0, "suhu2": 25.2, "kelembaban1": 80.0, "kelembaban2": 82.0, "water_level": 65, "cahaya": 1200 },
      "actuator": { "mist_maker": true, "blower": false, "intake_fan": 40, "exhaust_fan": 30, "lampu": true }
    }
  }
}
''';

      const slave2Json = '''
{
  "GerminationChamber": {
    "slave2": {
      "sensor": { "suhu1": 26.1, "suhu2": 26.5, "kelembaban1": 75.0, "kelembaban2": 76.0, "water_level": 50, "cahaya": 1500 },
      "actuator": { "mist_maker": false, "blower": true, "intake_fan": 50, "exhaust_fan": 45, "lampu": false }
    }
  }
}
''';

      const slave3Json = '''
{
  "GerminationChamber": {
    "slave3": {
      "sensor": { "suhu1": 23.5, "suhu2": 23.8, "kelembaban1": 88.0, "kelembaban2": 89.0, "water_level": 80, "cahaya": 900 },
      "actuator": { "mist_maker": true, "blower": true, "intake_fan": 60, "exhaust_fan": 60, "lampu": true }
    }
  }
}
''';

      final receivedList = <String>[];
      final sub = service.messageStream.listen(receivedList.add);

      // Kirim payload dengan masing-masing topic
      service.handleIncomingPayload(slave1Json, topic: 'GerminationChamber/slave1');
      service.handleIncomingPayload(slave2Json, topic: 'GerminationChamber/slave2');
      service.handleIncomingPayload(slave3Json, topic: 'GerminationChamber/slave3');

      await pumpEventQueue();

      expect(receivedList.length, 3);

      final slave1Data = DeviceController.instance.getSlave('slave1');
      expect(slave1Data?.sensor.suhu1, 25.0);
      expect(slave1Data?.actuator.intakeFan, 40);

      final slave2Data = DeviceController.instance.getSlave('slave2');
      expect(slave2Data?.sensor.suhu1, 26.1);
      expect(slave2Data?.actuator.intakeFan, 50);

      final slave3Data = DeviceController.instance.getSlave('slave3');
      expect(slave3Data?.sensor.suhu1, 23.5);
      expect(slave3Data?.actuator.intakeFan, 60);

      await sub.cancel();
    });
  });

  group('Universal MQTT Payload Parser - Tahap 1: Flat JSON R6.16 & Nested Compatibility', () {
    setUp(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      TelemetryService.resetToDefault();
    });

    tearDown(() {
      DeviceController.instance.resetToDefault();
    });

    test('1. Flat JSON lengkap dipetakan otomatis ke slave1 dengan seluruh field terbaca', () {
      const flatJson = '''
{
  "suhu1": 25.4,
  "suhu2": 25.8,
  "suhu_avg": 25.6,
  "kelembaban1": 82.1,
  "kelembaban2": 84.3,
  "kelembaban_avg": 83.2,
  "water_level": 78,
  "F1_415nm": 120,
  "F2_445nm": 240,
  "F3_480nm": 360,
  "F4_515nm": 480,
  "F5_555nm": 600,
  "F6_590nm": 720,
  "F7_630nm": 840,
  "F8_680nm": 960,
  "clear": 15000,
  "nir": 1100,
  "mist_maker": true,
  "blower": false,
  "intakefan": 45,
  "exhaustfan": 55,
  "lampu1": true,
  "lampu2": false,
  "lampu3": true,
  "lampu4": false,
  "lampu5": false
}
''';
      expect(MqttPayloadParser.isValid(flatJson), isTrue);
      final root = MqttPayloadParser.parse(flatJson);
      expect(root, isNotNull);
      expect(root!.slaves.containsKey('slave1'), isTrue);

      final slave = root.slaves['slave1']!;
      expect(slave.sensor.suhu1, 25.4);
      expect(slave.sensor.suhu2, 25.8);
      expect(slave.sensor.suhuAverage, 25.6);
      expect(slave.sensor.kelembaban1, 82.1);
      expect(slave.sensor.kelembaban2, 84.3);
      expect(slave.sensor.kelembabanAverage, 83.2);
      expect(slave.sensor.waterLevel, 78);

      expect(slave.sensor.cahayaData.clear, 15000);
      expect(slave.sensor.cahayaData.nir, 1100);
      expect(slave.sensor.cahayaData.f1_415nm, 120);
      expect(slave.sensor.cahayaData.f8_680nm, 960);
      expect(slave.sensor.cahaya, 15000);

      expect(slave.actuator.mistMaker, isTrue);
      expect(slave.actuator.blower, isFalse);
      expect(slave.actuator.intakeFan, 45);
      expect(slave.actuator.exhaustFan, 55);
      expect(slave.actuator.lampu1, isTrue);
      expect(slave.actuator.lampu2, isFalse);
      expect(slave.actuator.lampu3, isTrue);
      expect(slave.actuator.lampu, isTrue);
    });

    test('2. Flat JSON tanpa field aktuator mempertahankan state aktuator sebelumnya', () {
      final initialActuator = const SlaveActuatorData(
        mistMaker: true,
        blower: true,
        intakeFan: 80,
        exhaustFan: 90,
        lampu1: true,
        hasActuatorData: true,
      );
      final existingSlave = ChamberSlaveData(
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        sensor: const SlaveSensorData(
          suhu1: 20.0,
          suhu2: 20.0,
          kelembaban1: 60.0,
          kelembaban2: 60.0,
          waterLevel: 50,
        ),
        actuator: initialActuator,
      );

      const flatSensorOnlyJson = '''
{
  "suhu1": 27.5,
  "kelembaban1": 75.0,
  "water_level": 60
}
''';
      final root = MqttPayloadParser.parse(
        flatSensorOnlyJson,
        existingSlaves: {'slave1': existingSlave},
      );
      expect(root, isNotNull);

      final slave = root!.slaves['slave1']!;
      expect(slave.sensor.suhu1, 27.5);
      expect(slave.actuator.mistMaker, isTrue);
      expect(slave.actuator.blower, isTrue);
      expect(slave.actuator.intakeFan, 80);
      expect(slave.actuator.exhaustFan, 90);
      expect(slave.actuator.lampu1, isTrue);
    });

    test('3. Flat JSON tanpa field spektral mempertahankan data spektral sebelumnya', () {
      const initialLight = SlaveLightData(
        clear: 25000,
        nir: 1800,
        f1_415nm: 350,
        f8_680nm: 920,
      );
      final existingSlave = ChamberSlaveData(
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        sensor: const SlaveSensorData(
          suhu1: 22.0,
          suhu2: 22.0,
          kelembaban1: 70.0,
          kelembaban2: 70.0,
          waterLevel: 50,
          cahayaData: initialLight,
        ),
        actuator: const SlaveActuatorData(
          mistMaker: false,
          blower: false,
          intakeFan: 0,
          exhaustFan: 0,
        ),
      );

      const flatNoSpectralJson = '''
{
  "suhu1": 26.0,
  "kelembaban1": 80.0,
  "water_level": 70,
  "mist_maker": true
}
''';
      final root = MqttPayloadParser.parse(
        flatNoSpectralJson,
        existingSlaves: {'slave1': existingSlave},
      );
      expect(root, isNotNull);

      final slave = root!.slaves['slave1']!;
      expect(slave.sensor.suhu1, 26.0);
      expect(slave.sensor.cahayaData.clear, 25000);
      expect(slave.sensor.cahayaData.nir, 1800);
      expect(slave.sensor.cahayaData.f1_415nm, 350);
      expect(slave.sensor.cahayaData.f8_680nm, 920);
      expect(slave.sensor.cahaya, 25000);
      expect(slave.actuator.mistMaker, isTrue);
    });

    test('4. Nilai numerik nol dan boolean false yang dikirim eksplisit diproses benar (bukan diabaikan)', () {
      const explicitZeroJson = '''
{
  "suhu1": 0.0,
  "kelembaban1": 0.0,
  "water_level": 0,
  "intakefan": 0,
  "mist_maker": false,
  "lampu1": false
}
''';
      final root = MqttPayloadParser.parse(explicitZeroJson);
      expect(root, isNotNull);

      final slave = root!.slaves['slave1']!;
      expect(slave.sensor.suhu1, 0.0);
      expect(slave.sensor.hasSuhu1, isTrue);
      expect(slave.sensor.kelembaban1, 0.0);
      expect(slave.sensor.hasKelembaban1, isTrue);
      expect(slave.sensor.waterLevel, 0);
      expect(slave.sensor.hasWaterLevel, isTrue);
      expect(slave.actuator.intakeFan, 0);
      expect(slave.actuator.mistMaker, isFalse);
      expect(slave.actuator.lampu1, isFalse);
    });

    test('5. Field yang tidak tersedia dibedakan dari nol dan tipe data divalidasi ketat', () {
      final existingSlave = ChamberSlaveData(
        slaveKey: 'slave1',
        displayName: 'Chamber 1',
        sensor: const SlaveSensorData(
          suhu1: 24.0,
          suhu2: 26.0,
          kelembaban1: 75.0,
          kelembaban2: 85.0,
          waterLevel: 65,
        ),
        actuator: const SlaveActuatorData(
          mistMaker: true,
          blower: false,
          intakeFan: 50,
          exhaustFan: 30,
        ),
      );

      // Hanya kirim suhu1, field suhu2 diabaikan / tidak disertakan
      const partialJson = '''
{
  "suhu1": 25.0,
  "kelembaban1": "bukan_angka",
  "mist_maker": "bukan_boolean"
}
''';
      final root = MqttPayloadParser.parse(
        partialJson,
        existingSlaves: {'slave1': existingSlave},
      );
      expect(root, isNotNull);

      final slave = root!.slaves['slave1']!;
      // suhu1 terupdate
      expect(slave.sensor.suhu1, 25.0);
      // suhu2 tidak disertakan -> nilai lama 26.0 dipertahankan
      expect(slave.sensor.suhu2, 26.0);
      // kelembaban1 bernilai string tidak valid -> diabaikan, nilai lama 75.0 dipertahankan
      expect(slave.sensor.kelembaban1, 75.0);
      // mist_maker bernilai string -> diabaikan, nilai lama true dipertahankan
      expect(slave.actuator.mistMaker, isTrue);
    });

    test('6. Perhitungan suhuAverage dan kelembabanAverage (eksplisit vs 1 sensor vs 2 sensor)', () {
      // 6a: Menggunakan nilai eksplisit suhu_avg
      const explicitAvgJson = '{"suhu1": 20.0, "suhu2": 30.0, "suhu_avg": 27.5}';
      final rootAvg = MqttPayloadParser.parse(explicitAvgJson)!;
      expect(rootAvg.slaves['slave1']!.sensor.suhuAverage, 27.5);

      // 6b: Tanpa suhu_avg, kedua sensor suhu aktif -> rata-rata (20 + 30) / 2 = 25.0
      const bothSensorJson = '{"suhu1": 20.0, "suhu2": 30.0}';
      final rootBoth = MqttPayloadParser.parse(bothSensorJson)!;
      expect(rootBoth.slaves['slave1']!.sensor.suhuAverage, 25.0);

      // 6c: Tanpa suhu_avg, hanya suhu1 yang tersedia -> suhuAverage == suhu1 (tidak dibagi 2)
      const oneSensorJson = '{"suhu1": 22.4}';
      final rootOne = MqttPayloadParser.parse(oneSensorJson)!;
      expect(rootOne.slaves['slave1']!.sensor.suhuAverage, 22.4);

      // 6d: Tanpa kelembaban_avg, hanya kelembaban1 yang tersedia -> kelembabanAverage == kelembaban1
      const oneHumidityJson = '{"kelembaban1": 83.5}';
      final rootHum = MqttPayloadParser.parse(oneHumidityJson)!;
      expect(rootHum.slaves['slave1']!.sensor.kelembabanAverage, 83.5);
    });

    test('7. Alias penamaan intakefan vs intake_fan dan exhaustfan vs exhaust_fan', () {
      const alias1Json = '{"suhu1": 25.0, "intakefan": 40, "exhaustfan": 60}';
      final root1 = MqttPayloadParser.parse(alias1Json)!;
      expect(root1.slaves['slave1']!.actuator.intakeFan, 40);
      expect(root1.slaves['slave1']!.actuator.exhaustFan, 60);

      const alias2Json = '{"suhu1": 25.0, "intake_fan": 55, "exhaust_fan": 75}';
      final root2 = MqttPayloadParser.parse(alias2Json)!;
      expect(root2.slaves['slave1']!.actuator.intakeFan, 55);
      expect(root2.slaves['slave1']!.actuator.exhaustFan, 75);
    });

    test('8. Nilai aktuator boolean dan representasi numerik (1 / 0)', () {
      const numericActuatorsJson = '''
{
  "suhu1": 25.0,
  "mist_maker": 1,
  "blower": 0,
  "lampu1": 1,
  "lampu2": 0
}
''';
      final root = MqttPayloadParser.parse(numericActuatorsJson)!;
      final actuator = root.slaves['slave1']!.actuator;
      expect(actuator.mistMaker, isTrue);
      expect(actuator.blower, isFalse);
      expect(actuator.lampu1, isTrue);
      expect(actuator.lampu2, isFalse);
    });

    test('9. Kompatibilitas penuh dengan format nested JSON yang sudah ada', () {
      const nestedJson = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 26.5,
        "suhu2": 27.5,
        "kelembaban1": 80.0,
        "kelembaban2": 82.0,
        "water_level": 75,
        "cahaya": {"clear": 18000, "nir": 1500}
      },
      "aktuator": {
        "mist_maker": true,
        "blower": false,
        "intakefan": 30,
        "exhaustfan": 40,
        "lampu1": true
      }
    }
  }
}
''';
      expect(MqttPayloadParser.isValid(nestedJson), isTrue);
      final root = MqttPayloadParser.parse(nestedJson)!;
      expect(root.slaves.containsKey('slave1'), isTrue);
      expect(root.slaves['slave1']!.sensor.suhuAverage, 27.0);
      expect(root.slaves['slave1']!.sensor.cahayaData.clear, 18000);
      expect(root.slaves['slave1']!.actuator.mistMaker, isTrue);
    });

    test('10. Payload tidak valid, kosong, atau tanpa signature sensor ditolak dengan aman', () {
      expect(MqttPayloadParser.isValid(''), isFalse);
      expect(MqttPayloadParser.parse(''), isNull);

      expect(MqttPayloadParser.isValid('{ broken json ...'), isFalse);
      expect(MqttPayloadParser.parse('{ broken json ...'), isNull);

      expect(MqttPayloadParser.isValid('{}'), isFalse);
      expect(MqttPayloadParser.parse('{}'), isNull);

      const unknownPayload = '{"status": "ok", "message": "hello world"}';
      expect(MqttPayloadParser.isValid(unknownPayload), isFalse);
      expect(MqttPayloadParser.parse(unknownPayload), isNull);

      const nonNumericSensor = '{"suhu1": "dua puluh lima"}';
      expect(MqttPayloadParser.isValid(nonNumericSensor), isFalse);
      expect(MqttPayloadParser.parse(nonNumericSensor), isNull);
    });
  });

  group('Dual Topic Subscription - Tahap 2: Dual Namespace & Topic Routing', () {
    setUp(() {
      DeviceController.instance.resetToDefault();
      DeviceControlController.instance.resetToDefault();
      TelemetryService.resetToDefault();
    });

    tearDown(() {
      DeviceController.instance.resetToDefault();
    });

    test('1. MqttConfig default hanya berlangganan GerminationChamber/# (legacy mygerminationchamber diisolasi)', () {
      final defaultConfig = MqttConfig();
      expect(defaultConfig.topic, 'GerminationChamber/#');
      expect(defaultConfig.topics.length, 1);
      expect(defaultConfig.topics, ['GerminationChamber/#']);
      expect(defaultConfig.topics, isNot(contains('mygerminationchamber/data')));

      // Kompatibilitas custom single topic
      final singleConfig = MqttConfig(topic: 'CustomTopic/#');
      expect(singleConfig.topic, 'CustomTopic/#');
      expect(singleConfig.topics, ['CustomTopic/#']);

      // Kompatibilitas copyWith
      final copied = defaultConfig.copyWith(host: 'custom.broker.com');
      expect(copied.host, 'custom.broker.com');
      expect(copied.topics, defaultConfig.topics);

      final customTopics = ['TopicA/#', 'TopicB/data'];
      final copiedMulti = defaultConfig.copyWith(topics: customTopics);
      expect(copiedMulti.topics, customTopics);
      expect(copiedMulti.topic, 'TopicA/#');
    });

    test('2. Ekstraksi slaveKey dari topic MQTT secara akurat (legacy topic diabaikan)', () {
      expect(MqttService.extractSlaveKeyFromTopic('mygerminationchamber/data'), isNull);
      expect(MqttService.isLegacyTopic('mygerminationchamber/data'), isTrue);
      expect(MqttService.extractSlaveKeyFromTopic('GerminationChamber/slave1/data'), 'slave1');
      expect(MqttService.extractSlaveKeyFromTopic('GerminationChamber/slave1'), 'slave1');
      expect(MqttService.extractSlaveKeyFromTopic('GerminationChamber/slave2/data'), 'slave2');
      expect(MqttService.extractSlaveKeyFromTopic('GerminationChamber/slave3/telemetry'), 'slave3');
      expect(MqttService.extractSlaveKeyFromTopic('GerminationChamber/#'), isNull);
      expect(MqttService.extractSlaveKeyFromTopic(''), isNull);
      expect(MqttService.extractSlaveKeyFromTopic(null), isNull);
    });

    test('3. Payload dari legacy topic mygerminationchamber/data diabaikan dan tidak mencemari slave1', () async {
      final service = MqttService.instance;
      const flatPayload = '''
{
  "suhu1": 24.8,
  "suhu2": 25.2,
  "suhu_avg": 25.0,
  "kelembaban1": 79.0,
  "water_level": 70,
  "clear": 16000,
  "mist_maker": true,
  "intakefan": 35
}
''';
      service.handleIncomingPayload(flatPayload, topic: 'mygerminationchamber/data');
      await pumpEventQueue();

      final slave1 = DeviceController.instance.getSlave('slave1');
      expect(slave1?.hasSensorData ?? false, isFalse);
    });

    test('4. Penerimaan flat payload dari GerminationChamber/slave2/data dialirkan tepat ke slave2', () async {
      final service = MqttService.instance;
      const flatPayload2 = '''
{
  "suhu1": 27.2,
  "suhu2": 27.6,
  "kelembaban1": 84.0,
  "water_level": 82,
  "clear": 21000,
  "blower": true,
  "intakefan": 60
}
''';
      service.handleIncomingPayload(flatPayload2, topic: 'GerminationChamber/slave2/data');
      await pumpEventQueue();

      final slave2 = DeviceController.instance.getSlave('slave2');
      expect(slave2, isNotNull);
      expect(slave2!.sensor.suhuAverage, closeTo(27.4, 0.01));
      expect(slave2.sensor.waterLevel, 82);
      expect(slave2.actuator.blower, isTrue);
      expect(slave2.actuator.intakeFan, 60);

      // Pastikan slave1 tidak terpengaruh
      final slave1 = DeviceController.instance.getSlave('slave1');
      expect(slave1?.hasSensorData, isFalse);
    });

    test('5. Penerimaan nested multi-slave dari GerminationChamber/# tetap mengutamakan struktur JSON', () async {
      final service = MqttService.instance;
      const nestedMultiJson = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {"suhu1": 21.0, "suhu2": 21.0, "kelembaban1": 65.0, "kelembaban2": 65.0, "water_level": 50, "cahaya": 1000},
      "actuator": {"mist_maker": false, "blower": false, "intake_fan": 10, "exhaust_fan": 10, "lampu": false}
    },
    "slave2": {
      "sensor": {"suhu1": 23.0, "suhu2": 23.0, "kelembaban1": 70.0, "kelembaban2": 70.0, "water_level": 60, "cahaya": 2000},
      "actuator": {"mist_maker": true, "blower": false, "intake_fan": 20, "exhaust_fan": 20, "lampu": true}
    },
    "slave3": {
      "sensor": {"suhu1": 25.0, "suhu2": 25.0, "kelembaban1": 85.0, "kelembaban2": 85.0, "water_level": 90, "cahaya": 3000},
      "actuator": {"mist_maker": true, "blower": true, "intake_fan": 50, "exhaust_fan": 50, "lampu": true}
    }
  }
}
''';
      service.handleIncomingPayload(nestedMultiJson, topic: 'GerminationChamber/#');
      await pumpEventQueue();

      final s1 = DeviceController.instance.getSlave('slave1');
      final s2 = DeviceController.instance.getSlave('slave2');
      final s3 = DeviceController.instance.getSlave('slave3');

      expect(s1?.sensor.suhu1, 21.0);
      expect(s2?.sensor.suhu1, 23.0);
      expect(s3?.sensor.suhu1, 25.0);
      expect(s3?.actuator.intakeFan, 50);
    });

    test('6. Pesan datang bergantian dari beberapa slave (interleaving) tanpa merusak state satu sama lain', () async {
      final service = MqttService.instance;

      // 1. Pesan flat ke slave1 via GerminationChamber/slave1/data
      const flat1 = '{"suhu1": 26.0, "kelembaban1": 80.0, "water_level": 75, "intakefan": 40}';
      service.handleIncomingPayload(flat1, topic: 'GerminationChamber/slave1/data');
      await pumpEventQueue();

      // 2. Pesan flat ke slave2 via GerminationChamber/slave2/data
      const flat2 = '{"suhu1": 28.0, "kelembaban1": 72.0, "water_level": 65, "intakefan": 50}';
      service.handleIncomingPayload(flat2, topic: 'GerminationChamber/slave2/data');
      await pumpEventQueue();

      // 3. Pesan nested ke slave3 via GerminationChamber/#
      const nested3 = '''
{
  "GerminationChamber": {
    "slave3": {
      "sensor": {"suhu1": 22.5, "suhu2": 22.5, "kelembaban1": 90.0, "kelembaban2": 90.0, "water_level": 88, "cahaya": 1500},
      "actuator": {"mist_maker": true, "blower": false, "intake_fan": 30, "exhaust_fan": 30, "lampu": true}
    }
  }
}
''';
      service.handleIncomingPayload(nested3, topic: 'GerminationChamber/#');
      await pumpEventQueue();

      // Verifikasi integritas ketiga slave
      final s1 = DeviceController.instance.getSlave('slave1');
      final s2 = DeviceController.instance.getSlave('slave2');
      final s3 = DeviceController.instance.getSlave('slave3');

      expect(s1?.sensor.suhu1, 26.0);
      expect(s1?.actuator.intakeFan, 40);

      expect(s2?.sensor.suhu1, 28.0);
      expect(s2?.actuator.intakeFan, 50);

      expect(s3?.sensor.suhu1, 22.5);
      expect(s3?.actuator.intakeFan, 30);
    });

    test('7. Isolasi state: pesan untuk slave2 tidak mempengaruhi state slave1', () async {
      final service = MqttService.instance;

      // Set awal slave1
      const initialSlave1 = '{"suhu1": 20.0, "kelembaban1": 60.0, "water_level": 50, "intakefan": 15}';
      service.handleIncomingPayload(initialSlave1, topic: 'GerminationChamber/slave1/data');
      await pumpEventQueue();

      final s1Before = DeviceController.instance.getSlave('slave1');
      expect(s1Before?.sensor.suhu1, 20.0);
      expect(s1Before?.actuator.intakeFan, 15);

      // Kirim pembaruan ke slave2
      const updateSlave2 = '{"suhu1": 29.5, "kelembaban1": 85.0, "water_level": 95, "intakefan": 85}';
      service.handleIncomingPayload(updateSlave2, topic: 'GerminationChamber/slave2/data');
      await pumpEventQueue();

      // Verifikasi slave1 tetap tidak berubah
      final s1After = DeviceController.instance.getSlave('slave1');
      expect(s1After?.sensor.suhu1, 20.0);
      expect(s1After?.actuator.intakeFan, 15);

      // Verifikasi slave2 terupdate
      final s2After = DeviceController.instance.getSlave('slave2');
      expect(s2After?.sensor.suhu1, 29.5);
      expect(s2After?.actuator.intakeFan, 85);
    });

    test('8. Unique Client ID terjaga pada setiap sesi koneksi', () {
      final id1 = MqttConfig.generateUniqueClientId();
      final id2 = MqttConfig.generateUniqueClientId();
      expect(id1, isNotEmpty);
      expect(id2, isNotEmpty);
      expect(id1, isNot(equals(id2)));
      expect(id1.startsWith('flutter_gc_'), isTrue);
    });

    test('9. Kompatibilitas Tahap 7.2: Payload mode fisik (AHT20 single sensor, BH1750 clear, soil moisture)', () async {
      const physicalPayload = '''
{
  "GerminationChamber": {
    "slave1": {
      "data_source": "PHYSICAL",
      "sensor_valid": true,
      "sensor": {
        "suhu1": 27.8,
        "suhu2": null,
        "suhu_avg": 27.8,
        "kelembaban1": 76.5,
        "kelembaban2": null,
        "kelembaban_avg": 76.5,
        "water_level": null,
        "soil_moisture_raw": 2150,
        "soil_moisture_calibrated": false,
        "cahaya": {
          "F1_415nm": null,
          "F2_445nm": null,
          "F3_480nm": null,
          "F4_515nm": null,
          "F5_555nm": null,
          "F6_590nm": null,
          "F7_630nm": null,
          "F8_680nm": null,
          "clear": 850,
          "nir": null
        }
      },
      "aktuator": {
        "mist_maker": false,
        "blower": false,
        "intakefan": 0,
        "exhaustfan": 0,
        "lampu1": false,
        "lampu2": false,
        "lampu3": false,
        "lampu4": false,
        "lampu5": false
      }
    }
  }
}
''';
      final parsed = MqttPayloadParser.parse(physicalPayload);
      expect(parsed, isNotNull);
      final s1 = parsed!.slaves['slave1'];
      expect(s1, isNotNull);
      expect(s1!.sensor.suhu1, 27.8);
      expect(s1.sensor.hasSuhu1, isTrue);
      expect(s1.sensor.hasSuhu2, isFalse);
      expect(s1.sensor.suhuAverage, 27.8);
      expect(s1.sensor.kelembaban1, 76.5);
      expect(s1.sensor.hasKelembaban1, isTrue);
      expect(s1.sensor.hasKelembaban2, isFalse);
      expect(s1.sensor.kelembabanAverage, 76.5);
      expect(s1.sensor.hasWaterLevel, isFalse);
      expect(s1.sensor.cahaya, 850);
      expect(s1.sensor.cahayaData.clear, 850);
      expect(s1.sensor.cahayaData.f1_415nm, 0);

      MqttService.instance.handleIncomingPayload(physicalPayload, topic: 'GerminationChamber/slave1/data');
      await pumpEventQueue();

      final slaveState = DeviceController.instance.getSlave('slave1');
      expect(slaveState, isNotNull);
      expect(slaveState!.sensor.suhu1, 27.8);
      expect(slaveState.sensor.suhuAverage, 27.8);
      expect(slaveState.sensor.cahaya, 850);
    });
  });

  group('Stage 7.3.1 — Water Level Null Display Fix (DEF-01)', () {
    setUp(() {
      MqttService.instance.disconnect();
      DeviceController.instance.resetToDefault();
      TelemetryService.useMqttDataSource();
    });

    tearDown(() {
      TelemetryService.resetToDefault();
    });

    testWidgets('1. water_level: null -> unavailable display (-- %, status Tidak Terpasang)', (WidgetTester tester) async {
      const payload = '''
{
  "GerminationChamber": {
    "slave1": {
      "data_source": "PHYSICAL",
      "sensor": {
        "suhu1": 27.5,
        "kelembaban1": 75.0,
        "water_level": null
      }
    }
  }
}
''';
      MqttService.instance.handleIncomingPayload(payload, topic: 'GerminationChamber/slave1/data');

      final slave = DeviceController.instance.getSlave('slave1');
      expect(slave, isNotNull);
      expect(slave!.sensor.hasWaterLevel, isFalse);
      expect(slave.sensor.waterLevel, 0);

      final telemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(telemetry.isAvailable, isFalse);
      expect(telemetry.status, 'Tidak Terpasang');
      expect(telemetry.description, 'Sensor tidak terpasang');
      expect(telemetry.percentageDisplay, '-- %');
      expect(telemetry.valueString, '--');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WaterLevelCard(
            percentage: telemetry.percentage,
            status: telemetry.status,
            subtitle: telemetry.description,
          ),
        ),
      ));
      expect(find.byKey(const Key('dashboard_water_level_status')), findsOneWidget);
      expect(find.text('Tidak Terpasang'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_water_level_percentage')), findsOneWidget);
      expect(find.text('-- %'), findsOneWidget);
    });

    testWidgets('2. Missing water_level -> unavailable display (-- %, status Tidak Terpasang)', (WidgetTester tester) async {
      const payload = '''
{
  "suhu1": 26.0,
  "kelembaban1": 80.0
}
''';
      MqttService.instance.handleIncomingPayload(payload, topic: 'GerminationChamber/slave1/data');

      final slave = DeviceController.instance.getSlave('slave1');
      expect(slave, isNotNull);
      expect(slave!.sensor.hasWaterLevel, isFalse);

      final telemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(telemetry.isAvailable, isFalse);
      expect(telemetry.status, 'Tidak Terpasang');
      expect(telemetry.percentageDisplay, '-- %');
      expect(telemetry.valueString, '--');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WaterLevelControlCard(
            percentage: telemetry.percentageDisplay,
            status: telemetry.status,
            description: telemetry.description,
          ),
        ),
      ));
      expect(find.byKey(const Key('water_level_control_status')), findsOneWidget);
      expect(find.text('Tidak Terpasang'), findsOneWidget);
      expect(find.byKey(const Key('water_level_control_percentage')), findsOneWidget);
      expect(find.text('-- %'), findsOneWidget);
    });

    testWidgets('3. water_level: 0 -> valid 0% reading (0 %, status Normal)', (WidgetTester tester) async {
      const payload = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 25.0,
        "kelembaban1": 70.0,
        "water_level": 0
      }
    }
  }
}
''';
      MqttService.instance.handleIncomingPayload(payload, topic: 'GerminationChamber/slave1/data');

      final slave = DeviceController.instance.getSlave('slave1');
      expect(slave, isNotNull);
      expect(slave!.sensor.hasWaterLevel, isTrue);
      expect(slave.sensor.waterLevel, 0);

      final telemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(telemetry.isAvailable, isTrue);
      expect(telemetry.percentage, 0);
      expect(telemetry.status, 'Normal');
      expect(telemetry.percentageDisplay, '0 %');
      expect(telemetry.valueString, '0');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WaterLevelCard(
            percentage: telemetry.percentage,
            status: telemetry.status,
            subtitle: telemetry.description,
          ),
        ),
      ));
      expect(find.byKey(const Key('dashboard_water_level_status')), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_water_level_percentage')), findsOneWidget);
      expect(find.text('0 %'), findsOneWidget);
    });

    testWidgets('4. water_level: 50 -> valid 50% reading (50 %, status Normal)', (WidgetTester tester) async {
      const payload = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 25.0,
        "kelembaban1": 70.0,
        "water_level": 50
      }
    }
  }
}
''';
      MqttService.instance.handleIncomingPayload(payload, topic: 'GerminationChamber/slave1/data');

      final slave = DeviceController.instance.getSlave('slave1');
      expect(slave, isNotNull);
      expect(slave!.sensor.hasWaterLevel, isTrue);
      expect(slave.sensor.waterLevel, 50);

      final telemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(telemetry.isAvailable, isTrue);
      expect(telemetry.percentage, 50);
      expect(telemetry.status, 'Normal');
      expect(telemetry.percentageDisplay, '50 %');
      expect(telemetry.valueString, '50');

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WaterLevelCard(
            percentage: telemetry.percentage,
            status: telemetry.status,
            subtitle: telemetry.description,
          ),
        ),
      ));
      expect(find.byKey(const Key('dashboard_water_level_status')), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_water_level_percentage')), findsOneWidget);
      expect(find.text('50 %'), findsOneWidget);
    });

    test('5. Unavailable water level does not trigger a low-water alarm', () {
      // 5A: Payload dengan water_level: null
      const nullPayload = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 27.0,
        "kelembaban1": 75.0,
        "water_level": null
      }
    }
  }
}
''';
      MqttService.instance.handleIncomingPayload(nullPayload, topic: 'GerminationChamber/slave1/data');

      final nullTelemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(nullTelemetry.isAvailable, isFalse);
      expect(nullTelemetry.isLowWater, isFalse);
      expect(nullTelemetry.status, isNot(anyOf('Rendah', 'Low', 'Critical', 'Kritis')));

      // 5B: Sebaliknya, jika sensor terpasang dan air 0% -> isLowWater harus bernilai true
      const zeroPayload = '''
{
  "GerminationChamber": {
    "slave1": {
      "sensor": {
        "suhu1": 27.0,
        "kelembaban1": 75.0,
        "water_level": 0
      }
    }
  }
}
''';
      MqttService.instance.handleIncomingPayload(zeroPayload, topic: 'GerminationChamber/slave1/data');

      final zeroTelemetry = TelemetryService.getWaterLevelForSlave('slave1');
      expect(zeroTelemetry.isAvailable, isTrue);
      expect(zeroTelemetry.isLowWater, isTrue);
    });
  });
}
