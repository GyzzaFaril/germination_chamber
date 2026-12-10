# Local Mosquitto 2.x Setup — Germination Chamber (Windows)

This directory contains the version-controlled Mosquitto 2.x broker configuration and Access Control List (ACL) for the local Germination Chamber deployment.

> **Security Warning — Plaintext LAN Transport:**  
> Initial local deployment runs MQTT over TCP port `1883` without TLS. MQTT credentials (`gc_esp32_slave1`) traverse the Wi-Fi LAN unencrypted. Operate **only** on a dedicated/trusted WPA2-PSK private Wi-Fi network, restrict Windows Firewall inbound `TCP 1883` strictly to the local LAN subnet (`192.168.2.0/24`), disable VPN/WAN exposure, and **never** configure router port forwarding.

---

## 1. Directory & File Layout on Windows

Mosquitto `2.1.2` is installed at `C:\Program Files\mosquitto\`. Store runtime data, logs, and the hashed password file under `C:\ProgramData\mosquitto\` (outside the Git repository):

```powershell
# Run in an elevated (Administrator) PowerShell session:
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\data" | Out-Null
New-Item -ItemType Directory -Force -Path "C:\ProgramData\mosquitto\log"  | Out-Null

Copy-Item ".\deploy\mosquitto\mosquitto.local.conf" "C:\ProgramData\mosquitto\mosquitto.local.conf" -Force
Copy-Item ".\deploy\mosquitto\acl.conf"             "C:\ProgramData\mosquitto\acl.conf"             -Force
```

Verify the LAN IPv4 listener in `C:\ProgramData\mosquitto\mosquitto.local.conf` matches your Windows PC's DHCP-reserved Wi-Fi IPv4 address (recorded baseline: `192.168.2.192`). Binding explicitly to `127.0.0.1` and `192.168.2.192` prevents Mosquitto from listening on VPN/Tailscale interfaces (`100.x.y.z`).

---

## 2. Provision Separate MQTT Accounts (`mosquitto_passwd`)

Create **two** separate accounts with distinct strong passwords (do **not** create a Flutter MQTT account):

1. `gc_esp32_slave1` — used exclusively in `esp32script/secrets.h`
2. `gc_nestjs_backend` — used exclusively in `backend/.env`

```powershell
# Run in Administrator PowerShell (prompts interactively so passwords are not saved in shell history):
& "C:\Program Files\mosquitto\mosquitto_passwd.exe" -c "C:\ProgramData\mosquitto\mosquitto.passwd" gc_nestjs_backend
& "C:\Program Files\mosquitto\mosquitto_passwd.exe"    "C:\ProgramData\mosquitto\mosquitto.passwd" gc_esp32_slave1

# Restrict Windows NTFS ACL on mosquitto.passwd to SYSTEM and Administrators:
icacls "C:\ProgramData\mosquitto\mosquitto.passwd" /inheritance:r /grant:r "SYSTEM:(R)" "Administrators:(F)"
```

Never commit `mosquitto.passwd` to Git (`*.passwd` and `mosquitto.passwd` are ignored in `.gitignore`).

---

## 3. Configure Windows Service (`mosquitto`)

Point the `mosquitto` Windows Service to `C:\ProgramData\mosquitto\mosquitto.local.conf` and start it:

```powershell
# Run in Administrator PowerShell:
sc.exe config mosquitto binPath= "\"C:\Program Files\mosquitto\mosquitto.exe\" run -c \"C:\ProgramData\mosquitto\mosquitto.local.conf\"" start= auto
Start-Service mosquitto
Get-Service mosquitto
```

---

## 4. Windows Defender Firewall Rule (Trusted Local Subnet Only)

Allow inbound `TCP 1883` **only** on the `Private` network profile and **only** from the local Wi-Fi subnet (`192.168.2.0/24`):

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
