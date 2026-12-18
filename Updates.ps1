# LuVideo Studio Update Center. Imported after WPF and runner are initialized.
# Official sources only for tool versions; application updates are restricted
# to the explicitly trusted, public GitHub repository and verified SHA-256 asset.
$script:updates=@{
    Rows=[System.Collections.ObjectModel.ObservableCollection[LuVideo.UpdateRow]]::new()
    ByName=@{};Local=@{};Remote=@{};RemoteErrors=@{};LocalRuns=[System.Collections.Generic.List[object]]::new()
    RemoteRuns=[System.Collections.Generic.List[object]]::new();Checking=$false;LastCheck=''
    Window=$null;Controls=$null;Candidate=$null;AppDownload=$null;AppClient=$null;Staged=$null
    ToolRunner=$null;AppApplying=$false;AutoAppAttempted=$false;AutoYtdlpAttempted=$false;ManualApply=$false
    Log=[System.Text.StringBuilder]::new();Message='';Client=$null
}
$script:updateResultPath=Join-Path $script:settingsDir 'last-update.json'
if(-not $Demo){
    $script:updates.Client=[System.Net.Http.HttpClient]::new()
    $script:updates.Client.Timeout=[TimeSpan]::FromSeconds(20)
    $script:updates.Client.MaxResponseContentBufferSize=8MB
    $script:updates.Client.DefaultRequestHeaders.UserAgent.ParseAdd('LuVideo-Studio/2.1.0')
    $script:updates.Client.DefaultRequestHeaders.Accept.ParseAdd('application/json, text/html;q=0.9')
}
function Add-UpdateLog([string]$text) {
    [void]$script:updates.Log.AppendLine("$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $text")
    if($script:updates.Log.Length -gt 40000){$script:updates.Log.Remove(0,$script:updates.Log.Length-30000)|Out-Null}
}
function Convert-VersionNumber([string]$text) {
    if($text -match '(?<![0-9])v?(\d{1,9})\.(\d{1,9})(?:\.(\d{1,9}))?(?:\.(\d{1,9}))?(?![0-9])'){
        try{$a=[int]$Matches[1];$b=[int]$Matches[2];$c=if($Matches[3]){[int]$Matches[3]}else{0};$d=if($Matches[4]){[int]$Matches[4]}else{0};return [version]::new($a,$b,$c,$d)}catch{return $null}
    }
    return $null
}
function Find-UpdateRuntime([string]$name) {
    if($script:settings.JsPath -and (Test-Path -LiteralPath $script:settings.JsPath -PathType Leaf) -and [IO.Path]::GetFileNameWithoutExtension($script:settings.JsPath) -eq $name){return $script:settings.JsPath}
    $toolFolder=Split-Path -Parent $script:settings.Ytdlp
    if($toolFolder){$path=Join-Path $toolFolder ($name+'.exe');if(Test-Path -LiteralPath $path -PathType Leaf){return $path}}
    $cmd=Get-Command ($name+'.exe') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if($cmd){return $cmd.Source}
    return ''
}
function Add-UpdateRow([string]$name,[string]$link) {
    $r=[LuVideo.UpdateRow]::new();$r.Name=$name;$r.Link=$link
    $script:updates.Rows.Add($r);$script:updates.ByName[$name]=$r
}
function Set-UpdateRow([string]$name,[string]$installed,[string]$latest,[string]$status,[string]$code) {
    $r=$script:updates.ByName[$name]
    if($r){$r.Installed=$installed;$r.Latest=$latest;$r.Status=$status;$r.Code=$code}
}
function Start-LocalVersion([string]$name,[string]$path,[string[]]$arguments) {
    $u=$script:updates
    if(-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)){$u.Local[$name]='';return}
    try{
        $runner=[LuVideo.Runner]::Start($path,$arguments)
        $u.LocalRuns.Add(@{Name=$name;Runner=$runner;Text=[System.Text.StringBuilder]::new();Started=[datetime]::UtcNow})
    }catch{$u.Local[$name]='';Add-UpdateLog "$name : $($_.Exception.Message)"}
}
function Start-RemoteVersion([string]$key,[string]$url) {
    try{
        $task=$script:updates.Client.GetStringAsync([uri]$url)
        $script:updates.RemoteRuns.Add(@{Key=$key;Task=$task})
    }catch{$script:updates.RemoteErrors[$key]=$_.Exception.Message}
}
function Get-TrustedRepo {
    $repo=[string]$script:settings.UpdateRepo
    if($repo -match '^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$' -and $repo -notmatch '/\.\.?$'){return $repo}
    return ''
}
function Get-LauncherIdentity {
    try{
        if(-not $env:LUVIDEO_APP_EXE -or $env:LUVIDEO_LAUNCHER_PID -notmatch '^\d+$'){return $null}
        $path=[IO.Path]::GetFullPath($env:LUVIDEO_APP_EXE)
        $nativeId=[int]$env:LUVIDEO_LAUNCHER_PID
        $proc=Get-Process -Id $nativeId -ErrorAction Stop
        if(-not $proc.Path -or [IO.Path]::GetFullPath($proc.Path) -ne $path){return $null}
        $v=[Diagnostics.FileVersionInfo]::GetVersionInfo($path)
        if($v.ProductName -ne 'LuVideo Studio' -or $v.CompanyName -ne 'Lucas Pham' -or $v.ProductVersion -ne $script:buildInfo.version){return $null}
        return @{Path=$path;Pid=$nativeId}
    }catch{return $null}
}
function Start-UpdateCheck {
    $u=$script:updates
    if($u.Checking -or $u.ToolRunner -or $u.AppDownload -or $u.AppApplying -or $u.Staged){return}
    $u.Checking=$true;$u.LastCheck='';$u.Candidate=$null;$u.Local=@{};$u.Remote=@{};$u.RemoteErrors=@{}
    $u.Rows.Clear();$u.ByName.Clear()
    $repo=Get-TrustedRepo
    Add-UpdateRow 'LuVideo Studio' $(if($repo){"https://github.com/$repo/releases"}else{'https://github.com/'})
    Add-UpdateRow 'yt-dlp' 'https://github.com/yt-dlp/yt-dlp/releases'
    Add-UpdateRow 'FFmpeg' 'https://ffmpeg.org/download.html'
    Add-UpdateRow 'FFprobe' 'https://ffmpeg.org/download.html'
    Add-UpdateRow 'PowerShell' 'https://github.com/PowerShell/PowerShell/releases'
    Add-UpdateRow 'Deno' 'https://github.com/denoland/deno/releases'
    Add-UpdateRow 'Node.js (LTS)' 'https://nodejs.org/en/download'
    $u.Local['LuVideo Studio']=[string]$script:buildInfo.version
    $u.Local['PowerShell']=[string]$PSVersionTable.PSVersion
    $script:ui.UpdateNotice.Text='Đang kiểm tra phiên bản mới nhất…'
    $script:ui.UpdateCenterButton.Content='Cập nhật…'
    if($Demo){
        Set-UpdateRow 'LuVideo Studio' $script:buildInfo.version '2.2.0' 'Có bản mới (demo)' 'available'
        Set-UpdateRow 'yt-dlp' '2026.12.12' '2026.12.18' 'Có bản mới (demo)' 'available'
        Set-UpdateRow 'FFmpeg' '9.0.2' '9.1' 'Có bản mới (demo)' 'available'
        Set-UpdateRow 'FFprobe' '9.0.2' '9.1' 'Có bản mới (demo)' 'available'
        Set-UpdateRow 'PowerShell' '7.7.1' '7.7.1' 'Mới nhất (demo)' 'current'
        Set-UpdateRow 'Deno' '—' '2.6.0' 'Chưa cài (demo)' 'missing'
        Set-UpdateRow 'Node.js (LTS)' '24.0.0' '24.0.0' 'Mới nhất (demo)' 'current'
        $u.Checking=$false;$u.LastCheck='DEMO · không truy cập mạng';$u.Message='Demo: không cài hay tải bản cập nhật.'
        Update-UpdateUi
        return
    }
    Start-LocalVersion 'yt-dlp' $script:settings.Ytdlp @('--ignore-config','--version')
    Start-LocalVersion 'FFmpeg' $script:settings.Ffmpeg @('-version')
    $ffprobe=if($script:settings.Ffmpeg){Join-Path (Split-Path -Parent $script:settings.Ffmpeg) 'ffprobe.exe'}else{''}
    Start-LocalVersion 'FFprobe' $ffprobe @('-version')
    Start-LocalVersion 'Deno' (Find-UpdateRuntime 'deno') @('--version')
    Start-LocalVersion 'Node.js (LTS)' (Find-UpdateRuntime 'node') @('--version')
    Start-RemoteVersion 'yt-dlp' 'https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest'
    Start-RemoteVersion 'FFmpeg' 'https://ffmpeg.org/download.html'
    Start-RemoteVersion 'PowerShell' 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest'
    Start-RemoteVersion 'Deno' 'https://api.github.com/repos/denoland/deno/releases/latest'
    Start-RemoteVersion 'Node.js (LTS)' 'https://nodejs.org/dist/index.json'
    if($repo){Start-RemoteVersion 'LuVideo Studio' "https://api.github.com/repos/$repo/releases/latest"}
    else{$u.RemoteErrors['LuVideo Studio']='Chưa cấu hình GitHub Releases'}
    $u.Message='Đang kiểm tra nguồn phát hành chính thức và phiên bản cục bộ…'
    Add-UpdateLog 'Bắt đầu kiểm tra phiên bản.'
    Update-UpdateUi
}
function Read-AppRelease($release) {
    $u=$script:updates
    $tag=[string]$release.tag_name
    if($release.draft -or $release.prerelease -or $tag -notmatch '^v?(\d+\.\d+\.\d+)$'){throw 'Release chưa phải bản stable có tag vX.Y.Z.'}
    $version=$Matches[1];$u.Remote['LuVideo Studio']=$version
    if((Convert-VersionNumber $version) -le (Convert-VersionNumber $script:buildInfo.version)){return}
    $repo=Get-TrustedRepo
    $assetName="LuVideo-Studio-v$version.exe"
    $asset=@($release.assets | Where-Object {$_.name -ceq $assetName -and $_.state -eq 'uploaded'})
    if($asset.Count -ne 1){$u.RemoteErrors['LuVideo Studio']="Thiếu asset $assetName";return}
    $a=$asset[0]
    if([string]$a.digest -notmatch '^sha256:([a-fA-F0-9]{64})$'){$u.RemoteErrors['LuVideo Studio']='GitHub chưa cung cấp SHA-256 cho asset';return}
    $hash=$Matches[1].ToLowerInvariant()
    $url=[uri]$a.browser_download_url
    $expected="/$repo/releases/download/$tag/$assetName"
    if($url.Scheme -ne 'https' -or $url.Host -ne 'github.com' -or $url.AbsolutePath -ne $expected -or $url.UserInfo -or $url.Query -or $url.Fragment){$u.RemoteErrors['LuVideo Studio']='URL asset nằm ngoài kênh tin cậy';return}
    if([long]$a.size -le 0 -or [long]$a.size -gt 64MB){$u.RemoteErrors['LuVideo Studio']='Kích thước asset ngoài giới hạn 64 MiB';return}
    $u.Candidate=@{Version=$version;Hash=$hash;Url=$url.AbsoluteUri;Size=[long]$a.size;Repo=$repo}
}
function Parse-RemoteVersion([string]$key,[string]$text) {
    $u=$script:updates
    switch($key){
        'LuVideo Studio' {Read-AppRelease ($text | ConvertFrom-Json -Depth 30)}
        'FFmpeg' {
            $matches=[regex]::Matches($text,'ffmpeg-(\d+\.\d+(?:\.\d+)?)\.tar\.xz')
            $best=$matches | ForEach-Object {$_.Groups[1].Value} | Sort-Object {Convert-VersionNumber $_} -Descending | Select-Object -First 1
            if(-not $best){throw 'Không đọc được số phiên bản stable FFmpeg.'}
            $u.Remote['FFmpeg']=$best;$u.Remote['FFprobe']=$best
        }
        'Node.js (LTS)' {
            $items=$text | ConvertFrom-Json -Depth 10
            $best=$items | Where-Object {$_.lts -and $_.version} | Sort-Object {Convert-VersionNumber ([string]$_.version)} -Descending | Select-Object -First 1
            if(-not $best){throw 'Không đọc được Node.js LTS.'}
            $u.Remote[$key]=([string]$best.version).TrimStart('v')
        }
        default {
            $r=$text | ConvertFrom-Json -Depth 25
            if(-not $r.tag_name -or $r.draft -or $r.prerelease){throw 'Không có bản phát hành stable.'}
            $u.Remote[$key]=([string]$r.tag_name).TrimStart('v')
        }
    }
}
function Finish-UpdateCheck {
    $u=$script:updates
    foreach($r in $u.Rows){
        $name=$r.Name
        $installed=[string]$u.Local[$name];$latest=[string]$u.Remote[$name]
        if(-not $installed){$installed='—'}
        if(-not $latest){$latest='—'}
        $lv=Convert-VersionNumber $installed;$rv=Convert-VersionNumber $latest
        $err=$u.RemoteErrors[$name]
        if($name -eq 'FFprobe' -and -not $err){$err=$u.RemoteErrors['FFmpeg']}
        if($err){
            $label=if($name -eq 'LuVideo Studio'){'Chưa có release / asset hợp lệ'}else{'Không kiểm tra được nguồn'}
            Set-UpdateRow $name $installed $latest $label 'error'
            Add-UpdateLog "$name : $err"
        }elseif($installed -eq '—'){
            Set-UpdateRow $name $installed $latest 'Chưa tìm thấy công cụ' 'missing'
        }elseif(-not $lv -or -not $rv){
            Set-UpdateRow $name $installed $latest 'Không so sánh được phiên bản' 'error'
        }elseif($rv -gt $lv){
            Set-UpdateRow $name $installed $latest $(if($name -in @('FFmpeg','FFprobe')){'Có bản upstream mới'}else{'Có bản mới'}) 'available'
        }else{
            Set-UpdateRow $name $installed $latest $(if($lv -gt $rv){'Đang dùng bản mới hơn stable'}else{'Đã mới nhất'}) 'current'
        }
    }
    $u.Checking=$false;$u.LastCheck=Get-Date -Format 'dd/MM/yyyy HH:mm:ss'
    $u.Message='Hoàn tất kiểm tra. Chọn dòng công cụ để mở trang phát hành.'
    Add-UpdateLog "Hoàn tất kiểm tra lúc $($u.LastCheck)."
    if(Test-Path -LiteralPath $script:updateResultPath -PathType Leaf){
        try{$last=Get-Content -LiteralPath $script:updateResultPath -Raw | ConvertFrom-Json;if($last.message){Add-UpdateLog "Lần cập nhật app trước: $($last.status) · $($last.message)";$u.Message+=' · Lần cập nhật trước: '+$last.status}}catch{}
    }
    Update-UpdateUi
}
function Test-UpdateIdle {
    return (-not $script:probe -and -not $script:picker -and -not $script:about -and
        @($script:jobs|Where-Object {$_.Run -or $_.State -eq 'Queued'}).Count -eq 0)
}
function Test-TrustedAppChannel {
    $repo=Get-TrustedRepo
    return ([bool]$repo -and $script:settings.TrustedUpdateRepo -eq $repo)
}
function Update-UpdateUi {
    $u=$script:updates
    $new=@($u.Rows | Where-Object {$_.Code -eq 'available'}).Count
    $bad=@($u.Rows | Where-Object {$_.Code -eq 'error'}).Count
    $requiredMissing=@($u.Rows|Where-Object {$_.Name -in @('yt-dlp','FFmpeg','FFprobe') -and $_.Code -eq 'missing'}).Count
    $jsMissing=@($u.Rows|Where-Object {$_.Name -in @('Deno','Node.js (LTS)') -and $_.Code -eq 'missing'}).Count
    if($jsMissing -eq 2){$requiredMissing++}
    $summary=if($u.Checking){'Đang kiểm tra bản cập nhật…'}elseif($u.AppApplying){'Đang thay thế LuVideo…'}elseif($u.ToolRunner){'Đang cập nhật yt-dlp…'}elseif($u.AppDownload){'Đang tải phiên bản mới…'}elseif($u.Staged){'Bản LuVideo mới đã sẵn sàng cài đặt'}elseif($new -or $bad -or $requiredMissing){"$new bản mới · $requiredMissing công cụ thiếu · $bad chưa xác minh"}else{'Các phiên bản đã kiểm tra đều mới nhất'}
    if($Demo){$summary='DEMO · '+$summary}
    $script:ui.UpdateNotice.Text=$summary
    $script:ui.UpdateCenterButton.Content=if($new -gt 0){"Cập nhật ($new)"}else{'Cập nhật'}
    $script:ui.UpdateCenterButton.Background=[Windows.Media.BrushConverter]::new().ConvertFromString($(if($new -gt 0){'#784A18'}else{'#253247'}))
    if($u.Window){
        $c=$u.Controls;$c.UpdateSummary.Text=$summary
        $c.LastCheckLabel.Text=if($u.LastCheck){"Lần kiểm tra: $($u.LastCheck) · FFmpeg so với stable upstream · Node so với LTS"}else{'Đang chờ phản hồi từ nguồn chính thức'}
        $c.UpdateStatus.Text=$u.Message
        $c.RefreshUpdates.IsEnabled=-not($u.Checking -or $u.ToolRunner -or $u.AppDownload -or $u.Staged -or $u.AppApplying)
        $c.SaveChannel.IsEnabled=$c.RefreshUpdates.IsEnabled
        $c.InstallApp.Content=if($u.Staged){'Cài và khởi động lại'}else{'Cập nhật LuVideo'}
        $c.InstallApp.IsEnabled=(-not $Demo -and -not $u.Checking -and -not $u.ToolRunner -and -not $u.AppDownload -and -not $u.AppApplying -and ($u.Candidate -or $u.Staged) -and (Test-TrustedAppChannel) -and [bool](Get-LauncherIdentity))
        $c.InstallYtdlp.IsEnabled=(-not $Demo -and -not $u.Checking -and -not $u.ToolRunner -and -not $u.AppDownload -and -not $u.AppApplying -and (Test-Path -LiteralPath $script:settings.Ytdlp -PathType Leaf))
    }
}
function Confirm-UpdateAction([string]$message,[string]$title) {
    $owner=if($script:updates.Window){$script:updates.Window}else{$script:window}
    return [Windows.MessageBox]::Show($owner,$message,$title,[Windows.MessageBoxButton]::YesNo,[Windows.MessageBoxImage]::Question) -eq [Windows.MessageBoxResult]::Yes
}
function Start-YtdlpUpdate([switch]$Automatic) {
    $u=$script:updates
    if($Demo -or $u.ToolRunner -or $u.Checking -or $u.AppDownload -or $u.AppApplying){return}
    if(-not (Test-UpdateIdle)){$u.Message='Đợi hoặc tạm dừng mọi tác vụ trước khi cập nhật yt-dlp.';Update-UpdateUi;return}
    if(-not $Automatic -and -not (Confirm-UpdateAction 'Sao lưu và chạy chức năng tự cập nhật chính thức yt-dlp -U?' 'yt-dlp')){return}
    $u.AutoYtdlpAttempted=$true
    try{
        $backup=$script:settings.Ytdlp+'.'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)+'.bak'
        Copy-Item -LiteralPath $script:settings.Ytdlp -Destination $backup -ErrorAction Stop
        Add-UpdateLog "Backup yt-dlp: $backup"
        $u.ToolRunner=[LuVideo.Runner]::Start($script:settings.Ytdlp,[string[]]@('--ignore-config','-U'))
        $u.Message='Đang cập nhật yt-dlp bằng -U. Không đóng ứng dụng.'
        Update-UpdateUi
    }catch{$u.Message='Cập nhật yt-dlp thất bại: '+$_.Exception.Message;Add-UpdateLog $u.Message;Update-UpdateUi}
}
function Start-AppDownload([switch]$Automatic) {
    $u=$script:updates
    if($Demo -or $u.Checking -or $u.ToolRunner -or $u.AppDownload -or $u.Staged -or $u.AppApplying){return}
    if(-not $u.Candidate -or -not (Test-TrustedAppChannel) -or -not (Get-LauncherIdentity)){if($Automatic){$u.AutoAppAttempted=$true};$u.Message='Cần repo đã xác nhận, asset hợp lệ và chạy bằng EXE portable.';Update-UpdateUi;return}
    if(-not (Test-UpdateIdle)){$u.Message='Đợi hoặc tạm dừng các tác vụ trước khi cập nhật ứng dụng.';Update-UpdateUi;return}
    $c=$u.Candidate
    if(-not $Automatic -and -not (Confirm-UpdateAction "Tải LuVideo v$($c.Version) từ $($c.Repo), kiểm tra SHA-256, sao lưu EXE hiện tại rồi khởi động lại?" 'Cập nhật LuVideo')){return}
    $u.AutoAppAttempted=$true;$u.ManualApply=-not $Automatic
    try{
        $u.AppClient=[System.Net.Http.HttpClient]::new()
        $u.AppClient.Timeout=[TimeSpan]::FromSeconds(90)
        $u.AppClient.MaxResponseContentBufferSize=64MB
        $u.AppClient.DefaultRequestHeaders.UserAgent.ParseAdd('LuVideo-Studio/2.1.0')
        $u.AppDownload=$u.AppClient.GetByteArrayAsync([uri]$c.Url)
        $u.Message="Đang tải v$($c.Version) từ GitHub Releases…"
        Add-UpdateLog $u.Message;Update-UpdateUi
    }catch{$u.Message=$_.Exception.Message;Add-UpdateLog $u.Message;Update-UpdateUi}
}
function Finish-AppDownload {
    $u=$script:updates
    try{
        $bytes=$u.AppDownload.GetAwaiter().GetResult()
        $c=$u.Candidate
        if(-not $c -or $bytes.LongLength -ne $c.Size){throw 'Kích thước asset không khớp với GitHub.'}
        $sha=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$bytes)).ToLowerInvariant()
        if($sha -ne $c.Hash){throw 'SHA-256 không khớp; không cài đặt.'}
        $stage=Join-Path (Join-Path $script:settingsDir 'update-stage') ([guid]::NewGuid().ToString('N'))
        [void](New-Item -ItemType Directory -Path $stage -Force)
        $payload=Join-Path $stage 'payload.exe'
        [IO.File]::WriteAllBytes($payload,[byte[]]$bytes)
        $meta=[Diagnostics.FileVersionInfo]::GetVersionInfo($payload)
        if($meta.ProductName -ne 'LuVideo Studio' -or $meta.CompanyName -ne 'Lucas Pham' -or $meta.ProductVersion -ne $c.Version){throw 'Metadata sản phẩm không khớp với bản phát hành.'}
        if($bytes.Length -lt 128 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A){throw 'Không phải Windows EXE.'}
        $pe=[BitConverter]::ToInt32($bytes,0x3c)
        if($pe -lt 0 -or $pe -gt ($bytes.Length-6) -or [BitConverter]::ToUInt32($bytes,$pe) -ne 0x4550 -or [BitConverter]::ToUInt16($bytes,$pe+4) -ne 0x8664){throw 'Không phải Windows x64 EXE.'}
        $u.Staged=@{Folder=$stage;Payload=$payload;Hash=$sha;Version=$c.Version;Repo=$c.Repo}
        $u.Message="Đã xác minh SHA-256 v$($c.Version). Sẵn sàng cài khi ứng dụng rảnh."
        Add-UpdateLog "$($u.Message) SHA-256: $sha"
    }catch{$u.Message='Không thể chuẩn bị cập nhật: '+$_.Exception.Message;Add-UpdateLog $u.Message}
    finally{$u.AppDownload=$null;if($u.AppClient){$u.AppClient.Dispose();$u.AppClient=$null}}
    Update-UpdateUi
}
function Apply-AppUpdate {
    $u=$script:updates
    if($Demo -or $u.AppApplying -or -not $u.Staged -or -not (Test-UpdateIdle)){return}
    if(-not (Test-TrustedAppChannel) -or $u.Staged.Repo -ne (Get-TrustedRepo)){ $u.Message='Kênh tin cậy thay đổi; không cài asset đã tải.';Update-UpdateUi;return}
    $identity=Get-LauncherIdentity
    if(-not $identity){$u.Message='Không xác định được EXE launcher đang chạy.';Update-UpdateUi;return}
    try{
        $stage=$u.Staged
        $helper=Join-Path $stage.Folder 'UpdateHelper.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'UpdateHelper.ps1') -Destination $helper
        $plan=Join-Path $stage.Folder 'plan.json'
        $pwsh=(Get-Process -Id $PID).Path
        $oldHash=(Get-FileHash -LiteralPath $identity.Path -Algorithm SHA256).Hash.ToLowerInvariant()
        [ordered]@{target=$identity.Path;payload=$stage.Payload;sha256=$stage.Hash;oldHash=$oldHash;version=$stage.Version;launcherPid=$identity.Pid;psPid=$PID;psPath=$pwsh} | ConvertTo-Json | Set-Content -LiteralPath $plan -Encoding utf8
        Save-Queue -Force;Save-Settings
        $psi=[Diagnostics.ProcessStartInfo]::new($pwsh);$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
        foreach($arg in @('-NoLogo','-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',$helper,'-PlanPath',$plan)){$psi.ArgumentList.Add($arg)}
        [void][Diagnostics.Process]::Start($psi)
        $u.AppApplying=$true;Add-UpdateLog 'Đã chạy helper; đóng app để thay thế EXE.'
        if($u.Window){$u.Window.Close()}
        $script:window.Close()
    }catch{$u.AppApplying=$false;$u.Message='Không thể khởi chạy updater: '+$_.Exception.Message;Add-UpdateLog $u.Message;Update-UpdateUi}
}
function Poll-Updates {
    $u=$script:updates
    if($Demo){return}
    if($u.Checking){
        foreach($entry in $u.LocalRuns.ToArray()){
            foreach($line in $entry.Runner.Drain()){[void]$entry.Text.AppendLine($line.Text)}
            if(-not $entry.Runner.Exited){
                if(([datetime]::UtcNow-$entry.Started).TotalSeconds -gt 20){try{$entry.Runner.Stop()}catch{}}
                continue
            }
            $code=$entry.Runner.Finish()
            foreach($line in $entry.Runner.Drain()){[void]$entry.Text.AppendLine($line.Text)}
            $first=@($entry.Text.ToString().Split([char]10)|Where-Object {$_.Trim()}|Select-Object -First 1)
            if($code -eq 0 -and $first.Count -and $first[0] -match '(?<![0-9])v?(\d+\.\d+(?:\.\d+)?(?:\.\d+)?)'){$u.Local[$entry.Name]=$Matches[1]}
            else{$u.Local[$entry.Name]=''}
            $entry.Runner.Dispose();[void]$u.LocalRuns.Remove($entry)
        }
        foreach($entry in $u.RemoteRuns.ToArray()){
            if(-not $entry.Task.IsCompleted){continue}
            try{Parse-RemoteVersion $entry.Key ($entry.Task.GetAwaiter().GetResult())}
            catch{$u.RemoteErrors[$entry.Key]=$_.Exception.Message}
            [void]$u.RemoteRuns.Remove($entry)
        }
        if($u.LocalRuns.Count -eq 0 -and $u.RemoteRuns.Count -eq 0){Finish-UpdateCheck}
    }
    if($u.ToolRunner){
        foreach($line in $u.ToolRunner.Drain()){Add-UpdateLog $line.Text;$u.Message=$line.Text}
        if($u.ToolRunner.Exited){
            $code=$u.ToolRunner.Finish();foreach($line in $u.ToolRunner.Drain()){Add-UpdateLog $line.Text}
            $u.ToolRunner.Dispose();$u.ToolRunner=$null
            $u.Message=if($code -eq 0){'yt-dlp đã thực hiện kiểm tra/cập nhật.'}else{"Cập nhật yt-dlp thất bại (exit $code)."}
            Add-UpdateLog $u.Message;Update-Engine;Start-UpdateCheck
        }
    }
    if($u.AppDownload -and $u.AppDownload.IsCompleted){Finish-AppDownload}
    if(-not $u.Checking -and -not $u.ToolRunner -and -not $u.AppDownload -and -not $u.AppApplying -and (Test-UpdateIdle)){
        if($u.Staged -and ($u.ManualApply -or ($script:settings.AutoAppUpdate -and -not $script:info -and -not $u.Window))){Apply-AppUpdate}
        elseif(-not $u.Staged -and $u.Candidate -and $script:settings.AutoAppUpdate -and -not $u.AutoAppAttempted -and -not $script:info -and -not $u.Window -and (Test-TrustedAppChannel)){Start-AppDownload -Automatic}
        elseif(-not $u.Staged -and -not $u.Window -and $script:settings.AutoYtdlpUpdate -and -not $u.AutoYtdlpAttempted -and $u.ByName['yt-dlp'].Code -eq 'available'){Start-YtdlpUpdate -Automatic}
    }
    # UI refresh is event-driven except during active update; avoid launching or probing while installing.
    if($u.Window -and ($u.ToolRunner -or $u.AppDownload)){Update-UpdateUi}
}
function Stop-UpdateEngine {
    $u=$script:updates
    foreach($entry in $u.LocalRuns.ToArray()){try{$entry.Runner.Stop();$entry.Runner.Dispose()}catch{}}
    if($u.Client){$u.Client.Dispose()}
    if($u.AppClient){$u.AppClient.Dispose()}
}
function Open-UpdateCenter {
    $u=$script:updates
    if($u.Window){return}
    $dialog=Read-Xaml 'UpdateCenter.xaml';$dialog.Owner=$script:window
    try{$dialog.Icon=$script:window.Icon}catch{}
    $u.Window=$dialog
    $c=@{}
    @('RefreshUpdates','UpdateSummary','LastCheckLabel','UpdatesGrid','RepoBox','SaveChannel','AutoAppBox','AutoYtdlpBox','UpdateStatus','InstallApp','InstallYtdlp','OpenRelease','OpenUpdateLog','CloseUpdates')|ForEach-Object {$c[$_]=$dialog.FindName($_)}
    $u.Controls=$c;$c.UpdatesGrid.ItemsSource=$u.Rows
    $c.RepoBox.Text=[string]$script:settings.UpdateRepo
    $c.AutoAppBox.IsChecked=[bool]$script:settings.AutoAppUpdate
    $c.AutoYtdlpBox.IsChecked=[bool]$script:settings.AutoYtdlpUpdate
    $c.RefreshUpdates.Add_Click({Start-UpdateCheck})
    $c.SaveChannel.Add_Click({
        if($Demo){return}
        $c=$script:updates.Controls;$repo=$c.RepoBox.Text.Trim()
        if($repo -notmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$' -or $repo -match '/\.\.?$'){$script:updates.Message='Nhập owner/repository hợp lệ, không nhập URL.';Update-UpdateUi;return}
        if(-not (Confirm-UpdateAction "Bạn xác nhận tin cậy repo công khai $repo để nhận bản phát hành LuVideo Studio? Nếu bật tự cập nhật, app sẽ tải và cài EXE mới có SHA-256 từ repo này. Metadata tác giả không phải chữ ký số." 'Tin cậy kênh cập nhật')){return}
        $script:settings.UpdateRepo=$repo;$script:settings.TrustedUpdateRepo=$repo
        $script:settings.AutoAppUpdate=[bool]$c.AutoAppBox.IsChecked;$script:settings.AutoYtdlpUpdate=[bool]$c.AutoYtdlpBox.IsChecked
        $script:updates.AutoAppAttempted=$false;$script:updates.AutoYtdlpAttempted=$false
        Save-Settings;Start-UpdateCheck
    })
    $c.InstallApp.Add_Click({
        if($script:updates.Staged){
            if(Test-UpdateIdle){$script:updates.ManualApply=$true;Apply-AppUpdate}else{$script:updates.Message='Đợi toàn bộ tác vụ hoàn tất hoặc tạm dừng.';Update-UpdateUi}
        }else{Start-AppDownload}
    })
    $c.InstallYtdlp.Add_Click({Start-YtdlpUpdate})
    $c.OpenRelease.Add_Click({
        $row=$script:updates.Controls.UpdatesGrid.SelectedItem
        if($row -and $row.Link){Start-Process $row.Link}
        else{$repo=Get-TrustedRepo;if($repo){Start-Process "https://github.com/$repo/releases"}}
    })
    $c.OpenUpdateLog.Add_Click({Show-DetailText 'Nhật ký Update Center' $script:updates.Log.ToString()})
    $c.CloseUpdates.Add_Click({$script:updates.Window.Close()})
    Update-UpdateUi
    try{[void]$dialog.ShowDialog()}finally{$u.Window=$null;$u.Controls=$null}
}
$script:ui.UpdateCenterButton.Add_Click({try{Open-UpdateCenter}catch{Show-Notice $_.Exception.Message 'Update Center'}})
