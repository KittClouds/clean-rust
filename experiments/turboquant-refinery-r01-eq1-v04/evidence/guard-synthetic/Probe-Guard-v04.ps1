param(
    [Parameter(Mandatory=$true)][string]$ProtectedPath,
    [Parameter(Mandatory=$true)][string]$ReplacementPath
)

$ErrorActionPreference = 'Stop'
$result = [ordered]@{
    reader_succeeds = ([System.IO.File]::ReadAllText($ProtectedPath) -eq 'guard-test')
    write_denied = $false
    truncate_denied = $false
    delete_denied = $false
    replace_denied = $false
}
foreach ($operation in @('write','truncate','delete','replace')) {
    $denied = $false
    try {
        switch ($operation) {
            'write' { [System.IO.File]::WriteAllText($ProtectedPath,'changed') }
            'truncate' { $s=[System.IO.File]::Open($ProtectedPath,[System.IO.FileMode]::Truncate,[System.IO.FileAccess]::Write); $s.Dispose() }
            'delete' { [System.IO.File]::Delete($ProtectedPath) }
            'replace' { [System.IO.File]::Move($ReplacementPath,$ProtectedPath,$true) }
        }
    } catch [System.IO.IOException] { $denied = $true }
      catch [System.UnauthorizedAccessException] { $denied = $true }
    $result[($operation+'_denied')] = $denied
}
$result | ConvertTo-Json -Compress
if ($result.Values -contains $false) { exit 3 }
exit 0
