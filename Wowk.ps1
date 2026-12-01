chcp 65001 | Out-Null
$OutputEncoding = [System.Text.Encoding]::UTF8
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
$apiKey = Read-Host "API_Key"
if ([string]::IsNullOrWhiteSpace($apiKey)) {
    Write-Error "API_Key invalid"
    exit 1
}

$headers = @{
    Authorization  = "Bearer $apiKey"
    "Content-Type" = "application/json"
}

# persona loaded from persona.txt
$personaPath = Join-Path $(if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { (Get-Location).Path } else { $PSScriptRoot }) "persona.txt"
if (-not (Test-Path -LiteralPath $personaPath)) {
    Write-Error "persona.txt not found"
    exit 1
}
$persona = [System.IO.File]::ReadAllText($personaPath, [System.Text.Encoding]::UTF8)

# conversation history, kept across turns
$history = @(
    @{ role = "system"; content = $persona }
)

# ===== load core (hot reloadable) =====
$scriptDir = if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { (Get-Location).Path } else { $PSScriptRoot }
$corePath = Join-Path $scriptDir "Wowk.Core.ps1"
function Get-CoreStamp {
    if (-not (Test-Path -LiteralPath $corePath)) { return $null }
    $fi = Get-Item -LiteralPath $corePath
    return "$($fi.LastWriteTimeUtc.Ticks)_$($fi.Length)"
}

$script:coreStamp = Get-CoreStamp
. $corePath
Write-Host "[core] loaded Wowk.Core.ps1" -ForegroundColor DarkCyan

function Test-CoreReload {
    $now = Get-CoreStamp
    if ($now -ne $script:coreStamp) { return $true }
    return $false
}

Write-Host "Type [exit] to quit, [/reload] to reload core..." -ForegroundColor Cyan
while ($true) {
    # hot reload: dot-source core again when it changes
    if (Test-CoreReload) {
        try {
            . $corePath
            $script:coreStamp = Get-CoreStamp
            Write-Host "[core] changed, reloaded" -ForegroundColor DarkCyan
        } catch {
            Write-Warning ("[core] reload failed, using old version: " + $_.Exception.Message)
        }
    }

    Write-Host "you" -NoNewline -ForegroundColor White
    $q = [Console]::ReadLine()
    if ($q -eq "exit") { break }
    if ($q -eq "/reload") {
        try { . $corePath; $script:coreStamp = Get-CoreStamp; Write-Host "[core] manually reloaded" -ForegroundColor DarkCyan }
        catch { Write-Warning ("[core] reload failed: " + $_.Exception.Message) }
        continue
    }
    if ([string]::IsNullOrWhiteSpace($q)) { continue }

    $reply = Invoke-DeepSeekChat -Prompt $q
    if ($reply) {
        Write-Host "DeepSeek: $reply" -ForegroundColor Cyan
    }
}
# by little whale
