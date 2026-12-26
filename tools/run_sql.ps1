param(
 [string]$Server = '.\MSSQLSERVER01',
 [string]$Database = 'FitLife_TV2_20261208',
 [Parameter(Mandatory=$true)][string]$File,
 [string]$Output = '',
 [switch]$CreateDatabase
)
$ErrorActionPreference='Stop'
$base=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$inputPath=(Resolve-Path -LiteralPath $File).Path
$connection=New-Object System.Data.SqlClient.SqlConnection "Server=$Server;Database=master;Integrated Security=true;TrustServerCertificate=true;Application Name=FitLife TV2 validation"
$lines=New-Object 'System.Collections.Generic.List[string]'
$connection.add_InfoMessage({param($sender,$event) foreach($e in $event.Errors){$lines.Add($e.Message)}}.GetNewClosure())
try {
 $connection.Open()
 if($CreateDatabase){
  if($Database -notmatch '^FitLife_TV2_[A-Za-z0-9_]+$'){throw 'Only an isolated FitLife_TV2_* database may be created.'}
  $q=$connection.CreateCommand();$q.CommandText="IF DB_ID(N'$Database') IS NOT NULL THROW 51490,N'Test database already exists. Choose a new name.',1; CREATE DATABASE [$Database];";[void]$q.ExecuteNonQuery()
 }
 $connection.ChangeDatabase($Database)
 $sql=[IO.File]::ReadAllText($inputPath)
 $index=0
 foreach($batch in [regex]::Split($sql,'(?im)^\s*GO\s*(?:--[^\r\n]*)?\r?$')){
  if([string]::IsNullOrWhiteSpace($batch)){continue}
  $index++; $q=$connection.CreateCommand();$q.CommandText=$batch;$q.CommandTimeout=600
  $r=$q.ExecuteReader()
  try {do {
   if($r.FieldCount -eq 0){continue}
   $names=for($i=0;$i -lt $r.FieldCount;$i++){$r.GetName($i)}
   $lines.Add(($names -join "`t"))
   while($r.Read()){
    $values=for($i=0;$i -lt $r.FieldCount;$i++){if($r.IsDBNull($i)){'NULL'}else{[string]$r.GetValue($i)}}
    $lines.Add(($values -join "`t"))
   }
  }while($r.NextResult())}finally{$r.Dispose();$q.Dispose()}
 }
 $lines.Add("SUCCESS: $([IO.Path]::GetFileName($inputPath)); batches=$index; database=$Database; server=$Server")
}catch{$lines.Add("FAILED: $($_.Exception.Message)");throw}finally{
 $connection.Dispose()
 if($Output){$outPath=[IO.Path]::GetFullPath((Join-Path $base $Output));[IO.File]::WriteAllLines($outPath,$lines,[Text.UTF8Encoding]::new($false))}
 $lines | Write-Output
}
