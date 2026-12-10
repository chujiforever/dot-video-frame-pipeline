# Windows Graphics Capture for one explicitly selected window. No browser automation.
[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][long]$WindowHandle,
  [Parameter(Mandatory=$true)][string]$RunDir,
  [ValidateRange(1,7200)][int]$MaxSeconds = 180,
  [ValidateRange(0.1,10)][double]$Interval = 0.5,
  [ValidatePattern('^\d+:\d+:\d+:\d+$')][string]$Crop
)
$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath $RunDir) { throw 'Choose a new run directory.' }
$window = @(Get-Process | Where-Object { $_.MainWindowHandle -eq $WindowHandle -and $_.MainWindowTitle })
if ($window.Count -ne 1) { throw 'Expected exactly one visible window for this handle.' }
$exe = (Get-Command ffmpeg.exe -ErrorAction Stop).Source
$filters = & $exe -hide_banner -filters 2>&1 | Out-String
if ($filters -notmatch '(?m)\bgfxcapture\b') { throw 'This FFmpeg build has no gfxcapture filter.' }
$null = New-Item -ItemType Directory -Path $RunDir
$RunDir = (Resolve-Path -LiteralPath $RunDir).Path
$frames = Join-Path $RunDir 'raw'
$null = New-Item -ItemType Directory -Path $frames
$rate = (1 / $Interval).ToString('0.######',[Globalization.CultureInfo]::InvariantCulture)
$filter = ('gfxcapture=hwnd={0}:capture_cursor=0:max_framerate=20,hwdownload,format=bgra,scale=640:512' -f $WindowHandle)
if ($Crop) { $filter += ",crop=$Crop" }
$filter += ",fps=$rate"
$target = Join-Path $frames 'f%06d.jpg'
$stderr = Join-Path $RunDir 'capture.stderr.log'
$title = $window[0].MainWindowTitle
$windowId = $window[0].Id
$arguments = @('-nostdin','-hide_banner','-loglevel','warning','-filter_threads','2','-f','lavfi','-i',$filter,'-an','-t',"$MaxSeconds",'-c:v','mjpeg','-q:v','4','-f','image2','-atomic_writing','1',('"{0}"' -f $target))
$p = Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardError $stderr -PassThru
$watch = [Diagnostics.Stopwatch]::StartNew()
try {
  while (!$p.HasExited -and $watch.Elapsed.TotalSeconds -lt ($MaxSeconds + 5)) {
    if (Test-Path -LiteralPath (Join-Path $RunDir 'stop.flag')) { break }
    $now = Get-Process -Id $windowId -ErrorAction SilentlyContinue
    if (!$now -or $now.MainWindowHandle -ne $WindowHandle -or $now.MainWindowTitle -ne $title) {
      Write-Warning 'The selected window changed; capture stopped.'
      break
    }
    Start-Sleep -Milliseconds 250
  }
} finally {
  if (!$p.HasExited) { Stop-Process -Id $p.Id -ErrorAction SilentlyContinue; $p.WaitForExit() }
  [DateTimeOffset]::UtcNow.ToString('o') | Set-Content -LiteralPath (Join-Path $RunDir 'stopped.txt')
}
