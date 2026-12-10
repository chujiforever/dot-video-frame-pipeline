# Treat a batch JSON file as the ready signal; consume while this script runs.
[CmdletBinding(DefaultParameterSetName='Index')]
param(
 [Parameter(Mandatory=$true)][string]$RunDir,
 [Parameter(Mandatory=$true)][ValidateRange(1,100000)][int]$ExpectedFrames,
 [Parameter(ParameterSetName='Index')][ValidateRange(1,1000000)][int]$First = 1,
 [Parameter(Mandatory=$true,ParameterSetName='Clock')][DateTimeOffset]$PlayStartedUtc,
 [ValidateRange(1,48)][int]$BatchSize = 12,
 [ValidateRange(1,6)][int]$Columns = 3,
 [ValidateRange(200,1280)][int]$TileWidth = 416,
 [ValidateRange(0.1,10)][double]$Interval = 0.5,
 [ValidateRange(0.1,8)][double]$Speed = 2,
 [ValidateRange(1,120)][int]$WaitSeconds = 25
)
$ErrorActionPreference = 'Stop'
$RunDir=(Resolve-Path -LiteralPath $RunDir).Path
$raw=Join-Path $RunDir 'raw'
if (!(Test-Path -LiteralPath $raw -PathType Container)) { throw 'Missing raw folder.' }
$out=Join-Path $RunDir 'sheets'
if (Test-Path -LiteralPath $out) { throw 'A sheet directory already exists; use a fresh run.' }
$null=New-Item -ItemType Directory -Path $out
Add-Type -AssemblyName System.Drawing
function Save-Json($Data,[string]$Path) {
 $tmp="$Path.tmp"
 $Data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $Path
}
function Wait-One([scriptblock]$Find) {
 $t=[Diagnostics.Stopwatch]::StartNew()
 while ($true) {
  $match=& $Find
  if ($match) { return $match }
  if ((Test-Path -LiteralPath (Join-Path $RunDir 'stopped.txt')) -or $t.Elapsed.TotalSeconds -gt $WaitSeconds) {
   throw 'Capture ended or stalled before the next required frame arrived.'
  }
  Start-Sleep -Milliseconds 150
 }
}
if ($PSCmdlet.ParameterSetName -eq 'Clock') {
 $match=Wait-One { Get-ChildItem -LiteralPath $raw -Filter 'f*.jpg' -File | Sort-Object Name | Where-Object {$_.LastWriteTimeUtc -ge $PlayStartedUtc.UtcDateTime} | Select-Object -First 1 }
 $First=[int]$match.BaseName.Substring(1)
}
Save-Json @{expected=$ExpectedFrames; firstFileIndex=$First; batchSize=$BatchSize; interval=$Interval; speed=$Speed} (Join-Path $RunDir 'plan.json')
$height=[int][Math]::Round($TileWidth * 0.68)
$batch=0
for($offset=0;$offset -lt $ExpectedFrames;$offset+=$BatchSize) {
 $batch++
 $num=[Math]::Min($BatchSize,$ExpectedFrames-$offset)
 $need=Join-Path $raw ('f{0:000000}.jpg' -f ($First+$offset+$num-1))
 $null=Wait-One { if (Test-Path -LiteralPath $need -PathType Leaf) { $true } }
 $rows=[int][Math]::Ceiling($num/$Columns)
 $b=[Drawing.Bitmap]::new(($Columns*$TileWidth),($rows*($height+24)))
 $g=[Drawing.Graphics]::FromImage($b)
 $font=[Drawing.Font]::new('Arial',14)
 $g.Clear([Drawing.Color]::Black)
 try {
  $labels=@(for($i=0;$i -lt $num;$i++) {
   $id=$offset+$i; $fileIdx=$First+$id; $sourceSeconds=$id*$Interval*$Speed
   $src=Join-Path $raw ('f{0:000000}.jpg' -f $fileIdx)
   $pic=[Drawing.Image]::FromFile($src)
   try {
    $x=($i%$Columns)*$TileWidth; $y=[int][Math]::Floor($i/$Columns)*($height+24)
    $ratio=[Math]::Min($TileWidth/$pic.Width,$height/$pic.Height)
    $w=[int][Math]::Round($pic.Width*$ratio); $h=[int][Math]::Round($pic.Height*$ratio)
    $g.DrawImage($pic,[int]$x,[int]($y+24),$w,$h)
    $g.DrawString(('f{0:0000} | ~{1:0.###}s' -f $id,$sourceSeconds),$font,[Drawing.Brushes]::White,[single]($x+5),[single]$y)
   } finally { $pic.Dispose() }
   @{frame=$id; sourceSeconds=$sourceSeconds; rawFile=('f{0:000000}.jpg' -f $fileIdx)}
  })
  $base='batch{0:000}' -f $batch
  $jpg=Join-Path $out "$base.jpg"
  $b.Save("$jpg.tmp",[Drawing.Imaging.ImageFormat]::Jpeg)
  Move-Item -LiteralPath "$jpg.tmp" -Destination $jpg
  Save-Json @{batch=$batch; image="$base.jpg"; frames=$labels; publishedUtc=[DateTimeOffset]::UtcNow.ToString('o')} (Join-Path $out "$base.json")
  Write-Output "$base $num"
 } finally { $font.Dispose(); $g.Dispose(); $b.Dispose() }
}
Save-Json @{batches=$batch; frames=$ExpectedFrames} (Join-Path $RunDir 'capture-batches-complete.json')
