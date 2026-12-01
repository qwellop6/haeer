
$scriptDir = if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) { (Get-Location).Path } else { $PSScriptRoot }
$script:memoryBackupPath = Join-Path $scriptDir "memory.json.bak"
$script:memoryPath = Join-Path $scriptDir "memory.json"

function Backup-MemoryFile {
    try {
        if (-not (Test-Path -LiteralPath $script:memoryPath)) { return }
        $raw = [System.IO.File]::ReadAllText($script:memoryPath, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) { return }
        $null = $raw | ConvertFrom-Json
        $enc = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($script:memoryBackupPath, $raw, $enc)
    } catch {
        Write-Warning ("backup memory.json skipped: " + $_.Exception.Message)
    }
}

function Save-MemoryFile {
    param($Mem)
    try {
        $json = $Mem | ConvertTo-Json -Depth 10
        $enc = New-Object System.Text.UTF8Encoding $false
        $tmp = "$($script:memoryPath).tmp"
        [System.IO.File]::WriteAllText($tmp, $json, $enc)
        Backup-MemoryFile
        Move-Item -LiteralPath $tmp -Destination $script:memoryPath -Force
        try {
            [System.IO.File]::WriteAllText($script:memoryBackupPath, $json, $enc)
        } catch { }
    } catch {
        Write-Warning ("write memory.json failed: " + $_.Exception.Message)
        if (Test-Path -LiteralPath "$($script:memoryPath).tmp") {
            Remove-Item -LiteralPath "$($script:memoryPath).tmp" -Force -ErrorAction SilentlyContinue
        }
    }
}

function Initialize-Memory {
    $m = $null
    if (Test-Path -LiteralPath $script:memoryPath) {
        try {
            $raw = [System.IO.File]::ReadAllText($script:memoryPath, [System.Text.Encoding]::UTF8)
            if (-not [string]::IsNullOrWhiteSpace($raw)) {
                $m = $raw | ConvertFrom-Json
            }
        } catch {
            Write-Warning "memory.json parse failed, trying .bak"
            $m = $null
            if (Test-Path -LiteralPath $script:memoryBackupPath) {
                try {
                    $bakRaw = [System.IO.File]::ReadAllText($script:memoryBackupPath, [System.Text.Encoding]::UTF8)
                    if (-not [string]::IsNullOrWhiteSpace($bakRaw)) {
                        $m = $bakRaw | ConvertFrom-Json
                        Write-Warning "memory restored from .bak"
                    }
                } catch {
                    Write-Warning ".bak broken too, reset to empty"
                    $m = $null
                }
            }
        }
    }
    if (-not $m) {
        $m = [pscustomobject]@{ version = 1 }
    }
    $needSave = $false
    if (-not $m.PSObject.Properties["version"]) {
        $m | Add-Member -NotePropertyName version -NotePropertyValue 1 -Force
        $needSave = $true
    }
    foreach ($s in @("core", "long")) {
        $prop = $m.PSObject.Properties[$s]
        if (-not $prop -or $null -eq $prop.Value -or -not ($prop.Value -is [pscustomobject])) {
            $m | Add-Member -NotePropertyName $s -NotePropertyValue ([pscustomobject]@{}) -Force
            $needSave = $true
        }
    }
    if ($needSave) { Save-MemoryFile $m }
    return $m
}

function Get-MemoryBucket {
    param($Mem, [string]$Scope)
    if ($Scope -eq "core") { return $Mem.core }
    return $Mem.long
}

$script:reservedKeys = @(
    "Count", "Length", "Keys", "Values", "PSObject",
    "PSPath", "PSChildName", "PSDrive", "PSProvider",
    "version", "core", "long"
)

function Add-MemoryEntry {
    param($Mem, [string]$Key, [string]$Value, [string]$Scope)
    if ([string]::IsNullOrWhiteSpace($Scope)) { $Scope = "long" }
    $Scope = $Scope.Trim().ToLower()
    if ($Scope -ne "core" -and $Scope -ne "long") { return "scope must be core or long" }

    $Key = if ($null -eq $Key) { "" } else { $Key.Trim() }
    if ([string]::IsNullOrWhiteSpace($Key)) { return "key is empty" }
    if ($Key.Length -gt 40) { return "key too long" }
    for ($i = 0; $i -lt $script:reservedKeys.Count; $i++) {
        if ([string]::Equals($Key, $script:reservedKeys[$i], [System.StringComparison]::OrdinalIgnoreCase)) {
            return "key not usable"
        }
    }
    if ($null -eq $Value) { $Value = "" }
    $Value = $Value.Trim()
    if ($Value.Length -gt 500) { $Value = $Value.Substring(0, 500) + "…" }

    $bucket = Get-MemoryBucket -Mem $Mem -Scope $Scope

    if ($Scope -eq "core") {
        $preview = @{}
        foreach ($p in $bucket.PSObject.Properties) { $preview[$p.Name] = $p.Value.value }
        $preview[$Key] = $Value
        $len = 0
        foreach ($previewKey in $preview.Keys) { $len += ($previewKey.Length + ($preview[$previewKey]).Length + 6) }
        if ($len -gt 800) { return "core full, use long or tidy up" }
    }

    $now = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = [pscustomobject]@{ value = $Value; updated = $now }
    $bucket | Add-Member -NotePropertyName $Key -NotePropertyValue $entry -Force
    Save-MemoryFile $Mem
    return ("saved [$Scope] $Key")
}

function Get-MemoryEntries {
    param($Mem, [string]$Query, $Limit)
    $n = 5
    if ($null -ne $Limit -and [string]::IsNullOrWhiteSpace([string]$Limit) -eq $false) {
        $tmp = 0
        if ([int]::TryParse([string]$Limit, [ref]$tmp) -and $tmp -gt 0) { $n = $tmp }
    }
    if ($n -gt 20) { $n = 20 }

    if ($null -ne $Query) { $Query = $Query.Trim() }
    $rows = New-Object System.Collections.ArrayList

    foreach ($s in @("core", "long")) {
        $bucket = Get-MemoryBucket -Mem $Mem -Scope $s
        foreach ($p in $bucket.PSObject.Properties) {
            $v = ""
            $u = ""
            if ($p.Value -and $p.Value.PSObject.Properties["value"]) { $v = [string]$p.Value.value }
            if ($p.Value -and $p.Value.PSObject.Properties["updated"]) { $u = [string]$p.Value.updated }
            $hit = $false
            if ([string]::IsNullOrWhiteSpace($Query)) {
                $hit = $true
            } elseif ($p.Name.IndexOf($Query, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $hit = $true
            } elseif ($v.IndexOf($Query, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $hit = $true
            }
            if ($hit) {
                $show = $v
                if ($show.Length -gt 200) { $show = $show.Substring(0, 200) + "…" }
                [void]$rows.Add([pscustomobject]@{ scope = $s; key = $p.Name; value = $show; updated = $u })
            }
        }
    }

    if ($rows.Count -eq 0) { return "no related memory" }

    $sorted = $rows | Sort-Object -Property @{ Expression = { $_.updated }; Descending = $true }
    $picked = @($sorted | Select-Object -First $n)
    $lines = foreach ($r in $picked) { "[$($r.scope)] $($r.key): $($r.value) ($($r.updated))" }
    $text = ($lines -join "`n")
    if ($text.Length -gt 2000) { $text = $text.Substring(0, 2000) + "`n...(recall truncated)" }
    if ($rows.Count -gt $picked.Count) {
        $text += "`n($($rows.Count) matched, showing $($picked.Count))"
    }
    return $text
}

function Get-CoreMemoryFragment {
    param($Mem)
    $items = @()
    foreach ($p in $Mem.core.PSObject.Properties) {
        $v = ""
        $u = ""
        if ($p.Value -and $p.Value.PSObject.Properties["value"]) { $v = [string]$p.Value.value }
        if ($p.Value -and $p.Value.PSObject.Properties["updated"]) { $u = [string]$p.Value.updated }
        $items += [pscustomobject]@{ key = $p.Name; value = $v; updated = $u }
    }
    if ($items.Count -eq 0) { return "" }

    $orders = @($items | Sort-Object -Property @{ Expression = { $_.updated }; Descending = $true })

    $header = "`n`nFacts remembered from earlier conversations. Use them naturally, never recite them."
    $body = "`n--- long-term memory (core) ---"
    $budget = 800 - $header.Length - $body.Length
    $kept = @()
    $dropped = 0
    foreach ($it in $orders) {
        $line = "`n- $($it.key): $($it.value)"
        if (($budget - $line.Length) -lt 0) { $dropped++; continue }
        $budget -= $line.Length
        $kept += $line
    }
    $tail = ""
    if ($dropped -gt 0) { $tail = "`n($dropped more core entries hidden)" }
    return ($header + $body + ($kept -join "") + $tail)
}


if ($null -eq $script:memory) {
    $script:memory = Initialize-Memory
    $coreFragment = Get-CoreMemoryFragment -Mem $script:memory
    if (-not [string]::IsNullOrWhiteSpace($coreFragment)) {
        $history[0].content = $history[0].content + $coreFragment
    }
}


$tools = @(
    @{
        type = "function"
        function = @{
            name = "run_powershell"
            description = "Run any command in local Windows PowerShell to get real work done."
            parameters = @{
                type = "object"
                properties = @{
                    command = @{
                        type = "string"
                        description = "PowerShell command to run, e.g. Get-Process, Get-Date, Get-ChildItem"
                    }
                }
                required = @("command")
            }
        }
    },
    @{
        type = "function"
        function = @{
            name = "remember"
            description = "Save a long-term fact into memory.json. core=user identity/key agreements (auto-injected); long=other facts (use recall). Same key overwrites."
            parameters = @{
                type = "object"
                properties = @{
                    key = @{
                        type = "string"
                        description = "Memory key, short and unique, max 40 chars"
                    }
                    value = @{
                        type = "string"
                        description = "Content to remember"
                    }
                    scope = @{
                        type = "string"
                        enum = @("core", "long")
                        description = "core=key identity/agreements (auto-injected); long=other facts (default)"
                    }
                }
                required = @("key", "value")
            }
        }
    },
    @{
        type = "function"
        function = @{
            name = "recall"
            description = "Search memory.json by substring on key or value, newest first, up to limit. Empty query returns recent ones."
            parameters = @{
                type = "object"
                properties = @{
                    query = @{
                        type = "string"
                        description = "Keyword, may be empty"
                    }
                    limit = @{
                        type = "integer"
                        description = "Max entries, default 5, max 20"
                    }
                }
            }
        }
    }
)

function Invoke-DeepSeekChat {
    param([string]$Prompt)

    $script:history += @{ role = "user"; content = $Prompt }

    $softLimit = 10
    $hardLimit = 25
    $iteration = 0

    while ($true) {
        $iteration++

        if ($iteration -gt $hardLimit) {
            Write-Warning ("tool call hard limit $hardLimit reached, aborting...")
            $stopNote = "SYSTEM: tool call limit reached. Conclude now from existing results."
            $script:history += @{ role = "user"; content = $stopNote }
            try {
                $wc2 = New-Object System.Net.WebClient
                $wc2.Headers.Add("Authorization", "Bearer $apiKey")
                $wc2.Headers.Add("Content-Type", "application/json; charset=utf-8")
                $wc2.Encoding = [System.Text.Encoding]::UTF8
                $b2 = @{ model = "deepseek-chat"; messages = $script:history; stream = $false } | ConvertTo-Json -Depth 20
                $r2 = [System.Text.Encoding]::UTF8.GetString($wc2.UploadData("https://api.deepseek.com/chat/completions", "POST", [System.Text.Encoding]::UTF8.GetBytes($b2))) | ConvertFrom-Json
                $wc2.Dispose()
                $final = $r2.choices[0].message.content
                $script:history += @{ role = "assistant"; content = $final }
                return $final
            } catch {
                return $stopNote
            }
        }


        $body = @{
            model    = "deepseek-chat"
            messages = $script:history
            tools    = $tools
            stream   = $false
        } | ConvertTo-Json -Depth 20

        try {
            $wc = New-Object System.Net.WebClient
            $wc.Headers.Add("Authorization", "Bearer $apiKey")
            $wc.Headers.Add("Content-Type", "application/json; charset=utf-8")
            $wc.Encoding = [System.Text.Encoding]::UTF8
            $bytes = $wc.UploadData("https://api.deepseek.com/chat/completions", "POST", [System.Text.Encoding]::UTF8.GetBytes($body))
            $rawText = [System.Text.Encoding]::UTF8.GetString($bytes)
            $resp = $rawText | ConvertFrom-Json
            $wc.Dispose()
        } catch {
            $errMsg = $_.Exception.Message
            try {
                $ex2 = $_.Exception
                while ($ex2 -and -not $ex2.Response) { $ex2 = $ex2.InnerException }
                if ($ex2 -and $ex2.Response) {
                    $sr = New-Object System.IO.StreamReader($ex2.Response.GetResponseStream(), [System.Text.Encoding]::UTF8)
                    $errMsg = $sr.ReadToEnd()
                    $sr.Close()
                }
            } catch { }
            if ($script:history.Count -gt 1) {
                $script:history = $script:history[0..($script:history.Count - 2)]
            }
            Write-Error ("API call failed: " + $errMsg)
            return $null
        }

        $message = $resp.choices[0].message

        if ($message.tool_calls) {
            $script:history += $message

            foreach ($toolCall in $message.tool_calls) {
                $fnName = $toolCall.function.name
                $argsObj = $null
                try { $argsObj = $toolCall.function.arguments | ConvertFrom-Json } catch { $argsObj = $null }

                Write-Host ("`n[tool] $fnName") -ForegroundColor Magenta

                $output = ""
                switch ($fnName) {
                    "run_powershell" {
                        $cmd = if ($argsObj) { $argsObj.command } else { "" }
                        Write-Host ("  cmd: $cmd") -ForegroundColor DarkYellow
                        try {
                            $output = Invoke-Expression $cmd 2>&1 | Out-String
                            if ([string]::IsNullOrWhiteSpace($output)) {
                                $output = "(command ran, no output)"
                            }
                        } catch {
                            $output = ("error: " + $_.Exception.Message)
                        }
                    }
                    "remember" {
                        $memKey = if ($argsObj) { [string]$argsObj.key } else { "" }
                        $memValue = if ($argsObj) { [string]$argsObj.value } else { "" }
                        $memScope = if ($argsObj -and $argsObj.PSObject.Properties["scope"]) { [string]$argsObj.scope } else { "long" }
                        Write-Host ("  memory: [$memScope] $memKey = $memValue") -ForegroundColor DarkYellow
                        try {
                            $output = Add-MemoryEntry -Mem $script:memory -Key $memKey -Value $memValue -Scope $memScope
                        } catch {
                            $output = ("memory write failed: " + $_.Exception.Message)
                        }
                    }
                    "recall" {
                        $memQuery = if ($argsObj -and $argsObj.PSObject.Properties["query"]) { [string]$argsObj.query } else { "" }
                        $memLimit = if ($argsObj -and $argsObj.PSObject.Properties["limit"]) { $argsObj.limit } else { 5 }
                        Write-Host ("  recall: $memQuery (limit=$memLimit)") -ForegroundColor DarkYellow
                        try {
                            $output = Get-MemoryEntries -Mem $script:memory -Query $memQuery -Limit $memLimit
                        } catch {
                            $output = ("memory recall failed: " + $_.Exception.Message)
                        }
                    }
                    default {
                        $output = ("unknown tool: $fnName")
                    }
                }

                if ($output.Length -gt 4000) {
                    $output = $output.Substring(0, 4000) + "`n...(output truncated)"
                }

                Write-Host ("  out: " + $output.Trim()) -ForegroundColor DarkGray
                $script:history += @{
                    role         = "tool"
                    tool_call_id = $toolCall.id
                    content      = $output
                }
            }

            if ($iteration -eq $softLimit) {
                Write-Host ("  [hint] tool calls reached $softLimit, wrap up") -ForegroundColor Yellow
                $script:history += @{ role = "system"; content = "SYSTEM: $softLimit tool calls used this turn. Conclude from existing results, do not call tools again." }
            }

            continue
        }

        $reply = $message.content
        $script:history += @{ role = "assistant"; content = $reply }
        return $reply
    }

    return $null
}



