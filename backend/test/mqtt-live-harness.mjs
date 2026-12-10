import mqtt from 'mqtt';

const BROKER_URL = process.env.MQTT_BROKER_URL || 'mqtt://127.0.0.1:1883';
const DATA_TOPIC = 'GerminationChamber/slave1/data';
const CONTROL_TOPIC = 'GerminationChamber/slave1/control';

console.log('=== MQTT Hardware-Independent Testing Harness ===');
console.log(`Connecting to Local Mosquitto Broker: ${BROKER_URL}...`);

const client = mqtt.connect(BROKER_URL, {
  clientId: `test_harness_${Date.now()}`,
  username: process.env.MQTT_USERNAME || undefined,
  password: process.env.MQTT_PASSWORD || undefined,
  clean: true,
  connectTimeout: 10000,
});

let step = 0;
let lastTelemetry = null;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

client.on('connect', async () => {
  console.log('[OK] Connected to HiveMQ Broker.');
  console.log(`Subscribing to ${DATA_TOPIC}...`);
  client.subscribe(DATA_TOPIC, (err) => {
    if (err) {
      console.error('[FAIL] Subscription error:', err);
      process.exit(1);
    }
    console.log('[OK] Subscribed to telemetry. Waiting for initial ESP32 telemetry packet...');
  });
});

client.on('message', async (topic, payload) => {
  if (topic !== DATA_TOPIC) return;

  try {
    const json = JSON.parse(payload.toString());
    const slave1 = json?.GerminationChamber?.slave1;
    if (!slave1 || !slave1.aktuator) return;

    lastTelemetry = slave1.aktuator;
    console.log(`\n[TELEMETRY RECEIVED] State:`, JSON.stringify(lastTelemetry));

    if (step === 0) {
      step = 1;
      console.log('\n--- UJI 1: Perintah Parsial Satu Aktuator (mist_maker: true) ---');
      const payload1 = { mist_maker: true };
      console.log(`Publish ke ${CONTROL_TOPIC}:`, JSON.stringify(payload1));
      client.publish(CONTROL_TOPIC, JSON.stringify(payload1));
    } else if (step === 1) {
      // Periksa apakah mist_maker menjadi true
      if (lastTelemetry.mist_maker === true) {
        console.log('[PASS] UJI 1 Berhasil: mist_maker terkonfirmasi TRUE');
        step = 2;
        await sleep(1000);
        console.log('\n--- UJI 2: Perintah Parsial Kedua (intakefan: 75) & Preservasi Field Lain ---');
        const payload2 = { intakefan: 75 };
        console.log(`Publish ke ${CONTROL_TOPIC}:`, JSON.stringify(payload2));
        client.publish(CONTROL_TOPIC, JSON.stringify(payload2));
      } else {
        console.log('[WAIT] Menunggu siklus telemetri berikutnya untuk UJI 1...');
      }
    } else if (step === 2) {
      // Periksa apakah intakefan menjadi 75 dan mist_maker tetap true
      if (lastTelemetry.intakefan === 75) {
        console.log('[PASS] UJI 2 Berhasil: intakefan = 75');
        if (lastTelemetry.mist_maker === true) {
          console.log('[PASS] Preservasi Berhasil: mist_maker tetap TRUE setelah perintah intakefan');
        } else {
          console.error('[FAIL] Preservasi Gagal: mist_maker berubah menjadi:', lastTelemetry.mist_maker);
        }
        if (lastTelemetry.blower === false && lastTelemetry.exhaustfan === 0) {
          console.log('[PASS] Preservasi Berhasil: blower dan exhaustfan tetap pada state awal');
        }

        step = 3;
        await sleep(1000);
        console.log('\n--- UJI 3: Pengiriman Payload Tidak Valid (Field Tidak Dikenal & Fan Out-of-Range) ---');
        console.log('Mengirim payload tidak valid: { unknown_key: 123, intakefan: 999 }');
        client.publish(CONTROL_TOPIC, JSON.stringify({ unknown_key: 123, intakefan: 999 }));
      } else {
        console.log('[WAIT] Menunggu siklus telemetri berikutnya untuk UJI 2...');
      }
    } else if (step === 3) {
      // Periksa bahwa payload tidak valid DITOLAK: intakefan tidak boleh menjadi 999
      console.log('Memverifikasi bahwa payload tidak valid ditolak oleh ESP32...');
      if (lastTelemetry.intakefan === 75 && lastTelemetry.mist_maker === true) {
        console.log('[PASS] UJI 3 Berhasil: State aktuator dipertahankan (intakefan tetap 75, mist_maker tetap true)');
        console.log('[PASS] Tidak ada perubahan state parsial akibat payload yang tidak valid');
        step = 4;
        await sleep(1000);
        console.log('\n--- UJI 4: Pembersihan / Reset State ke Kondisi Awal ---');
        client.publish(CONTROL_TOPIC, JSON.stringify({ mist_maker: false, intakefan: 0 }));
      } else {
        console.error('[FAIL] Payload tidak valid menyebabkan mutasi state yang tidak sah!');
      }
    } else if (step === 4) {
      if (lastTelemetry.mist_maker === false && lastTelemetry.intakefan === 0) {
        console.log('[PASS] UJI 4 Berhasil: Seluruh aktuator kembali ke OFF / 0.');
        console.log('\n=== SELURUH PENGUJIAN MQTT TELAH BERHASIL (PASS) ===');
        client.end();
        process.exit(0);
      }
    }
  } catch (err) {
    console.error('Error parsing telemetry:', err);
  }
});

setTimeout(() => {
  console.error('\n[TIMEOUT] Waktu pengujian habis setelah 45 detik');
  client.end();
  process.exit(1);
}, 45000);
