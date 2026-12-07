# Matched predecessor-versus-successor timing for the dense v2 golden verify.
# Measures wall time, user and kernel CPU, and peak working set per run, from the
# Windows process object. Runs strictly in series, alternating pred and succ.
# Refuses to overwrite: every output directory and file must be new.
param(
    [string]$Root = 'C:\code land\clean-rust\experiments\genesis-foundry-i-b-assayer-return-20261205-v01\receipts\economics',
    [int]$Pairs = 3,
    [string]$Tag = 'run2'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $Root

$csv = Join-Path $Root "ps-timings-$Tag.csv"
if (Test-Path -LiteralPath $csv) { throw "refusing to overwrite $csv" }
'label,run,wall_s,user_s,kernel_s,peak_ws_mib,exit,checked,mismatches' |
    Out-File -FilePath $csv -Encoding utf8

for ($i = 1; $i -le $Pairs; $i++) {
    foreach ($label in @('pred', 'succ')) {
        $exe = Join-Path $Root "bin\$label-golden.exe"
        $dir = Join-Path $Root "runs\ps-$Tag-$label-$i"
        $json = Join-Path $Root "runs\ps-$Tag-$label-$i.json"
        $err = Join-Path $Root "runs\ps-$Tag-$label-$i.stderr.log"
        foreach ($p in @($dir, $json, $err)) {
            if (Test-Path -LiteralPath $p) { throw "refusing to reuse $p" }
        }

        # Quote the directory: the root path contains a space.
        $argLine = 'verify "' + $dir + '" --compiled-format v2'
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $proc = Start-Process -FilePath $exe -ArgumentList $argLine `
            -RedirectStandardOutput $json -RedirectStandardError $err `
            -NoNewWindow -PassThru
        # Cache the process handle now. Without this, ExitCode and processor times read
        # blank after exit (verified on a trivial process in this session).
        $null = $proc.Handle

        $peakBytes = [int64]0
        while (-not $proc.HasExited) {
            try {
                $proc.Refresh()
                $ws = $proc.PeakWorkingSet64
                if ($ws -gt $peakBytes) { $peakBytes = $ws }
            } catch { }
            Start-Sleep -Milliseconds 100
        }
        $proc.WaitForExit()
        $sw.Stop()

        $userS = ''
        $kernelS = ''
        try {
            $userS = '{0:N3}' -f $proc.UserProcessorTime.TotalSeconds
            $kernelS = '{0:N3}' -f $proc.PrivilegedProcessorTime.TotalSeconds
        } catch {
            $userS = 'n/a'
            $kernelS = 'n/a'
        }
        $exit = $proc.ExitCode
        $peakMib = '{0:N1}' -f ($peakBytes / 1MB)

        $checked = ''
        $mism = ''
        if (Test-Path -LiteralPath $json) {
            $text = Get-Content -LiteralPath $json -Raw
            $m1 = [regex]::Match($text, '"checked":\s*(\d+)')
            $m2 = [regex]::Match($text, '"mismatches":\s*(\d+)')
            if ($m1.Success) { $checked = $m1.Groups[1].Value }
            if ($m2.Success) { $mism = $m2.Groups[1].Value }
        }

        $wall = '{0:N3}' -f $sw.Elapsed.TotalSeconds
        "$label,$i,$wall,$userS,$kernelS,$peakMib,$exit,$checked,$mism" |
            Out-File -FilePath $csv -Append -Encoding utf8
    }
}
'done' | Out-File -FilePath (Join-Path $Root "ps-economics-$Tag.done") -Encoding utf8
