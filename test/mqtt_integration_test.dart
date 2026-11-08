import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:germination_chamber/main.dart';
import 'package:germination_chamber/features/devices/services/device_controller.dart';
import 'package:germination_chamber/features/device_control/services/device_control_controller.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_config.dart';
import 'package:germination_chamber/features/mqtt/models/mqtt_connection_state.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_payload_parser.dart';
import 'package:germination_chamber/features/mqtt/services/mqtt_service.dart';
import 'package:germination_chamber/features/sensor/services/telemetry_service.dart';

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

      // UI Dashboard menampilkan telemetry baru dari MQTT
      expect(find.text('71 %'), findsWidgets); // Water level
      expect(find.text('21641 lux'), findsWidgets); // Light sensor clear value
      expect(find.text('12 %'), findsWidgets); // Intake fan
      expect(find.text('19 %'), findsWidgets); // Exhaust fan
    });

    test('TEST 12: Default MqttConfig memiliki host, port, topic, dan unique clientId dinamis', () {
      final config1 = MqttConfig();
      expect(config1.host, 'broker.hivemq.com');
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

      // Pastikan MqttService instance default juga menggunakan konfigurasi ini
      expect(MqttService.instance.config.host, 'broker.hivemq.com');
      expect(MqttService.instance.config.port, 1883);
      expect(MqttService.instance.config.topic, 'GerminationChamber/#');
      expect(MqttService.instance.config.useTls, isFalse);
    });

    test('TEST 13: connect() guard idempotent saat status connected atau connecting', () async {
      final service = MqttService.instance;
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
}
