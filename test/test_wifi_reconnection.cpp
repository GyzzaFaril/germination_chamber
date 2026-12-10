#include <iostream>
#include <cassert>
#include <cstring>
#include <string>

// Fixture kredensial pengujian (tanpa kredensial asli di source control)
#ifndef WIFI_SSID
#define WIFI_SSID "TEST_CHAMBER_SSID"
#define WIFI_PASSWORD "TEST_CHAMBER_PASSWORD"
#endif

// Enum wl_status_t persis seperti di Arduino WiFi.h
typedef enum {
  WL_NO_SHIELD = 255,
  WL_IDLE_STATUS = 0,
  WL_NO_SSID_AVAIL = 1,
  WL_SCAN_COMPLETED = 2,
  WL_CONNECTED = 3,
  WL_CONNECT_FAILED = 4,
  WL_CONNECTION_LOST = 5,
  WL_DISCONNECTED = 6
} wl_status_t;

// Helper persis dari esp32script.ino
const char* getWiFiStatusName(wl_status_t status) {
  switch (status) {
    case WL_IDLE_STATUS:     return "WL_IDLE_STATUS (Menunggu proses)";
    case WL_NO_SSID_AVAIL:   return "WL_NO_SSID_AVAIL (SSID tidak ditemukan / di luar jangkauan)";
    case WL_SCAN_COMPLETED:  return "WL_SCAN_COMPLETED (Pemindaian selesai)";
    case WL_CONNECTED:       return "WL_CONNECTED (Terhubung)";
    case WL_CONNECT_FAILED:  return "WL_CONNECT_FAILED (Autentikasi gagal / Password salah)";
    case WL_CONNECTION_LOST: return "WL_CONNECTION_LOST (Koneksi terputus dari AP)";
    case WL_DISCONNECTED:    return "WL_DISCONNECTED (Terputus / Belum terhubung)";
    default:                 return "WL_UNKNOWN (Status tidak dikenal)";
  }
}

// Simulasi lingkungan mock WiFi
struct MockWiFi {
  wl_status_t currentStatus = WL_IDLE_STATUS;
  int beginCallCount = 0;
  int disconnectCallCount = 0;
  std::string lastSsid;
  std::string lastPassword;

  void begin(const char* s, const char* p) {
    beginCallCount++;
    lastSsid = s ? s : "";
    lastPassword = p ? p : "";
  }

  void disconnect(bool wifioff = false) {
    disconnectCallCount++;
  }

  wl_status_t status() {
    return currentStatus;
  }
};

static MockWiFi g_mockWiFi;

// Simulasi logika maintainWiFiConnection persis seperti esp32script.ino
unsigned long s_lastWiFiAttemptMillis = 0;
unsigned long s_wifiConnectStartMillis = 0;
const unsigned long S_WIFI_RETRY_INTERVAL = 10000;
const unsigned long S_WIFI_CONNECT_TIMEOUT = 15000;
bool s_wifiWasConnected = false;
bool s_wifiIsConnecting = false;

const char* s_ssid = WIFI_SSID;
const char* s_password = WIFI_PASSWORD;

void simulateMaintainWiFi(unsigned long currentMillis) {
  wl_status_t status = g_mockWiFi.status();

  if (status == WL_CONNECTED) {
    if (!s_wifiWasConnected) {
      s_wifiWasConnected = true;
      s_wifiIsConnecting = false;
    }
    return;
  }

  if (s_wifiWasConnected) {
    s_wifiWasConnected = false;
    s_wifiIsConnecting = false;
    s_lastWiFiAttemptMillis = currentMillis;
    g_mockWiFi.disconnect(false);
    return;
  }

  if (s_wifiIsConnecting) {
    if (status == WL_CONNECT_FAILED) {
      s_wifiIsConnecting = false;
      s_lastWiFiAttemptMillis = currentMillis;
      g_mockWiFi.disconnect(false);
      return;
    }

    if (status == WL_NO_SSID_AVAIL) {
      s_wifiIsConnecting = false;
      s_lastWiFiAttemptMillis = currentMillis;
      g_mockWiFi.disconnect(false);
      return;
    }

    if (currentMillis - s_wifiConnectStartMillis >= S_WIFI_CONNECT_TIMEOUT) {
      s_wifiIsConnecting = false;
      s_lastWiFiAttemptMillis = currentMillis;
      g_mockWiFi.disconnect(false);
      return;
    }

    // Sedang connecting: JANGAN panggil begin!
    return;
  }

  if (s_lastWiFiAttemptMillis != 0 && (currentMillis - s_lastWiFiAttemptMillis < S_WIFI_RETRY_INTERVAL)) {
    return;
  }

  s_lastWiFiAttemptMillis = currentMillis;
  s_wifiConnectStartMillis = currentMillis;
  s_wifiIsConnecting = true;

  g_mockWiFi.disconnect(false);
  g_mockWiFi.begin(s_ssid, s_password);
}

// Simulasi MQTT check guard
bool simulateMQTTCheck() {
  if (g_mockWiFi.status() != WL_CONNECTED) {
    return false; // MQTT guard: ditolak jika Wi-Fi belum connected
  }
  return true; // Wi-Fi connected, MQTT boleh connect
}

static int g_testCount = 0;
static int g_passCount = 0;

#define ASSERT_TEST(cond, msg) do { \
  g_testCount++; \
  if (cond) { \
    g_passCount++; \
    std::cout << "PASS: " << msg << std::endl; \
  } else { \
    std::cerr << "FAIL [LINE " << __LINE__ << "]: " << msg << std::endl; \
  } \
} while(0)

int main() {
  std::cout << "========================================" << std::endl;
  std::cout << " RUNNING WIFI RECONNECTION UNIT TESTS   " << std::endl;
  std::cout << " STAGE 7.4.3: NON-BLOCKING & FAILSAFE   " << std::endl;
  std::cout << "========================================" << std::endl;

  // Test 1: Verifikasi Kredensial Fixture
  ASSERT_TEST(std::string(WIFI_SSID) == "TEST_CHAMBER_SSID", "WIFI_SSID fixture assigned");
  ASSERT_TEST(std::string(WIFI_PASSWORD) == "TEST_CHAMBER_PASSWORD", "WIFI_PASSWORD fixture assigned");
  ASSERT_TEST(std::string(s_ssid) == "TEST_CHAMBER_SSID", "s_ssid variable correctly assigned");
  ASSERT_TEST(std::string(s_password) == "TEST_CHAMBER_PASSWORD", "s_password variable correctly assigned");

  // Test 2: Inisiasi koneksi pertama pada t = 1000
  g_mockWiFi.currentStatus = WL_DISCONNECTED;
  simulateMaintainWiFi(1000);
  ASSERT_TEST(g_mockWiFi.beginCallCount == 1, "First WiFi.begin() called");
  ASSERT_TEST(g_mockWiFi.lastSsid == "TEST_CHAMBER_SSID", "WiFi.begin received fixture SSID");
  ASSERT_TEST(s_wifiIsConnecting == true, "s_wifiIsConnecting is true during connection");
  ASSERT_TEST(simulateMQTTCheck() == false, "MQTT rejected while Wi-Fi is connecting");

  // Test 3: Selama connecting (t = 2000 s/d 14000), WiFi.begin() TIDAK BOLEH dipanggil lagi
  for (unsigned long t = 2000; t <= 14000; t += 1000) {
    simulateMaintainWiFi(t);
  }
  ASSERT_TEST(g_mockWiFi.beginCallCount == 1, "WiFi.begin() NOT called repeatedly while connecting (No error 'sta is connecting')");
  ASSERT_TEST(s_wifiIsConnecting == true, "Still in connecting state within 15s timeout");
  ASSERT_TEST(simulateMQTTCheck() == false, "MQTT remains blocked while connecting");

  // Test 4: Timeout tercapai pada t = 16500 (15.5s > 15s)
  simulateMaintainWiFi(16500);
  ASSERT_TEST(s_wifiIsConnecting == false, "s_wifiIsConnecting reset to false upon timeout");
  ASSERT_TEST(g_mockWiFi.disconnectCallCount >= 2, "WiFi.disconnect() called on timeout to reset STA state");
  ASSERT_TEST(g_mockWiFi.beginCallCount == 1, "WiFi.begin() was NOT called on timeout");

  // Test 5: Dalam periode cooldown retry (t = 17000 s/d 25000 < 16500 + 10000 = 26500)
  for (unsigned long t = 17000; t <= 26000; t += 1000) {
    simulateMaintainWiFi(t);
  }
  ASSERT_TEST(g_mockWiFi.beginCallCount == 1, "WiFi.begin() NOT called during 10s retry cooldown");

  // Test 6: Setelah cooldown retry berakhir (t = 27000 > 26500)
  simulateMaintainWiFi(27000);
  ASSERT_TEST(g_mockWiFi.beginCallCount == 2, "Second WiFi.begin() retry called cleanly after cooldown");
  ASSERT_TEST(s_wifiIsConnecting == true, "s_wifiIsConnecting set to true for second attempt");

  // Test 7: Kegagalan eksplisit (WL_CONNECT_FAILED) pada t = 28000
  g_mockWiFi.currentStatus = WL_CONNECT_FAILED;
  simulateMaintainWiFi(28000);
  ASSERT_TEST(s_wifiIsConnecting == false, "WL_CONNECT_FAILED cancels connecting state immediately");
  ASSERT_TEST(g_mockWiFi.beginCallCount == 2, "WiFi.begin() NOT called on WL_CONNECT_FAILED");

  // Test 8: Retry setelah cooldown kegagalan pada t = 39000 (28000 + 11000)
  g_mockWiFi.currentStatus = WL_DISCONNECTED;
  simulateMaintainWiFi(39000);
  ASSERT_TEST(g_mockWiFi.beginCallCount == 3, "Third WiFi.begin() attempt initiated after failure cooldown");

  // Test 9: Koneksi berhasil (WL_CONNECTED) pada t = 41000
  g_mockWiFi.currentStatus = WL_CONNECTED;
  simulateMaintainWiFi(41000);
  ASSERT_TEST(s_wifiWasConnected == true, "s_wifiWasConnected is true on WL_CONNECTED");
  ASSERT_TEST(s_wifiIsConnecting == false, "s_wifiIsConnecting is false on WL_CONNECTED");
  ASSERT_TEST(simulateMQTTCheck() == true, "MQTT connection allowed now that Wi-Fi is connected");

  // Test 10: Siklus loop saat sudah connected tidak memanggil WiFi.begin()
  simulateMaintainWiFi(45000);
  simulateMaintainWiFi(50000);
  ASSERT_TEST(g_mockWiFi.beginCallCount == 3, "No begin calls while comfortably connected");
  ASSERT_TEST(simulateMQTTCheck() == true, "MQTT connection still allowed");

  // Test 11: Koneksi Wi-Fi terputus pada t = 55000
  g_mockWiFi.currentStatus = WL_CONNECTION_LOST;
  simulateMaintainWiFi(55000);
  ASSERT_TEST(s_wifiWasConnected == false, "Disconnect detected, s_wifiWasConnected set to false");
  ASSERT_TEST(simulateMQTTCheck() == false, "MQTT immediately blocked upon Wi-Fi disconnect");

  // Test 12: Deskripsi status Wi-Fi human readable
  ASSERT_TEST(std::string(getWiFiStatusName(WL_CONNECTED)).find("Terhubung") != std::string::npos, "WL_CONNECTED description correct");
  ASSERT_TEST(std::string(getWiFiStatusName(WL_CONNECT_FAILED)).find("Autentikasi gagal") != std::string::npos, "WL_CONNECT_FAILED description correct");
  ASSERT_TEST(std::string(getWiFiStatusName(WL_NO_SSID_AVAIL)).find("tidak ditemukan") != std::string::npos, "WL_NO_SSID_AVAIL description correct");

  std::cout << "========================================" << std::endl;
  std::cout << " RESULTS: " << g_passCount << " / " << g_testCount << " PASSED" << std::endl;
  std::cout << "========================================" << std::endl;

  return (g_passCount == g_testCount) ? 0 : 1;
}
