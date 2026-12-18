#ifndef SECRETS_H
#define SECRETS_H

// ==============================================================================
// TEMPLATE KREDENSIAL WI-FI & MQTT — GERMINATION CHAMBER ESP32
// ==============================================================================
// Salin file ini menjadi `esp32script/secrets.h` lalu isi kredensial lokal Anda.
// File `esp32script/secrets.h` diabaikan oleh Git (.gitignore) agar secret tidak
// pernah masuk ke version control.
// ==============================================================================

// Kredensial Wi-Fi lokal 2.4 GHz yang digunakan bersama oleh Laptop & ESP32
// (dapat berupa Wi-Fi rumah, kampus, kos, router lokal, atau hotspot HP 2.4 GHz).
// Saat berpindah jaringan Wi-Fi, cukup sesuaikan SSID, password, dan IPv4 broker di bawah ini.
#define SECRET_WIFI_SSID      "YOUR_LOCAL_24GHZ_WIFI_SSID"
#define SECRET_WIFI_PASSWORD  "YOUR_LOCAL_WIFI_PASSWORD"

// Broker Mosquitto 2.x lokal pada Laptop Windows (jalankan `ipconfig` pada laptop
// setelah tersambung ke Wi-Fi, lalu isi IPv4 Wireless LAN adapter Wi-Fi di sini).
// Jangan gunakan broker publik; akses anonim dinonaktifkan (wajib akun gc_esp32_slave1).
#define SECRET_MQTT_BROKER    "192.168.2.102"
#define SECRET_MQTT_PORT      1883
#define SECRET_MQTT_USERNAME  "gc_esp32_slave1"
#define SECRET_MQTT_PASSWORD  "CHANGE_ME_LOCAL_MQTT_ESP32_PASSWORD"

#endif // SECRETS_H

