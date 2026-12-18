param([switch]$Demo)
$ErrorActionPreference='Stop'
try {
    & (Join-Path $PSScriptRoot 'LuVideoStudio.ps1') -Demo:$Demo
} catch {
    $diagnostic = ($_ | Out-String) + [Environment]::NewLine + $_.ScriptStackTrace
    $path = Join-Path $env:LOCALAPPDATA 'LuVideoStudio'
    try {
        New-Item -ItemType Directory -Path $path -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $path 'startup-error.log') -Value $diagnostic -Encoding utf8
        Add-Type -AssemblyName PresentationFramework
        [void][Windows.MessageBox]::Show("LuVideo Studio could not start.`n$($_.Exception.Message)`nLog: $path\startup-error.log",'LuVideo Studio')
    } catch {}
    exit 1
}
