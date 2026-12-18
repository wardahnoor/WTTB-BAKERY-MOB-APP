param([string]$ServerAddress, [int]$Port = 8787)

$ErrorActionPreference = 'Stop'
$data = Join-Path $PSScriptRoot 'data'
New-Item -ItemType Directory -Path $data -Force | Out-Null
if (-not $ServerAddress) {
    $ServerAddress = Get-NetIPConfiguration | Where-Object IPv4DefaultGateway |
        ForEach-Object { $_.IPv4Address.IPAddress } | Select-Object -First 1
}
if (-not $ServerAddress) { $ServerAddress = '127.0.0.1' }

$envFile = Join-Path $PSScriptRoot '.env'
if (-not (Test-Path -LiteralPath $envFile)) {
    $jwtSecret = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(40))
    $ownerPassword = 'Wttb-' + [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(8))
    @("JWT_SECRET=$jwtSecret", 'OWNER_EMAIL=owner@wttb.test', "OWNER_PASSWORD=$ownerPassword",
        'SUPPORT_EMAIL=wardatriestobake@gmail.com') | Set-Content -LiteralPath $envFile
    @('Email: owner@wttb.test', "Password: $ownerPassword") |
        Set-Content -LiteralPath (Join-Path $data 'owner-login.txt')
}

$node = Get-Command node.exe -ErrorAction SilentlyContinue
if (-not $node) { throw 'Node.js 24 or later is required to start WTTB.' }
$env:WTTB_HOST = $ServerAddress
$env:WTTB_PORT = "$Port"
$env:PORT = "$Port"
$serverUrl = "http://${ServerAddress}:$Port"
$firebaseConfig = Join-Path (Split-Path $PSScriptRoot) 'android/app/google-services.json'
if (-not $env:FIREBASE_PROJECT_ID -and (Test-Path -LiteralPath $firebaseConfig)) {
    $env:FIREBASE_PROJECT_ID = (Get-Content -LiteralPath $firebaseConfig -Raw | ConvertFrom-Json).project_info.project_id
}

$installed = Join-Path $PSScriptRoot 'node_modules\express'
$reference = 'D:\wttb\wttb-backend\node_modules'
if (-not (Test-Path -LiteralPath $installed)) {
    if ($env:FIREBASE_PROJECT_ID) {
        throw 'Run npm install in the server folder to install Firebase Admin before starting WTTB.'
    }
    if (Test-Path -LiteralPath (Join-Path $reference 'express')) {
        $env:NODE_PATH = $reference
    } else {
        throw 'From the server folder, run npm install before starting WTTB.'
    }
}

$modelFolder = Join-Path $data 'ai'
$model = Join-Path $modelFolder 'qwen2.5-0.5b-instruct-q4_k_m.gguf'
$llama = Get-ChildItem (Join-Path $modelFolder 'llama-b13171') -Filter 'llama-server.exe' -Recurse -ErrorAction SilentlyContinue |
    Select-Object -First 1
if ($llama -and (Test-Path -LiteralPath $model)) {
    $env:LLM_URL = 'http://127.0.0.1:8788/v1/chat/completions'
    $env:LLM_MODEL = 'wttb-local'
    try { $modelHealth = Invoke-RestMethod 'http://127.0.0.1:8788/health' -TimeoutSec 2 } catch { $modelHealth = $null }
    if (-not $modelHealth) {
        $modelArgs = @('-m', ('"{0}"' -f $model), '--host', '127.0.0.1', '--port', '8788',
            '-c', '1024', '-t', '3', '--parallel', '1', '--alias', 'wttb-local')
        $launch = @{FilePath=$llama.FullName; WorkingDirectory=$llama.DirectoryName;
            WindowStyle='Hidden'; ArgumentList=$modelArgs;
            RedirectStandardOutput=(Join-Path $data 'model-out.log');
            RedirectStandardError=(Join-Path $data 'model-error.log')}
        Start-Process @launch
    }
}

try { $health = Invoke-RestMethod "$serverUrl/health" -TimeoutSec 2 } catch { $health = $null }
if ($health.service -ne 'WTTB') {
    $launch = @{FilePath=$node.Source; WorkingDirectory=$PSScriptRoot; WindowStyle='Hidden';
        ArgumentList=('"{0}"' -f (Join-Path $PSScriptRoot 'index.js')); PassThru=$true;
        RedirectStandardOutput=(Join-Path $data 'server-out.log');
        RedirectStandardError=(Join-Path $data 'server-error.log')}
    $process = Start-Process @launch
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        Start-Sleep -Milliseconds 500
        try { $health = Invoke-RestMethod "$serverUrl/health" -TimeoutSec 2 } catch { $health = $null }
        if ($health.service -eq 'WTTB' -or $process.HasExited) { break }
    }
    if ($health.service -ne 'WTTB') { throw "The server did not start. Check $data\server-error.log." }
    $process.Id | Set-Content -LiteralPath (Join-Path $data 'server.pid')
}
Write-Output "WTTB server: $serverUrl"
Write-Output "Owner login: $data\owner-login.txt"
