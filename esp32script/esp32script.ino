#include <WiFi.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>

// =====================================================
// WIFI
// =====================================================
const char* ssid = "KOS LANTAI 3";
const char* password = "11223344";

// =====================================================
// MQTT - HIVEMQ
// =====================================================
const char* mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// ESP32 -> Flutter / MQTT
const char* topic_data =
  "GerminationChamber/slave1/data";

// Flutter -> ESP32
const char* topic_control =
  "GerminationChamber/slave1/control";

// =====================================================
// MQTT CLIENT
// =====================================================
WiFiClient espClient;
PubSubClient mqttClient(espClient);

// =====================================================
// TIMER
// =====================================================
unsigned long previousMillis = 0;
const unsigned long interval = 5000; // 5 detik

// =====================================================
// STATUS AKTUATOR
// Nilai awal semua OFF / 0
// Nilai hanya berubah dari MQTT aplikasi
// =====================================================

bool mistMaker = false;
bool blower = false;

int intakeFan = 0;
int exhaustFan = 0;

bool lampu1 = false;
bool lampu2 = false;
bool lampu3 = false;
bool lampu4 = false;
bool lampu5 = false;


// =====================================================
// CONNECT WIFI
// =====================================================
void connectWiFi() {

  Serial.println();
  Serial.println("====================================");
  Serial.println(" CONNECTING WIFI");
  Serial.println("====================================");

  Serial.print("SSID : ");
  Serial.println(ssid);

  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);

  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }

  Serial.println();
  Serial.println();

  Serial.println("====================================");
  Serial.println(" WIFI CONNECTED");
  Serial.println("====================================");

  Serial.print("SSID       : ");
  Serial.println(WiFi.SSID());

  Serial.print("IP Address : ");
  Serial.println(WiFi.localIP());

  Serial.print("RSSI       : ");
  Serial.print(WiFi.RSSI());
  Serial.println(" dBm");

  Serial.println("====================================");
}


// =====================================================
// MQTT CALLBACK
// Menerima kontrol dari Flutter
// =====================================================
void mqttCallback(
  char* topic,
  byte* payload,
  unsigned int length
) {

  Serial.println();
  Serial.println("====================================");
  Serial.println(" MQTT CONTROL RECEIVED");
  Serial.println("====================================");

  Serial.print("Topic : ");
  Serial.println(topic);

  String message = "";

  for (unsigned int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  Serial.print("Data  : ");
  Serial.println(message);

  // ===================================================
  // PARSE JSON
  // ===================================================

  StaticJsonDocument<512> doc;

  DeserializationError error =
    deserializeJson(doc, message);

  if (error) {

    Serial.print("JSON ERROR : ");
    Serial.println(error.c_str());

    return;
  }

  // ===================================================
  // UPDATE AKTUATOR
  // Hanya field yang dikirim yang berubah
  // ===================================================

  if (doc.containsKey("mist_maker")) {
    mistMaker = doc["mist_maker"];
  }

  if (doc.containsKey("blower")) {
    blower = doc["blower"];
  }

  if (doc.containsKey("intakefan")) {

    intakeFan =
      doc["intakefan"].as<int>();

    intakeFan =
      constrain(intakeFan, 0, 100);
  }

  if (doc.containsKey("exhaustfan")) {

    exhaustFan =
      doc["exhaustfan"].as<int>();

    exhaustFan =
      constrain(exhaustFan, 0, 100);
  }

  if (doc.containsKey("lampu1")) {
    lampu1 = doc["lampu1"];
  }

  if (doc.containsKey("lampu2")) {
    lampu2 = doc["lampu2"];
  }

  if (doc.containsKey("lampu3")) {
    lampu3 = doc["lampu3"];
  }

  if (doc.containsKey("lampu4")) {
    lampu4 = doc["lampu4"];
  }

  if (doc.containsKey("lampu5")) {
    lampu5 = doc["lampu5"];
  }


  // ===================================================
  // DEBUG STATUS AKTUATOR
  // ===================================================

  Serial.println();
  Serial.println("--------- STATUS AKTUATOR ---------");

  Serial.print("Mist Maker  : ");
  Serial.println(
    mistMaker ? "ON" : "OFF"
  );

  Serial.print("Blower      : ");
  Serial.println(
    blower ? "ON" : "OFF"
  );

  Serial.print("Intake Fan  : ");
  Serial.print(intakeFan);
  Serial.println(" %");

  Serial.print("Exhaust Fan : ");
  Serial.print(exhaustFan);
  Serial.println(" %");

  Serial.print("Lampu 1     : ");
  Serial.println(
    lampu1 ? "ON" : "OFF"
  );

  Serial.print("Lampu 2     : ");
  Serial.println(
    lampu2 ? "ON" : "OFF"
  );

  Serial.print("Lampu 3     : ");
  Serial.println(
    lampu3 ? "ON" : "OFF"
  );

  Serial.print("Lampu 4     : ");
  Serial.println(
    lampu4 ? "ON" : "OFF"
  );

  Serial.print("Lampu 5     : ");
  Serial.println(
    lampu5 ? "ON" : "OFF"
  );

  Serial.println("-----------------------------------");
}


// =====================================================
// CONNECT MQTT
// =====================================================
void connectMQTT() {

  while (!mqttClient.connected()) {

    Serial.println();
    Serial.println("====================================");
    Serial.println(" CONNECTING HIVEMQ");
    Serial.println("====================================");

    String clientId = "ESP32_Germination_";

    uint64_t chipId =
      ESP.getEfuseMac();

    clientId +=
      String(
        (uint32_t)(chipId & 0xFFFFFFFF),
        HEX
      );

    Serial.print("Client ID : ");
    Serial.println(clientId);

    Serial.print("Broker    : ");
    Serial.println(mqtt_server);

    Serial.print("Port      : ");
    Serial.println(mqtt_port);

    Serial.print("Connecting... ");

    if (mqttClient.connect(clientId.c_str())) {

      Serial.println("CONNECTED");

      // ===============================================
      // SUBSCRIBE CONTROL
      // ===============================================

      mqttClient.subscribe(
        topic_control
      );

      Serial.println();
      Serial.println("MQTT READY");

      Serial.print("Publish   : ");
      Serial.println(topic_data);

      Serial.print("Subscribe : ");
      Serial.println(topic_control);

    } else {

      Serial.println("FAILED");

      Serial.print("MQTT State : ");
      Serial.println(
        mqttClient.state()
      );

      Serial.println(
        "Retry 3 detik..."
      );

      delay(3000);
    }
  }
}


// =====================================================
// SETUP
// =====================================================
void setup() {

  Serial.begin(115200);

  delay(1000);

  Serial.println();
  Serial.println("============================================");
  Serial.println(" GERMINATION CHAMBER");
  Serial.println(" ESP32 + HIVEMQ");
  Serial.println(" SENSOR DUMMY + MQTT CONTROL");
  Serial.println("============================================");

  randomSeed(micros());

  connectWiFi();

  mqttClient.setServer(
    mqtt_server,
    mqtt_port
  );

  mqttClient.setCallback(
    mqttCallback
  );

  mqttClient.setBufferSize(
    2048
  );

  connectMQTT();
}


// =====================================================
// LOOP
// =====================================================
void loop() {

  // ===================================================
  // CHECK WIFI
  // ===================================================

  if (WiFi.status() != WL_CONNECTED) {

    Serial.println(
      "WiFi disconnected..."
    );

    connectWiFi();
  }


  // ===================================================
  // CHECK MQTT
  // ===================================================

  if (!mqttClient.connected()) {

    Serial.println(
      "MQTT disconnected..."
    );

    connectMQTT();
  }

  mqttClient.loop();


  // ===================================================
  // TIMER PUBLISH
  // ===================================================

  unsigned long currentMillis =
    millis();

  if (
    currentMillis - previousMillis
    >= interval
  ) {

    previousMillis =
      currentMillis;


    // =================================================
    // DUMMY SENSOR
    // =================================================

    float suhu1 =
      random(200, 301) / 10.0;

    float suhu2 =
      random(200, 301) / 10.0;

    float kelembaban1 =
      random(700, 951) / 10.0;

    float kelembaban2 =
      random(700, 951) / 10.0;

    int waterLevel =
      random(0, 101);


    // =================================================
    // DUMMY AS7341
    // =================================================

    int F1 =
      random(800, 2001);

    int F2 =
      random(1500, 3501);

    int F3 =
      random(2500, 5001);

    int F4 =
      random(3500, 7001);

    int F5 =
      random(5000, 10001);

    int F6 =
      random(4000, 9001);

    int F7 =
      random(3000, 7001);

    int F8 =
      random(2000, 5001);

    int clearChannel =
      random(10000, 25001);

    int nirChannel =
      random(500, 2001);


    // =================================================
    // BUILD JSON
    // =================================================

    StaticJsonDocument<2048> doc;

    // =================================================
    // GerminationChamber
    // =================================================

    JsonObject chamber =
      doc.createNestedObject(
        "GerminationChamber"
      );

    // =================================================
    // slave1
    // =================================================

    JsonObject slave1 =
      chamber.createNestedObject(
        "slave1"
      );


    // =================================================
    // SENSOR
    // =================================================

    JsonObject sensor =
      slave1.createNestedObject(
        "sensor"
      );

    sensor["suhu1"] =
      suhu1;

    sensor["suhu2"] =
      suhu2;

    sensor["kelembaban1"] =
      kelembaban1;

    sensor["kelembaban2"] =
      kelembaban2;

    sensor["water_level"] =
      waterLevel;


    // =================================================
    // AS7341
    // =================================================

    JsonObject cahaya =
      sensor.createNestedObject(
        "cahaya"
      );

    cahaya["F1_415nm"] =
      F1;

    cahaya["F2_445nm"] =
      F2;

    cahaya["F3_480nm"] =
      F3;

    cahaya["F4_515nm"] =
      F4;

    cahaya["F5_555nm"] =
      F5;

    cahaya["F6_590nm"] =
      F6;

    cahaya["F7_630nm"] =
      F7;

    cahaya["F8_680nm"] =
      F8;

    cahaya["clear"] =
      clearChannel;

    cahaya["nir"] =
      nirChannel;


    // =================================================
    // AKTUATOR
    // =================================================

    JsonObject aktuator =
      slave1.createNestedObject(
        "aktuator"
      );

    aktuator["mist_maker"] =
      mistMaker;

    aktuator["blower"] =
      blower;

    aktuator["intakefan"] =
      intakeFan;

    aktuator["exhaustfan"] =
      exhaustFan;

    aktuator["lampu1"] =
      lampu1;

    aktuator["lampu2"] =
      lampu2;

    aktuator["lampu3"] =
      lampu3;

    aktuator["lampu4"] =
      lampu4;

    aktuator["lampu5"] =
      lampu5;


    // =================================================
    // SERIALIZE JSON
    // =================================================

    char jsonBuffer[1600];

    size_t jsonLength =
      serializeJson(
        doc,
        jsonBuffer,
        sizeof(jsonBuffer)
      );


    // =================================================
    // PUBLISH MQTT
    // =================================================

    bool publishStatus =
      mqttClient.publish(
        topic_data,
        jsonBuffer,
        jsonLength
      );


    // =================================================
    // SERIAL MONITOR
    // =================================================

    Serial.println();
    Serial.println("============================================");
    Serial.println(" MQTT PUBLISH");
    Serial.println("============================================");

    Serial.print("Topic : ");
    Serial.println(topic_data);

    Serial.println();

    Serial.println(jsonBuffer);

    Serial.println();

    if (publishStatus) {

      Serial.println(
        "STATUS : PUBLISH SUCCESS"
      );

    } else {

      Serial.println(
        "STATUS : PUBLISH FAILED"
      );
    }


    // =================================================
    // DEBUG SENSOR
    // =================================================

    Serial.println();
    Serial.println(
      "------------- SENSOR -------------"
    );

    Serial.print("Suhu 1       : ");
    Serial.print(suhu1, 1);
    Serial.println(" C");

    Serial.print("Suhu 2       : ");
    Serial.print(suhu2, 1);
    Serial.println(" C");

    Serial.print("Kelembaban 1 : ");
    Serial.print(kelembaban1, 1);
    Serial.println(" %");

    Serial.print("Kelembaban 2 : ");
    Serial.print(kelembaban2, 1);
    Serial.println(" %");

    Serial.print("Water Level  : ");
    Serial.print(waterLevel);
    Serial.println(" %");


    // =================================================
    // DEBUG AS7341
    // =================================================

    Serial.println();
    Serial.println(
      "------------- AS7341 -------------"
    );

    Serial.print("F1 415nm : ");
    Serial.println(F1);

    Serial.print("F2 445nm : ");
    Serial.println(F2);

    Serial.print("F3 480nm : ");
    Serial.println(F3);

    Serial.print("F4 515nm : ");
    Serial.println(F4);

    Serial.print("F5 555nm : ");
    Serial.println(F5);

    Serial.print("F6 590nm : ");
    Serial.println(F6);

    Serial.print("F7 630nm : ");
    Serial.println(F7);

    Serial.print("F8 680nm : ");
    Serial.println(F8);

    Serial.print("Clear    : ");
    Serial.println(clearChannel);

    Serial.print("NIR      : ");
    Serial.println(nirChannel);


    // =================================================
    // DEBUG AKTUATOR
    // =================================================

    Serial.println();
    Serial.println(
      "------------ AKTUATOR ------------"
    );

    Serial.print("Mist Maker  : ");
    Serial.println(
      mistMaker ? "ON" : "OFF"
    );

    Serial.print("Blower      : ");
    Serial.println(
      blower ? "ON" : "OFF"
    );

    Serial.print("Intake Fan  : ");
    Serial.print(intakeFan);
    Serial.println(" %");

    Serial.print("Exhaust Fan : ");
    Serial.print(exhaustFan);
    Serial.println(" %");

    Serial.print("Lampu 1     : ");
    Serial.println(
      lampu1 ? "ON" : "OFF"
    );

    Serial.print("Lampu 2     : ");
    Serial.println(
      lampu2 ? "ON" : "OFF"
    );

    Serial.print("Lampu 3     : ");
    Serial.println(
      lampu3 ? "ON" : "OFF"
    );

    Serial.print("Lampu 4     : ");
    Serial.println(
      lampu4 ? "ON" : "OFF"
    );

    Serial.print("Lampu 5     : ");
    Serial.println(
      lampu5 ? "ON" : "OFF"
    );

    Serial.println(
      "============================================"
    );
  }
}