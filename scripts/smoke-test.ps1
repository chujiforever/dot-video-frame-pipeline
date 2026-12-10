# Exercises early batch publication and failure on one missing review. Uses synthetic footage.
[CmdletBinding()]
param([string]$RunDir=(Join-Path ([IO.Path]::GetTempPath()) ('video-frame-skill-'+[guid]::NewGuid().ToString('N'))))
$ErrorActionPreference='Stop'
if (Test-Path -LiteralPath $RunDir) { throw 'Choose a fresh smoke test directory.' }
$null=New-Item -ItemType Directory -Path $RunDir
$RunDir=(Resolve-Path -LiteralPath $RunDir).Path
$null=New-Item -ItemType Directory -Path (Join-Path $RunDir 'raw'),(Join-Path $RunDir 'reviews')
$ffmpeg=(Get-Command ffmpeg.exe).Source
& $ffmpeg -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=480x270:rate=12' -t 12 -c:v mpeg4 "$RunDir\input.mp4"
if($LASTEXITCODE -ne 0){throw 'Synthetic clip generation failed.'}
$argv=@('-hide_banner','-nostdin','-loglevel','error','-readrate','2','-i',('"{0}"' -f "$RunDir\input.mp4"),'-an','-vf','fps=1:start_time=0:round=up','-q:v','4','-f','image2','-atomic_writing','1',('"{0}"' -f "$RunDir\raw\f%06d.jpg"))
$p=Start-Process -FilePath $ffmpeg -ArgumentList $argv -WindowStyle Hidden -PassThru
try {
 & "$PSScriptRoot\publish-batches.ps1" -RunDir $RunDir -ExpectedFrames 12 -BatchSize 4
 $p.WaitForExit()
 if($p.ExitCode -ne 0){throw 'Synthetic decoder failed.'}
 $a=Get-Item -LiteralPath "$RunDir\sheets\batch001.json"
 $b=Get-Item -LiteralPath "$RunDir\raw\f000012.jpg"
 if($a.LastWriteTimeUtc -ge $b.LastWriteTimeUtc){throw 'First batch was not published before the last frame.'}
 $files=@(Get-ChildItem -LiteralPath "$RunDir\sheets" -Filter 'batch*.json')
 if($files.Count -ne 3){throw 'Expected exactly three batches.'}
 foreach($f in $files){
  $m=Get-Content -LiteralPath $f.FullName -Raw|ConvertFrom-Json
  $fixture=@($m.frames|ForEach-Object{@{frame=$_.frame;note='synthetic verifier fixture; not a vision result'}})
  ConvertTo-Json -InputObject $fixture|Set-Content -LiteralPath (Join-Path "$RunDir\reviews" $f.Name)
 }
 $ps=Join-Path $PSHOME 'powershell.exe'
 if(!(Test-Path -LiteralPath $ps)){$ps=(Get-Process -Id $PID).Path}
 & $ps -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\verify-coverage.ps1" -RunDir $RunDir
 if($LASTEXITCODE -ne 0){throw 'Verifier rejected all 12 IDs.'}
 $file="$RunDir\reviews\batch003.json"
 $original=Get-Content -LiteralPath $file -Raw
 $short=@($original|ConvertFrom-Json|Select-Object -First 3)
 ConvertTo-Json -InputObject $short|Set-Content -LiteralPath $file
 & $ps -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\verify-coverage.ps1" -RunDir $RunDir
 if($LASTEXITCODE -ne 1){throw 'Verifier did not flag a missing review.'}
 $original|Set-Content -LiteralPath $file
 "PASS: first batch preceded last capture; exact coverage and missing-review rejection verified. Synthetic artifacts: $RunDir"
} finally {
 if(!$p.HasExited){Stop-Process -Id $p.Id -ErrorAction SilentlyContinue}
}
