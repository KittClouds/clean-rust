$ErrorActionPreference = 'Stop'
$scratch = 'C:\Users\shuga\AppData\Local\Temp\claude\b481879dcb68434f\5ad7b84a-bb43-4ae2-a9b5-51e60206ba8d\scratchpad'
$outDir = 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N1'
$specPath = Join-Path $scratch 'N1_B6_spec.txt'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$stamp = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')

$lines = [System.IO.File]::ReadAllLines($specPath, $utf8)
$specs = @{}
$current = $null
foreach ($line in $lines) {
    if ($line.Trim() -eq '') { continue }
    if ($line -match '^Q\d+$') {
        $current = $line
        $specs[$current] = @{}
        continue
    }
    $parts = $line.Split('|', 4)
    if ($parts.Count -ne 4) { throw "Bad spec line: $line" }
    $docNum = [int]$parts[0]
    $grade = [int]$parts[1]
    $tag = $parts[2]
    $notes = $parts[3]
    if ($grade -eq 0 -and $tag -eq 'unrelated') { throw "Explicit unrelated line must not be listed: $line" }
    if ($grade -ge 1 -and $notes.Length -eq 0) { throw "Missing note: $line" }
    $specs[$current]["G4V2-DOC-{0:D3}" -f $docNum] = @{ grade = $grade; tag = $tag; notes = $notes }
}

foreach ($q in @('Q51','Q52','Q53','Q54','Q55','Q56','Q57','Q58','Q59','Q60')) {
    if (-not $specs.ContainsKey($q)) { throw "No spec block for $q" }
    $map = $specs[$q]
    $records = New-Object System.Collections.ArrayList
    for ($i = 1; $i -le 200; $i++) {
        $id = "G4V2-DOC-{0:D3}" -f $i
        if ($map.ContainsKey($id)) {
            $s = $map[$id]
            [void]$records.Add([ordered]@{ doc_id = $id; grade = $s.grade; relation_tag = $s.tag; notes = $s.notes })
        } else {
            [void]$records.Add([ordered]@{ doc_id = $id; grade = 0; relation_tag = 'unrelated'; notes = '' })
        }
    }
    $obj = [ordered]@{
        query_id = $q
        annotator = 'N1'
        records = $records
        provenance = [ordered]@{
            role = 'annotator'
            annotator_id = 'N1'
            session = 'unknown'
            model = 'claude-haiku-5-5'
            batch = 'B6'
            date_utc = $stamp
        }
    }
    $json = $obj | ConvertTo-Json -Depth 6
    $path = Join-Path $outDir "$q.json"
    [System.IO.File]::WriteAllText($path, $json, $utf8)

    # validate
    $parsed = Get-Content -Raw -Path $path | ConvertFrom-Json
    $ids = @($parsed.records | ForEach-Object { $_.doc_id })
    $unique = @($ids | Select-Object -Unique)
    $c = @{ 3 = 0; 2 = 0; 1 = 0; 0 = 0 }
    foreach ($r in $parsed.records) { $c[[int]$r.grade] += 1 }
    Write-Output ("{0}: records={1} unique={2} g3={3} g2={4} g1={5} g0={6} unresolved=0" -f $q, $ids.Count, $unique.Count, $c[3], $c[2], $c[1], $c[0])
}
