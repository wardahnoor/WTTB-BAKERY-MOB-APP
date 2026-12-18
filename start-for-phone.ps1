# Starts the WTTB server (current code on disk) and links the USB-connected phone to it.
# Run:  powershell -ExecutionPolicy Bypass -File D:\Projects\wttbapp\start-for-phone.ps1
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$listening = Get-NetTCPConnection -LocalPort 8787 -State Listen -ErrorAction SilentlyContinue
if ($listening) {
    # Stop an old server so the latest code is always the one running.
    $listening | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    Start-Sleep 2
}
Start-Process powershell -WindowStyle Minimized -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', (Join-Path $PSScriptRoot 'server\start-wttb.ps1'), '-ServerAddress', '127.0.0.1'
Start-Sleep 6
& $adb reverse tcp:8787 tcp:8787
Write-Host 'Server running on 127.0.0.1:8787 and phone linked over USB. Open the WTTB app.'
