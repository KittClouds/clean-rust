$ErrorActionPreference = 'Stop'
$root = 'D:\genesis-refinery-rf04-rf05-v01'
$measurements = Join-Path $root 'measurements'
$ledger = @(Get-Content -LiteralPath (Join-Path $root 'receipts\resource\execution-ledger.jsonl') | ForEach-Object { $_ | ConvertFrom-Json })
function Median([double[]] $Values) { $s=@($Values|Sort-Object); if($s.Count%2){return [double]$s[[int][math]::Floor($s.Count/2)]}; return ([double]$s[$s.Count/2-1]+[double]$s[$s.Count/2])/2 }
function Range([double[]] $Values) { $s=@($Values|Sort-Object); return [pscustomobject]@{minimum=$s[0];median=(Median $Values);maximum=$s[-1]} }
function ResultRows([object[]] $Rows) { return (@($Rows | ForEach-Object { "$($_.query_id)|$($_.hit_count)|$($_.result_sha256)" }) -join "`n") }
$samples = foreach ($arm in @('c0','a1p')) {
    $firstName = "scale100k-mapped-$arm-r01.json"
    $first = Get-Content -LiteralPath (Join-Path $measurements $firstName) -Raw | ConvertFrom-Json
    $sampleRows = @()
    $embedded = $first.fresh_process_mapped_open
    $sampleRows += [pscustomobject]@{
        label='r01-embedded';hash_ns=[long]$embedded.whole_artifact_hash_before_open_ns;open_ns=[long]$embedded.open_ns
        private_after_open=[long]$embedded.memory_after_open.private_bytes;ws_after_open=[long]$embedded.memory_after_open.working_set_bytes
        private_after_query=[long]$embedded.memory_after_queries.private_bytes;ws_after_query=[long]$embedded.memory_after_queries.working_set_bytes
        sha=$embedded.artifact_sha256;builder=[int]$embedded.builder_calls_during_open;rechecked=[bool]$embedded.whole_artifact_hash_rechecked_after_open
        results=(ResultRows $embedded.query_results)
    }
    foreach ($event in $ledger | Where-Object { $_.run_label -match "^mapped-open-$arm-r0[2-4]$" }) {
        $data = Get-Content -LiteralPath $event.stdout_path -Raw | ConvertFrom-Json
        $sampleRows += [pscustomobject]@{
            label=$event.run_label;hash_ns=[long]$data.whole_artifact_hash_before_open_ns;open_ns=[long]$data.open_ns
            private_after_open=[long]$data.memory_after_open.private_bytes;ws_after_open=[long]$data.memory_after_open.working_set_bytes
            private_after_query=[long]$data.memory_after_queries.private_bytes;ws_after_query=[long]$data.memory_after_queries.working_set_bytes
            sha=$data.artifact_sha256;builder=[int]$data.builder_calls_during_open;rechecked=[bool]$data.whole_artifact_hash_rechecked_after_open
            results=(ResultRows $data.query_results)
        }
    }
    $allResults = @($sampleRows | ForEach-Object { $_.results } | Select-Object -Unique)
    [pscustomobject]@{
        arm=$arm;sample_count=$sampleRows.Count;samples=$sampleRows
        hash_ns=(Range ([double[]]@($sampleRows|%{$_.hash_ns})))
        open_ns=(Range ([double[]]@($sampleRows|%{$_.open_ns})))
        total_integrity_plus_open_ns=(Range ([double[]]@($sampleRows|%{$_.hash_ns+$_.open_ns})))
        private_after_open=(Range ([double[]]@($sampleRows|%{$_.private_after_open})))
        working_set_after_open=(Range ([double[]]@($sampleRows|%{$_.ws_after_open})))
        private_after_query=(Range ([double[]]@($sampleRows|%{$_.private_after_query})))
        working_set_after_query=(Range ([double[]]@($sampleRows|%{$_.ws_after_query})))
        output_rows_identical_within_arm=($allResults.Count -eq 1)
        all_whole_artifact_checks_repeated=(@($sampleRows|?{-not $_.rechecked}).Count -eq 0)
        all_builder_calls_zero=(@($sampleRows|?{$_.builder -ne 0}).Count -eq 0)
        artifact_sha256=$sampleRows[0].sha
    }
}
$byte = foreach ($arm in @('c0','a1p')) {
    $runs = foreach ($i in 1..6) {
        $tag='b{0:D2}' -f $i
        Get-Content -LiteralPath (Join-Path $measurements "scale100k-native-$arm-$tag.json") -Raw | ConvertFrom-Json
    }
    [pscustomobject]@{
        arm=$arm;sample_count=6
        file_read_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.read_ns}))
        open_bytes_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.open_ns}))
        total_read_plus_open_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.read_ns+$_.fresh_process_open.open_ns}))
        private_at_open_peak=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_open.private_bytes}))
        private_after_buffer_release=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_input_release.private_bytes}))
        working_set_at_open_peak=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_open.working_set_bytes}))
    }
}
$doc=[ordered]@{
    schema='genesis.refinery.rf04-rf05.mapped-open-comparison/v1'
    method='Mapped open measured in four fresh processes per arm against the same 282103911-byte warm-cache artifact; external SHA-256 is streamed before open and rechecked after open. Byte-buffer comparison uses six fresh-process observations per arm. All elapsed values are nanoseconds; ranges show minimum, median and maximum. This is not a cold-storage benchmark.'
    source_population='scale100k-mixed-seed102';source_sha256='76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef'
    generation_manifest_sha256='06ff7bf840f1d20f6f4a9cb35c874fc855aeb8edd0110f34c1fba5a1ac257f08'
    artifact_sha256='d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c';artifact_bytes=282103911
    byte_buffer=@($byte);mapped=@($samples)
    mapped_peak_private_avoided_bytes_c0_median=([double]$byte[0].private_at_open_peak.median-[double]$samples[0].private_after_open.median)
    mapped_peak_private_avoided_bytes_a1p_median=([double]$byte[1].private_at_open_peak.median-[double]$samples[1].private_after_open.median)
    whole_hash_then_mapped_open_has_separate_path_hash_recheck=$true
    limitations=@('open_compiled mapping is not bound to the caller whole-file digest through one stable file handle; this diagnostic prechecks and postchecks a locally immutable file.','Fresh-process activation was measured with warm filesystem cache, not cold storage.','Mapped pages are not retained by NativeIndex after restore; restored computational arrays remain owned allocations.')
}
$out=Join-Path $measurements 'mapped-open-comparison-v01.json'
$doc|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $out -Encoding utf8
Get-FileHash -LiteralPath $out -Algorithm SHA256|Format-List Path,Hash
Get-Content -LiteralPath $out -Raw
