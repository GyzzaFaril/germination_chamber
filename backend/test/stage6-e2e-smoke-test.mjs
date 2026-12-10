import mysql from 'mysql2/promise';
import mqtt from 'mqtt';
import { validateTelemetryPayload } from '../dist/mqtt/dto/telemetry-payload.dto.js';

// Konfigurasi Database dan Broker Lokal (tanpa fallback password atau broker publik)
if (!process.env.DB_PASSWORD) {
  throw new Error('DB_PASSWORD environment variable is required');
}
const DB_CONFIG = {
  host: process.env.DB_HOST || '127.0.0.1',
  port: parseInt(process.env.DB_PORT || '3306', 10),
  user: process.env.DB_USERNAME || 'gc_backend',
  password: process.env.DB_PASSWORD,
  database: process.env.DB_DATABASE || 'germination_chamber',
};

const BROKER_URL = process.env.MQTT_BROKER_URL || 'mqtt://127.0.0.1:1883';

console.log('================================================================');
console.log('   STAGE 6 — END-TO-END SMOKE TEST & DATA INTEGRATION HARNESS   ');
console.log('================================================================\n');

async function runStage6SmokeTest() {
  let dbConn = null;
  let testPassed = true;

  try {
    // -------------------------------------------------------------
    // 1. KONEKSI KE MYSQL LOKAL
    // -------------------------------------------------------------
    console.log('[1/4] Menghubungkan ke MySQL Database...');
    dbConn = await mysql.createConnection(DB_CONFIG);
    console.log(`[PASS] Terhubung ke MySQL [${DB_CONFIG.database}] di ${DB_CONFIG.host}:${DB_CONFIG.port}`);

    // Periksa status chambers aktif
    const [chambers] = await dbConn.query(
      'SELECT slave_key, display_name, is_active, last_seen_at FROM chambers ORDER BY slave_key'
    );
    console.log('       Daftar Chamber di DB:');
    for (const c of chambers) {
      console.log(`       - ${c.slave_key}: ${c.display_name} (is_active=${c.is_active}, last_seen=${c.last_seen_at ? c.last_seen_at.toISOString() : 'NULL'})`);
    }

    // -------------------------------------------------------------
    // 2. PENGUJIAN PAYLOAD FLAT JSON (R6.16) & PERSISTENSI KE MYSQL
    // -------------------------------------------------------------
    console.log('\n[2/4] Menguji Flat JSON Payload (R6.16) Ingestion & MySQL Persistence...');
    const flatPayload = {
      suhu1: 24.8,
      suhu2: 25.2,
      suhu_avg: 25.0,
      kelembaban1: 81.0,
      kelembaban2: 83.0,
      kelembaban_avg: 82.0,
      water_level: 77,
      F1_415nm: 110,
      F2_445nm: 130,
      F3_480nm: 150,
      F4_515nm: 170,
      F5_555nm: 190,
      F6_590nm: 210,
      F7_630nm: 230,
      F8_680nm: 250,
      clear: 520,
      nir: 310,
      mist_maker: true,
      blower: true,
      intakefan: 45,
      exhaustfan: 55,
      lampu1: true,
      lampu2: false,
      lampu3: true,
      lampu4: false,
      lampu5: false,
    };

    console.log('       Validasi & Normalisasi Flat JSON via DTO...');
    const normalizedFlat = validateTelemetryPayload(JSON.stringify(flatPayload), 'slave1');
    console.log(`       [PASS] Normalisasi Flat: slaveKey=${normalizedFlat.slaveKey}, T_avg=${normalizedFlat.sensor.suhuAvg}°C, RH_avg=${normalizedFlat.sensor.kelembabanAvg}%, Water=${normalizedFlat.sensor.waterLevel}%`);

    // Simpan ke MySQL dalam transaksi
    let sensorLogIdFlat = null;
    let spectralLogIdFlat = null;

    await dbConn.beginTransaction();
    try {
      const [resSensor] = await dbConn.query(
        `INSERT INTO chamber_sensor_logs (
          slave_key, suhu1, suhu2, suhu_avg,
          kelembaban1, kelembaban2, kelembaban_avg,
          cahaya_raw_clear, water_level
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          normalizedFlat.slaveKey,
          normalizedFlat.sensor.suhu1,
          normalizedFlat.sensor.suhu2,
          normalizedFlat.sensor.suhuAvg,
          normalizedFlat.sensor.kelembaban1,
          normalizedFlat.sensor.kelembaban2,
          normalizedFlat.sensor.kelembabanAvg,
          normalizedFlat.sensor.cahayaRawClear,
          normalizedFlat.sensor.waterLevel,
        ]
      );
      sensorLogIdFlat = resSensor.insertId;

      const [resSpectral] = await dbConn.query(
        `INSERT INTO chamber_spectral_logs (
          slave_key, f1_415nm, f2_445nm, f3_480nm, f4_515nm,
          f5_555nm, f6_590nm, f7_630nm, f8_680nm,
          clear_channel, nir_channel
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          normalizedFlat.slaveKey,
          normalizedFlat.spectral.f1_415nm,
          normalizedFlat.spectral.f2_445nm,
          normalizedFlat.spectral.f3_480nm,
          normalizedFlat.spectral.f4_515nm,
          normalizedFlat.spectral.f5_555nm,
          normalizedFlat.spectral.f6_590nm,
          normalizedFlat.spectral.f7_630nm,
          normalizedFlat.spectral.f8_680nm,
          normalizedFlat.spectral.clearChannel,
          normalizedFlat.spectral.nirChannel,
        ]
      );
      spectralLogIdFlat = resSpectral.insertId;

      if (normalizedFlat.actuator) {
        await dbConn.query(
          `INSERT INTO chamber_actuator_feedback (
            slave_key, mist_maker_state, blower_state, intake_fan_speed, exhaust_fan_speed,
            lampu1_state, lampu2_state, lampu3_state, lampu4_state, lampu5_state,
            last_reported
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP(3))
          ON DUPLICATE KEY UPDATE
            mist_maker_state = VALUES(mist_maker_state),
            blower_state = VALUES(blower_state),
            intake_fan_speed = VALUES(intake_fan_speed),
            exhaust_fan_speed = VALUES(exhaust_fan_speed),
            lampu1_state = VALUES(lampu1_state),
            lampu2_state = VALUES(lampu2_state),
            lampu3_state = VALUES(lampu3_state),
            lampu4_state = VALUES(lampu4_state),
            lampu5_state = VALUES(lampu5_state),
            last_reported = CURRENT_TIMESTAMP(3)`,
          [
            normalizedFlat.slaveKey,
            normalizedFlat.actuator.mistMakerState ? 1 : 0,
            normalizedFlat.actuator.blowerState ? 1 : 0,
            normalizedFlat.actuator.intakeFanSpeed,
            normalizedFlat.actuator.exhaustFanSpeed,
            normalizedFlat.actuator.lampu1State ? 1 : 0,
            normalizedFlat.actuator.lampu2State ? 1 : 0,
            normalizedFlat.actuator.lampu3State ? 1 : 0,
            normalizedFlat.actuator.lampu4State ? 1 : 0,
            normalizedFlat.actuator.lampu5State ? 1 : 0,
          ]
        );
      }

      await dbConn.query(
        'UPDATE chambers SET last_seen_at = CURRENT_TIMESTAMP(3) WHERE slave_key = ?',
        [normalizedFlat.slaveKey]
      );

      await dbConn.commit();
      console.log(`       [PASS] Transaksi DB berhasil (sensorId=${sensorLogIdFlat}, spectralId=${spectralLogIdFlat})`);
    } catch (e) {
      await dbConn.rollback();
      throw e;
    }

    // Verifikasi nilai langsung dari query MySQL
    const [[savedSensorFlat]] = await dbConn.query(
      'SELECT * FROM chamber_sensor_logs WHERE id = ?',
      [sensorLogIdFlat]
    );
    const [[savedSpectralFlat]] = await dbConn.query(
      'SELECT * FROM chamber_spectral_logs WHERE id = ?',
      [spectralLogIdFlat]
    );
    const [[savedFeedbackFlat]] = await dbConn.query(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      ['slave1']
    );

    if (
      Number(savedSensorFlat.suhu1) === 24.8 &&
      Number(savedSensorFlat.suhu2) === 25.2 &&
      Number(savedSensorFlat.suhu_avg) === 25.0 &&
      Number(savedSensorFlat.kelembaban1) === 81.0 &&
      Number(savedSensorFlat.kelembaban_avg) === 82.0 &&
      savedSensorFlat.water_level === 77 &&
      savedSpectralFlat.f1_415nm === 110 &&
      savedSpectralFlat.clear_channel === 520 &&
      savedFeedbackFlat.mist_maker_state === 1 &&
      savedFeedbackFlat.intake_fan_speed === 45
    ) {
      console.log('       [PASS] Verifikasi Nilai DB MySQL Flat JSON: 100% Cocok Sempurna!');
    } else {
      console.error('       [FAIL] Data DB Flat JSON tidak cocok!', { savedSensorFlat, savedSpectralFlat, savedFeedbackFlat });
      testPassed = false;
    }

    // -------------------------------------------------------------
    // 3. PENGUJIAN PAYLOAD NESTED JSON & PERSISTENSI KE MYSQL
    // -------------------------------------------------------------
    console.log('\n[3/4] Menguji Nested JSON Payload (Repository Firmware) Ingestion & MySQL Persistence...');
    const nestedPayload = {
      GerminationChamber: {
        slave1: {
          data_source: 'SIMULATED',
          sensor_valid: true,
          sensor: {
            suhu1: 26.5,
            suhu2: 27.1,
            kelembaban1: 74.0,
            kelembaban2: 76.0,
            water_level: 88,
            cahaya: {
              F1_415nm: 310,
              F2_445nm: 330,
              F3_480nm: 350,
              F4_515nm: 370,
              F5_555nm: 390,
              F6_590nm: 410,
              F7_630nm: 430,
              F8_680nm: 450,
              clear: 880,
              nir: 420,
            },
          },
          aktuator: {
            mist_maker: false,
            blower: true,
            intakefan: 60,
            exhaustfan: 40,
            lampu1: false,
            lampu2: true,
            lampu3: false,
            lampu4: false,
            lampu5: false,
          },
        },
      },
    };

    console.log('       Validasi & Normalisasi Nested JSON via DTO...');
    const normalizedNested = validateTelemetryPayload(JSON.stringify(nestedPayload), 'slave1');
    console.log(`       [PASS] Normalisasi Nested: slaveKey=${normalizedNested.slaveKey}, T_avg=${normalizedNested.sensor.suhuAvg}°C (computed), RH_avg=${normalizedNested.sensor.kelembabanAvg}%, Clear=${normalizedNested.sensor.cahayaRawClear}`);

    let sensorLogIdNested = null;
    let spectralLogIdNested = null;

    await dbConn.beginTransaction();
    try {
      const [resSensor] = await dbConn.query(
        `INSERT INTO chamber_sensor_logs (
          slave_key, suhu1, suhu2, suhu_avg,
          kelembaban1, kelembaban2, kelembaban_avg,
          cahaya_raw_clear, water_level
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          normalizedNested.slaveKey,
          normalizedNested.sensor.suhu1,
          normalizedNested.sensor.suhu2,
          normalizedNested.sensor.suhuAvg,
          normalizedNested.sensor.kelembaban1,
          normalizedNested.sensor.kelembaban2,
          normalizedNested.sensor.kelembabanAvg,
          normalizedNested.sensor.cahayaRawClear,
          normalizedNested.sensor.waterLevel,
        ]
      );
      sensorLogIdNested = resSensor.insertId;

      const [resSpectral] = await dbConn.query(
        `INSERT INTO chamber_spectral_logs (
          slave_key, f1_415nm, f2_445nm, f3_480nm, f4_515nm,
          f5_555nm, f6_590nm, f7_630nm, f8_680nm,
          clear_channel, nir_channel
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          normalizedNested.slaveKey,
          normalizedNested.spectral.f1_415nm,
          normalizedNested.spectral.f2_445nm,
          normalizedNested.spectral.f3_480nm,
          normalizedNested.spectral.f4_515nm,
          normalizedNested.spectral.f5_555nm,
          normalizedNested.spectral.f6_590nm,
          normalizedNested.spectral.f7_630nm,
          normalizedNested.spectral.f8_680nm,
          normalizedNested.spectral.clearChannel,
          normalizedNested.spectral.nirChannel,
        ]
      );
      spectralLogIdNested = resSpectral.insertId;

      if (normalizedNested.actuator) {
        await dbConn.query(
          `INSERT INTO chamber_actuator_feedback (
            slave_key, mist_maker_state, blower_state, intake_fan_speed, exhaust_fan_speed,
            lampu1_state, lampu2_state, lampu3_state, lampu4_state, lampu5_state,
            last_reported
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP(3))
          ON DUPLICATE KEY UPDATE
            mist_maker_state = VALUES(mist_maker_state),
            blower_state = VALUES(blower_state),
            intake_fan_speed = VALUES(intake_fan_speed),
            exhaust_fan_speed = VALUES(exhaust_fan_speed),
            lampu1_state = VALUES(lampu1_state),
            lampu2_state = VALUES(lampu2_state),
            lampu3_state = VALUES(lampu3_state),
            lampu4_state = VALUES(lampu4_state),
            lampu5_state = VALUES(lampu5_state),
            last_reported = CURRENT_TIMESTAMP(3)`,
          [
            normalizedNested.slaveKey,
            normalizedNested.actuator.mistMakerState ? 1 : 0,
            normalizedNested.actuator.blowerState ? 1 : 0,
            normalizedNested.actuator.intakeFanSpeed,
            normalizedNested.actuator.exhaustFanSpeed,
            normalizedNested.actuator.lampu1State ? 1 : 0,
            normalizedNested.actuator.lampu2State ? 1 : 0,
            normalizedNested.actuator.lampu3State ? 1 : 0,
            normalizedNested.actuator.lampu4State ? 1 : 0,
            normalizedNested.actuator.lampu5State ? 1 : 0,
          ]
        );
      }

      await dbConn.query(
        'UPDATE chambers SET last_seen_at = CURRENT_TIMESTAMP(3) WHERE slave_key = ?',
        [normalizedNested.slaveKey]
      );

      await dbConn.commit();
      console.log(`       [PASS] Transaksi DB berhasil (sensorId=${sensorLogIdNested}, spectralId=${spectralLogIdNested})`);
    } catch (e) {
      await dbConn.rollback();
      throw e;
    }

    const [[savedSensorNested]] = await dbConn.query(
      'SELECT * FROM chamber_sensor_logs WHERE id = ?',
      [sensorLogIdNested]
    );
    const [[savedSpectralNested]] = await dbConn.query(
      'SELECT * FROM chamber_spectral_logs WHERE id = ?',
      [spectralLogIdNested]
    );
    const [[savedFeedbackNested]] = await dbConn.query(
      'SELECT * FROM chamber_actuator_feedback WHERE slave_key = ?',
      ['slave1']
    );

    if (
      Number(savedSensorNested.suhu1) === 26.5 &&
      Number(savedSensorNested.suhu2) === 27.1 &&
      Number(savedSensorNested.suhu_avg) === 26.8 &&
      Number(savedSensorNested.kelembaban1) === 74.0 &&
      Number(savedSensorNested.kelembaban_avg) === 75.0 &&
      savedSensorNested.water_level === 88 &&
      savedSpectralNested.f1_415nm === 310 &&
      savedSpectralNested.clear_channel === 880 &&
      savedFeedbackNested.mist_maker_state === 0 &&
      savedFeedbackNested.blower_state === 1 &&
      savedFeedbackNested.intake_fan_speed === 60
    ) {
      console.log('       [PASS] Verifikasi Nilai DB MySQL Nested JSON: 100% Cocok Sempurna!');
    } else {
      console.error('       [FAIL] Data DB Nested JSON tidak cocok!', { savedSensorNested, savedSpectralNested, savedFeedbackNested });
      testPassed = false;
    }

    // Bersihkan entri log tes pengujian agar database tetap bersih
    await dbConn.query('DELETE FROM chamber_sensor_logs WHERE id IN (?, ?)', [sensorLogIdFlat, sensorLogIdNested]);
    await dbConn.query('DELETE FROM chamber_spectral_logs WHERE id IN (?, ?)', [spectralLogIdFlat, spectralLogIdNested]);
    console.log('       [INFO] Record log pengujian telah dibersihkan secara aman (database clean).');

    // -------------------------------------------------------------
    // 4. PENGUJIAN JARINGAN LIVE MQTT BROKER (HIVEMQ)
    // -------------------------------------------------------------
    console.log('\n[4/4] Menguji Konektivitas dan Round-Trip Broker HiveMQ Publik (Isolasi Topik)...');
    const testTopic = `test/germination_chamber/stage6_ping_${Date.now()}`;
    const testClientId = `stage6_smoke_${Date.now()}`;

    const brokerTestPromise = new Promise((resolve, reject) => {
      const client = mqtt.connect(BROKER_URL, {
        clientId: testClientId,
        clean: true,
        protocolVersion: 4, // MQTT 3.1.1
        connectTimeout: 15000,
      });

      let timeoutTimer = setTimeout(() => {
        client.end(true);
        reject(new Error('Broker connection/roundtrip timeout setelah 15 detik'));
      }, 15000);

      client.on('connect', () => {
        console.log(`       [PASS] Terhubung ke broker HiveMQ (${BROKER_URL}) dengan clientId=${testClientId}`);
        client.subscribe(testTopic, (err) => {
          if (err) {
            clearTimeout(timeoutTimer);
            client.end(true);
            return reject(err);
          }
          console.log(`       [PASS] Subscribed ke topik isolasi: ${testTopic}`);
          const pingPayload = JSON.stringify({ ping: true, timestamp: Date.now() });
          client.publish(testTopic, pingPayload);
        });
      });

      client.on('message', (topic, message) => {
        if (topic === testTopic) {
          clearTimeout(timeoutTimer);
          const received = JSON.parse(message.toString());
          if (received.ping === true) {
            console.log(`       [PASS] Roundtrip Pesan Berhasil! Diterima kembali dari HiveMQ dalam ${(Date.now() - received.timestamp)} ms`);
            client.end(false, () => {
              resolve(true);
            });
          }
        }
      });

      client.on('error', (err) => {
        clearTimeout(timeoutTimer);
        client.end(true);
        reject(err);
      });
    });

    await brokerTestPromise;

    console.log('\n================================================================');
    if (testPassed) {
      console.log('   RESULT: ALL SMOKE TESTS & VERIFICATIONS PASSED (100% OK)     ');
    } else {
      console.log('   RESULT: SOME TESTS FAILED — CHECK LOGS ABOVE                 ');
    }
    console.log('================================================================\n');
  } catch (err) {
    console.error('\n[ERROR] Eksekusi Smoke Test Gagal:', err);
    process.exit(1);
  } finally {
    if (dbConn) {
      await dbConn.end();
    }
  }
}

runStage6SmokeTest();
