# HARDWARE REFERENCE — Germination Chamber Prototype v2

## 1. Pemetaan Pin GPIO ESP32 (`esp32script/esp32script.ino:48-76`)
| Komponen | GPIO | Tipe Driver / Antarmuka | Polaritas & Parameter | Kondisi Aman (Boot / Dry-Run / OFF) |
|---|---:|---|---|---|
| **I2C SDA** | `21` | Bus I2C (`100 kHz`) | AHT20 (`0x38`) & BH1750 (`0x23`) | Non-blocking I2C recovery |
| **I2C SCL** | `22` | Bus I2C (`100 kHz`) | Clock I2C | - |
| **Soil Moisture v1.2** | `34` | `ADC1` Input-Only (`12-bit`, `ADC_11db`) | Raw ADC `0–4095`; persentase `null` (belum dikalibrasi) | Aman digunakan bersama Wi-Fi (`ADC1`) |
| **Mist Maker** | `26` | Relay 2-Ch 5V Optoisolator (CH1) | **Active-LOW** (`LOW = ON`, `HIGH = OFF`) | `HIGH` (Relay de-energized / OFF) |
| **LED Heater** | `27` | Relay 2-Ch 5V Optoisolator (CH2) | **Active-LOW** (`LOW = ON`, `HIGH = OFF`) | `HIGH` (Relay de-energized / OFF) |
| **Fan Group** | `18` | Dual MOSFET Trigger Switch PWM | **Active-HIGH** (`5 kHz`, `8-bit` `0..255`, 1 grup kipas) | `LOW` / Duty `0` (`0%` OFF) |

> **Catatan Penting Hardware:**
> - **Fan Group** adalah **satu kanal PWM bersama** pada `GPIO 18` yang mengendalikan Intake + Exhaust Fan sekaligus (bukan dua kanal PWM terpisah).
> - **BH1750** dan **Soil Moisture v1.2** hanya berfungsi sebagai sensor monitoring; keduanya **tidak** menggerakkan aktuator (`auto_evaluator.h:52-56`).

## 2. Parameter Kontrol Default & Safety (`chamber_config.h:220-256`, `auto_evaluator.h:123-137`)
- **Suhu (AHT20 → LED Heater & Fan Group):**
  - `tempLower = 26.0 °C` (LED Heater ON di `AUTO` saat `< 26.0 °C`)
  - `tempSetpoint = 28.0 °C` (LED Heater OFF di `AUTO` saat `>= 28.0 °C`)
  - `tempUpper = 30.0 °C` (Fan Cooling `100%` aktif saat `>= 30.0 °C`, lepas pada `<= 29.5 °C` dengan histeresis `0.5 °C`)
  - Overtemperature Safety Override: `tempUpper + 2.0 °C` (`32.0 °C`) atau batas keras `40.0 °C` → paksa LED Heater `OFF` & Fan `100%` (mengalahkan mode `MANUAL`).
- **Kelembapan Udara (AHT20 → Mist Maker & Fan Purge):**
  - `humidityLower = 80.0 %` (Mist Maker ON di `AUTO` saat `< 80.0 %`)
  - `humiditySetpoint = 85.0 %` (Mist Maker OFF di `AUTO` saat `>= 85.0 %`)
  - `humidityUpper = 90.0 %` + histeresis `2.0 %` (`> 92.0 %` memicu `DEHUMIDIFYING`: Fan `100%`, Mist Maker & LED Heater ditahan `OFF`).
- **Kecepatan Fan Group (`0–100%` → Duty `0–255`):**
  - Normal sirkulasi `AUTO`: `30%` (`duty = 77`)
  - Cooling / Dehumidifying / Overtemp: `100%` (`duty = 255`)
  - Failsafe sensor AHT20 invalid/stale (`> 30 detik`): `30%`, LED Heater & Mist Maker dipaksa `OFF`.
  - Transisi `AUTO → MANUAL`: target manual Fan wajib diinisialisasi ke **`0%`**.
- **Proteksi Mist Maker (Berlaku di `AUTO` maupun `MANUAL`):**
  - Durasi ON kontinu maksimum default: `60 detik` (rentang valid `5–600 detik`).
  - Durasi cooldown wajib setelah OFF: `120 detik` (rentang valid `0–3600 detik`).
  - Anti-auto-restart di `MANUAL`: saat batas durasi ON tercapai di `MANUAL`, `manualMistTargetReset = true` mereset target manual ke `OFF` agar tidak menyala sendiri seusai cooldown (`esp32script.ino:440-442`).

## 3. Physical Output Gate (`esp32script/esp32script.ino:60`)
```cpp
#define ENABLE_PHYSICAL_ACTUATORS false
```
- Selama bernilai `false`, `setupSafeActuatorPins()` tidak mengaktifkan LEDC PWM dan `writeRelayPinSafe()` / `writeFanPwmDuty()` selalu menulis level aman OFF ke GPIO 26, 27, dan 18.
- Perubahan ke `true` dan flashing ke ESP32 hanya boleh dilakukan setelah seluruh blocker infrastruktur lokal selesai dan disetujui secara eksplisit oleh pemilik project.
