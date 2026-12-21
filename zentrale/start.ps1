# Startet (oder ergänzt) Dienst und Arbeiter eines Laufs. Mehrfach aufrufbar: läuft schon alles, tut es nichts.
# Eine Windows-Aufgabe ruft es alle 5 Minuten auf – so setzt der Lauf nach Absturz oder Neustart (nach der Anmeldung) fort.
#   powershell -ExecutionPolicy Bypass -File zentrale\start.ps1 -Lauf C:\kampf-ki-lauf2\lauf2 -Arbeiter 7
param(
    [Parameter(Mandatory = $true)][string]$Lauf,
    [int]$Arbeiter = 7,
    [int]$Port = 8765,
    [string]$Python = "",
    [string]$Godot = ""
)
$ErrorActionPreference = "Continue"
$zentrale = $PSScriptRoot
if (-not $Python) { $Python = Join-Path (Split-Path $zentrale) "training\.venv\Scripts\python.exe" }
if ($Godot) { $env:KAMPFKERN_GODOT = $Godot }
$env:PYTHONUTF8 = "1"
$logs = Join-Path $Lauf "logs"
New-Item -ItemType Directory -Force $logs | Out-Null
if (Test-Path (Join-Path $Lauf "FERTIG")) { exit 0 }

function Test-Laeuft([string]$pidDatei) {
    if (-not (Test-Path $pidDatei)) { return $false }
    $p = Get-Process -Id ([int](Get-Content $pidDatei)) -ErrorAction SilentlyContinue
    return ($null -ne $p -and $p.ProcessName -like "python*")
}

$stempel = Get-Date -Format "yyyyMMdd_HHmmss"
$dienstPid = Join-Path $logs "dienst.pid"
if (-not (Test-Laeuft $dienstPid)) {
    $p = Start-Process -FilePath $Python -ArgumentList @("`"$zentrale\dienst.py`"", "--lauf", "`"$Lauf`"", "--port", $Port) `
        -WindowStyle Hidden -PassThru -RedirectStandardOutput "$logs\dienst_$stempel.log" -RedirectStandardError "$logs\dienst_$stempel.err.log"
    $p.Id | Out-File -Encoding ascii $dienstPid
    "$(Get-Date -Format s) Dienst gestartet (PID $($p.Id))" | Out-File -Append -Encoding utf8 "$logs\start.log"
    Start-Sleep -Seconds 5
}
for ($i = 1; $i -le $Arbeiter; $i++) {
    $pidDatei = Join-Path $logs "arbeiter_$i.pid"
    if (-not (Test-Laeuft $pidDatei)) {
        $p = Start-Process -FilePath $Python -ArgumentList @("`"$zentrale\arbeiter.py`"", "--dienst", "http://127.0.0.1:$Port", "--name", "$env:COMPUTERNAME-$i") `
            -WindowStyle Hidden -PassThru -RedirectStandardOutput "$logs\arbeiter_${i}_$stempel.log" -RedirectStandardError "$logs\arbeiter_${i}_$stempel.err.log"
        $p.Id | Out-File -Encoding ascii $pidDatei
        "$(Get-Date -Format s) Arbeiter $i gestartet (PID $($p.Id))" | Out-File -Append -Encoding utf8 "$logs\start.log"
    }
}
