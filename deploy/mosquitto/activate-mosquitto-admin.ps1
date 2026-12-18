#Requires -RunAsAdministrator
$ErrorActionPreference = "Stop"
$adminLog = "C:\ProgramData\mosquitto\log\activate_admin.log"

try {
  "Starting activation at $(Get-Date -Format o)" | Set-Content -Path $adminLog -Encoding UTF8

  $mosqDir     = "C:\Program Files\Mosquitto"
  $mosqExe     = Join-Path $mosqDir "mosquitto.exe"
  $serviceConf = Join-Path $mosqDir "mosquitto.conf"
  $backupConf  = Join-Path $mosqDir "mosquitto.conf.default.bak"
  $stagedConf  = "C:\ProgramData\mosquitto\mosquitto.local.conf"
  $pwPath      = "C:\ProgramData\mosquitto\mosquitto.passwd"
  $aclPath     = "C:\ProgramData\mosquitto\acl.conf"
  $dataDir     = "C:\ProgramData\mosquitto\data"
  $logDir      = "C:\ProgramData\mosquitto\log"
  $ruleName    = "GerminationChamber - Local Mosquitto MQTT (LocalSubnet Only)"

  if (-not (Test-Path $mosqExe))    { throw "Mosquitto binary not found at $mosqExe" }
  if (-not (Test-Path $stagedConf)) { throw "Staged config not found at $stagedConf" }
  if (-not (Test-Path $pwPath))     { throw "Mosquitto password file not found at $pwPath" }
  if (-not (Test-Path $aclPath))    { throw "Mosquitto ACL file not found at $aclPath" }

  # 1. Configure NTFS permissions for SYSTEM service account + Administrators
  & icacls.exe $pwPath /inheritance:r /grant:r "NT AUTHORITY\SYSTEM:(R)" "BUILTIN\Administrators:(F)" | Out-Null
  & icacls.exe $aclPath /grant "NT AUTHORITY\SYSTEM:(R)" "BUILTIN\Administrators:(F)" | Out-Null
  & icacls.exe $dataDir /grant "NT AUTHORITY\SYSTEM:(OI)(CI)F" "BUILTIN\Administrators:(OI)(CI)F" /T | Out-Null
  & icacls.exe $logDir /grant "NT AUTHORITY\SYSTEM:(OI)(CI)F" "BUILTIN\Administrators:(OI)(CI)F" "BUILTIN\Users:(OI)(CI)RX" /T | Out-Null
  "Step 1 (NTFS ACLs) OK" | Add-Content -Path $adminLog -Encoding UTF8

  # 2. Deploy active service configuration to %MOSQUITTO_DIR%\mosquitto.conf (preserve factory backup)
  if ((Test-Path $serviceConf) -and (-not (Test-Path $backupConf))) {
    Copy-Item -Path $serviceConf -Destination $backupConf -Force
  }
  Copy-Item -Path $stagedConf -Destination $serviceConf -Force
  "Step 2 (Deployed mosquitto.conf to MOSQUITTO_DIR) OK" | Add-Content -Path $adminLog -Encoding UTF8

  # 3. Configure Mosquitto Windows Service (Mosquitto service mode requires exact `"mosquitto.exe" run` without extra args)
  $servicePathName = "`"$mosqExe`" run"
  $svcObj = Get-CimInstance -ClassName Win32_Service -Filter "Name='mosquitto'"
  $svcChange = Invoke-CimMethod -InputObject $svcObj -MethodName Change -Arguments @{
    PathName  = $servicePathName
    StartMode = "Automatic"
  }
  if ($svcChange.ReturnValue -ne 0) {
    throw "Failed to update mosquitto Windows Service configuration (ReturnValue=$($svcChange.ReturnValue))"
  }
  "Step 3 (Service PathName + Auto start) OK" | Add-Content -Path $adminLog -Encoding UTF8

  # 4. Set active Wi-Fi connection profile to Private so LocalSubnet rule applies cleanly
  Get-NetConnectionProfile -ErrorAction SilentlyContinue |
    Where-Object { $_.InterfaceAlias -like "Wi-Fi*" -or $_.InterfaceAlias -like "WiFi*" } |
    ForEach-Object {
      if ($_.NetworkCategory -ne "Private") {
        Set-NetConnectionProfile -InterfaceIndex $_.InterfaceIndex -NetworkCategory Private
      }
    }
  "Step 4 (Wi-Fi Private profile) OK" | Add-Content -Path $adminLog -Encoding UTF8

  # 5. Create or replace idempotent Windows Firewall rule (TCP 1883, Private profile, LocalSubnet only)
  Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
  New-NetFirewallRule `
    -DisplayName $ruleName `
    -Direction Inbound `
    -Action Allow `
    -Protocol TCP `
    -LocalPort 1883 `
    -Profile Private `
    -RemoteAddress LocalSubnet `
    -Program $mosqExe | Out-Null
  "Step 5 (Firewall rule) OK" | Add-Content -Path $adminLog -Encoding UTF8

  # 6. Start (or restart) Mosquitto Windows Service
  if ((Get-Service -Name mosquitto).Status -eq "Running") {
    Restart-Service -Name mosquitto -Force
  } else {
    Start-Service -Name mosquitto
  }
  "Step 6 (Mosquitto service Running) OK" | Add-Content -Path $adminLog -Encoding UTF8
  exit 0
} catch {
  ("ERROR: " + $_.Exception.Message) | Add-Content -Path $adminLog -Encoding UTF8
  exit 1
}
