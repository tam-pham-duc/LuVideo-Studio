#requires -Version 7.2
param([switch]$Demo)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'LuVideo Studio requires Windows and WPF.' }
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { throw 'Start with Launch-LuVideo.cmd or pwsh -STA -File LuVideoStudio.ps1' }
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Text;
using System.Collections.Concurrent;
using System.ComponentModel;
using System.Runtime.CompilerServices;
namespace LuVideo {
 public class Line { public bool Error; public string Text; public Line(bool error,string text){Error=error;Text=text;} }
 public class Runner : IDisposable {
   public Process Process {get; private set;}
   private ConcurrentQueue<Line> lines=new ConcurrentQueue<Line>();
   public static Runner Start(string exe,string[] args) {
     var r=new Runner();
     var info=new ProcessStartInfo(exe){UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8};
     foreach(var a in args) info.ArgumentList.Add(a);
     info.Environment["PYTHONUTF8"]="1"; info.Environment["PYTHONIOENCODING"]="utf-8";
     r.Process=new Process{StartInfo=info};
     r.Process.OutputDataReceived+=(s,e)=>{if(e.Data!=null)r.lines.Enqueue(new Line(false,e.Data));};
     r.Process.ErrorDataReceived+=(s,e)=>{if(e.Data!=null)r.lines.Enqueue(new Line(true,e.Data));};
     try { if(!r.Process.Start())throw new Exception("Unable to start yt-dlp"); r.Process.BeginOutputReadLine();r.Process.BeginErrorReadLine(); return r; }
     catch { try {if(!r.Process.HasExited)r.Process.Kill(true);}catch{} r.Process.Dispose();throw; }
   }
   public Line[] Drain(){var all=new System.Collections.Generic.List<Line>();Line v;while(lines.TryDequeue(out v))all.Add(v);return all.ToArray();}
   public bool Exited {get{return Process.HasExited;}}
   public int Finish(){Process.WaitForExit();return Process.ExitCode;}
   public void Stop(){try{if(!Process.HasExited)Process.Kill(true);}catch(InvalidOperationException){}}
   public void Dispose(){Process.Dispose();}
 }
 public class FormatRow : INotifyPropertyChanged {
   private bool selected;
   public event PropertyChangedEventHandler PropertyChanged;
   public bool Checked {get{return selected;}set{selected=value;PropertyChanged?.Invoke(this,new PropertyChangedEventArgs("Checked"));}}
   public string Id{get;set;} public string Resolution{get;set;} public string Fps{get;set;} public string Codec{get;set;} public string Bitrate{get;set;} public string Size{get;set;} public string Note{get;set;} public string Ext{get;set;}
   public long Bytes{get;set;} public bool Approx{get;set;} public bool HasAudio{get;set;} public bool AudioUnknown{get;set;} public double ResRank{get;set;} public double FpsRank{get;set;} public int Rank{get;set;}
 }
 public class UpdateRow : INotifyPropertyChanged {
   public event PropertyChangedEventHandler PropertyChanged;
   private void Change([CallerMemberName]string name=null){PropertyChanged?.Invoke(this,new PropertyChangedEventArgs(name));}
   public string Name{get;set;} public string Link{get;set;}
   private string installed="—",latest="—",status="Đang kiểm tra",code="checking";
   public string Installed{get{return installed;}set{installed=value;Change();}}
   public string Latest{get{return latest;}set{latest=value;Change();}}
   public string Status{get{return status;}set{status=value;Change();}}
   public string Code{get{return code;}set{code=value;Change();}}
 }
 public class PlaceRow {
   public string Label{get;set;} public string Path{get;set;}
   public PlaceRow(string label,string path){Label=label;Path=path;}
 }
 public class JobRow : INotifyPropertyChanged {
   public event PropertyChangedEventHandler PropertyChanged;
   private void Change([CallerMemberName]string name=null){PropertyChanged?.Invoke(this,new PropertyChangedEventArgs(name));}
   public string Id{get;set;}=Guid.NewGuid().ToString("N");
   public string Name{get;set;} public string Folder{get;set;} public string Url{get;set;}
   public string Kind{get;set;} public string Selector{get;set;} public string Container{get;set;}
   public string CreatedUtc{get;set;}=DateTime.UtcNow.ToString("o");
   public string FinalPath{get;set;}
   public Runner Run{get;set;}
   public StringBuilder Log{get;}=new StringBuilder();
   private string state="Queued",speed="—",percent="—"; private double progress=0;
   public string State{get{return state;}set{if(state==value)return;state=value;Change();Change("Status");}}
   public string Status{get{switch(state){
     case "Queued":return "Chờ";case "Starting":return "Khởi động";case "Downloading":return "Đang tải";
     case "Merging":return "Đang xử lý";case "Pausing":return "Đang tạm dừng";case "Paused":return "Tạm dừng";
     case "Cancelling":return "Đang hủy";case "Cancelled":return "Đã hủy";case "Completed":return "Hoàn tất";
     case "Failed":return "Lỗi";default:return state;
   }}}
   public bool CanPause{get{return state=="Queued"||state=="Starting"||state=="Downloading";}}
   public bool CanResume{get{return state=="Paused"||state=="Failed"||state=="Cancelled";}}
   public bool CanCancel{get{return state=="Queued"||state=="Starting"||state=="Downloading"||state=="Merging"||state=="Paused";}}
   public bool IsHistory{get{return state=="Completed"||state=="Failed"||state=="Cancelled";}}
   public bool CanRemove{get{return Run==null&&(IsHistory||state=="Paused");}}
   public bool IsActive{get{return Run!=null||state=="Starting"||state=="Downloading"||state=="Merging"||state=="Pausing"||state=="Cancelling";}}
   public static string ExitState(string before,int exitCode){if(exitCode==0)return "Completed";if(before=="Pausing")return "Paused";if(before=="Cancelling")return "Cancelled";return "Failed";}
   public static string RestoreState(string before){
     switch(before){case "Completed":case "Cancelled":case "Failed":case "Paused":return before;case "Cancelling":return "Cancelled";default:return "Paused";}
   }
   public string Speed{get{return speed;}set{speed=value;Change();}}
   public string Percent{get{return percent;}set{percent=value;Change();}}
   public double Progress{get{return progress;}set{progress=Math.Max(0,Math.Min(100,value));Change();}}
   public void Append(string line){Log.AppendLine(line);if(Log.Length>80000)Log.Remove(0,Log.Length-60000);}
 }

}
'@

function Read-Xaml([string]$name) {
    $reader = [System.Xml.XmlNodeReader]::new([xml](Get-Content -LiteralPath (Join-Path $PSScriptRoot $name) -Raw -Encoding utf8))
    try { [Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Close() }
}
function Show-Notice([string]$message, [string]$title='LuVideo Studio') {
    [void][Windows.MessageBox]::Show($script:window, $message, $title, [Windows.MessageBoxButton]::OK, [Windows.MessageBoxImage]::Information)
}
function Format-Bytes([long]$n) {
    if ($n -le 0) { return '—' }
    if ($n -ge 1GB) { return ('{0:N2} GiB' -f ($n / 1GB)) }
    if ($n -ge 1MB) { return ('{0:N1} MiB' -f ($n / 1MB)) }
    return ('{0:N1} KiB' -f ($n / 1KB))
}
function Format-Duration($n) {
    if ($null -eq $n -or [double]$n -le 0) { return 'Không rõ thời lượng' }
    $s = [TimeSpan]::FromSeconds([double]$n)
    return ('{0:00}:{1:00}:{2:00}' -f [math]::Floor($s.TotalHours),$s.Minutes,$s.Seconds)
}
function Format-Codec([string]$codec) {
    if ($codec -match '^avc') { 'H.264' } elseif ($codec -match '^(hev|hvc|hevc)') { 'H.265' }
    elseif ($codec -match '^av01') { 'AV1' } elseif ($codec -match '^vp09|^vp9') { 'VP9' }
    elseif ($codec -match '^mp4a|^aac') { 'AAC' } elseif ($codec -match '^opus') { 'Opus' } else { $codec }
}
function Get-ValidatedUrl([string]$text) {
    $uri = $null
    if (-not [uri]::TryCreate($text.Trim(),[UriKind]::Absolute,[ref]$uri)) { return $null }
    if ($uri.Scheme -ne 'https' -and $uri.Scheme -ne 'http') { return $null }
    if ($uri.UserInfo -or -not $uri.Host -or $text -match '[\r\n]') { return $null }
    $hostName = $uri.IdnHost.ToLowerInvariant()
    if ($hostName -eq 'www.bilibili.com' -and $uri.AbsolutePath -match '^/(vi|en)/video/') {
        $builder = [UriBuilder]::new($uri)
        $builder.Path = $uri.AbsolutePath -replace '^/(vi|en)/video/','/video/'
        return $builder.Uri.AbsoluteUri
    }
    return $uri.AbsoluteUri
}
$script:settingsDir = Join-Path $env:LOCALAPPDATA 'LuVideoStudio'
$script:settingsPath = Join-Path $script:settingsDir 'settings.json'
$script:historyPath = Join-Path $script:settingsDir 'history-v2.json'
$script:settings = @{ Ytdlp='D:\Tools\yt-dlp\yt-dlp.exe'; Ffmpeg=''; LastFolder='F:\Bilibili'; Recent=@(); JsPath=''; Parallel=2; UpdateRepo='tam-pham-duc/LuVideo-Studio'; TrustedUpdateRepo=''; AutoAppUpdate=$false; AutoYtdlpUpdate=$false }
try {
    if (Test-Path -LiteralPath $script:settingsPath) {
        $stored=Get-Content -LiteralPath $script:settingsPath -Raw | ConvertFrom-Json -AsHashtable
        foreach($key in @($script:settings.Keys)) { if($stored.ContainsKey($key)){$script:settings[$key]=$stored[$key]} }
    }
} catch {}
if (-not (Test-Path -LiteralPath $script:settings.Ytdlp -PathType Leaf)) {
    $cmd = Get-Command yt-dlp.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $script:settings.Ytdlp = $cmd.Source }
}
if (-not $script:settings.Ffmpeg -or -not (Test-Path -LiteralPath $script:settings.Ffmpeg -PathType Leaf)) {
    $cmd = Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $script:settings.Ffmpeg = $cmd.Source }
}
$script:instanceMutex=$null
if(-not $Demo){
    $script:instanceMutex=[Threading.Mutex]::new($false,'Local\LuVideoStudio-v2')
    $acquired=$false
    try{$acquired=$script:instanceMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true}
    if(-not $acquired){
        [void][Windows.MessageBox]::Show('LuVideo Studio 2.x đã mở. Chỉ dùng một cửa sổ để tránh ghi đè hàng đợi.','LuVideo Studio')
        $script:instanceMutex.Dispose()
        return
    }
}
function Get-JsRuntime {
    if($script:settings.JsPath -and (Test-Path -LiteralPath $script:settings.JsPath -PathType Leaf)){
        $name=[IO.Path]::GetFileNameWithoutExtension($script:settings.JsPath).ToLowerInvariant()
        if($name -in @('deno','node')){return @{Name=$name;Path=$script:settings.JsPath}}
    }
    $toolFolder=Split-Path -Parent $script:settings.Ytdlp
    foreach($name in @('deno','node')){
        if($toolFolder){
            $local=Join-Path $toolFolder ($name+'.exe')
            if(Test-Path -LiteralPath $local -PathType Leaf){return @{Name=$name;Path=$local}}
        }
        $cmd=Get-Command ($name+'.exe') -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if($cmd){return @{Name=$name;Path=$cmd.Source}}
    }
    return $null
}
function Get-JsArguments {
    $rt=Get-JsRuntime
    if($rt){return @('--js-runtimes',($rt.Name+':'+$rt.Path))}
}
function Save-Settings {
    if ($Demo) { return }
    try {
        [void](New-Item -ItemType Directory -Path $script:settingsDir -Force)
        $script:settings | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:settingsPath -Encoding utf8
    } catch { $script:ui.StatusText.Text = 'Không thể lưu thiết lập: ' + $_.Exception.Message }
}
$script:window = Read-Xaml 'MainWindow.xaml'
$script:buildInfo = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'BuildInfo.json') -Raw -Encoding utf8 | ConvertFrom-Json
try {
    $script:window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri](Join-Path $PSScriptRoot 'AppIcon.ico'))
} catch {}
$script:ui = @{}
@('BrandImage','EngineStatus','UpdateCenterButton','RuntimeButton','SettingsButton','AboutButton','NavNewButton','NavQueueButton','UpdateNotice','QueueSummary','AnalyzeView','UrlBox','PasteButton','AnalyzeButton','StopProbeButton','ThumbPlaceholder','ThumbnailImage','SourceLabel','VideoTitle','VideoMeta','SaveThumb','SaveAudio','ContainerBox','ProbeLogButton','BestButton','ClearButton','VideoGrid','BestAudioButton','AudioGrid','EstimateLabel','SelectionNote','DownloadButton','QueueView','RunningCount','PendingCount','PausedCount','DoneCount','QueueSearch','QueueFilter','ParallelBox','PauseButton','ResumeButton','CancelButton','PauseAllButton','ResumeAllButton','RemoveButton','ClearHistoryButton','QueueCount','QueueGrid','JobDetail','OpenFolderButton','LogButton','StatusText') | ForEach-Object {$script:ui[$_]=$script:window.FindName($_)}
try { $script:ui.BrandImage.Source = [Windows.Media.Imaging.BitmapImage]::new([uri](Join-Path $PSScriptRoot 'AppIcon.png')) } catch {}
$script:videos=[System.Collections.ObjectModel.ObservableCollection[LuVideo.FormatRow]]::new()
$script:audios=[System.Collections.ObjectModel.ObservableCollection[LuVideo.FormatRow]]::new()
$script:jobs=[System.Collections.ObjectModel.ObservableCollection[LuVideo.JobRow]]::new()
$script:ui.VideoGrid.ItemsSource=$script:videos
$script:ui.AudioGrid.ItemsSource=$script:audios
$script:ui.QueueGrid.ItemsSource=$script:jobs
$script:queueView=[Windows.Data.CollectionViewSource]::GetDefaultView($script:jobs)
$script:queueDirty=$false;$script:queueViewDirty=$true;$script:lastSave=[datetime]::MinValue;$script:historyWriteBlocked=$false
try{$script:ui.ParallelBox.SelectedIndex=[Math]::Max(0,[Math]::Min(2,[int]$script:settings.Parallel-1))}catch{}
$script:info=$null; $script:currentUrl=$null; $script:loadedInput=''; $script:probe=$null; $script:lastAttempt=''; $script:editAt=[datetime]::UtcNow
$script:probeText=[System.Text.StringBuilder]::new(); $script:probeErrors=[System.Text.StringBuilder]::new()
$script:probeStarted=[datetime]::UtcNow
function Has-Tools {
    if ($Demo){return $true}
    return ((Test-Path -LiteralPath $script:settings.Ytdlp -PathType Leaf) -and $script:settings.Ffmpeg -and (Test-Path -LiteralPath $script:settings.Ffmpeg -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $script:settings.Ffmpeg) 'ffprobe.exe') -PathType Leaf))
}
function Update-Engine {
    if ($Demo) { $script:ui.EngineStatus.Text='DEMO · dữ liệu mẫu'; return }
    if (Has-Tools) { $rt=Get-JsRuntime; $js=if($rt){' · JS '+$rt.Name}else{' · chưa có JS runtime'}; $script:ui.EngineStatus.Text='● Công cụ sẵn sàng'+$js;$script:ui.EngineStatus.Foreground=[Windows.Media.Brushes]::LightGreen}
    else {$script:ui.EngineStatus.Text='● Thiếu công cụ · chọn Công cụ';$script:ui.EngineStatus.Foreground=[Windows.Media.Brushes]::Orange}
}
function Pick-Executable([string]$title,[string]$current,[string]$filter) {
    $dialog=[Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Title=$title; $dialog.Filter=$filter; $dialog.CheckFileExists=$true
    if ($current -and (Test-Path -LiteralPath $current -PathType Leaf)) { $dialog.InitialDirectory=Split-Path -Parent $current; $dialog.FileName=Split-Path -Leaf $current }
    if ($dialog.ShowDialog($script:window) -eq $true) {return $dialog.FileName}
    return $null
}
function Reset-Metadata {
    $script:info=$null;$script:currentUrl=$null;$script:loadedInput=''
    $script:videos.Clear();$script:audios.Clear()
    $script:ui.ThumbnailImage.Source=$null;$script:ui.ThumbPlaceholder.Text='Chưa có thumbnail';$script:ui.ThumbPlaceholder.Visibility='Visible'
    $script:ui.SaveThumb.IsChecked=$false;$script:ui.SaveAudio.IsChecked=$false
    $script:ui.VideoTitle.Text='Đang phân tích…';$script:ui.VideoMeta.Text='';$script:ui.SourceLabel.Text='ĐANG KIỂM TRA'
}
function New-FormatRow($f,[int]$rank,[bool]$audioOnly) {
    $r=[LuVideo.FormatRow]::new()
    $r.Id=[string]$f.format_id;$r.Ext=[string]$f.ext
    $r.Rank=$rank;$r.ResRank=[double]$f.height;$r.FpsRank=[double]$f.fps
    $r.Resolution=if($f.width -and $f.height){"$($f.width) × $($f.height)"}elseif($f.resolution){[string]$f.resolution}else{'Nguồn gốc'}
    $r.Fps=if($f.fps){[string]$f.fps}else{'—'}
    $r.Codec=Format-Codec $(if($audioOnly){$f.acodec}else{$f.vcodec})
    $r.AudioUnknown=(-not $audioOnly -and (-not $f.acodec -or $f.acodec -eq 'unknown'))
    $r.HasAudio=([bool]$f.acodec -and $f.acodec -ne 'none' -and $f.acodec -ne 'unknown') -or $r.AudioUnknown
    if(-not $r.Codec){$r.Codec='Không rõ'}
    $rate=if($audioOnly){if($f.abr){$f.abr}else{$f.tbr}}else{if($f.vbr){$f.vbr}else{$f.tbr}}
    $r.Bitrate=if($rate){'{0:N0} kb/s' -f [double]$rate}else{'—'}
    $r.Bytes=if($f.filesize){[long]$f.filesize}elseif($f.filesize_approx){[long]$f.filesize_approx}else{0}
    $r.Approx=(!$f.filesize -and $r.Bytes -gt 0)
    $r.Size=$(if($r.Approx){'~ '}) + (Format-Bytes $r.Bytes)
    $details=@()
    if($audioOnly){if($f.language){$details+=[string]$f.language}else{$details+='Ngôn ngữ không rõ'}}
    else {if($r.AudioUnknown){$details+='Audio chưa xác minh'}elseif($r.HasAudio){$details+='Có audio'}else{$details+='Video riêng'}}
    if($f.format_note){$details+=[string]$f.format_note}
    if($r.Ext){$details+=$r.Ext.ToUpperInvariant()}
    $r.Note=$details -join ' · '
    return $r
}
function Select-Best {
    foreach($row in $script:videos){$row.Checked=$false}
    if($script:videos.Count -gt 0){
        $best=if($script:audios.Count -gt 0){$script:videos[0]}else{$script:videos | Where-Object HasAudio | Select-Object -First 1}
        if($best){$best.Checked=$true}
    }
    if($script:audios.Count -gt 0){$script:ui.AudioGrid.SelectedIndex=0}
}
function Apply-Metadata($info,[string]$sourceUrl) {
    if($info._type -in @('playlist','multi_video') -or $null -ne $info.entries) { throw 'Link này trả về danh sách nhiều video. Hãy dán URL của một video cụ thể.' }
    $script:info=$info;$script:currentUrl=$sourceUrl;$script:loadedInput=$script:lastAttempt
    $script:ui.VideoTitle.Text=[string]$info.title
    $source=if($info.extractor_key){[string]$info.extractor_key}else{([uri]$sourceUrl).Host}
    $script:ui.SourceLabel.Text=$source.ToUpperInvariant()
    $uploader=if($info.uploader){[string]$info.uploader}else{$source}
    $script:ui.VideoMeta.Text="$uploader  ·  $(Format-Duration $info.duration)  ·  $($info.id)"
    $rowsV=[System.Collections.Generic.List[LuVideo.FormatRow]]::new()
    $rowsA=[System.Collections.Generic.List[LuVideo.FormatRow]]::new()
    $i=0
    $formats=@($info.formats)
    if(-not $info.formats -and $info.url -and $info.format_id){$formats=@($info)}
    foreach($format in $formats){
        $i++
        if(-not $format -or -not $format.format_id -or -not $format.url -or $format.has_drm -eq $true){continue}
        $video=$format.vcodec -and $format.vcodec -ne 'none' -and $format.vcodec -ne 'images'
        $audio=$format.acodec -and $format.acodec -ne 'none'
        $mediaExt=[string]$format.ext
        $directVideo=(!$format.vcodec -and $mediaExt -match '^(mp4|mkv|webm|mov|avi|flv|ts|m4v|mpeg|mpg)$')
        $directAudio=(!$format.vcodec -and $mediaExt -match '^(mp3|m4a|aac|opus|wav|flac|ogg)$')
        if($video -or $directVideo){$rowsV.Add((New-FormatRow $format $i $false))}
        elseif($audio -or $directAudio){$rowsA.Add((New-FormatRow $format $i $true))}
    }
    foreach($r in ($rowsV | Sort-Object ResRank,FpsRank,Rank -Descending)){$script:videos.Add($r)}
    foreach($r in ($rowsA | Sort-Object Rank -Descending)){$script:audios.Add($r)}
    if($info.thumbnail -and -not $Demo) {
        try {
            $uri=[uri]$info.thumbnail
            if($uri.Scheme -in @('https','http')){
                $bitmap=[Windows.Media.Imaging.BitmapImage]::new()
                $bitmap.BeginInit();$bitmap.UriSource=$uri;$bitmap.DecodePixelWidth=560;$bitmap.EndInit()
                $script:ui.ThumbnailImage.Source=$bitmap
                $script:ui.ThumbPlaceholder.Visibility='Collapsed'
            }
        } catch { $script:ui.ThumbPlaceholder.Text='Không xem được thumbnail';$script:ui.ThumbPlaceholder.Visibility='Visible' }
    }
    if ($Demo) { $script:ui.ThumbPlaceholder.Text='Thumbnail mẫu (không truy cập mạng)' }
    Select-Best
    $script:ui.StatusText.Text="$source · $($script:videos.Count) định dạng video · $($script:audios.Count) track audio. Chỉ hiện luồng truy cập được."
    if(-not $Demo -and $sourceUrl -match '(youtube\.com|youtu\.be)' -and -not (Get-JsRuntime)){$script:ui.StatusText.Text+=' Cần JS runtime để truy vấn đầy đủ chất lượng YouTube.'}
}
function Start-Probe {
    if($script:probe -or $script:updates.ToolRunner -or $script:updates.AppApplying){return}
    $script:lastAttempt=$script:ui.UrlBox.Text.Trim()
    if($Demo){ return }
    $script:loadedInput=''
    $url=Get-ValidatedUrl $script:lastAttempt
    if(-not $url){Reset-Metadata;$script:ui.VideoTitle.Text='URL không hợp lệ';$script:ui.SourceLabel.Text='CHƯA CÓ NGUỒN';$script:ui.StatusText.Text='Hãy dán URL HTTP(S) hợp lệ của một video.';return}
    if(-not (Has-Tools)){Show-Notice 'Chưa tìm thấy yt-dlp.exe hoặc FFmpeg/FFprobe. Nhấn Công cụ để chọn đường dẫn.';return}
    Reset-Metadata
    $script:probeText.Clear() | Out-Null;$script:probeErrors.Clear() | Out-Null
    $script:probeStarted=[datetime]::UtcNow
    $script:probeUrl=$url
    $script:ui.AnalyzeButton.IsEnabled=$false;$script:ui.StopProbeButton.IsEnabled=$true
    $script:ui.StatusText.Text='Đang đọc thông tin nguồn bằng yt-dlp…'
    try {
        $script:probe=[LuVideo.Runner]::Start($script:settings.Ytdlp,[string[]](@('--ignore-config','--no-playlist','--skip-download','--dump-single-json','--no-progress','--socket-timeout','25','--retries','2','--extractor-retries','2')+@(Get-JsArguments)+@('--',$url)))
    } catch {
        $script:ui.AnalyzeButton.IsEnabled=$true;$script:ui.StopProbeButton.IsEnabled=$false
        $script:ui.VideoTitle.Text='Không phân tích được'
        $script:ui.StatusText.Text=$_.Exception.Message
    }
}
function Drain-Probe {
    foreach($line in $script:probe.Drain()){
        if($line.Error){[void]$script:probeErrors.AppendLine($line.Text)}
        else{[void]$script:probeText.AppendLine($line.Text)}
    }
}
function Complete-Probe {
    if(-not $script:probe){return}
    Drain-Probe
    if(-not $script:probe.Exited){
        if(([datetime]::UtcNow-$script:probeStarted).TotalSeconds -gt 180){$script:probe.Stop();$script:ui.StatusText.Text='Phân tích quá thời gian chờ.'}
        return
    }
    $code=$script:probe.Finish();Drain-Probe;$script:probe.Dispose();$script:probe=$null
    $script:ui.AnalyzeButton.IsEnabled=$true;$script:ui.StopProbeButton.IsEnabled=$false
    if($script:ui.UrlBox.Text.Trim() -ne $script:lastAttempt){return}
    try {
        if($code -ne 0){$errText=$script:probeErrors.ToString().Trim();if(-not $errText){$errText="yt-dlp exit code $code"};throw $errText}
        $metadata=$script:probeText.ToString() | ConvertFrom-Json -Depth 100
        Apply-Metadata $metadata $script:probeUrl
    } catch {
        $script:info=$null;$script:currentUrl=$null
        $script:ui.VideoTitle.Text='Không lấy được thông tin video';$script:ui.SourceLabel.Text='KHÔNG THỂ PHÂN TÍCH'
        $msg=$_.Exception.Message
        if($msg.Length -gt 350){$msg=$msg.Substring(0,350)+'…'}
        $script:ui.StatusText.Text=$msg
        if($script:probeUrl -match '(youtube\.com|youtu\.be)' -and -not (Get-JsRuntime)){$script:ui.StatusText.Text='YouTube có thể cần Deno/Node. Nhấn JS Runtime để cấu hình, hoặc Chi tiết phân tích để xem lỗi.'}
    }
}
function Update-Selection {
    $valid=$null -ne $script:info -and ($Demo -or ($script:ui.UrlBox.Text.Trim() -eq $script:loadedInput))
    $script:ui.SaveThumb.IsEnabled=$valid -and [bool]$script:info.thumbnail
    $script:ui.SaveAudio.IsEnabled=$valid -and $script:audios.Count -gt 0
    $chosen=@($script:videos | Where-Object Checked)
    $audio=$script:ui.AudioGrid.SelectedItem
    $thumb=$valid -and $script:ui.SaveThumb.IsChecked -and $script:info.thumbnail
    $separate=$valid -and $script:ui.SaveAudio.IsChecked -and $audio
    $bytes=[long]0;$unknown=$false;$approx=$false;$canDownload=$true
    foreach($v in $chosen){
        $bytes+=$v.Bytes; if($v.Bytes -le 0){$unknown=$true};if($v.Approx){$approx=$true}
        if(-not $v.HasAudio){
            if(-not $audio){$canDownload=$false}
            else{$bytes+=$audio.Bytes;if($audio.Bytes -le 0){$unknown=$true};if($audio.Approx){$approx=$true}}
        }
    }
    if($separate){$bytes+=$audio.Bytes;if($audio.Bytes -le 0){$unknown=$true};if($audio.Approx){$approx=$true}}
    $sizeText=Format-Bytes $bytes
    if($unknown){$sizeText=if($bytes -gt 0){"Ít nhất $sizeText + phần chưa rõ"}else{'Chưa rõ'}}
    elseif($approx){$sizeText='~ '+$sizeText}
    if($thumb){$sizeText+=' + ảnh'}
    $script:ui.EstimateLabel.Text="Dung lượng: $sizeText"
    $total=$chosen.Count+[int][bool]$separate+[int][bool]$thumb
    $script:ui.SelectionNote.Text=if(-not $canDownload){'Thiếu track âm thanh cho video đã chọn.'}elseif(@($chosen | Where-Object AudioUnknown).Count -gt 0){"$total tác vụ · một số nguồn trực tiếp chưa xác minh audio."}else{"$total tác vụ · giữ audio nguồn, ghép track nếu cần."}
    $script:ui.DownloadButton.IsEnabled=$valid -and $canDownload -and $total -gt 0 -and (Has-Tools) -and -not $script:probe
}

function Set-PickerLocation([string]$path) {
    $p=$script:picker
    try{
        $expanded=[Environment]::ExpandEnvironmentVariables($path.Trim())
        if(-not [IO.Path]::IsPathFullyQualified($expanded)){throw 'Nhập đường dẫn tuyệt đối, ví dụ F:\Bilibili.'}
        $item=Get-Item -LiteralPath $expanded -ErrorAction Stop
        if(-not $item.PSIsContainer -or $item.PSProvider.Name -ne 'FileSystem'){throw 'Đây không phải thư mục.'}
        $p.Current=$item.FullName;$p.PathBox.Text=$p.Current
        $list=[System.Collections.Generic.List[LuVideo.PlaceRow]]::new()
        foreach($dir in (Get-ChildItem -LiteralPath $p.Current -Directory -ErrorAction Stop | Sort-Object Name)){
            $list.Add([LuVideo.PlaceRow]::new('▸  '+$dir.Name,$dir.FullName))
        }
        $p.Folders.ItemsSource=$list
        $p.FolderStatus.Text="Lưu tại: $($p.Current)"
        try {
            $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($p.Current))
            $p.DiskInfo.Text="Trống $(Format-Bytes $drive.AvailableFreeSpace) / $(Format-Bytes $drive.TotalSize)"
        } catch {$p.DiskInfo.Text='Không xác định dung lượng trống'}
    } catch {
        $p.Folders.ItemsSource=$null;$p.FolderStatus.Text=$_.Exception.Message
    }
}
function Ask-FolderName {
    $dialog=[Windows.Window]::new()
    $dialog.Title='Tạo thư mục mới';$dialog.Width=420;$dialog.Height=180;$dialog.Owner=$script:picker.Window
    $dialog.WindowStartupLocation='CenterOwner';$dialog.ResizeMode='NoResize';$dialog.Background=[Windows.Media.Brushes]::White
    $panel=[Windows.Controls.StackPanel]::new();$panel.Margin=[Windows.Thickness]::new(16)
    $label=[Windows.Controls.TextBlock]::new();$label.Text='Tên thư mục';$panel.Children.Add($label) | Out-Null
    $input=[Windows.Controls.TextBox]::new();$input.Margin=[Windows.Thickness]::new(0,7,0,12);$input.Padding=[Windows.Thickness]::new(8);$panel.Children.Add($input) | Out-Null
    $button=[Windows.Controls.Button]::new();$button.Content='Tạo';$button.IsDefault=$true;$button.Padding=[Windows.Thickness]::new(8);$panel.Children.Add($button) | Out-Null
    $button.Add_Click({param($sender,$e) [Windows.Window]::GetWindow($sender).DialogResult=$true})
    $dialog.Content=$panel;$input.Focus()|Out-Null
    if($dialog.ShowDialog() -eq $true){return $input.Text.Trim()}
    return $null
}
function Show-FolderPicker {
    $script:picker=@{Window=(Read-Xaml 'FolderPicker.xaml'); Current='';Result=$null}
    $p=$script:picker
    $p.Window.Owner=$script:window
    @('UpButton','PathBox','GoButton','NativeButton','Places','Folders','DiskInfo','NewFolderButton','FolderStatus','CancelFolderButton','ChooseFolderButton') | ForEach-Object {$p[$_]=$p.Window.FindName($_)}
    $places=[System.Collections.Generic.List[LuVideo.PlaceRow]]::new()
    $seen=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $favorites=[System.Collections.Generic.List[LuVideo.PlaceRow]]::new()
    $favorites.Add([LuVideo.PlaceRow]::new('Thư mục lần trước',[string]$script:settings.LastFolder))
    $favorites.Add([LuVideo.PlaceRow]::new('Bilibili','F:\Bilibili'))
    $favorites.Add([LuVideo.PlaceRow]::new('Downloads',(Join-Path $env:USERPROFILE 'Downloads')))
    $favorites.Add([LuVideo.PlaceRow]::new('Desktop',[Environment]::GetFolderPath('DesktopDirectory')))
    $favorites.Add([LuVideo.PlaceRow]::new('Documents',[Environment]::GetFolderPath('MyDocuments')))
    foreach($recent in @($script:settings.Recent)){
        if($recent){$favorites.Add([LuVideo.PlaceRow]::new(('Gần đây · '+[IO.Path]::GetFileName($recent)),$recent))}
    }
    foreach($favorite in $favorites){
        if($favorite.Path -and (Test-Path -LiteralPath $favorite.Path -PathType Container) -and $seen.Add($favorite.Path)){
            $places.Add($favorite)
        }
    }
    foreach($drive in [IO.DriveInfo]::GetDrives()){
        try{if($drive.IsReady -and $seen.Add($drive.RootDirectory.FullName)){
            $label=if($drive.VolumeLabel){$drive.VolumeLabel}else{'Ổ đĩa'}
            $places.Add([LuVideo.PlaceRow]::new("$($drive.Name)  $label", $drive.RootDirectory.FullName))
        }}catch{}
    }
    $p.Places.ItemsSource=$places
    $p.Places.Add_SelectionChanged({if($script:picker.Places.SelectedItem){Set-PickerLocation $script:picker.Places.SelectedItem.Path}})
    $p.Folders.Add_MouseDoubleClick({if($script:picker.Folders.SelectedItem){Set-PickerLocation $script:picker.Folders.SelectedItem.Path}})
    $p.Folders.Add_SelectionChanged({
        $picked=$script:picker.Folders.SelectedItem
        if($picked){$script:picker.FolderStatus.Text="Lưu tại: $($picked.Path)"}
        else{$script:picker.FolderStatus.Text="Lưu tại: $($script:picker.Current)"}
    })
    $p.GoButton.Add_Click({Set-PickerLocation $script:picker.PathBox.Text})
    $p.PathBox.Add_KeyDown({param($sender,$e)if($e.Key -eq 'Enter'){Set-PickerLocation $script:picker.PathBox.Text;$e.Handled=$true}})
    $p.UpButton.Add_Click({
        if($script:picker.Current){
            $parent=[IO.Directory]::GetParent($script:picker.Current)
            if($parent){Set-PickerLocation $parent.FullName}
        }
    })
    $p.NativeButton.Add_Click({
        $dlg=[System.Windows.Forms.FolderBrowserDialog]::new()
        try {
            $dlg.Description='Chọn thư mục lưu';$dlg.ShowNewFolderButton=$true
            if($dlg.PSObject.Properties['UseDescriptionForTitle']){$dlg.UseDescriptionForTitle=$true}
            $dlg.SelectedPath=$script:picker.Current
            if($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK){Set-PickerLocation $dlg.SelectedPath}
        } finally {$dlg.Dispose()}
    })
    $p.NewFolderButton.Add_Click({
        if(-not $script:picker.Current){return}
        $name=Ask-FolderName
        if(-not $name){return}
        try {
            if($name -in @('.','..') -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $name.EndsWith('.') -or $name.EndsWith(' ')){throw 'Tên thư mục không hợp lệ.'}
            $new=Join-Path $script:picker.Current $name
            [void][IO.Directory]::CreateDirectory($new)
            Set-PickerLocation $new
        }catch{$script:picker.FolderStatus.Text=$_.Exception.Message}
    })
    $p.CancelFolderButton.Add_Click({$script:picker.Window.DialogResult=$false})
    $p.ChooseFolderButton.Add_Click({
        try {
            $path=if($script:picker.PathBox.Text.Trim() -ne $script:picker.Current){$script:picker.PathBox.Text.Trim()}elseif($script:picker.Folders.SelectedItem){$script:picker.Folders.SelectedItem.Path}else{$script:picker.Current}
            $path=[Environment]::ExpandEnvironmentVariables($path)
            if(-not [IO.Path]::IsPathFullyQualified($path)){throw 'Đường dẫn phải là đường dẫn tuyệt đối.'}
            $item=Get-Item -LiteralPath $path -ErrorAction Stop
            if(-not $item.PSIsContainer -or $item.PSProvider.Name -ne 'FileSystem'){throw 'Hãy chọn thư mục có thật.'}
            $script:picker.Result=$item.FullName
            $script:picker.Window.DialogResult=$true
        }catch{$script:picker.FolderStatus.Text=$_.Exception.Message}
    })
    $initial=$script:settings.LastFolder
    if(-not $initial -or -not (Test-Path -LiteralPath $initial -PathType Container)){
        $initial=Join-Path $env:USERPROFILE 'Downloads'
        if(-not (Test-Path -LiteralPath $initial -PathType Container)){$initial=$env:USERPROFILE}
    }
    Set-PickerLocation $initial
    $result=$null
    if($p.Window.ShowDialog() -eq $true){$result=$p.Result}
    $script:picker=$null
    return $result
}

function Show-View([string]$which) {
    $isQueue=$which -eq 'queue'
    $script:ui.AnalyzeView.Visibility=if($isQueue){'Collapsed'}else{'Visible'}
    $script:ui.QueueView.Visibility=if($isQueue){'Visible'}else{'Collapsed'}
    $primary=[Windows.Media.BrushConverter]::new().ConvertFromString('#2868DC')
    $normal=[Windows.Media.BrushConverter]::new().ConvertFromString('#253247')
    $script:ui.NavNewButton.Background=if($isQueue){$normal}else{$primary}
    $script:ui.NavQueueButton.Background=if($isQueue){$primary}else{$normal}
}
function Set-JobState([LuVideo.JobRow]$job,[string]$state) {
    if($job.State -eq $state){return}
    $job.State=$state;$script:queueDirty=$true;$script:queueViewDirty=$true
}
function Save-Queue([switch]$Force) {
    if($Demo -or $script:historyWriteBlocked -or (-not $Force -and (-not $script:queueDirty -or ([datetime]::UtcNow-$script:lastSave).TotalSeconds -lt 3))){return}
    try {
        [void](New-Item -ItemType Directory -Path $script:settingsDir -Force)
        $items=@($script:jobs | ForEach-Object {
            $text=$_.Log.ToString()
            if($text.Length -gt 10000){$text=$text.Substring($text.Length-10000)}
            [ordered]@{
                id=$_.Id;name=$_.Name;folder=$_.Folder;url=$_.Url;kind=$_.Kind;selector=$_.Selector;container=$_.Container
                state=$_.State;progress=$_.Progress;percent=$_.Percent;createdUtc=$_.CreatedUtc;finalPath=$_.FinalPath;log=$text
            }
        })
        $tmp=$script:historyPath+'.tmp'
        [ordered]@{schema=2;jobs=$items} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tmp -Encoding utf8
        [IO.File]::Move($tmp,$script:historyPath,$true)
        $script:queueDirty=$false;$script:lastSave=[datetime]::UtcNow
    } catch {
        $script:lastSave=[datetime]::UtcNow
        $script:ui.StatusText.Text='Không lưu được lịch sử: '+$_.Exception.Message
    }
}
function Load-Queue {
    if($Demo -or -not (Test-Path -LiteralPath $script:historyPath -PathType Leaf)){return}
    try {
        $stored=Get-Content -LiteralPath $script:historyPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
        if($stored.schema -ne 2){throw 'Phiên bản dữ liệu lịch sử không hỗ trợ.'}
        $invalid=0;$seen=[System.Collections.Generic.HashSet[string]]::new()
        foreach($row in @($stored.jobs)){
            try{
                if(-not $row -or -not $row.id -or -not $seen.Add([string]$row.id)){throw 'ID thiếu hoặc trùng'}
                if($row.kind -notin @('video','audio','thumbnail')){throw 'Loại tác vụ không hợp lệ'}
                $url=Get-ValidatedUrl ([string]$row.url)
                if(-not $url -or -not [IO.Path]::IsPathFullyQualified([string]$row.folder)){throw 'Đường dẫn không hợp lệ'}
                if($row.kind -ne 'thumbnail' -and (-not $row.selector -or ([string]$row.selector).Length -gt 300 -or $row.selector -match '[\r\n]')){throw 'Format ID không hợp lệ'}
                if($row.kind -eq 'video' -and $row.container -notin @('mp4','mkv')){throw 'Container không hợp lệ'}
                $j=[LuVideo.JobRow]::new();$j.Id=[string]$row.id;$j.Name=[string]$row.name;$j.Folder=[string]$row.folder
                $j.Url=$url;$j.Kind=[string]$row.kind;$j.Selector=[string]$row.selector;$j.Container=[string]$row.container
                $j.CreatedUtc=[string]$row.createdUtc;$j.FinalPath=[string]$row.finalPath
                $j.State=[LuVideo.JobRow]::RestoreState([string]$row.state)
                $j.Progress=[double]$row.progress;$j.Percent=if($row.percent){[string]$row.percent}else{'—'}
                if($row.log){$j.Append([string]$row.log)}
                if($j.State -eq 'Paused' -and $row.state -ne 'Paused'){$j.Append('Khôi phục từ phiên trước; bấm Tiếp tục để tải lại phần còn thiếu.')}
                $script:jobs.Add($j)
            }catch{$invalid++}
        }
        $script:queueDirty=$true;$script:queueViewDirty=$true
        $script:ui.StatusText.Text="Đã khôi phục $($script:jobs.Count) tác vụ. Tác vụ gián đoạn nằm ở trạng thái Tạm dừng."
        if($invalid){
            try{Copy-Item -LiteralPath $script:historyPath -Destination ($script:historyPath+'.invalid-'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'.bak') -ErrorAction Stop}
            catch{$script:historyWriteBlocked=$true}
            $script:ui.StatusText.Text+=" Bỏ qua $invalid bản ghi không hợp lệ. Kiểm tra bản sao lưu."
        }
    }catch{
        # Preserve a corrupt original instead of silently overwriting it.
        try{
            $backup=$script:historyPath+'.invalid-'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'.bak'
            Copy-Item -LiteralPath $script:historyPath -Destination $backup -ErrorAction Stop
            $script:ui.StatusText.Text='Lịch sử không đọc được. Đã lưu bản sao trước khi tạo lịch sử mới.'
        }catch{$script:historyWriteBlocked=$true;$script:ui.StatusText.Text='Không thể đọc hoặc sao lưu lịch sử. Tắt ghi lịch sử để tránh mất dữ liệu.'}
    }
}
function New-Job([string]$name,[string]$folder,[string]$url,[string]$kind,[string]$selector,[string]$container) {
    if(@($script:jobs | Where-Object {
        -not $_.IsHistory -and $_.Url -eq $url -and $_.Folder -eq $folder -and $_.Kind -eq $kind -and $_.Selector -eq $selector -and $_.Container -eq $container
    }).Count -gt 0){return $false}
    $j=[LuVideo.JobRow]::new();$j.Name=$name;$j.Folder=$folder;$j.Url=$url;$j.Kind=$kind;$j.Selector=$selector;$j.Container=$container
    $script:jobs.Add($j);$script:queueDirty=$true;$script:queueViewDirty=$true
    return $true
}
function Get-JobArguments([LuVideo.JobRow]$j,[int]$limit) {
    if(-not (Has-Tools)){throw 'Thiếu yt-dlp hoặc FFmpeg/FFprobe.'}
    if(-not (Test-Path -LiteralPath $j.Folder -PathType Container)){throw 'Thư mục lưu không còn tồn tại. Kết nối lại ổ đĩa rồi thử lại.'}
    $fragments=if($limit -eq 1){16}else{4}
    $base=@('--ignore-config','--no-playlist','--continue','--part','--no-overwrites','--no-abort-on-error','--abort-on-unavailable-fragments','--retries','10','--fragment-retries','10','--file-access-retries','10','--socket-timeout','30','--windows-filenames','--newline','--progress','--progress-delta','0.5','--no-simulate','--concurrent-fragments',[string]$fragments,'--progress-template','download:LU_PROGRESS|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s','--progress-template','postprocess:LU_POST|%(progress.status)s','--ffmpeg-location',(Split-Path -Parent $script:settings.Ffmpeg),'-P',$j.Folder)
    $safe=$j.Selector -replace '[^a-zA-Z0-9_.+-]','_'
    $prefix='%(title).105B [%(id)s]'
    switch($j.Kind){
        'video'{$specific=@('-f',$j.Selector,'--merge-output-format',$j.Container,'--remux-video',$j.Container,'--print','after_move:LU_FINAL|%(filepath)s','-o',"$prefix [$safe].%(ext)s")}
        'audio'{$specific=@('-f',$j.Selector,'--print','after_move:LU_FINAL|%(filepath)s','-o',"$prefix [audio-$safe].%(ext)s")}
        'thumbnail'{$specific=@('--skip-download','--write-thumbnail','-o',"$prefix [thumbnail].%(ext)s")}
        default{throw 'Loại tác vụ không hợp lệ.'}
    }
    return [string[]]($base+@(Get-JsArguments)+$specific+@('--',$j.Url))
}
function Add-SelectedJobs {
    if(-not $script:info -or -not $script:currentUrl -or (-not $Demo -and $script:ui.UrlBox.Text.Trim() -ne $script:loadedInput)){return}
    $chosen=@($script:videos | Where-Object Checked)
    $audio=$script:ui.AudioGrid.SelectedItem
    $thumb=[bool]($script:ui.SaveThumb.IsChecked -and $script:info.thumbnail)
    $separate=[bool]($script:ui.SaveAudio.IsChecked -and $audio)
    $container=if($script:ui.ContainerBox.SelectedIndex -eq 1){'mkv'}else{'mp4'}
    $url=$script:currentUrl;$title=[string]$script:info.title
    if(@($chosen|Where-Object {-not $_.HasAudio}).Count -gt 0 -and -not $audio){Show-Notice 'Video đã chọn cần một track âm thanh.';return}
    $folder=Show-FolderPicker
    if(-not $folder){return}
    $script:settings.LastFolder=$folder
    $script:settings.Recent=@(@($folder)+@($script:settings.Recent) | Select-Object -Unique -First 5)
    Save-Settings
    $added=0
    foreach($v in $chosen){
        $selector=if($v.HasAudio){$v.Id}else{$v.Id+'+'+$audio.Id}
        $label="[video $($v.Resolution) $($v.Codec)] $title"
        if(New-Job $label $folder $url 'video' $selector $container){$added++}
    }
    if($separate -and (New-Job "[audio $($audio.Codec)] $title" $folder $url 'audio' $audio.Id '')){$added++}
    if($thumb -and (New-Job "[thumbnail] $title" $folder $url 'thumbnail' '' '')){$added++}
    Save-Queue -Force
    $script:ui.StatusText.Text=if($added){"Đã thêm $added tác vụ vào hàng đợi."}else{'Tác vụ trùng đang tồn tại. Chọn tác vụ cũ để tiếp tục.'}
    Show-View 'queue'
}
function Handle-JobLine([LuVideo.JobRow]$j,[LuVideo.Line]$line) {
    $s=$line.Text.Trim()
    if($s.StartsWith('LU_PROGRESS|')){
        $tokens=$s.Split('|')
        if($tokens.Count -ge 4){
            $number=0.0
            if([double]::TryParse($tokens[1].Trim().TrimEnd('%'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number)){
                $j.Progress=$number;$j.Percent=('{0:0.0}%' -f $number)
            }
            $j.Speed=$tokens[2].Trim()+' · '+$tokens[3].Trim()
            if($j.State -notin @('Pausing','Cancelling')){Set-JobState $j 'Downloading'}
            $script:queueDirty=$true
        }
    } elseif($s.StartsWith('LU_POST|')){
        if($j.State -notin @('Pausing','Cancelling')){Set-JobState $j 'Merging'}
    } elseif($s.StartsWith('LU_FINAL|')){
        $j.FinalPath=$s.Substring(9);$script:queueDirty=$true
    } else {
        $j.Append($s)
        if($s -match '^\[(Merger|VideoRemuxer|Fixup)'){
            if($j.State -notin @('Pausing','Cancelling')){Set-JobState $j 'Merging'}
        }
    }
}
function Complete-Job([LuVideo.JobRow]$j) {
    $code=$j.Run.Finish()
    foreach($line in $j.Run.Drain()){Handle-JobLine $j $line}
    $j.Run.Dispose();$j.Run=$null
    Set-JobState $j ([LuVideo.JobRow]::ExitState($j.State,$code))
    if($j.State -eq 'Completed'){$j.Progress=100;$j.Percent='100%'}
    $j.Speed='—';$j.Append("Exit code: $code");$script:queueDirty=$true
}
function Pause-Job([LuVideo.JobRow]$j) {
    if(-not $j.CanPause){return}
    if(-not $j.Run){Set-JobState $j 'Paused';$j.Speed='—';return}
    $old=$j.State
    try{Set-JobState $j 'Pausing';$j.Run.Stop()}
    catch{Set-JobState $j $old;$j.Append($_.Exception.Message);$script:ui.StatusText.Text='Không thể dừng: '+$_.Exception.Message}
}
function Resume-Job([LuVideo.JobRow]$j) {
    if($j.CanResume -and -not $j.Run){
        Set-JobState $j 'Queued';$j.Speed='—';$j.Append('Đã yêu cầu tiếp tục / thử lại.')
    }
}
function Cancel-Job([LuVideo.JobRow]$j) {
    if(-not $j.CanCancel){return}
    if(-not $j.Run){Set-JobState $j 'Cancelled';$j.Speed='—';return}
    $old=$j.State
    try{Set-JobState $j 'Cancelling';$j.Run.Stop()}
    catch{Set-JobState $j $old;$j.Append($_.Exception.Message);$script:ui.StatusText.Text='Không thể hủy: '+$_.Exception.Message}
}
function Poll-Jobs {
    foreach($j in @($script:jobs | Where-Object {$null -ne $_.Run})){
        foreach($line in $j.Run.Drain()){Handle-JobLine $j $line}
        if($j.Run.Exited){Complete-Job $j}
    }
    $limit=[int]$script:ui.ParallelBox.SelectedItem.Content
    if($Demo){
        foreach($j in @($script:jobs|Where-Object {$_.State -eq 'Downloading'})){
            $j.Progress=[Math]::Min(100,$j.Progress+0.65);$j.Percent='{0:0.0}%' -f $j.Progress
            $j.Speed='Demo · mô phỏng'
            if($j.Progress -ge 100){Set-JobState $j 'Completed';$j.Speed='—';$j.Percent='100%'}
        }
        $running=@($script:jobs|Where-Object {$_.State -eq 'Downloading'}).Count
        foreach($j in @($script:jobs|Where-Object {$_.State -eq 'Queued'})){
            if($running -ge $limit){break};Set-JobState $j 'Downloading';$running++
        }
        return
    }
    if($script:updates.ToolRunner -or $script:updates.AppApplying){return}
    $running=@($script:jobs | Where-Object {$null -ne $_.Run}).Count
    foreach($j in @($script:jobs | Where-Object {$_.State -eq 'Queued'})){
        if($running -ge $limit){break}
        # Do not run different tasks for the same source into the same folder at once.
        if(@($script:jobs | Where-Object {$null -ne $_.Run -and $_.Url -eq $j.Url -and $_.Folder -eq $j.Folder}).Count -gt 0){continue}
        try {
            Set-JobState $j 'Starting'
            $j.Run=[LuVideo.Runner]::Start($script:settings.Ytdlp,[string[]](Get-JobArguments $j $limit))
            $running++
        } catch {Set-JobState $j 'Failed';$j.Append($_.Exception.Message);$j.Speed='—'}
    }
}
function Get-QueueSelection {
    return @($script:ui.QueueGrid.SelectedItems | Where-Object {$_ -is [LuVideo.JobRow]})
}
function Test-QueueFilter([LuVideo.JobRow]$j) {
    $tag=[string]$script:ui.QueueFilter.SelectedItem.Tag
    switch($tag){
        'active' {if(-not $j.IsActive){return $false}}
        'queued' {if($j.State -ne 'Queued'){return $false}}
        'paused' {if($j.State -ne 'Paused'){return $false}}
        'completed' {if($j.State -ne 'Completed'){return $false}}
        'cancelled' {if($j.State -ne 'Cancelled'){return $false}}
        'failed' {if($j.State -ne 'Failed'){return $false}}
    }
    $term=$script:ui.QueueSearch.Text.Trim()
    if($term){
        $search="$($j.Name) $($j.Url) $($j.Folder)"
        if($search.IndexOf($term,[StringComparison]::OrdinalIgnoreCase) -lt 0){return $false}
    }
    return $true
}
function Refresh-QueueFilter {
    $selected=@(Get-QueueSelection)
    $script:queueView.Refresh()
    foreach($j in $selected){if($script:queueView.Contains($j) -and -not $script:ui.QueueGrid.SelectedItems.Contains($j)){[void]$script:ui.QueueGrid.SelectedItems.Add($j)}}
    $script:queueViewDirty=$false
}
function Update-QueueUi {
    if($script:queueViewDirty){Refresh-QueueFilter}
    $active=@($script:jobs|Where-Object IsActive).Count
    $pending=@($script:jobs|Where-Object {$_.State -eq 'Queued'}).Count
    $paused=@($script:jobs|Where-Object {$_.State -eq 'Paused'}).Count
    $done=@($script:jobs|Where-Object {$_.State -eq 'Completed'}).Count
    $script:ui.RunningCount.Text=[string]$active;$script:ui.PendingCount.Text=[string]$pending
    $script:ui.PausedCount.Text=[string]$paused;$script:ui.DoneCount.Text=[string]$done
    $script:ui.QueueSummary.Text="$active đang xử lý  ·  $pending chờ  ·  $paused tạm dừng"
    $script:ui.QueueCount.Text="$($script:ui.QueueGrid.Items.Count) / $($script:jobs.Count) tác vụ"
    $sel=@(Get-QueueSelection)
    $script:ui.PauseButton.IsEnabled=@($sel|Where-Object CanPause).Count -gt 0
    $script:ui.ResumeButton.IsEnabled=@($sel|Where-Object CanResume).Count -gt 0
    $script:ui.CancelButton.IsEnabled=@($sel|Where-Object CanCancel).Count -gt 0
    $script:ui.RemoveButton.IsEnabled=@($sel|Where-Object CanRemove).Count -gt 0
    $script:ui.PauseAllButton.IsEnabled=@($script:jobs|Where-Object CanPause).Count -gt 0
    $script:ui.ResumeAllButton.IsEnabled=$paused -gt 0
    $script:ui.ClearHistoryButton.IsEnabled=@($script:jobs|Where-Object IsHistory).Count -gt 0
    $script:ui.LogButton.IsEnabled=$sel.Count -eq 1
    if($sel.Count -eq 1){$script:ui.JobDetail.Text="$($sel[0].Status) · $($sel[0].Folder)"}
    elseif($sel.Count -gt 1){$script:ui.JobDetail.Text="Đã chọn $($sel.Count) tác vụ · Ctrl/Shift để chọn nhiều"}
    else{$script:ui.JobDetail.Text='Chọn tác vụ để quản lý. Xóa lịch sử không xóa video hoặc file tải dở.'}
}
function Confirm-Action([string]$message,[string]$title) {
    return [Windows.MessageBox]::Show($script:window,$message,$title,[Windows.MessageBoxButton]::YesNo,[Windows.MessageBoxImage]::Question) -eq [Windows.MessageBoxResult]::Yes
}
function Remove-History([switch]$AllFinished) {
    $targets=if($AllFinished){@($script:jobs | Where-Object IsHistory)}else{@(Get-QueueSelection | Where-Object CanRemove)}
    if(@($targets).Count -eq 0){return}
    if(-not (Confirm-Action "Xóa $(@($targets).Count) bản ghi khỏi lịch sử? File đã tải và file .part sẽ được giữ nguyên. Tác vụ đã xóa không còn dữ liệu để tiếp tục từ app." 'Xóa lịch sử')){return}
    foreach($j in @($targets)){if($j.CanRemove){[void]$script:jobs.Remove($j)}}
    $script:queueDirty=$true;$script:queueViewDirty=$true;Save-Queue -Force
}
function Show-JobLog {
    $j=$script:ui.QueueGrid.SelectedItem
    if(-not $j){Show-Notice 'Hãy chọn một tác vụ trong hàng đợi.';return}
    Show-DetailText ('Nhật ký · '+$j.Name) "Trạng thái: $($j.Status)`r`nTạo lúc (UTC): $($j.CreatedUtc)`r`nThư mục: $($j.Folder)`r`nFile: $($j.FinalPath)`r`n`r`n$($j.Log.ToString())"
}
function Show-DetailText([string]$title,[string]$text) {
    $dialog=[Windows.Window]::new();$dialog.Owner=if($script:updates.Window){$script:updates.Window}else{$script:window};$dialog.Title=$title
    $dialog.Width=850;$dialog.Height=480;$dialog.WindowStartupLocation='CenterOwner'
    $box=[Windows.Controls.TextBox]::new();$box.IsReadOnly=$true;$box.TextWrapping='Wrap';$box.VerticalScrollBarVisibility='Auto'
    $box.FontFamily=[Windows.Media.FontFamily]::new('Consolas');$box.Padding=[Windows.Thickness]::new(15)
    $box.Background=[Windows.Media.Brushes]::Black;$box.Foreground=[Windows.Media.Brushes]::Gainsboro
    $box.Text=$text;$dialog.Content=$box;[void]$dialog.ShowDialog()
}
# About / maintenance: asynchronous commands, no auto-updates.
function Get-ToolSnapshotText {
    $a=$script:about
    $parts=@(
        "Product: LuVideo Studio"
        "Version: $($script:buildInfo.version)"
        "Author: Lucas Pham"
        "Build (ICT): $($script:buildInfo.build_ict)"
        "Build (UTC): $($script:buildInfo.build_utc)"
        "Package: Windows x64 portable EXE"
        "UI: $($script:buildInfo.ui_runtime)"
        "Launcher compiler: GCC $($script:buildInfo.build_compiler)"
        "Launcher linker: $($script:buildInfo.build_linker)"
        "OS: $([Environment]::OSVersion.VersionString)"
        ".NET: $([Environment]::Version)"
        "PowerShell: $($PSVersionTable.PSVersion)"
        "PowerShell path: $((Get-Process -Id $PID).Path)"
        ""
        "yt-dlp: $($a.Versions['yt-dlp'])"
        "Path: $($script:settings.Ytdlp)"
        ""
        "FFmpeg: $($a.Versions['FFmpeg'])"
        "Path: $($script:settings.Ffmpeg)"
        ""
        "FFprobe: $($a.Versions['FFprobe'])"
        "Path: $($a.ProbePath)"
        ""
        "JS runtime: $($a.Versions['JS runtime'])"
        "Path: $($a.JsPath)"
        "History: $script:historyPath"
        "Settings: $script:settingsPath"
        "Authenticode: bản phát hành chưa ký số."
    )
    $a.ToolDetails.Text=$parts -join [Environment]::NewLine
}
function Start-ToolRefresh {
    $a=$script:about
    if($a.Updating -or $a.Runs.Count -gt 0){return}
    $a.AboutStatus.Text='Đang truy vấn phiên bản cục bộ…'
    $a.RefreshVersions.IsEnabled=$false;$a.UpdateYtdlp.IsEnabled=$false
    $a.Versions=@{}
    $targets=@(
        @{Name='yt-dlp';Path=$script:settings.Ytdlp;Args=@('--ignore-config','--version')}
        @{Name='FFmpeg';Path=$script:settings.Ffmpeg;Args=@('-version')}
        @{Name='FFprobe';Path=$a.ProbePath;Args=@('-version')}
    )
    $runtime=Get-JsRuntime
    $a.JsPath=if($runtime){$runtime.Path}else{'Chưa phát hiện'}
    if($runtime){$targets+=@{Name='JS runtime';Path=$runtime.Path;Args=@('--version')}}else{$a.Versions['JS runtime']='Không tìm thấy Deno/Node'}
    foreach($target in $targets){
        $name=$target.Name
        if(-not $target.Path -or -not (Test-Path -LiteralPath $target.Path -PathType Leaf)){$a.Versions[$name]='Không tìm thấy';continue}
        $a.Versions[$name]='Đang kiểm tra…'
        try{
            $runner=[LuVideo.Runner]::Start($target.Path,[string[]]$target.Args)
            $a.Runs.Add(@{Name=$name;Runner=$runner;Text=[System.Text.StringBuilder]::new();Started=[datetime]::UtcNow})
        }catch{$a.Versions[$name]='Không chạy được: '+$_.Exception.Message}
    }
    Get-ToolSnapshotText
}
function Poll-ToolRefresh {
    if(-not $script:about){return}
    $a=$script:about
    foreach($entry in $a.Runs.ToArray()){
        foreach($line in $entry.Runner.Drain()){[void]$entry.Text.AppendLine($line.Text)}
        if(-not $entry.Runner.Exited){
            if(([datetime]::UtcNow-$entry.Started).TotalSeconds -gt 30){try{$entry.Runner.Stop()}catch{}}
            continue
        }
        $code=$entry.Runner.Finish()
        foreach($line in $entry.Runner.Drain()){[void]$entry.Text.AppendLine($line.Text)}
        $first=@($entry.Text.ToString().Split([char]10) | Where-Object {$_.Trim()} | Select-Object -First 1)
        if($code -eq 0 -and $first.Count){$a.Versions[$entry.Name]=$first[0].Trim()}else{$a.Versions[$entry.Name]="Không đọc được (exit $code)"}
        $entry.Runner.Dispose();[void]$a.Runs.Remove($entry)
        Get-ToolSnapshotText
    }
    if($a.Updater){
        foreach($line in $a.Updater.Drain()){[void]$a.UpdateLog.AppendLine($line.Text);$a.AboutStatus.Text=$line.Text}
        if($a.Updater.Exited){
            $code=$a.Updater.Finish()
            foreach($line in $a.Updater.Drain()){[void]$a.UpdateLog.AppendLine($line.Text)}
            $a.Updater.Dispose();$a.Updater=$null;$a.Updating=$false
            $a.UpdateResult=if($code -eq 0){'Hoàn tất kiểm tra/cập nhật yt-dlp.'}else{"Cập nhật thất bại (exit $code)."}
            Update-Engine;Start-ToolRefresh
        }
    }
    if($a.Runs.Count -eq 0 -and -not $a.Updater){
        $a.RefreshVersions.IsEnabled=$true
        $a.UpdateYtdlp.IsEnabled=(-not $Demo -and (Test-Path -LiteralPath $script:settings.Ytdlp -PathType Leaf))
        $a.AboutStatus.Text=if($a.UpdateResult){$a.UpdateResult}else{'Phiên bản đã được đọc từ máy tính.'}
    }
}
function Open-About {
    if($script:about){return}
    $a=@{Window=(Read-Xaml 'About.xaml');Versions=@{};Runs=[System.Collections.Generic.List[object]]::new();Updater=$null;Updating=$false;UpdateLog=[System.Text.StringBuilder]::new();UpdateResult=''}
    $script:about=$a;$a.Window.Owner=$script:window
    $a.ProbePath=if($script:settings.Ffmpeg){Join-Path (Split-Path -Parent $script:settings.Ffmpeg) 'ffprobe.exe'}else{''}
    @('AboutImage','VersionLabel','BuildLabel','RefreshVersions','ToolDetails','AboutStatus','UpdateYtdlp','FFmpegReleases','PowerShellReleases','CopyDetails','CloseAbout') | ForEach-Object {$a[$_]=$a.Window.FindName($_)}
    try{$a.Window.Icon=$script:window.Icon;$a.AboutImage.Source=$script:ui.BrandImage.Source}catch{}
    $a.VersionLabel.Text="Version $($script:buildInfo.version) · $($script:buildInfo.channel)"
    $a.BuildLabel.Text="Build: $($script:buildInfo.build_ict) (GMT+7)"
    $a.RefreshVersions.Add_Click({$script:about.UpdateResult='';Start-ToolRefresh})
    $a.CopyDetails.Add_Click({try{[Windows.Clipboard]::SetText($script:about.ToolDetails.Text + [Environment]::NewLine + $script:about.UpdateLog.ToString());$script:about.AboutStatus.Text='Đã sao chép thông tin và nhật ký.'}catch{$script:about.AboutStatus.Text=$_.Exception.Message}})
    $a.FFmpegReleases.Add_Click({Start-Process 'https://ffmpeg.org/download.html'})
    $a.PowerShellReleases.Add_Click({Start-Process 'https://github.com/PowerShell/PowerShell/releases'})
    $a.CloseAbout.Add_Click({$script:about.Window.Close()})
    $a.UpdateYtdlp.Add_Click({
        $a=$script:about
        if($Demo -or $a.Updating -or $a.Runs.Count -gt 0 -or $script:updates.ToolRunner -or $script:updates.AppDownload -or $script:updates.AppApplying){return}
        if($script:probe -or @($script:jobs|Where-Object {$_.Run -or $_.State -eq 'Queued'}).Count -gt 0){$a.AboutStatus.Text='Đợi toàn bộ tác vụ hoàn tất trước khi cập nhật.';return}
        $yes=[Windows.MessageBox]::Show($a.Window,"Cập nhật binary yt-dlp tại đường dẫn sau bằng chức năng tự cập nhật chính thức?`n$($script:settings.Ytdlp)`nApp sẽ sao lưu binary hiện tại trước khi chạy -U.",'Cập nhật yt-dlp','YesNo','Question')
        if($yes -ne 'Yes'){return}
        try{
            $backup=$script:settings.Ytdlp+'.'+(Get-Date -Format 'yyyyMMdd_HHmmss')+'.bak'
            Copy-Item -LiteralPath $script:settings.Ytdlp -Destination $backup -ErrorAction Stop
            $a.UpdateLog.Clear() | Out-Null
            [void]$a.UpdateLog.AppendLine("Backup: $backup")
            $a.Updater=[LuVideo.Runner]::Start($script:settings.Ytdlp,[string[]]@('--ignore-config','-U'))
            $a.Updating=$true;$a.UpdateYtdlp.IsEnabled=$false;$a.RefreshVersions.IsEnabled=$false
            $a.AboutStatus.Text='Đang cập nhật… không đóng ứng dụng.'
        }catch{$a.AboutStatus.Text=$_.Exception.Message}
    })
    $a.Window.Add_Closing({param($sender,$e)if($script:about.Updating){$e.Cancel=$true;$script:about.AboutStatus.Text='Vui lòng chờ cập nhật hoàn tất.'}})
    $a.Timer=[Windows.Threading.DispatcherTimer]::new();$a.Timer.Interval=[TimeSpan]::FromMilliseconds(300)
    $a.Timer.Add_Tick({try{Poll-ToolRefresh}catch{$script:about.AboutStatus.Text=$_.Exception.Message}})
    try{Start-ToolRefresh;$a.Timer.Start();[void]$a.Window.ShowDialog()}
    finally{
        $a.Timer.Stop()
        foreach($entry in $a.Runs.ToArray()){try{$entry.Runner.Stop();$entry.Runner.Dispose()}catch{}}
        $script:about=$null
    }
}
$script:about=$null
$script:ui.AboutButton.Add_Click({try{Open-About}catch{Show-Notice $_.Exception.Message 'Giới thiệu'}})
$script:ui.SettingsButton.Add_Click({
    if($Demo){Show-Notice 'Chế độ demo không thay đổi đường dẫn công cụ.';return}
    if($script:probe -or $script:updates.ToolRunner -or $script:updates.AppApplying -or @($script:jobs|Where-Object {$_.Run -or $_.State -eq 'Queued'}).Count -gt 0){Show-Notice 'Đợi các tác vụ đang chạy hoặc đang chờ hoàn tất trước khi thay đổi công cụ.';return}
    $exe=Pick-Executable 'Chọn yt-dlp.exe (Hủy để giữ đường dẫn cũ)' $script:settings.Ytdlp 'yt-dlp (yt-dlp.exe)|yt-dlp.exe|Executable (*.exe)|*.exe'
    if($exe){$script:settings.Ytdlp=$exe}
    $ff=Pick-Executable 'Chọn ffmpeg.exe (Hủy để giữ đường dẫn cũ)' $script:settings.Ffmpeg 'FFmpeg (ffmpeg.exe)|ffmpeg.exe|Executable (*.exe)|*.exe'
    if($ff){$script:settings.Ffmpeg=$ff}
    Save-Settings;Update-Engine
})
$script:ui.ThumbnailImage.Add_ImageFailed({
    $script:ui.ThumbPlaceholder.Text='Không xem được thumbnail';$script:ui.ThumbPlaceholder.Visibility='Visible'
})
$script:ui.PasteButton.Add_Click({
    try {$script:ui.UrlBox.Text=[Windows.Clipboard]::GetText().Trim();Start-Probe}
    catch {$script:ui.StatusText.Text='Không đọc được clipboard.'}
})
$script:ui.UrlBox.Add_TextChanged({$script:editAt=[datetime]::UtcNow})
$script:ui.UrlBox.Add_KeyDown({param($sender,$e)if($e.Key -eq 'Enter'){Start-Probe;$e.Handled=$true}})
$script:ui.AnalyzeButton.Add_Click({Start-Probe})
$script:ui.StopProbeButton.Add_Click({if($script:probe){try{$script:probe.Stop()}catch{};$script:ui.StatusText.Text='Đã yêu cầu dừng phân tích.'}})
$script:ui.BestButton.Add_Click({Select-Best})
$script:ui.ClearButton.Add_Click({foreach($v in $script:videos){$v.Checked=$false}})
$script:ui.BestAudioButton.Add_Click({if($script:audios.Count -gt 0){$script:ui.AudioGrid.SelectedIndex=0}})
$script:ui.DownloadButton.Add_Click({try{Add-SelectedJobs}catch{Show-Notice $_.Exception.Message 'Không thể thêm tác vụ'}})
$script:ui.LogButton.Add_Click({Show-JobLog})
$script:ui.OpenFolderButton.Add_Click({
    $j=$script:ui.QueueGrid.SelectedItem
    $folder=if($j){$j.Folder}else{$script:settings.LastFolder}
    if($folder -and (Test-Path -LiteralPath $folder -PathType Container)){
        try{
            $psi=[Diagnostics.ProcessStartInfo]::new('explorer.exe');$psi.UseShellExecute=$false;$psi.ArgumentList.Add($folder);[void][Diagnostics.Process]::Start($psi)
        }catch{Show-Notice $_.Exception.Message}
    }else{Show-Notice 'Chưa có thư mục lưu tồn tại.'}
})

$script:ui.RuntimeButton.Add_Click({
    if($Demo){Show-Notice 'Demo không thay đổi runtime.';return}
    if($script:probe -or $script:updates.ToolRunner -or $script:updates.AppApplying -or @($script:jobs|Where-Object {$_.Run -or $_.State -eq 'Queued'}).Count -gt 0){Show-Notice 'Đợi tác vụ đang chạy hoặc tạm dừng tất cả trước khi đổi runtime.';return}
    $rt=Get-JsRuntime;$current=if($rt){$rt.Path}else{''}
    $path=Pick-Executable 'Chọn deno.exe hoặc node.exe (Hủy nếu chưa cài)' $current 'JavaScript runtime (deno.exe;node.exe)|deno.exe;node.exe'
    if($path){
        if([IO.Path]::GetFileNameWithoutExtension($path).ToLowerInvariant() -notin @('deno','node')){Show-Notice 'Chỉ hỗ trợ chọn deno.exe hoặc node.exe.';return}
        $script:settings.JsPath=$path;Save-Settings;Update-Engine
        $script:ui.StatusText.Text='Đã cấu hình JS runtime. Phân tích lại link YouTube nếu cần.'
    }else{
        if(Confirm-Action "YouTube có thể cần Deno 2.3+ hoặc Node 22+. Nếu chưa cài, có thể xem hướng dẫn chính thức yt-dlp. Mở trang hướng dẫn?" 'JavaScript runtime'){Start-Process 'https://github.com/yt-dlp/yt-dlp/wiki/EJS'}
    }
})
$script:ui.ProbeLogButton.Add_Click({Show-DetailText 'Chi tiết phân tích nguồn' $(if($script:probeErrors.Length){$script:probeErrors.ToString()}else{'Chưa có lỗi hoặc cảnh báo từ yt-dlp.'})})
$script:ui.NavNewButton.Add_Click({Show-View 'new'})
$script:ui.NavQueueButton.Add_Click({Show-View 'queue'})
$script:ui.QueueSearch.Add_TextChanged({$script:queueViewDirty=$true})
$script:ui.QueueFilter.Add_SelectionChanged({$script:queueViewDirty=$true})
$script:ui.ParallelBox.Add_SelectionChanged({
    if($script:ui.ParallelBox.SelectedItem){
        $script:settings.Parallel=[int]$script:ui.ParallelBox.SelectedItem.Content;Save-Settings
    }
})
$script:ui.PauseButton.Add_Click({foreach($j in @(Get-QueueSelection)){Pause-Job $j};Save-Queue -Force})
$script:ui.ResumeButton.Add_Click({foreach($j in @(Get-QueueSelection)){Resume-Job $j};Save-Queue -Force})
$script:ui.CancelButton.Add_Click({
    $targets=@(Get-QueueSelection | Where-Object CanCancel)
    if($targets.Count -and (Confirm-Action "Hủy $($targets.Count) tác vụ? File đã tải dở vẫn được giữ. Có thể thử lại sau nếu muốn." 'Hủy tải')){
        foreach($j in $targets){Cancel-Job $j};Save-Queue -Force
    }
})
$script:ui.PauseAllButton.Add_Click({
    foreach($j in @($script:jobs|Where-Object CanPause)){Pause-Job $j}
    Save-Queue -Force
    $script:ui.StatusText.Text='Đã yêu cầu tạm dừng tất cả tác vụ có thể dừng. Tác vụ đang ghép được phép hoàn tất.'
})
$script:ui.ResumeAllButton.Add_Click({foreach($j in @($script:jobs|Where-Object {$_.State -eq 'Paused'})){Resume-Job $j};Save-Queue -Force})
$script:ui.RemoveButton.Add_Click({Remove-History})
$script:ui.ClearHistoryButton.Add_Click({Remove-History -AllFinished})
$script:queueView.Filter=[Predicate[object]]{param($item)if($item -is [LuVideo.JobRow]){return (Test-QueueFilter $item)}return $false}
. (Join-Path $PSScriptRoot 'Updates.ps1')
$script:timer=[Windows.Threading.DispatcherTimer]::new()
$script:timer.Interval=[TimeSpan]::FromMilliseconds(350)
$script:timer.Add_Tick({
    try {
        Complete-Probe;Poll-Jobs;Update-Selection;Update-QueueUi;Save-Queue;Poll-Updates
        if(-not $Demo -and -not $script:probe -and ([datetime]::UtcNow-$script:editAt).TotalMilliseconds -gt 850){
            $text=$script:ui.UrlBox.Text.Trim()
            if($text -ne $script:lastAttempt -and (Get-ValidatedUrl $text)){Start-Probe}
        }
    }catch{$script:ui.StatusText.Text='Lỗi ứng dụng: '+$_.Exception.Message}
})
$script:window.Add_Closing({
    param($sender,$e)
    if($script:updates.ToolRunner){ $e.Cancel=$true;$script:ui.StatusText.Text='Đang cập nhật yt-dlp. Vui lòng đợi.';return }
    if($script:probe -or @($script:jobs | Where-Object {$_.Run -or $_.State -eq 'Queued'}).Count -gt 0){
        if(-not (Confirm-Action 'Tạm dừng hàng đợi và đóng? Tác vụ đang xử lý có thể phải ghép lại khi tiếp tục. File .part được giữ.' 'LuVideo Studio')){$e.Cancel=$true;return}
    }
    $script:timer.Stop()
    if($script:probe){try{$script:probe.Stop();$script:probe.Dispose()}catch{}}
    foreach($j in $script:jobs){
        if($j.Run){
            try{
                if($j.State -ne 'Cancelling'){Set-JobState $j 'Pausing'}
                $j.Run.Stop()
                if($j.Run.Process.WaitForExit(2000)){Complete-Job $j}
                else{Set-JobState $j ([LuVideo.JobRow]::RestoreState($j.State));$j.Run.Dispose();$j.Run=$null}
            }catch{Set-JobState $j ([LuVideo.JobRow]::RestoreState($j.State));try{$j.Run.Dispose()}catch{};$j.Run=$null}
        }elseif($j.State -eq 'Queued'){Set-JobState $j 'Paused'}
    }
    Save-Queue -Force;Save-Settings
})
try{
    Update-Engine
    Load-Queue
    Start-UpdateCheck
    if($Demo){
        $fixture=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Demo.json') -Raw | ConvertFrom-Json
        $script:ui.UrlBox.Text='https://www.bilibili.com/video/BV18pyMzvEwj/'
        $script:lastAttempt=$script:ui.UrlBox.Text
        Apply-Metadata $fixture $script:lastAttempt
        $demoFolder=$script:settings.LastFolder
        [void](New-Job 'DEMO · Video 1080p (đã tạm dừng)' $demoFolder 'https://www.bilibili.com/video/BV18pyMzvEwj/' 'video' '30080+30280' 'mp4')
        $script:jobs[0].State='Paused';$script:jobs[0].Progress=47;$script:jobs[0].Percent='47%'
        [void](New-Job 'DEMO · YouTube 1080p (đã hoàn tất)' $demoFolder 'https://www.youtube.com/watch?v=demo' 'video' '137+140' 'mp4')
        $script:jobs[1].State='Completed';$script:jobs[1].Progress=100;$script:jobs[1].Percent='100%'
        [void](New-Job 'DEMO · Thumbnail (chờ)' $demoFolder 'https://www.bilibili.com/video/BV18pyMzvEwj/' 'thumbnail' '' '')
        $script:ui.StatusText.Text='DEMO · dữ liệu và tiến độ mô phỏng, không tải mạng và không ghi lịch sử.'
    }
    Update-QueueUi
    $script:timer.Start()
    [void]$script:window.ShowDialog()
}finally{
    $script:timer.Stop()
    Stop-UpdateEngine
    if($script:instanceMutex){try{$script:instanceMutex.ReleaseMutex()}catch{};$script:instanceMutex.Dispose()}
}
