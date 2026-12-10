# Germination Chamber — Windows Local Network Deployment Guide

This guide documents the complete, cloud-independent local deployment procedure on a single Windows PC hosting **MySQL 8**, **Mosquitto 2.x**, **NestJS Backend**, and the **Flutter Windows Desktop** operator application, communicating with the **ESP32 Chamber Controller** over a trusted private Wi-Fi LAN.

---

## Architecture & Operational Endpoints

```text
ESP32 Chamber Controller (slave1)
  │  MQTT over local 2.4 GHz Wi-Fi (<PC_LAN_IP>:1883, user: gc_esp32_slave1)
  ▼
Mosquitto 2.x Broker (Windows PC)
  │  MQTT loopback (127.0.0.1:1883, user: gc_nestjs_backend)
  ▼
NestJS Backend (http://127.0.0.1:3000/api — loopback ONLY, ApiKeyGuard enabled)
  │  MySQL loopback (127.0.0.1:3306 — loopback ONLY, user: gc_backend@127.0.0.1)
  ▼
MySQL 8.0 Database (germination_chamber)

Flutter Windows Desktop (same Windows PC)
  │  REST API ONLY (http://127.0.0.1:3000/api + in-memory x-api-key; NO direct MQTT)
  ▼
NestJS Backend
```

| Service | Operational Endpoint | Exposure Scope |
|---|---|---|
| **NestJS REST API** | `http://127.0.0.1:3000/api` | Loopback only (`127.0.0.1`) — **NOT** exposed to LAN |
| **Mosquitto (Backend)** | `mqtt://127.0.0.1:1883` | Loopback listener (`gc_nestjs_backend`) |
| **Mosquitto (ESP32)** | `mqtt://<PC_LAN_IP>:1883` *(baseline: `192.168.2.192:1883`)* | Private Wi-Fi LAN listener only (`gc_esp32_slave1`) |
| **MySQL 8.0** | `127.0.0.1:3306` | Loopback only (`127.0.0.1`) — **NEVER** exposed to LAN |

---

## 1. Windows Prerequisites

- **OS:** Windows 10 / 11 (x64) with local Administrator access for initial service and firewall setup.
- **Database:** MySQL Server `8.0.46` (`MySQL80` Windows Service).
- **MQTT Broker:** Eclipse Mosquitto `2.1.2` (`C:\Program Files\mosquitto\`).
- **Backend Runtime:** Node.js LTS (`>= 20.x`) and `npm`.
- **Desktop Client:** Flutter SDK (`3.x` Windows Desktop target) or prebuilt `build\windows\x64\runner\Release\germination_chamber.exe`.
- **Firmware Toolchain:** Arduino IDE / `arduino-cli` with `esp32:esp32` core, `ArduinoJson`, `PubSubClient`, `Adafruit AHTX0`, and `BH1750`.
- **Network:** Dedicated or trusted 2.4 GHz WPA2-PSK Wi-Fi router with a **DHCP static IPv4 reservation** assigned to the Windows PC (recorded baseline IP: `192.168.2.192/24`).

---

## 2. Mosquitto Installation

Verify Mosquitto `2.x` is installed in `C:\Program Files\mosquitto\`:

```powershell
& "C:\Program Files\mosquitto\mosquitto.exe" -h | Select-Object -First 3
```

Create the local data and log directories (outside the Git repository) in an **Administrator PowerShell** session:

```powershell
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\data" | Out-Null
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\log"  | Out-Null
```

---

## 3. Password File Generation

Generate hashed credentials for the **two** separate MQTT principals (`gc_nestjs_backend` and `gc_esp32_slave1`). Do **not** create an account for Flutter:

```powershell
# Run in Administrator PowerShell (interactive prompt avoids storing passwords in history):
& "C:\Program Files\mosquitto\mosquitto_passwd.exe" -c "C:\ProgramData\mosquitto\mosquitto.passwd" gc_nestjs_backend
& "C:\Program Files\mosquitto\mosquitto_passwd.exe"    "C:\ProgramData\mosquitto\mosquitto.passwd" gc_esp32_slave1

# Restrict file permissions to SYSTEM and Administrators:
icacls "C:\ProgramData\mosquitto\mosquitto.passwd" /inheritance:r /grant:r "SYSTEM:(R)" "Administrators:(F)"
```

Ensure the passwords entered above match `MQTT_PASSWORD` in `backend/.env` and `SECRET_MQTT_PASSWORD` in `esp32script/secrets.h`. Never commit `mosquitto.passwd`.

---

## 4. ACL Setup

Copy the least-privilege ACL file into `C:\ProgramData\mosquitto\acl.conf`:

```powershell
Copy-Item ".\deploy\mosquitto\acl.conf" "C:\ProgramData\mosquitto\acl.conf" -Force
```

Enforced permissions:
- `gc_esp32_slave1`: `write` `GerminationChamber/slave1/data` & `GerminationChamber/slave1/ack`; `read` `GerminationChamber/slave1/control`, `/setpoint`, `/mode`.
- `gc_nestjs_backend`: `read` `GerminationChamber/+/data` & `GerminationChamber/+/ack`; `write` `GerminationChamber/+/control`, `/setpoint`, `/mode`.

---

## 5. Mosquitto Service Configuration

1. Review `deploy\mosquitto\mosquitto.local.conf` and confirm the second `listener 1883 <PC_LAN_IP>` line matches your PC's DHCP-reserved Wi-Fi IPv4 (`192.168.2.192`). Explicit IP binding prevents Mosquitto from listening on VPN/Tailscale interfaces.
2. Copy the config and configure the `mosquitto` Windows Service:

```powershell
# Run in Administrator PowerShell:
Copy-Item ".\deploy\mosquitto\mosquitto.local.conf" "C:\ProgramData\mosquitto\mosquitto.local.conf" -Force
sc.exe config mosquitto binPath= "\"C:\Program Files\mosquitto\mosquitto.exe\" run -c \"C:\ProgramData\mosquitto\mosquitto.local.conf\"" start= auto
Restart-Service mosquitto
Get-Service mosquitto
```

---

## 6. Windows Firewall Configuration

Set the Windows Wi-Fi connection profile to **Private**, then allow inbound `TCP 1883` **only** from the local subnet (`192.168.2.0/24`). Do **not** open ports `3000`, `3306`, or `33060`:

```powershell
# Run in Administrator PowerShell:
New-NetFirewallRule `
  -DisplayName "GerminationChamber - Local Mosquitto MQTT (LAN Only)" `
  -Direction Inbound `
  -Action Allow `
  -Protocol TCP `
  -LocalPort 1883 `
  -Profile Private `
  -RemoteAddress 192.168.2.0/24 `
  -Program "C:\Program Files\mosquitto\mosquitto.exe"
```

---

## 7. MySQL Configuration (Loopback-Only Hardening)

Edit `C:\ProgramData\MySQL\MySQL Server 8.0\my.ini` under `[mysqld]` as Administrator so both classic MySQL (`3306`) and X Protocol (`33060`) bind strictly to `127.0.0.1`:

```ini
[mysqld]
bind-address = 127.0.0.1
mysqlx-bind-address = 127.0.0.1
```

Restart `MySQL80` and verify loopback-only listeners:

```powershell
# Run in Administrator PowerShell:
Restart-Service MySQL80
netstat -ano | Select-String ":3306"
# Expected: ONLY 127.0.0.1:3306 and 127.0.0.1:33060 LISTENING (no 0.0.0.0 or [::])
```

---

## 8. MySQL Runtime Account Setup (`gc_backend@127.0.0.1`)

Create a dedicated least-privilege runtime user restricted to `127.0.0.1` with DML-only permissions (`SELECT, INSERT, UPDATE, DELETE` — no `DROP`, `ALTER`, `SUPER`, or `GRANT`):

```sql
-- Execute as MySQL root administrator on localhost:
CREATE USER IF NOT EXISTS 'gc_backend'@'127.0.0.1'
  IDENTIFIED BY '<REPLACE_WITH_DB_PASSWORD_FROM_BACKEND_ENV>';

GRANT SELECT, INSERT, UPDATE, DELETE
  ON `germination_chamber`.*
  TO 'gc_backend'@'127.0.0.1';

FLUSH PRIVILEGES;
```

---

## 9. Database Backup Procedure

Always create a timestamped full SQL backup before applying any migration or maintenance:

```powershell
$ts = Get-Date -Format "yyyyMMdd_HHmmss"
New-Item -ItemType Directory -Force -Path "C:\Backups\germination_chamber" | Out-Null
& "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqldump.exe" `
  -h 127.0.0.1 -P 3306 -u root -p `
  --single-transaction --routines --triggers `
  germination_chamber > "C:\Backups\germination_chamber\germination_chamber_$ts.sql"
```

Verify the `.sql` dump file is non-empty before proceeding.

---

## 10. Migration Procedure

Check currently applied migrations in `germination_chamber`:

```sql
SELECT id, migration_name, executed_at FROM germination_chamber._migrations ORDER BY id ASC;
```

After completing Section 9 backup and receiving explicit operator approval, apply any pending sequential migration (specifically `006_independent_actuator_modes_and_telemetry.sql` if operational schema is at `005`) using the administrative MySQL account:

```powershell
Get-Content ".\backend\src\database\migrations\006_independent_actuator_modes_and_telemetry.sql" -Raw |
  & "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -h 127.0.0.1 -P 3306 -u root -p germination_chamber
```

*(Rollback file `006_independent_actuator_modes_and_telemetry.rollback.sql` is available if reversion to `005` is ever required).*

---

## 11. NestJS Environment Configuration

Copy `backend\.env.example` to `backend\.env` (gitignored) and set all operational secrets:

```dotenv
HOST=127.0.0.1
PORT=3000
API_KEY=<STRONG_RANDOM_LOCAL_API_KEY>
CORS_ORIGINS=http://127.0.0.1:3000,http://localhost:3000

DB_HOST=127.0.0.1
DB_PORT=3306
DB_USERNAME=gc_backend
DB_PASSWORD=<STRONG_LOCAL_MYSQL_GC_BACKEND_PASSWORD>
DB_DATABASE=germination_chamber

MQTT_ENABLED=true
MQTT_BROKER_PROTOCOL=mqtt
MQTT_BROKER_HOST=127.0.0.1
MQTT_BROKER_PORT=1883
MQTT_CLIENT_ID=germination-chamber-backend
MQTT_USERNAME=gc_nestjs_backend
MQTT_PASSWORD=<STRONG_LOCAL_MQTT_BACKEND_PASSWORD>
MQTT_TOPIC_TELEMETRY=GerminationChamber/+/data
```

Startup validation (`validateOperationalEnvironment`) aborts startup if `HOST` or `DB_HOST` is non-loopback, if `DB_USERNAME=root`, if `API_KEY` is missing, or if `MQTT_BROKER_HOST` is missing or points to a public broker.

---

## 12. NestJS Production Build and Startup

```powershell
Set-Location .\backend
npm ci
npm run build
npm run start:prod
```

Verify startup logs show:
- `MySQL connection pool initialized successfully (127.0.0.1:3306/germination_chamber)`
- `Terhubung ke broker MQTT. Mendaftar langganan: GerminationChamber/+/data, GerminationChamber/+/ack`
- `NestJS local backend listening strictly on http://127.0.0.1:3000/api`

---

## 13. Flutter Windows Build and Startup

1. Build the Windows release executable from the repository root:
   ```powershell
   flutter build windows
   ```
2. Launch `build\windows\x64\runner\Release\germination_chamber.exe`.
3. Open **Settings → Server & Authentication**:
   - Confirm **Active Base URL** is `http://127.0.0.1:3000/api` and **Transport Mode** is `REST-Only via NestJS (Direct Flutter MQTT Disabled)`.
   - Enter the local `API_KEY` (matching `backend/.env`) and click **Apply Session Key**, then click **Test Connection**.
   - Note: The API Key is stored **only in RAM** for the active process and must be re-entered each time the Flutter application is restarted.

---

## 14. ESP32 Broker Configuration

1. Copy `esp32script\secrets.example.h` to `esp32script\secrets.h` (gitignored) and configure:
   - `SECRET_WIFI_SSID` / `SECRET_WIFI_PASSWORD`: Local 2.4 GHz WPA2 Wi-Fi credentials.
   - `SECRET_MQTT_BROKER`: `"192.168.2.192"` (your Windows PC's DHCP-reserved LAN IPv4).
   - `SECRET_MQTT_PORT`: `1883`.
   - `SECRET_MQTT_USERNAME`: `"gc_esp32_slave1"`.
   - `SECRET_MQTT_PASSWORD`: Password matching `mosquitto_passwd` for `gc_esp32_slave1`.
2. **Safety Check:** Verify `#define ENABLE_PHYSICAL_ACTUATORS false` in `esp32script\esp32script.ino` (line 60) during all network and dry-run commissioning tests.
3. Compile without flashing to verify configuration:
   ```powershell
   arduino-cli compile --fqbn esp32:esp32:esp32 esp32script
   ```
   *(Flashing to physical ESP32 hardware requires explicit operator approval).*

---

## 15. Troubleshooting

- **ESP32 logs `MQTT State: 5` (`MQTT_CONNECT_UNAUTHORIZED`):** Check `SECRET_MQTT_USERNAME` (`gc_esp32_slave1`) and `SECRET_MQTT_PASSWORD` in `esp32script/secrets.h` against `C:\ProgramData\mosquitto\mosquitto.passwd`.
- **ESP32 logs `MQTT State: -2` (`MQTT_CONNECT_FAILED`):** Verify Windows PC IPv4 (`ipconfig`) matches `SECRET_MQTT_BROKER` and `mosquitto.local.conf`, confirm Windows network profile is `Private`, confirm Firewall rule for `TCP 1883` (`192.168.2.0/24`) is enabled, and confirm Wi-Fi router AP/Client Isolation is disabled.
- **ESP32 logs `WL_NO_SSID_AVAIL`:** ESP32 supports **2.4 GHz** Wi-Fi only; ensure the router broadcasts a 2.4 GHz WPA2-PSK SSID.
- **Flutter control/setpoint actions fail with `401`:** Re-enter the session `x-api-key` in **Settings → Server & Authentication** (keys clear from RAM on app restart).
- **NestJS refuses to start:** Read the `[STARTUP VALIDATION FAILED]` output; verify `HOST=127.0.0.1`, `DB_USERNAME=gc_backend` (not `root`), non-empty `API_KEY`, and `MQTT_BROKER_HOST=127.0.0.1`.

---

## 16. Service Startup Order

Always start components in this exact sequence:

1. **MySQL (`MySQL80`)** — `Start-Service MySQL80`
2. **Mosquitto (`mosquitto`)** — `Start-Service mosquitto`
3. **NestJS Backend** — `npm run start:prod` (in `backend\`)
4. **ESP32 Controller** — Power on chamber controller (in Dry-Run mode until hardware commissioning is approved)
5. **Flutter Windows Application** — Launch `germination_chamber.exe` and enter session `x-api-key`

---

## 17. Safe Shutdown Procedure

1. If any actuator is in `MANUAL` mode, command actuators to safe `OFF` / `0%` (or return to `AUTO` mode) from Flutter, then close Flutter (`germination_chamber.exe`) — this automatically wipes the in-memory `x-api-key`.
2. Power down or disconnect ESP32 if chamber operation is ending (otherwise ESP32 continues safe autonomous local control).
3. Stop NestJS gracefully (`Ctrl+C`) so `enableShutdownHooks()` closes MQTT and MySQL pools cleanly.
4. If shutting down services manually: `Stop-Service mosquitto`, then `Stop-Service MySQL80`.

---

## 18. Recovery Procedure When the PC Restarts

1. **During PC Reboot:** ESP32 automatically continues its non-blocking autonomous local `AUTO` control and safety interlocks (AHT20/BH1750/Soil sampling, Mist Maker max-ON/cooldown, overtemperature fan override) while retrying MQTT with exponential backoff (`5s` → `60s`).
2. **After Windows Boots:**
   - Verify `MySQL80` and `mosquitto` services are `Running` (`Get-Service MySQL80, mosquitto`).
   - Confirm the PC received its DHCP-reserved LAN IPv4 (`ipconfig`).
   - Start NestJS (`cd backend; npm run start:prod`). ESP32 will reconnect automatically within `<= 60` seconds and resume 5-second telemetry.
   - Launch `germination_chamber.exe` and re-enter the session `x-api-key` in **Settings → Server & Authentication**.

---

## 19. Security Limitations of Local Plaintext MQTT / HTTP

- **Mosquitto (`TCP 1883`):** While anonymous access is disabled and per-principal topic ACLs are enforced, MQTT over TCP `1883` does not use TLS encryption; `gc_esp32_slave1` credentials and telemetry payloads travel in plaintext over local Wi-Fi frames.
- **NestJS (`HTTP 3000`) & MySQL (`TCP 3306`):** Bound strictly to `127.0.0.1` loopback on the host PC, so neither `x-api-key` nor MySQL traffic ever leaves the Windows kernel loopback interface onto the Wi-Fi LAN.
- **Single Shared Operator Key:** `ApiKeyGuard` uses a single static server `API_KEY` suitable for one trusted local operator on the host PC (held in RAM only on Flutter), not multi-user role-based auditing.

---

## 20. Keeping the Host PC on the Trusted Private LAN

- Connect the Windows PC and ESP32 **only** to a private, WPA2-PSK (or WPA2/WPA3 transitional) Wi-Fi network under operator control — never to public/guest hotspots.
- Keep Windows Network Profile set to **Private** on the trusted SSID and **Public** (blocking all inbound rules) on any untrusted network.
- Configure a **DHCP static IP reservation** on the router for the Windows PC's Wi-Fi MAC address so `<PC_LAN_IP>` remains constant.
- Keep router **UPnP** and **WAN Port Forwarding** disabled for ports `1883`, `3000`, `3306`, and `33060`.
- Keep Mosquitto bound explicitly to `127.0.0.1` and `<PC_LAN_IP>` (`192.168.2.192`) so overlay/VPN adapters (e.g., Tailscale `100.x.y.z`) cannot reach the MQTT broker.
