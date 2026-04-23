[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ThreadId,

    [string]$CodexHome = "$env:USERPROFILE\.codex",

    [string]$OutputDir = (Join-Path (Split-Path -Parent $PSScriptRoot) "logs"),

    [switch]$ReplayExisting
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Shorten-Text {
    param(
        [AllowNull()]
        [object]$Value,
        [int]$MaxLength = 400
    )

    if ($null -eq $Value) {
        return ""
    }

    $text = [string]$Value
    $text = $text -replace "\r?\n", " "
    if ($text.Length -le $MaxLength) {
        return $text
    }

    return $text.Substring(0, $MaxLength) + "..."
}

function Join-CommandText {
    param([AllowNull()][object]$CommandValue)

    if ($CommandValue -is [System.Array]) {
        return ($CommandValue -join " ")
    }

    return [string]$CommandValue
}

function Get-MessageText {
    param([AllowNull()][object[]]$ContentItems)

    if ($null -eq $ContentItems) {
        return ""
    }

    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($item in $ContentItems) {
        if ($null -eq $item) {
            continue
        }

        if ($item.PSObject.Properties.Name -contains "text" -and $item.text) {
            $parts.Add([string]$item.text)
            continue
        }

        $parts.Add([string]$item)
    }

    return ($parts -join " ")
}

function Emit-Line {
    param([string]$Line)

    Add-Content -Path $script:PrettyLogPath -Value $Line -Encoding utf8
    Write-Output $Line
}

function Get-RegexValue {
    param(
        [string]$Text,
        [string]$Pattern
    )

    $match = [regex]::Match($Text, $Pattern)
    if ($match.Success) {
        return $match.Groups[1].Value
    }

    return ""
}

function Process-LooseJsonLine {
    param([string]$Line)

    $timestamp = Get-RegexValue -Text $Line -Pattern '"timestamp":"([^"]+)"'
    $entryType = Get-RegexValue -Text $Line -Pattern '"type":"([^"]+)"'
    $payloadType = Get-RegexValue -Text $Line -Pattern '"payload":\{"type":"([^"]+)"'
    $callId = Get-RegexValue -Text $Line -Pattern '"call_id":"([^"]+)"'
    $name = Get-RegexValue -Text $Line -Pattern '"name":"([^"]+)"'
    $turnId = Get-RegexValue -Text $Line -Pattern '"turn_id":"([^"]+)"'
    $status = Get-RegexValue -Text $Line -Pattern '"status":"([^"]+)"'
    $exitCode = Get-RegexValue -Text $Line -Pattern '"exit_code":([0-9-]+)'
    $message = Get-RegexValue -Text $Line -Pattern '"message":"((?:\\.|[^"])*)"'
    $summaryMap = [ordered]@{
        ts = $timestamp
        type = $entryType
        payloadType = $payloadType
        name = $name
        callId = $callId
        turnId = $turnId
        exitCode = $exitCode
        status = $status
        message = $message
    }
    $summary = $summaryMap.GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { "{0}={1}" -f $_.Key, $_.Value }

    if ($summary.Count -gt 0) {
        Emit-Line ("[fallback] " + ($summary -join " "))
        return
    }

    Emit-Line ("[raw] " + (Shorten-Text -Value $Line -MaxLength 1000))
}

function Process-JsonLine {
    param([string]$Line)

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return
    }

    Add-Content -Path $script:RawLogPath -Value $Line -Encoding utf8

    try {
        $entry = $Line | ConvertFrom-Json -Depth 100
    } catch {
        Process-LooseJsonLine -Line $Line
        return
    }

    $timestamp = [string]$entry.timestamp
    $entryType = [string]$entry.type
    $payload = $entry.payload

    switch ($entryType) {
        "session_meta" {
            Emit-Line ("[{0}] session_meta id={1} cwd={2} source={3}" -f $timestamp, $payload.id, $payload.cwd, $payload.source)
            return
        }

        "event_msg" {
            $kind = [string]$payload.type

            switch ($kind) {
                "task_started" {
                    Emit-Line ("[{0}] task_started turn={1}" -f $timestamp, $payload.turn_id)
                    return
                }

                "task_complete" {
                    Emit-Line (
                        "[{0}] task_complete turn={1} duration_ms={2} message={3}" -f
                        $timestamp,
                        $payload.turn_id,
                        $payload.duration_ms,
                        (Shorten-Text -Value $payload.last_agent_message -MaxLength 500)
                    )
                    return
                }

                "exec_command_end" {
                    Emit-Line (
                        "[{0}] exec_command_end exit={1} status={2} cmd={3}" -f
                        $timestamp,
                        $payload.exit_code,
                        $payload.status,
                        (Shorten-Text -Value (Join-CommandText -CommandValue $payload.command) -MaxLength 500)
                    )

                    $commandOutput = Shorten-Text -Value $payload.aggregated_output -MaxLength 1200
                    if ($commandOutput) {
                        Emit-Line ("    output=" + $commandOutput)
                    }
                    return
                }

                "patch_apply_end" {
                    Emit-Line ("[{0}] patch_apply_end success={1}" -f $timestamp, $payload.success)
                    $stdout = Shorten-Text -Value $payload.stdout -MaxLength 600
                    if ($stdout) {
                        Emit-Line ("    stdout=" + $stdout)
                    }
                    return
                }

                "token_count" {
                    return
                }

                default {
                    Emit-Line ("[{0}] event={1}" -f $timestamp, $kind)
                    return
                }
            }
        }

        "response_item" {
            $itemType = [string]$payload.type

            switch ($itemType) {
                "message" {
                    Emit-Line (
                        "[{0}] message role={1} text={2}" -f
                        $timestamp,
                        $payload.role,
                        (Shorten-Text -Value (Get-MessageText -ContentItems $payload.content) -MaxLength 800)
                    )
                    return
                }

                "function_call" {
                    Emit-Line (
                        "[{0}] call name={1} id={2} args={3}" -f
                        $timestamp,
                        $payload.name,
                        $payload.call_id,
                        (Shorten-Text -Value $payload.arguments -MaxLength 800)
                    )
                    return
                }

                "function_call_output" {
                    Emit-Line (
                        "[{0}] call_output id={1} output={2}" -f
                        $timestamp,
                        $payload.call_id,
                        (Shorten-Text -Value $payload.output -MaxLength 1200)
                    )
                    return
                }

                "reasoning" {
                    return
                }

                default {
                    Emit-Line ("[{0}] response_item type={1}" -f $timestamp, $itemType)
                    return
                }
            }
        }

        default {
            Emit-Line ("[{0}] type={1}" -f $timestamp, $entryType)
            return
        }
    }
}

$sessionRoot = Join-Path $CodexHome "sessions"
if (-not (Test-Path $sessionRoot)) {
    throw "Session root not found: $sessionRoot"
}

$sessionFile = Get-ChildItem -Path $sessionRoot -Recurse -File |
    Where-Object { $_.Name -like "*$ThreadId.jsonl" } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (-not $sessionFile) {
    throw "No session jsonl found for thread $ThreadId under $sessionRoot"
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

$script:PrettyLogPath = Join-Path $OutputDir ("codex-thread-{0}.pretty.log" -f $ThreadId)
$script:RawLogPath = Join-Path $OutputDir ("codex-thread-{0}.raw.jsonl" -f $ThreadId)
$pidPath = Join-Path $OutputDir ("codex-thread-{0}.pid" -f $ThreadId)
$metaPath = Join-Path $OutputDir ("codex-thread-{0}.meta.json" -f $ThreadId)

$meta = [ordered]@{
    threadId = $ThreadId
    sessionFile = $sessionFile.FullName
    prettyLog = $script:PrettyLogPath
    rawLog = $script:RawLogPath
    watcherPid = $PID
    startedAt = (Get-Date).ToString("o")
}

Set-Content -Path $pidPath -Value $PID -Encoding utf8
$meta | ConvertTo-Json | Set-Content -Path $metaPath -Encoding utf8

Emit-Line ("=== watcher_start thread={0} pid={1} session={2} started_at={3} ===" -f $ThreadId, $PID, $sessionFile.FullName, $meta.startedAt)

if ($ReplayExisting) {
    Get-Content -Path $sessionFile.FullName | ForEach-Object {
        Process-JsonLine -Line $_
    }
}

Get-Content -Path $sessionFile.FullName -Tail 0 -Wait | ForEach-Object {
    Process-JsonLine -Line $_
}
