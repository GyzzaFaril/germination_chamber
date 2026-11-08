# Spesifikasi Aturan Kontrol Mode AUTO (Deterministic Rule-Based Logic)

**Proyek:** Germination Chamber  
**Dokumen:** `backend/docs/automation-rules-specification.md`  
**Status:** Draf Spesifikasi & Fondasi Logika Deterministik  
**Target Komponen:** Backend NestJS (`src/automation/`)  
**Versi:** 1.0.0  
**Tanggal:** 19 Oktober 2026  

---

## 1. Ringkasan Eksekutif & Batasan Ruang Lingkup

Tahap ini mengimplementasikan **fondasi logika evaluasi mode AUTO berbasis aturan deterministik (rule-based deterministic engine)** yang murni, terisolasi, dan dapat diuji secara mandiri (pure function / side-effect free).

### Batasan Tegas:
1. **Bukan Machine Learning / AI / Decision Tree:** Tidak menggunakan model probabilistik atau inferensi prediktif. Logika bersifat 100% deterministik, dapat diprediksi (*reproducible*), dan dapat diaudit (*traceable*).
2. **Bukan Cloud / AWS:** Dijalankan secara lokal pada lingkungan NestJS.
3. **Tanpa Pembacaan Fisik RS485:** Enam sensor RS485 (water temp, humidity, ORP, EC, pH, turbidity) belum memiliki konfirmasi register/wiring hardware, sehingga evaluasi berpatokan pada sensor lingkungan mikro yang disimulasikan saat ini.
4. **Tanpa Pengaktifan Aktuator Fisik:** `ENABLE_PHYSICAL_ACTUATORS = false` tetap dipertahankan pada firmware.
5. **Tanpa Efek Samping (Side-Effects Free):** Evaluator tidak memanggil MQTT, tidak menulis langsung ke database MySQL, dan tidak mengubah state sistem. Evaluator hanya menerima input snapshot konteks dan mengembalikan kandidat keputusan (`EvaluationDecisionDto`).
6. **Tidak Mengarang Aturan Tanpa Konfirmasi:** Nilai threshold dan relasi aktuator yang belum disepakati dikelompokkan ke dalam daftar pertanyaan klarifikasi. Parameter kontrol dirancang dapat dikonfigurasi melalui `AutomationRulesConfig` dengan nilai default konservatif.

---

## 2. Audit Ketersediaan Field (Setpoint, Telemetri, Aktuator)

Berdasarkan audit kode aktual pada entity, DTO, dan skema database:

### 2.1. Parameter Telemetri Aktual (`TelemetrySnapshotDto`)
| Field Sensor | Tipe Data | Unit | Sumber Data | Status Implementasi | Keterangan |
|---|---|---|---|---|---|
| `suhu1` | `number` | °C | SHT31 Sensor 1 | Tersedia (Simulasi ESP32) | Suhu udara titik 1 |
| `suhu2` | `number` | °C | SHT31 Sensor 2 | Tersedia (Simulasi ESP32) | Suhu udara titik 2 |
| `suhuAvg` | `number` | °C | Kalkulasi ESP32 | **Tersedia & Digunakan** | Rata-rata mikroklimat udara |
| `kelembaban1` | `number` | % RH | SHT31 Sensor 1 | Tersedia (Simulasi ESP32) | Kelembaban udara titik 1 |
| `kelembaban2` | `number` | % RH | SHT31 Sensor 2 | Tersedia (Simulasi ESP32) | Kelembaban udara titik 2 |
| `kelembabanAvg` | `number` | % RH | Kalkulasi ESP32 | **Tersedia & Digunakan** | Rata-rata kelembaban mikroklimat |
| `cahayaRawClear` | `number` | ADC/lux | Sensor Cahaya TCS | Tersedia (Simulasi ESP32) | Nilai intensitas cahaya |
| `waterLevel` | `number` | % (0–100) | Analog/Ultrasonic | **Tersedia & Digunakan** | Level air reservoir mist maker |
| `recordedAt` | `ISO Date` | Timestamp | Timestamp ESP32 / Server | **Tersedia & Digunakan** | Validasi kebaruan data (*freshness*) |
| *6 Sensor RS485* | - | - | RS485 Water Kit | **Belum Tersedia** | Draf arsitektur masa depan |

### 2.2. Parameter Setpoint Aktual (`SetpointResponseDto`)
| Field Setpoint | Tipe Data | Unit | Default | Batas Input Valid | Status Evaluasi AUTO |
|---|---|---|---|---|---|
| `tempSetpoint` | `number` | °C | 28.0 | 15.0 – 40.0 | Target acuan suhu |
| `tempLower` | `number` | °C | 26.0 | 15.0 – 40.0 | **Digunakan**: Ambang batas bawah suhu |
| `tempUpper` | `number` | °C | 30.0 | 15.0 – 40.0 | **Digunakan**: Ambang batas atas suhu |
| `humiditySetpoint` | `number` | % RH | 85 | 30 – 100 | Target acuan kelembaban |
| `humidityLower` | `number` | % RH | 80 | 30 – 100 | **Digunakan**: Pemicu Mist Maker ON |
| `humidityUpper` | `number` | % RH | 90 | 30 – 100 | Ambang batas atas kelembaban |
| `lightSetpoint` | `number` | lux | 7000 | 0 – 65535 | Target acuan pencahayaan |
| `lightLower` | `number` | lux | 6000 | 0 – 65535 | Ambang batas bawah cahaya |
| `lightUpper` | `number` | lux | 8000 | 0 – 65535 | Ambang batas atas cahaya |
| `intakeFanSpeed` | `number` | % | 60 | 0 – 100 | **Digunakan**: Kecepatan default kipas masuk |
| `exhaustFanSpeed`| `number` | % | 50 | 0 – 100 | **Digunakan**: Kecepatan default kipas buang |
| `blowerDelay` | `number` | detik | 60 | 0 – 3600 | *Memerlukan konfirmasi durasi sirkulasi* |
| `mistOff` | `number` | detik | 50 | 0 – 3600 | *Memerlukan konfirmasi durasi istirahat* |

### 2.3. Parameter Aktuator & State Perintah Aktual (`ActuatorCommandState`)
| Field Aktuator | Mode | Perintah Fisik | Domain AUTO/MANUAL | Perilaku Desain AUTO |
|---|---|---|---|---|
| `operatingMode` | Global | N/A | `auto` / `manual` | Jika `manual`, seluruh evaluasi dibypass |
| `mistMaker` | `auto`/`manual` | `boolean` (ON/OFF) | Target Mikroklimat | Dikendalikan oleh `kelembabanAvg` & `waterLevel` |
| `blower` | `auto`/`manual` | `boolean` (ON/OFF) | Target Sirkulasi | Disinkronkan dengan `mistMaker` (kabut mengalir) |
| `intakeFan` | `auto`/`manual` | `number` (0–100%) | Sirkulasi & Termal | Dikendalikan oleh `suhuAvg` & setpoint |
| `exhaustFan` | `auto`/`manual` | `number` (0–100%) | Pembuangan Panas | Dikendalikan oleh `suhuAvg` & setpoint |
| `lampu1` .. `lampu5` | Manual Only | `boolean` (ON/OFF) | **Khusus Manual** | **Selalu dipertahankan**; tidak diubah otomatis |

---

## 3. Matriks Aturan Kontrol Deterministik

### 3.1. Prioritas Failsafe & Interlock Keselamatan
Sebelum aturan kontrol mikroklimat dievaluasi, sistem menjalankan rantai proteksi (*safety interlock chain*) berurutan:

1. **Interlock 1: Chamber Nonaktif (`chamberActive = false`)**  
   - Status: `CHAMBER_INACTIVE`  
   - Keputusan: Tidak ada perubahan (`hasChanges = false`). Semua aktuator mempertahankan status terakhir.

2. **Interlock 2: Telemetri Null / Hilang (`telemetry === null`)**  
   - Status: `FAILSAFE_INVALID_DATA`  
   - Keputusan: Mengamankan aktuator otomatis ke status aman (Mist Maker OFF, Blower OFF, Kipas Intake & Exhaust 20%).

3. **Interlock 3: Data Sensor Kadaluarsa / Stale Telemetry (`now - recordedAt > 30s`)**  
   - Status: `FAILSAFE_STALE`  
   - Keputusan:
     - Mist Maker disetel ke `OFF` (mencegah kabut berlebih saat sensor macet).
     - Blower disetel ke `OFF`.
     - Kipas Intake & Exhaust disetel ke batas sirkulasi aman (`undercoolFanSpeed` = 20%).
     - Aktuator dalam mode manual individu tidak disentuh.

4. **Interlock 4: Sensor Rusak / Nilai di Luar Batas Fisik (*Out-of-Bounds Check*)**  
   - Suhu: Valid jika $0.0^\circ\text{C} \le \text{suhuAvg} \le 60.0^\circ\text{C}$.  
   - Kelembaban: Valid jika $0.0\% \le \text{kelembabanAvg} \le 100.0\%$.  
   - Level Air: Valid jika $0\% \le \text{waterLevel} \le 100\%$.  
   - Pelanggaran memicu status: `FAILSAFE_INVALID_DATA` dan mengalihkan aktuator otomatis ke status aman (*fail-safe shutoff*).

5. **Interlock 5: Setpoint Belum Tersedia (`setpoint === null`)**  
   - Status: `SETPOINT_UNAVAILABLE`  
   - Keputusan: Tidak ada perubahan perintah.

6. **Interlock 6: Bypass Mode Manual Global (`operatingMode === 'manual'`)**  
   - Status: `BYPASS_MANUAL`  
   - Keputusan: Seluruh aktuator diserahkan 100% pada kontrol manual pengguna.

7. **Interlock 7: Proteksi Kering Mist Maker (*Dry-Run Protection*)**  
   - Jika `waterLevel < 20%` ATAU `waterLevel` bernilai `null`/`undefined` (data air tidak terkonfirmasi):
     - Mist Maker dipaksa `OFF` meskipun kelembaban udara sangat rendah.
     - Mencegah kerusakan piezoelektrik transduser ultrasonik akibat ketiadaan air.

---

### 3.2. Logika Mikroklimat & Histeresis Aktuator

Untuk mencegah *flapping* / osilasi frekuensi tinggi (sakelar nyala-mati terlalu cepat), diterapkan histeresis:
- **Toleransi Suhu ($H_{\text{temp}}$):** Default $0.5^\circ\text{C}$.
- **Toleransi Kelembaban ($H_{\text{rh}}$):** Default $2.0\% \text{ RH}$.

#### A. Mist Maker (Humidifier)
- **Kondisi ON:**  
  $$\text{kelembabanAvg} < (\text{humidityLower} - H_{\text{rh}})$$  
  *Syarat mutlak:* $\text{waterLevel} \ge 20\%$ dan bukan `null`/`undefined`.  
  *Aksi:* `mistMakerCommand = true`.
- **Kondisi OFF:**  
  $$\text{kelembabanAvg} \ge (\text{humiditySetpoint} + H_{\text{rh}})$$  
  *Aksi:* `mistMakerCommand = false`.
- **Kondisi Deadband:**  
  $$(\text{humidityLower} - H_{\text{rh}}) \le \text{kelembabanAvg} < (\text{humiditySetpoint} + H_{\text{rh}})$$  
  *Aksi:* Pertahankan status aktif sebelumnya (`mistMakerCommand` tidak berubah), menghasilkan status `HOLD`.

#### B. Blower Sirkulasi
- **Sinkronisasi Mist Maker:**  
  Blower berfungsi meniupkan kabut ultrasonik dari reservoir ke dalam bilik tanaman.
  - Jika `mistMakerCommand === true` $\implies$ `blowerCommand = true`.
  - Jika `mistMakerCommand === false` $\implies$ `blowerCommand = false`.

#### C. Kipas Intake & Kipas Exhaust (Pengendali Termal & Ventilasi)
- **Kondisi Overheat (Suhu Tinggi):**  
  $$\text{suhuAvg} > (\text{tempUpper} + H_{\text{temp}})$$  
  *Aksi:* Kecepatan kedua kipas dinaikkan ke nilai pendinginan maksimal:  
  `intakeFanSpeed = overheatFanSpeed (100%)`  
  `exhaustFanSpeed = overheatFanSpeed (100%)`
- **Kondisi Undercool (Suhu Dingin):**  
  $$\text{suhuAvg} < (\text{tempLower} - H_{\text{temp}})$$  
  *Aksi:* Kecepatan kedua kipas diturunkan ke nilai ventilasi minimum:  
  `intakeFanSpeed = undercoolFanSpeed (20%)`  
  `exhaustFanSpeed = undercoolFanSpeed (20%)`
- **Kondisi Termal Normal:**  
  $$(\text{tempLower} - H_{\text{temp}}) \le \text{suhuAvg} \le (\text{tempUpper} + H_{\text{temp}})$$  
  *Aksi:* Kipas beroperasi pada kecepatan setpoint default pengguna:  
  `intakeFanSpeed = setpoint.intakeFanSpeed`  
  `exhaustFanSpeed = setpoint.exhaustFanSpeed`  
  *Catatan Review:* Transisi kembali ke setpoint normal saat ini bersifat step langsung tanpa deadband pelepasan; hal ini direkomendasikan untuk disepakati agar kipas tidak flapping saat suhu berosilasi di sekitar $T_{\text{upper}} + H_{\text{temp}}$.

#### D. Lampu Tumbuh (Lampu 1 .. Lampu 5)
- Lampu adalah aktuator fotoperiode yang saat ini tidak dikontrol oleh sensor mikro, melainkan oleh operator/peneliti.
- Evaluator AUTO **selalu mempertahankan status manual lampu** (`lampu1Command` s.d. `lampu5Command` tidak disentuh).

#### E. Taksonomi Status Keputusan Evaluator
1. `APPLY_CHANGES`: Perubahan target teridentifikasi dan perlu diaplikasikan ke perangkat.
2. `NO_OP`: Target aktif saat ini identik dengan hasil kalkulasi; tidak ada tindakan yang perlu dikirim.
3. `HOLD`: Parameter sensor berada dalam rentang toleransi deadband histeresis; status aktuator dipertahankan aktif demi kestabilan sistem.
4. `BYPASS_MANUAL`: Evaluasi dilewati karena mode operasi global chamber disetel ke MANUAL.
5. `CHAMBER_INACTIVE`: Evaluasi dilewati karena kabinet dalam status nonaktif.
6. `SETPOINT_UNAVAILABLE`: Evaluasi tidak dapat diproses karena data setpoint belum tersedia.
7. `FAILSAFE_STALE`: Data telemetri kadaluarsa (>30s); aktuator otomatis dialihkan ke status aman.
8. `FAILSAFE_INVALID_DATA`: Data sensor korup, null, atau out-of-bounds; aktuator otomatis dialihkan ke status aman.


## 4. Identifikasi Aturan yang Belum Ditetapkan & Daftar Pertanyaan Klarifikasi

Berikut adalah daftar pertanyaan spesifik yang memerlukan kesepakatan pengguna / *plant physiologist* sebelum tahap integrasi aktif:

| No | Topik | Parameter Terkait | Pertanyaan Klarifikasi Teknis | Rekomendasi Konservatif Saat Ini |
|---|---|---|---|---|
| 1 | **Siklus Istirahat Mist Maker** | `mistOff` & `blowerDelay` | Apakah Mist Maker wajib memiliki siklus on/off periodik (*duty cycle*) saat kelembaban belum tercapai, atau dibiarkan menyala terus menerus hingga batas target tercapai? | Dinyalakan terus hingga target tercapai (dilindungi deadband histeresis). |
| 2 | **Blower Post-Purge Delay** | `blowerDelay` (detik) | Apakah blower sirkulasi harus tetap menyala selama beberapa detik setelah Mist Maker mati guna membersihkan sisa kabut di saluran (*purge*)? | Saat ini mati bersamaan dengan Mist Maker (`sync ON/OFF`). |
| 3 | **Otomatisasi Lampu Berdasarkan Fotoperiode** | `lightSetpoint`, `lampu1..5` | Apakah lampu 1–5 nantinya akan dikontrol berdasarkan jadwal jam (fotoperiode misalnya 16 jam ON / 8 jam OFF) atau sensor intensitas `cahayaRawClear`? | Lampu ditetapkan sebagai **Manual Only** pada tahap ini. |
| 4 | **Diferensial Kipas Intake vs Exhaust** | `intakeFanSpeed`, `exhaustFanSpeed` | Apakah bilik harus memiliki tekanan udara positif atau negatif (apakah kipas exhaust harus berputar lebih cepat dari intake untuk mencegah kebocoran spora/patogen)? | Mengikuti rasio kecepatan setpoint yang dikonfigurasi pengguna. |
| 5 | **Ambang Batas Air Minimum** | `dryRunWaterLevelThreshold` | Apakah batas 20% cukup aman untuk sensor analog level air saat ini, atau ada batasan fisik khusus dari tangki reservoir? | Default disetel pada 20% dengan opsi konfigurasi. |
| 6 | **Tindakan Saat Sensor Stale** | `staleTelemetryTimeoutMs` | Jika ESP32 tidak mengirim telemetri selama >30 detik, apakah kipas harus tetap menyala pelan (20%) untuk respirasi benih atau dimatikan total? | Kipas disetel pelan (20%) dan humidifier dimatikan. |

---

## 5. Arsitektur Komponen `AutomationEvaluatorService`

Komponen dirancang mengikuti prinsip *Pure Functional Architecture*:
```
[ TelemetrySnapshotDto ]
[ SetpointResponseDto  ]  --->  AutomationEvaluatorService.evaluate()  ---> [ EvaluationDecisionDto ]
[ Current ActuatorCmd  ]             (Fungsi Deterministik)                  (hasChanges, proposed, reasons)
[ AutomationRulesConfig]
```

### Karakteristik Desain:
1. **Idempotensi & Anti-Flapping:** Fungsi membandingkan `currentCommands` dengan hasil kalkulasi. Jika tidak ada perbedaan fisik, fungsi mengembalikan `status: 'NO_OP'` dan `hasChanges: false`.
2. **Pencatatan Alasan (*Audit Reasons*):** Setiap perubahan atau penahanan nilai disertai string alasan eksplisit (misal: `INTERLOCK_LOW_WATER_LEVEL`, `HUMIDITY_BELOW_LOWER_BOUND`).
3. **Konfigurabilitas Penuh:** Aturan memiliki konstanta default aman (`DEFAULT_AUTOMATION_RULES`), namun dapat di-*override* per eksekusi jika diperlukan pengujian kondisi khusus.
4. **Terisolasi Dari I/O:** Tidak ada dependensi ke MQTT client, MySQL TypeORM repository, atau timer background.

---

## 6. Struktur File yang Diimplementasikan

- Interface & Rule Config: [automation-rules.interface.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/interfaces/automation-rules.interface.ts)
- Data Transfer Objects: [automation-evaluator.dto.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/dto/automation-evaluator.dto.ts)
- Core Evaluator Service: [automation-evaluator.service.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/automation-evaluator.service.ts)
- NestJS Module: [automation.module.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/automation.module.ts)
- Test Suite (Vitest): [automation-evaluator.service.spec.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/automation/automation-evaluator.service.spec.ts)
- Module Registration: [app.module.ts](file:///c:/Test%20flutter/germination_chamber/backend/src/app.module.ts)
