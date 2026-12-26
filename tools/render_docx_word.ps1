# Windows preview fallback when the bundled LibreOffice renderer is unavailable.
# Opens each generated document read-only in a private, hidden Word instance.
param([string]$Only='')
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$out=Join-Path $root 'tmp/work/rendered'
[void][IO.Directory]::CreateDirectory($out)
$word=New-Object -ComObject Word.Application
try{
 $word.Visible=$false;$word.DisplayAlerts=0
 foreach($file in Get-ChildItem (Join-Path $root 'docs') -Filter '*.docx'){
  if($Only -and $file.Name -ne $Only){continue}
  $doc=$word.Documents.Open($file.FullName,$false,$true)
  try{
   $doc.Repaginate()
   $pdf=Join-Path $out ($file.BaseName+'.pdf')
   $doc.ExportAsFixedFormat($pdf,17)
   Write-Output "$($file.Name): $($doc.ComputeStatistics(2)) pages"
  }finally{$doc.Close(0);[void][Runtime.InteropServices.Marshal]::ReleaseComObject($doc)}
 }
}finally{$word.Quit();[void][Runtime.InteropServices.Marshal]::ReleaseComObject($word)}
