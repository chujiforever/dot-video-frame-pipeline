# Verify evidence structure and IDs, not model accuracy or source continuity.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$RunDir)
$ErrorActionPreference='Stop'
$plan=Get-Content -LiteralPath (Join-Path $RunDir 'plan.json') -Raw | ConvertFrom-Json
$sheets=@(Get-ChildItem -LiteralPath (Join-Path $RunDir 'sheets') -Filter 'batch*.json' -File)
$reviews=Join-Path $RunDir 'reviews'
$cap=@{}; $rev=@{}; $bad=@()
foreach($f in $sheets){
 $obj=Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
 $img=Join-Path $f.DirectoryName ($f.BaseName+'.jpg')
 if (!(Test-Path -LiteralPath $img -PathType Leaf)) { $bad+=('missing image '+$f.BaseName) }
 $expected=@{}
 foreach($cell in $obj.frames){
  $id=[string]$cell.frame
  if ($cap.ContainsKey($id)) { $bad+=('duplicate capture '+$id) }
  $cap[$id]=1; $expected[$id]=1
 }
 $review=Join-Path $reviews $f.Name
 if (Test-Path -LiteralPath $review -PathType Leaf) {
  $notes=Get-Content -LiteralPath $review -Raw | ConvertFrom-Json
  foreach($n in $notes){
   $id=[string]$n.frame
   if (!$expected.ContainsKey($id) -or $rev.ContainsKey($id) -or [string]::IsNullOrWhiteSpace([string]$n.note)) { $bad+=('invalid or duplicate review '+$id+' in '+$f.Name) }
   else { $rev[$id]=1 }
  }
 }
}
$missingCapture=@();$missingReview=@()
for($i=0;$i -lt $plan.expected;$i++){
 $id=[string]$i
 if (!$cap.ContainsKey($id)) { $missingCapture+=$i }
 if (!$rev.ContainsKey($id)) { $missingReview+=$i }
}
if ($cap.Count -ne ($plan.expected-$missingCapture.Count)) { $bad+='unexpected capture IDs' }
[pscustomobject]@{planned=$plan.expected;captureIds=$cap.Count;reviewIds=$rev.Count;missingCapture=$missingCapture;missingReview=$missingReview;errors=$bad}|ConvertTo-Json -Depth 5
if ($bad.Count -or $missingCapture.Count -or $missingReview.Count) { exit 1 }
