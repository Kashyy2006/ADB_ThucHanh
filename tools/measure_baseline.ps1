param([string]$Server='.\MSSQLSERVER01',[string]$Database='FitLife_TV2_20261208')
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$output=Join-Path $root 'results/baseline'
[void][IO.Directory]::CreateDirectory($output)
$sql=[IO.File]::ReadAllText((Join-Path $root '05_queries.sql'))
$blocks=[regex]::Matches($sql,'(?s)-- BEGIN (T\d\d)\s*(.*?)-- END \1')
$cs="Server=$Server;Database=$Database;Integrated Security=true;TrustServerCertificate=true;Application Name=FitLife TV2 baseline"
$records=New-Object 'System.Collections.Generic.List[object]'
foreach($block in $blocks){
 $id=$block.Groups[1].Value;$body=$block.Groups[2].Value
 for($run=0;$run -le 3;$run++){
  $c=New-Object System.Data.SqlClient.SqlConnection $cs
  $messages=New-Object 'System.Collections.Generic.List[string]'
  $c.add_InfoMessage({param($s,$e)foreach($err in $e.Errors){$messages.Add($err.Message)}}.GetNewClosure())
  $c.Open();$q=$c.CreateCommand();$q.CommandTimeout=600
  # Actual XML chỉ bật trong vùng đo; fixture và rollback không nằm trong plan/IO.
  $work=$body
  if($run -gt 0){
   $work=$work.Replace('SET STATISTICS IO ON; SET STATISTICS TIME ON;','SET STATISTICS IO ON; SET STATISTICS TIME ON; SET STATISTICS XML ON;')
   $work=$work.Replace('SET STATISTICS IO OFF; SET STATISTICS TIME OFF;','SET STATISTICS XML OFF; SET STATISTICS IO OFF; SET STATISTICS TIME OFF;')
  }
  $q.CommandText="SET NOCOUNT ON; SET XACT_ABORT ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON; SET QUOTED_IDENTIFIER ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF; $work"
  $sw=[Diagnostics.Stopwatch]::StartNew();$plan=0;$rows=0;$workloadMs=0
  try{
   $r=$q.ExecuteReader()
   try{do{
    while($r.Read()){
     if($r.FieldCount -eq 1 -and $r.GetName(0) -like '*Showplan*'){
      $plan++;$xml=[string]$r.GetValue(0)
      if($run -gt 0){[IO.File]::WriteAllText((Join-Path $output "$id-run$run-plan$plan.sqlplan"),$xml,[Text.UTF8Encoding]::new($false))}
     }elseif($r.GetName(0) -eq 'TV2_WorkloadMs'){$workloadMs=[decimal]$r.GetValue(0)}else{$rows++}
    }
   }while($r.NextResult())}finally{$r.Dispose()}
  }finally{$sw.Stop();$q.Dispose();$c.Dispose()}
  if($run -gt 0){
   $log=$messages -join "`r`n"
   [IO.File]::WriteAllText((Join-Path $output "$id-run$run.log"),$log,[Text.UTF8Encoding]::new($false))
   $reads=0L;foreach($m in [regex]::Matches($log,'(?<!lob )(?<!page server )logical reads (\d+)')){$reads += [long]$m.Groups[1].Value}
   $cpu=0L;$elapsed=0L
   foreach($m in [regex]::Matches($log,'SQL Server Execution Times:\s*CPU time = (\d+) ms,\s*elapsed time = (\d+) ms')){
    $cpu += [long]$m.Groups[1].Value;$elapsed += [long]$m.Groups[2].Value
   }
   # Nested STATISTICS TIME có thể lồng nhau: chỉ giữ raw, không cộng để coi là latency giao tác.
   $records.Add([pscustomobject]@{Transaction=$id;Run=$run;LogicalReads=$reads;WorkloadMs=$workloadMs;ClientTotalMs=[math]::Round($sw.Elapsed.TotalMilliseconds,2);ResultRows=$rows;PlanFiles=$plan;RawCpuSumMs=$cpu;RawElapsedSumMs=$elapsed})
   Write-Output "$id run $run : reads=$reads; client including fixture=$($sw.ElapsedMilliseconds) ms; plans=$plan"
  }
 }
}
$records | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $output 'measurements.csv')
$c=New-Object System.Data.SqlClient.SqlConnection $cs;$c.Open();$q=$c.CreateCommand()
$q.CommandText="SELECT @@VERSION AS Version,DB_NAME() AS DatabaseName,compatibility_level,collation_name FROM sys.databases WHERE database_id=DB_ID(); SELECT t.name,SUM(p.rows) AS ApproxRows FROM sys.tables t JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN(0,1) GROUP BY t.name ORDER BY t.name; SELECT name,index_id,object_name(object_id) AS TableName FROM sys.indexes WHERE object_id IN(SELECT object_id FROM sys.tables) AND index_id>0 ORDER BY TableName,index_id;"
$da=New-Object System.Data.SqlClient.SqlDataAdapter $q;$ds=New-Object System.Data.DataSet;[void]$da.Fill($ds)
$metadata=foreach($t in $ds.Tables){$t | Format-List * | Out-String -Width 240}
[IO.File]::WriteAllLines((Join-Path $output 'environment.txt'),$metadata,[Text.UTF8Encoding]::new($false));$c.Dispose()
