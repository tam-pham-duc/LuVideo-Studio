#requires -Version 7.2
param([Parameter(Mandatory)][string]$PlanPath)
$ErrorActionPreference='Stop'
# Detached replacement helper. Never downloads anything; only applies an already
# validated payload from a user-confirmed GitHub release.
$plan=$null;$temp=$null;$backup=$null;$replaced=$false
$stage=Split-Path -Parent $PlanPath
$stateDir=Join-Path $env:LOCALAPPDATA 'LuVideoStudio'
$logPath=Join-Path $stateDir 'last-update.json'
function Write-Result([string]$status,[string]$message) {
    try{
        [void](New-Item -ItemType Directory -Path $stateDir -Force)
        $tmp=Join-Path $stateDir ('last-update-'+[guid]::NewGuid().ToString('N')+'.tmp')
        [ordered]@{status=$status;message=$message;utc=[datetime]::UtcNow.ToString('o');version=$plan.version;backup=$backup;target=$plan.target} | ConvertTo-Json | Set-Content -LiteralPath $tmp -Encoding utf8
        [IO.File]::Move($tmp,$logPath,$true)
    }catch{}
}
function Get-Sha([string]$path) {return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Wait-OldProcess([int]$processId,[string]$expectedPath) {
    if($processId -le 0){throw 'Invalid process ID.'}
    $process=Get-Process -Id $processId -ErrorAction SilentlyContinue
    if($process){
        if($process.Path -and [IO.Path]::GetFullPath($process.Path) -ne [IO.Path]::GetFullPath($expectedPath)){return}
        if(-not $process.WaitForExit(45000)){throw 'Old application did not close in time; update cancelled.'}
    }
}
try {
    $plan=Get-Content -LiteralPath $PlanPath -Raw -Encoding utf8 | ConvertFrom-Json
    if($plan.sha256 -notmatch '^[0-9a-fA-F]{64}$' -or $plan.oldHash -notmatch '^[0-9a-fA-F]{64}$' -or $plan.version -notmatch '^\d+\.\d+\.\d+$'){throw 'Invalid update plan.'}
    $target=[IO.Path]::GetFullPath([string]$plan.target)
    $payload=[IO.Path]::GetFullPath([string]$plan.payload)
    if([IO.Path]::GetExtension($target) -ne '.exe' -or (Split-Path -Parent $payload) -ne [IO.Path]::GetFullPath($stage)){throw 'Invalid target or payload.'}
    if((Get-Sha $payload) -ne $plan.sha256){throw 'Payload SHA-256 mismatch.'}
    $metadata=[Diagnostics.FileVersionInfo]::GetVersionInfo($payload)
    if($metadata.ProductName -ne 'LuVideo Studio' -or $metadata.CompanyName -ne 'Lucas Pham' -or $metadata.ProductVersion -ne $plan.version){throw 'Payload product/version metadata mismatch.'}
    Wait-OldProcess ([int]$plan.psPid) ([string]$plan.psPath)
    Wait-OldProcess ([int]$plan.launcherPid) $target
    if(-not (Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Sha $target) -ne $plan.oldHash){throw 'Current EXE was changed; update cancelled to protect it.'}
    $current=[Diagnostics.FileVersionInfo]::GetVersionInfo($target)
    if($current.ProductName -ne 'LuVideo Studio' -or $current.CompanyName -ne 'Lucas Pham' -or [version]$current.ProductVersion -ge [version]$plan.version){throw 'Refusing an unrelated product or non-newer version.'}
    $parent=Split-Path -Parent $target
    $token=[guid]::NewGuid().ToString('N')
    $temp=Join-Path $parent ('.LuVideo-update-'+$token+'.exe')
    $backup=Join-Path $parent ([IO.Path]::GetFileNameWithoutExtension($target)+'.backup-'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'-'+$token.Substring(0,8)+'.exe')
    [IO.File]::Copy($payload,$temp,$false)
    if((Get-Sha $temp) -ne $plan.sha256){throw 'Staged same-volume copy failed integrity check.'}
    # Atomic same-volume replacement with backup; never delete original first.
    [IO.File]::Replace($temp,$target,$backup,$true);$replaced=$true
    if((Get-Sha $target) -ne $plan.sha256){
        if((Test-Path -LiteralPath $backup -PathType Leaf) -and (Get-Sha $backup) -eq $plan.oldHash){
            $rollbackCopy=Join-Path $parent ('.LuVideo-rollback-'+$token+'.exe')
            [IO.File]::Copy($backup,$rollbackCopy,$false)
            [IO.File]::Replace($rollbackCopy,$target,$null,$true)
            $replaced=$false
        }
        throw 'Replacement verification failed. Check retained backup.'
    }
    Write-Result 'success' "Updated LuVideo Studio to $($plan.version). Previous EXE saved as backup."
    try{
        $psi=[Diagnostics.ProcessStartInfo]::new($target);$psi.UseShellExecute=$true
        [void][Diagnostics.Process]::Start($psi)
    }catch{Write-Result 'success' "Updated to $($plan.version); open the EXE manually. Restart: $($_.Exception.Message)"}
}catch{
    Write-Result 'error' $_.Exception.Message
    try{Add-Type -AssemblyName PresentationFramework;[void][Windows.MessageBox]::Show("LuVideo update not completed.`n$($_.Exception.Message)`nCheck: $logPath",'LuVideo Studio Update')}catch{}
}finally{
    if($temp -and (Test-Path -LiteralPath $temp -PathType Leaf)){try{Remove-Item -LiteralPath $temp -Force}catch{}}
    # Keep stage and plan on errors for diagnostics. Successful helper leaves only logs/backup.
    if($replaced){try{Remove-Item -LiteralPath $PlanPath -Force;Remove-Item -LiteralPath $plan.payload -Force}catch{}}
}
