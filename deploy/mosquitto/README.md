# Local Mosquitto 2.x Setup — Germination Chamber (Windows)

This directory contains the version-controlled Mosquitto 2.x broker configuration and Access Control List (ACL) for the local Germination Chamber deployment.

> **Security Warning — Plaintext Local Wi-Fi Transport:**  
> Local deployment runs MQTT over TCP port `1883` without TLS. MQTT credentials (`gc_esp32_slave1`) traverse the shared local Wi-Fi network unencrypted. Operate **only** on a trusted local Wi-Fi network (rumah, kampus, kos, router lokal, atau hotspot HP WPA2-PSK 2.4 GHz), restrict Windows Firewall inbound `TCP 1883` strictly to `LocalSubnet` (`Private` profile — set the active Wi-Fi network profile to **Private** in Windows Network Settings), disable WAN exposure, and **never** configure router port forwarding.

---

## 1. Directory & File Layout on Windows

Mosquitto `2.1.2` is installed at `C:\Program Files\Mosquitto\` (`%MOSQUITTO_DIR%`). Runtime data, logs, ACL, and the hashed password file live under `C:\ProgramData\mosquitto\` (outside the Git repository):

```powershell
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\data" | Out-Null
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\log"  | Out-Null

Copy-Item ".\deploy\mosquitto\mosquitto.local.conf" "C:\ProgramData\mosquitto\mosquitto.local.conf" -Force
Copy-Item ".\deploy\mosquitto\acl.conf"             "C:\ProgramData\mosquitto\acl.conf"             -Force
```

`mosquitto.local.conf` uses `listener 1883 0.0.0.0` so Mosquitto serves both `127.0.0.1` (for NestJS loopback) and whatever local IPv4 address the active Wi-Fi network assigns to the laptop (verify via `ipconfig` whenever switching Wi-Fi networks and update `SECRET_MQTT_BROKER` in `esp32script/secrets.h`).

---

## 2. Provision Separate MQTT Accounts (`mosquitto_passwd`)

Create **two** separate accounts with distinct strong passwords (do **not** create a Flutter MQTT account):

1. `gc_esp32_slave1` — used exclusively in `esp32script/secrets.h`
2. `gc_nestjs_backend` — used exclusively in `backend/.env`

```powershell
# Prompts interactively so passwords are not saved in shell history:
& "C:\Program Files\Mosquitto\mosquitto_passwd.exe" -c "C:\ProgramData\mosquitto\mosquitto.passwd" gc_nestjs_backend
& "C:\Program Files\Mosquitto\mosquitto_passwd.exe"    "C:\ProgramData\mosquitto\mosquitto.passwd" gc_esp32_slave1
```

Never commit `mosquitto.passwd` to Git (`*.passwd` and `mosquitto.passwd` are ignored in `.gitignore`).

---

## 3. Activate Windows Service & LocalSubnet Firewall Rule

When running as a Windows Service (`"C:\Program Files\Mosquitto\mosquitto.exe" run`), Mosquitto loads `%MOSQUITTO_DIR%\mosquitto.conf` (`C:\Program Files\Mosquitto\mosquitto.conf`). Run the included Administrator activation script to harden NTFS ACLs, deploy `mosquitto.conf` (preserving `mosquitto.conf.default.bak`), set the active Wi-Fi profile to `Private`, create the `LocalSubnet`-only inbound `TCP 1883` Windows Firewall rule, and start the `mosquitto` service (`Automatic`):

```powershell
# Run in Administrator PowerShell:
powershell -NoProfile -ExecutionPolicy Bypass -File ".\deploy\mosquitto\activate-mosquitto-admin.ps1"
Get-Service mosquitto
```

Do **not** open port `3000` (NestJS) or port `3306`/`33060` (MySQL) in Windows Firewall.

---

## 5. Verification Commands (`mosquitto_sub` / `mosquitto_pub`)

1. **Anonymous rejection (`Connection Refused: not authorised`):**
   ```powershell
   & "C:\Program Files\mosquitto\mosquitto_sub.exe" -h 127.0.0.1 -p 1883 -t "GerminationChamber/#" -C 1
   ```
2. **ESP32 cannot publish `/control` or `slave2/data` (denied by ACL):**
   ```powershell
   & "C:\Program Files\mosquitto\mosquitto_pub.exe" -h 127.0.0.1 -p 1883 -u gc_esp32_slave1 -P "<ESP32_PASS>" -t "GerminationChamber/slave1/control" -m "{}" -q 1
   & "C:\Program Files\mosquitto\mosquitto_pub.exe" -h 127.0.0.1 -p 1883 -u gc_esp32_slave1 -P "<ESP32_PASS>" -t "GerminationChamber/slave2/data" -m "{}" -q 1
   ```
3. **NestJS cannot forge `/data` or `/ack` (denied by ACL):**
   ```powershell
   & "C:\Program Files\mosquitto\mosquitto_pub.exe" -h 127.0.0.1 -p 1883 -u gc_nestjs_backend -P "<BACKEND_PASS>" -t "GerminationChamber/slave1/data" -m "{}" -q 1
   ```
