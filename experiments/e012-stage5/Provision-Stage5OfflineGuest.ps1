#Requires -Version 5.1
#Requires -RunAsAdministrator

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'Provision-Stage5Guest.ps1'
$answer = Join-Path $PSScriptRoot 'Offline-Unattend-v01.xml'
$sha = [Security.Cryptography.SHA256]::Create()
try {
    $sourceBytes = [IO.File]::ReadAllBytes($source)
    $answerBytes = [IO.File]::ReadAllBytes($answer)
    $sourceHash = [BitConverter]::ToString($sha.ComputeHash($sourceBytes)).Replace('-', '')
    $answerHash = [BitConverter]::ToString($sha.ComputeHash($answerBytes)).Replace('-', '')
} finally { $sha.Dispose() }
if ($sourceHash -ne 'EA28E838D20EBBAC9DD0AB4C47C712F27B9AFD901005C45E5766115A245C402C' -or
    $answerHash -ne 'F1A2A2AE38B464F4F40256FE193160C4BCFAC2E401E2591323300A8445091866') {
    throw 'Offline provisioning input identity mismatch.'
}
$null = [xml] [Text.Encoding]::UTF8.GetString($answerBytes)
$script = [Text.Encoding]::UTF8.GetString($sourceBytes).
    Replace('E012-Stage5-Worker-v01', 'E012-Stage5-Worker-v02').
    Replace('Kammi-E012-Stage5-v01', 'Kammi-E012-Stage5-v02').
    Replace('HOST-PROVISIONING-v01.json', 'HOST-OFFLINE-PROVISIONING-v02.json')
$placeAndBoot = @'
    $unattendDirectory = Join-Path $osRoot 'Windows\Panther\Unattend'
    New-Item -Path $unattendDirectory -ItemType Directory -Force | Out-Null
    $answerPath = Join-Path $unattendDirectory 'Unattend.xml'
    $answerStream = [IO.File]::Open($answerPath, 'CreateNew', 'Write', 'None')
    try { $answerStream.Write($answerBytes, 0, $answerBytes.Length) }
    finally { $answerStream.Dispose() }
    $receipt['answer_sha256'] = $answerHash.ToLowerInvariant()
    Dismount-VHD -Path $diskPath
'@
$start = @'
    $previous = Get-VM -Id ([guid]'bf687b4c-51dc-444c-af6a-4ff547131049')
    if ($previous.Name -ne 'E012-Stage5-Worker-v01') { throw 'Original guest identity mismatch.' }
    if ($previous.State -eq 'Running') {
        Save-VM -VM $previous
        $receipt['previous_guest_saved'] = $true
    }
    Start-VM -VM $vm
'@
$script = $script.Replace('    Dismount-VHD -Path $diskPath', $placeAndBoot).
    Replace('    Start-VM -VM $vm', $start)
& ([ScriptBlock]::Create($script))
