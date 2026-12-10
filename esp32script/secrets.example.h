#ifndef SECRETS_H
#define SECRETS_H

// ==============================================================================
// TEMPLATE KREDENSIAL WI-FI & MQTT — GERMINATION CHAMBER ESP32
// ==============================================================================
// Salin file ini menjadi `esp32script/secrets.h` lalu isi kredensial lokal Anda.
// File `esp32script/secrets.h` diabaikan oleh Git (.gitignore) agar secret tidak
// pernah masuk ke version control.
// ==============================================================================

#define SECRET_WIFI_SSID      "YOUR_LOCAL_24GHZ_WIFI_SSID"
#define SECRET_WIFI_PASSWORD  "YOUR_LOCAL_WIFI_PASSWORD"

// Local Mosquitto 2.x broker running on the Windows Host PC (use DHCP-reserved LAN IPv4)
// Never use public brokers (e.g. broker.hivemq.com); anonymous access is disabled.
#define SECRET_MQTT_BROKER    "192.168.2.192"
#define SECRET_MQTT_PORT      1883
#define SECRET_MQTT_USERNAME  "gc_esp32_slave1"
#define SECRET_MQTT_PASSWORD  "CHANGE_ME_LOCAL_MQTT_ESP32_PASSWORD"

#endif // SECRETS_H

