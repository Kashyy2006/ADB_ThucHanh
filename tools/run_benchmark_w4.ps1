param(
    [string]$Server = '.\MSSQLSERVER01',
    [string[]]$Scales = @('SMALL', 'MEDIUM', 'LARGE'),
    [int]$MeasuredRuns = 3,
    [bool]$CleanupDb = $true
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$outDir = Join-Path $root 'results\benchmark'
$planLargeDir = Join-Path $outDir 'plans_large'

if (Test-Path $outDir) { Remove-Item -Recurse -Force $outDir }
[void][IO.Directory]::CreateDirectory($outDir)
[void][IO.Directory]::CreateDirectory($planLargeDir)

function Invoke-SqlBatches {
    param(
        [string]$ServerName,
        [string]$DatabaseName,
        [string]$SqlText,
        [int]$TimeoutSec = 1800
    )
    $cs = "Server=$ServerName;Database=$DatabaseName;Integrated Security=true;TrustServerCertificate=true;Application Name=FitLife W4 Benchmark"
    $conn = New-Object System.Data.SqlClient.SqlConnection $cs
    $messages = New-Object 'System.Collections.Generic.List[string]'
    $tables = New-Object 'System.Collections.Generic.List[System.Data.DataTable]'
    $conn.add_InfoMessage({
        param($s, $e)
        foreach ($err in $e.Errors) { $messages.Add($err.Message) }
    }.GetNewClosure())
    $conn.Open()
    try {
        $batches = [regex]::Split($SqlText, '(?im)^\s*GO\s*(?:--[^\r\n]*)?\r?$')
        foreach ($batch in $batches) {
            if ([string]::IsNullOrWhiteSpace($batch)) { continue }
            $cmd = $conn.CreateCommand()
            $cmd.CommandText = $batch
            $cmd.CommandTimeout = $TimeoutSec
            $da = New-Object System.Data.SqlClient.SqlDataAdapter $cmd
            $ds = New-Object System.Data.DataSet
            [void]$da.Fill($ds)
            foreach ($dt in $ds.Tables) { $tables.Add($dt) }
            $da.Dispose()
            $cmd.Dispose()
        }
    } finally {
        $conn.Dispose()
    }
    return [pscustomobject]@{ Messages = $messages; Tables = $tables }
}

function Recreate-Database {
    param([string]$ServerName, [string]$DatabaseName)
    $sql = @"
IF DB_ID(N'$DatabaseName') IS NOT NULL
BEGIN
    ALTER DATABASE [$DatabaseName] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [$DatabaseName];
END;
CREATE DATABASE [$DatabaseName];
"@
    [void](Invoke-SqlBatches -ServerName $ServerName -DatabaseName 'master' -SqlText $sql)
}

function Drop-Database {
    param([string]$ServerName, [string]$DatabaseName)
    $sql = @"
IF DB_ID(N'$DatabaseName') IS NOT NULL
BEGIN
    ALTER DATABASE [$DatabaseName] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [$DatabaseName];
END;
"@
    [void](Invoke-SqlBatches -ServerName $ServerName -DatabaseName 'master' -SqlText $sql)
}

function Analyze-ShowplanXml {
    param([string]$XmlText)
    try {
        [xml]$doc = $XmlText
        $ns = New-Object System.Xml.XmlNamespaceManager($doc.NameTable)
        $ns.AddNamespace('sp', 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
        $stmt = $doc.SelectSingleNode('//sp:StmtSimple', $ns)
        if ($null -eq $stmt) { return $null }
        $stmtText = ([string]$stmt.StatementText).Trim() -replace '\s+', ' '
        if ($stmtText.Length -gt 220) { $stmtText = $stmtText.Substring(0, 220) + '...' }
        $cost = 0.0
        if ($stmt.StatementSubTreeCost) { $cost = [double]$stmt.StatementSubTreeCost }
        $rootOp = $stmt.SelectSingleNode('.//sp:QueryPlan/sp:RelOp', $ns)
        $opName = if ($rootOp) { [string]$rootOp.PhysicalOp } else { '' }
        $estRows = if ($rootOp -and $rootOp.EstimateRows) { [double]$rootOp.EstimateRows } else { 0.0 }
        $actRows = 0.0
        if ($rootOp) {
            $rtNodes = $rootOp.SelectNodes('./sp:RunTimeInformation/sp:RunTimeCountersPerThread', $ns)
            foreach ($rt in $rtNodes) {
                if ($rt.ActualRows) { $actRows += [double]$rt.ActualRows }
            }
        }
        $allOps = $stmt.SelectNodes('.//sp:RelOp', $ns)
        $scans = 0; $seeks = 0; $lookups = 0
        foreach ($op in $allOps) {
            $p = [string]$op.PhysicalOp
            if ($p -like '*Scan*') { $scans++ }
            elseif ($p -like '*Seek*') { $seeks++ }
            elseif ($p -like '*Lookup*') { $lookups++ }
        }
        return [pscustomobject]@{
            Statement = $stmtText
            Cost = [math]::Round($cost, 6)
            RootOp = $opName
            EstimatedRows = [math]::Round($estRows, 2)
            ActualRows = [math]::Round($actRows, 2)
            ScanOps = $scans
            SeekOps = $seeks
            LookupOps = $lookups
        }
    } catch {
        return $null
    }
}

function Collect-Storage {
    param([string]$ServerName, [string]$DatabaseName, [string]$Scale, [string]$PlanName)
    $sql = @"
;WITH ps AS (
    SELECT
        t.object_id,
        t.name AS TenBang,
        MAX(CASE WHEN p.index_id IN (0, 1) THEN p.row_count ELSE 0 END) AS SoDong,
        SUM(CASE WHEN p.index_id IN (0, 1) THEN p.used_page_count ELSE 0 END) * 8 AS DataKB,
        SUM(CASE WHEN p.index_id > 1 THEN p.used_page_count ELSE 0 END) * 8 AS IndexKB,
        SUM(p.reserved_page_count - p.used_page_count) * 8 AS UnusedKB,
        SUM(p.reserved_page_count) * 8 AS ReservedKB
    FROM sys.tables t
    JOIN sys.dm_db_partition_stats p ON p.object_id = t.object_id
    WHERE t.schema_id = SCHEMA_ID(N'dbo')
    GROUP BY t.object_id, t.name
), ix AS (
    SELECT object_id, COUNT(*) AS SoNCI
    FROM sys.indexes
    WHERE index_id > 1 AND is_hypothetical = 0
    GROUP BY object_id
)
SELECT
    ps.TenBang, ps.SoDong, COALESCE(ix.SoNCI, 0) AS SoNCI,
    ps.DataKB, ps.IndexKB, ps.UnusedKB, ps.ReservedKB
FROM ps LEFT JOIN ix ON ix.object_id = ps.object_id
ORDER BY ps.TenBang;
"@
    $res = Invoke-SqlBatches -ServerName $ServerName -DatabaseName $DatabaseName -SqlText $sql
    $rows = New-Object 'System.Collections.Generic.List[object]'
    foreach ($r in $res.Tables[0].Rows) {
        $rows.Add([pscustomobject]@{
            Scale = $Scale
            Plan = $PlanName
            TableName = [string]$r['TenBang']
            RowCount = [long]$r['SoDong']
            NonclusteredIndexCount = [int]$r['SoNCI']
            DataKB = [long]$r['DataKB']
            IndexKB = [long]$r['IndexKB']
            UnusedKB = [long]$r['UnusedKB']
            ReservedKB = [long]$r['ReservedKB']
        })
    }
    return $rows
}

$sql01 = [IO.File]::ReadAllText((Join-Path $root '01_schema.sql'))
$sql02 = [IO.File]::ReadAllText((Join-Path $root '02_constraints .sql'))
$sql03 = [IO.File]::ReadAllText((Join-Path $root '03_seed.sql'))
$sql04 = [IO.File]::ReadAllText((Join-Path $root '04_procedures.sql'))
$sql06 = [IO.File]::ReadAllText((Join-Path $root '06_optimization.sql'))
$sql07 = [IO.File]::ReadAllText((Join-Path $root '07_views_security.sql'))
$sql08 = [IO.File]::ReadAllText((Join-Path $root '08_benchmark.sql'))

function Invoke-ScalePostcheck {
    param([string]$ServerName, [string]$DatabaseName, [string]$Scale)
    $sqlCheck = @"
SET NOCOUNT ON;
EXEC dbo.usp_RB_KiemHoaDon;
EXEC dbo.usp_RB_KiemCapGoi;
EXEC dbo.usp_RB_KiemDiem;
EXEC dbo.usp_RB_KiemQuyen;
EXEC dbo.usp_RB_KiemNhanSu;
EXEC dbo.usp_RB_KiemHang;
DECLARE @QuyMo varchar(10) = '$Scale';
DECLARE @ThongKe TABLE(TenBang sysname PRIMARY KEY, [SMALL] bigint, [MEDIUM] bigint, [LARGE] bigint);
INSERT @ThongKe VALUES
(N'CHI_NHANH', 12, 12, 12),
(N'SAN_PHAM', 12, 12, 12),
(N'KINH_DOANH_SAN_PHAM', 144, 144, 144),
(N'SP_CHINH_SACH_HOA_HONG', 144, 144, 144),
(N'TON_KHO', 144, 144, 144),
(N'DICH_VU', 5, 5, 5),
(N'CHI_NHANH_DICH_VU', 60, 60, 60),
(N'GOI_DICH_VU', 6, 6, 6),
(N'HANG_HOI_VIEN', 3, 3, 3),
(N'HOI_VIEN', 120, 600, 2400),
(N'LICH_SU_HANG', 160, 800, 3200),
(N'NHAN_VIEN', 84, 84, 84),
(N'HOA_DON', 240, 1200, 4800),
(N'GIAO_DICH_THANH_TOAN', 259, 1301, 5203),
(N'CHI_TIET_HOA_DON', 304, 1520, 6080),
(N'GOI_DA_MUA', 184, 920, 3680),
(N'SU_DUNG_DICH_VU', 24, 120, 480),
(N'LICH_PT', 120, 600, 2400),
(N'LUOT_CHECK_IN', 840, 4200, 16800),
(N'CHECK_IN_TU_DO', 740, 3700, 14800),
(N'CHECK_IN_PT', 100, 500, 2000),
(N'NHAT_KY_SUA_CHECK_IN', 10, 50, 200),
(N'DANH_GIA_PT', 40, 200, 800),
(N'GIAO_DICH_DIEM', 222, 1110, 4440),
(N'NV_CHINH_SACH_HOA_HONG', 12, 12, 12),
(N'LICH_SU_LUONG', 84, 84, 84),
(N'LICH_SU_CONG_TAC', 84, 84, 84);
DECLARE @t sysname, @want bigint, @actual bigint, @s nvarchar(max);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT TenBang, CASE @QuyMo WHEN 'SMALL' THEN [SMALL] WHEN 'MEDIUM' THEN [MEDIUM] ELSE [LARGE] END FROM @ThongKe ORDER BY TenBang;
OPEN c; FETCH NEXT FROM c INTO @t, @want;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @s = N'SELECT @n = COUNT_BIG(*) FROM dbo.' + QUOTENAME(@t);
    EXEC sys.sp_executesql @s, N'@n bigint OUTPUT', @n = @actual OUTPUT;
    IF @actual <> @want THROW 51999, N'So dong 27 bang goc da thay doi sau benchmark.', 1;
    FETCH NEXT FROM c INTO @t, @want;
END;
CLOSE c; DEALLOCATE c;
IF @@TRANCOUNT <> 0 THROW 51999, N'Con transaction chua dong.', 1;
"@
    [void](Invoke-SqlBatches -ServerName $ServerName -DatabaseName $DatabaseName -SqlText $sqlCheck)
}

# Extract PA1 (Part 1: 10 Nonclustered Indexes only) from 06_optimization.sql
$p2Marker = '-- PHAN 2:'
$p2Idx = $sql06.IndexOf($p2Marker)
if ($p2Idx -lt 0) { throw "Khong tim thay '$p2Marker' trong 06_optimization.sql" }
$sql06_PA1 = $sql06.Substring(0, $p2Idx)

$blocks = [regex]::Matches($sql08, '(?s)-- BEGIN ([A-Za-z0-9_]+)\s*(.*?)-- END \1')
if ($blocks.Count -lt 8) { throw "Khong tach duoc cac block tu 08_benchmark.sql" }

$allMeasurements = New-Object 'System.Collections.Generic.List[object]'
$allStorage = New-Object 'System.Collections.Generic.List[object]'
$allSeeds = New-Object 'System.Collections.Generic.List[object]'
$allPlanSummaries = New-Object 'System.Collections.Generic.List[object]'

function Run-PlanBenchmark {
    param(
        [string]$ServerName,
        [string]$DatabaseName,
        [string]$Scale,
        [string]$PlanName
    )
    Write-Output "  -> Measuring $Scale / $PlanName ..."

    # Storage snapshot
    foreach ($s in (Collect-Storage -ServerName $ServerName -DatabaseName $DatabaseName -Scale $Scale -PlanName $PlanName)) {
        $allStorage.Add($s)
    }

    $cs = "Server=$ServerName;Database=$DatabaseName;Integrated Security=true;TrustServerCertificate=true;Application Name=FitLife W4 $Scale $PlanName"

    foreach ($block in $blocks) {
        $txId = $block.Groups[1].Value
        $body = $block.Groups[2].Value
        if ($PlanName -ne 'PA2' -and ($txId -eq 'T08b' -or $txId -eq 'W_REFRESH')) { continue }

        for ($run = 0; $run -le $MeasuredRuns; $run++) {
            $conn = New-Object System.Data.SqlClient.SqlConnection $cs
            $msgs = New-Object 'System.Collections.Generic.List[string]'
            $conn.add_InfoMessage({
                param($s, $e)
                foreach ($err in $e.Errors) { $msgs.Add($err.Message) }
            }.GetNewClosure())
            $conn.Open()

            $cmd = $conn.CreateCommand()
            $cmd.CommandTimeout = 1800
            $work = $body
            # Enable Actual XML only on Run 1 (so Run 2 & 3 have zero XML serialization overhead; wait - for consistent WorkloadMs across runs, let's capture XML in a separate dedicated plan pass OR keep Run 1-3 pure and do a separate plan capture pass!)
            # EVEN BETTER: keep runs 1..MeasuredRuns 100% pure (no SET STATISTICS XML overhead skewing WorkloadMs!), then do 1 dedicated XML capture run!
            $cmd.CommandText = "SET NOCOUNT ON; SET XACT_ABORT ON; SET ANSI_NULLS ON; SET ANSI_PADDING ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON; SET QUOTED_IDENTIFIER ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF; $work"

            $sw = [Diagnostics.Stopwatch]::StartNew()
            $workloadMs = 0.0
            $rows = 0
            try {
                $r = $cmd.ExecuteReader()
                try {
                    do {
                        while ($r.Read()) {
                            if ($r.FieldCount -ge 1 -and $r.GetName(0) -eq 'W4_WorkloadMs') {
                                $workloadMs = [double]$r.GetValue(0)
                            } else {
                                $rows++
                            }
                        }
                    } while ($r.NextResult())
                } finally { $r.Dispose() }
            } finally {
                $sw.Stop()
                $cmd.Dispose()
                $conn.Dispose()
            }

            if ($run -gt 0) {
                $logText = $msgs -join "`r`n"
                $logicalReads = 0L
                $physicalReads = 0L
                $scanCount = 0L
                foreach ($m in [regex]::Matches($logText, '(?<!lob )(?<!page server )logical reads (\d+)')) {
                    $logicalReads += [long]$m.Groups[1].Value
                }
                foreach ($m in [regex]::Matches($logText, '(?<!lob )(?<!page server )physical reads (\d+)')) {
                    $physicalReads += [long]$m.Groups[1].Value
                }
                foreach ($m in [regex]::Matches($logText, 'Scan count (\d+)')) {
                    $scanCount += [long]$m.Groups[1].Value
                }
                $cpuSum = 0L; $elapsedSum = 0L
                foreach ($m in [regex]::Matches($logText, 'SQL Server Execution Times:\s*CPU time = (\d+) ms,\s*elapsed time = (\d+) ms')) {
                    $cpuSum += [long]$m.Groups[1].Value
                    $elapsedSum += [long]$m.Groups[2].Value
                }

                $allMeasurements.Add([pscustomobject]@{
                    Scale = $Scale
                    Plan = $PlanName
                    Transaction = $txId
                    Run = $run
                    LogicalReads = $logicalReads
                    PhysicalReads = $physicalReads
                    ScanCount = $scanCount
                    WorkloadMs = [math]::Round($workloadMs, 3)
                    ClientTotalMs = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
                    ResultRows = $rows
                    RawCpuSumMs = $cpuSum
                    RawElapsedSumMs = $elapsedSum
                })

                if ($Scale -eq 'LARGE' -and $run -eq 1) {
                    [IO.File]::WriteAllText((Join-Path $planLargeDir "${PlanName}_${txId}_io.log"), $logText, [Text.UTF8Encoding]::new($false))
                }
            }
        }

        # Dedicated Actual Execution Plan XML capture pass (isolated from WorkloadMs timing)
        $connP = New-Object System.Data.SqlClient.SqlConnection $cs
        $connP.Open()
        $cmdP = $connP.CreateCommand()
        $cmdP.CommandTimeout = 1800
        $workXml = $body.Replace('SET STATISTICS IO ON; SET STATISTICS TIME ON;', 'SET STATISTICS XML ON;').Replace('SET STATISTICS IO OFF; SET STATISTICS TIME OFF;', 'SET STATISTICS XML OFF;')
        $cmdP.CommandText = "SET NOCOUNT ON; SET XACT_ABORT ON; SET ANSI_NULLS ON; SET ANSI_PADDING ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON; SET QUOTED_IDENTIFIER ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF; $workXml"
        $planCount = 0; $totalScans = 0; $totalSeeks = 0; $totalLookups = 0
        $bestCost = -1.0; $bestInfo = $null; $bestXml = $null
        try {
            $r = $cmdP.ExecuteReader()
            try {
                do {
                    while ($r.Read()) {
                        if ($r.FieldCount -eq 1 -and $r.GetName(0) -like '*Showplan*') {
                            $planCount++
                            $xmlStr = [string]$r.GetValue(0)
                            $info = Analyze-ShowplanXml -XmlText $xmlStr
                            if ($null -ne $info) {
                                $totalScans += $info.ScanOps
                                $totalSeeks += $info.SeekOps
                                $totalLookups += $info.LookupOps
                                if ($info.Cost -gt $bestCost) {
                                    $bestCost = $info.Cost
                                    $bestInfo = $info
                                    $bestXml = $xmlStr
                                }
                            }
                        }
                    }
                } while ($r.NextResult())
            } finally { $r.Dispose() }
        } finally {
            $cmdP.Dispose()
            $connP.Dispose()
        }

        if ($null -ne $bestInfo) {
            $planFileRel = ''
            if ($Scale -eq 'LARGE' -and $null -ne $bestXml) {
                $planFileName = "${PlanName}_${txId}_top.sqlplan"
                [IO.File]::WriteAllText((Join-Path $planLargeDir $planFileName), $bestXml, [Text.UTF8Encoding]::new($false))
                $planFileRel = "plans_large/$planFileName"
            }
            $allPlanSummaries.Add([pscustomobject]@{
                Scale = $Scale
                Plan = $PlanName
                Transaction = $txId
                PlanStatements = $planCount
                TotalScanOps = $totalScans
                TotalSeekOps = $totalSeeks
                TotalLookupOps = $totalLookups
                TopCost = $bestInfo.Cost
                TopRootOp = $bestInfo.RootOp
                TopEstimatedRows = $bestInfo.EstimatedRows
                TopActualRows = $bestInfo.ActualRows
                TopStatement = $bestInfo.Statement
                SavedPlanFile = $planFileRel
            })
        }

        $txRuns = $allMeasurements | Where-Object { $_.Scale -eq $Scale -and $_.Plan -eq $PlanName -and $_.Transaction -eq $txId }
        $avgReads = [math]::Round(($txRuns | Measure-Object LogicalReads -Average).Average, 1)
        $avgMs = [math]::Round(($txRuns | Measure-Object WorkloadMs -Average).Average, 2)
        Write-Output ("    {0,-10} avg_reads={1,10}  avg_ms={2,8}  plans={3,2}  scans={4,3}  seeks={5,3}" -f $txId, $avgReads, $avgMs, $planCount, $totalScans, $totalSeeks)
    }

    # Verify scale-aware postcheck after benchmark
    Invoke-ScalePostcheck -ServerName $ServerName -DatabaseName $DatabaseName -Scale $Scale
}

$envLog = New-Object 'System.Collections.Generic.List[string]'
$envRes = Invoke-SqlBatches -ServerName $Server -DatabaseName 'master' -SqlText "SELECT @@VERSION AS SqlVersion, SERVERPROPERTY('Edition') AS Edition, SERVERPROPERTY('ProductLevel') AS ProductLevel, cpu_count, physical_memory_kb/1024 AS PhysicalMemoryMB FROM sys.dm_os_sys_info;"
$envLog.Add("=== SQL SERVER ENVIRONMENT ===")
$envLog.Add(($envRes.Tables[0] | Format-List * | Out-String -Width 200))
$envLog.Add("Run Timestamp: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')")
$envLog.Add("Scales: $($Scales -join ', '); MeasuredRuns: $MeasuredRuns (+1 warm-up per transaction)")

foreach ($scale in $Scales) {
    $db = "FitLife_W4_$scale"
    Write-Output "============================================================"
    Write-Output "SCALE: $scale (DB: $db)"
    Write-Output "============================================================"
    Recreate-Database -ServerName $Server -DatabaseName $db
    try {
        [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql01)
        [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql02)

        $seedSql = $sql03.Replace("DECLARE @QuyMo varchar(10) = 'SMALL';", "DECLARE @QuyMo varchar(10) = '$scale';")
        $swSeed = [Diagnostics.Stopwatch]::StartNew()
        $seedRes = Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $seedSql -TimeoutSec 1800
        $swSeed.Stop()

        $seedTable = $seedRes.Tables[0]
        $totalSeedRows = 0L
        $mismatchCount = 0
        foreach ($row in $seedTable.Rows) {
            $totalSeedRows += [long]$row['SoDong']
            if ([long]$row['ChenhLech'] -ne 0) { $mismatchCount++ }
            $allSeeds.Add([pscustomobject]@{
                Scale = $scale
                TableName = [string]$row['TenBang']
                ExpectedRows = [long]$row['SoDongDuKien']
                ActualRows = [long]$row['SoDong']
                Diff = [long]$row['ChenhLech']
                SHA256 = [string]$row['SHA256']
                SeedTotalMs = [math]::Round($swSeed.Elapsed.TotalMilliseconds, 1)
            })
        }
        if ($mismatchCount -ne 0) { throw "Seed mismatch on $scale!" }
        Write-Output "  Seed $scale OK: 27 tables, $totalSeedRows rows, mismatch=0, elapsed=$([math]::Round($swSeed.Elapsed.TotalSeconds, 2))s"

        [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql04)

        # PA0: Baseline
        Run-PlanBenchmark -ServerName $Server -DatabaseName $db -Scale $scale -PlanName 'PA0'

        # PA1: 10 Nonclustered Indexes only
        [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql06_PA1)
        Run-PlanBenchmark -ServerName $Server -DatabaseName $db -Scale $scale -PlanName 'PA1'

        # PA2: Full 06_optimization.sql (Indexes + Trigger scope tuning + Extract table)
        [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql06)
        Run-PlanBenchmark -ServerName $Server -DatabaseName $db -Scale $scale -PlanName 'PA2'

        if ($scale -eq 'LARGE') {
            # Also record index catalog and verify 07_views_security + 08_benchmark end-to-end
            $ixRes = Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText "SELECT OBJECT_NAME(object_id) AS TableName, name AS IndexName, type_desc FROM sys.indexes WHERE object_id IN (SELECT object_id FROM sys.tables) AND index_id > 0 ORDER BY TableName, index_id;"
            $envLog.Add("=== INDEX CATALOG ON PA2 (LARGE) ===")
            $envLog.Add(($ixRes.Tables[0] | Format-Table -AutoSize | Out-String -Width 200))

            Write-Output "  -> Integration smoke test: 07_views_security.sql + 08_benchmark.sql on LARGE ..."
            [void](Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql07)
            $smoke = Invoke-SqlBatches -ServerName $Server -DatabaseName $db -SqlText $sql08
            Invoke-ScalePostcheck -ServerName $Server -DatabaseName $db -Scale $scale
            $envLog.Add("=== END-TO-END SMOKE TEST (01 -> 08 ON LARGE) ===")
            $envLog.Add("Status: PASS (01_schema -> 02_constraints -> 03_seed[LARGE] -> 04_procedures -> 06_optimization -> 07_views_security -> 08_benchmark -> 04_postcheck)")
            Write-Output "  -> End-to-end 01..08 smoke test: PASS!"
        }
    } finally {
        if ($CleanupDb) {
            Drop-Database -ServerName $Server -DatabaseName $db
            Write-Output "  Dropped temporary DB $db."
        }
    }
}

$allMeasurements | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $outDir 'w4_measurements.csv')
$allStorage | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $outDir 'w4_storage.csv')
$allSeeds | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $outDir 'w4_seed_verification.csv')
$allPlanSummaries | Export-Csv -NoTypeInformation -Encoding utf8 (Join-Path $outDir 'w4_plan_summary.csv')
[IO.File]::WriteAllLines((Join-Path $outDir 'w4_environment.txt'), $envLog, [Text.UTF8Encoding]::new($false))

Write-Output "ALL W4 BENCHMARKS COMPLETED SUCCESSFULLY!"
