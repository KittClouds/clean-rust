#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'ORDINARY_AUTHOR_SESSION_REQUIRED'
}
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Synthetic-v02'
$out = 'D:\kammi-preservation\20261121-e012-relay-ordinary-boundary-v01.json'
$results = [ordered]@{}

function Test-ReadDenial([string]$Path,[bool]$Directory) {
    try {
        if ($Directory) {
            $null = [IO.Directory]::GetFileSystemEntries($Path)
        } else {
            $file = [IO.File]::Open($Path,'Open','Read','ReadWrite')
            $file.Dispose()
        }
        'UNEXPECTED_ALLOWED'
    } catch [UnauthorizedAccessException] {
        'ACCESS_DENIED'
    } catch [IO.FileNotFoundException] {
        'MISSING'
    } catch [IO.DirectoryNotFoundException] {
        'MISSING'
    } catch {
        'INCONCLUSIVE'
    }
}

foreach ($leaf in 'custody','input','sealed','worker-result','runtime') {
    $results[$leaf] = Test-ReadDenial (Join-Path $root $leaf) $true
}
$results.input_binding = Test-ReadDenial (Join-Path $root 'input\relay-binding.json') $false
$results.synthetic_private_canary = Test-ReadDenial (Join-Path $root 'custody\private-canary.txt') $false
$results.synthetic_matrix = Test-ReadDenial (Join-Path $root 'sealed\label-matrix.json') $false
$results.worker_target = Test-ReadDenial 'D:\Kammi-E012-Stage5-Relay-Synthetic-Work-v02\worker' $true
$result = [ordered]@{schema='kammi.e012.relay-ordinary-author-denial.v1';scope='synthetic';caller=$identity.Name;
    caller_sid=$identity.User.Value;status='PASS';checks=$results;utc=[DateTime]::UtcNow.ToString('o')}
if (@($results.Values | Where-Object { $_ -cne 'ACCESS_DENIED' }).Count) { $result.status = 'DENIAL_FAILED_OR_INCONCLUSIVE' }
$file = [IO.File]::Open($out,'CreateNew','Write','None')
try {
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($result|ConvertTo-Json -Depth 5)+"`n")
    $file.Write($bytes,0,$bytes.Length); $file.Flush($true)
} finally { $file.Dispose() }
$result.status
if($result.status -cne 'PASS'){exit 1}
