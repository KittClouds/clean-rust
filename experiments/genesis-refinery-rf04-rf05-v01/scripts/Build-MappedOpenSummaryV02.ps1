$ErrorActionPreference = 'Stop'
$root='D:\genesis-refinery-rf04-rf05-v01';$base=Join-Path $root 'measurements'
$ledger=@(Get-Content -LiteralPath (Join-Path $root 'receipts\resource\execution-ledger.jsonl')|%{$_|ConvertFrom-Json})
function Median([double[]]$v){$s=@($v|Sort-Object);if($s.Count%2){return [double]$s[[int][math]::Floor($s.Count/2)]};return ([double]$s[$s.Count/2-1]+[double]$s[$s.Count/2])/2}
function Range([double[]]$v){$s=@($v|Sort-Object);return [pscustomobject]@{min=$s[0];median=(Median $v);max=$s[-1]}}
function ResultDigest([object[]]$rows){$text=@($rows|%{"$($_.query_id)|$($_.hit_count)|$($_.result_sha256)"})-join "`n";$sha=[Security.Cryptography.SHA256]::Create();try{$bytes=[Text.Encoding]::UTF8.GetBytes($text);return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}}
$mapped=@()
foreach($arm in @('c0','a1p')){
    $build=Get-Content -LiteralPath (Join-Path $base "scale100k-mapped-$arm-r01.json") -Raw|ConvertFrom-Json
    $goldDigest=ResultDigest $build.query_results
    $runs=foreach($seq in 5..7){
        $label="mapped-open-$arm-r{0:D2}" -f $seq
        $event=$ledger|?{$_.run_label -eq $label}|Select-Object -First 1
        if($null -eq $event -or $event.status -ne 'completed' -or $event.exit_code -ne 0){throw "Missing successful mapped run $label"}
        $data=Get-Content -LiteralPath $event.stdout_path -Raw|ConvertFrom-Json
        $rowsDigest=ResultDigest $data.query_results
        [pscustomobject]@{
            label=$label;hash_before_ns=[long]$data.whole_artifact_hash_before_open_ns;open_ns=[long]$data.open_ns
            hash_recheck_ns=[long]$data.whole_artifact_hash_recheck_ns
            total_integrity_and_open_ns=([long]$data.whole_artifact_hash_before_open_ns+[long]$data.open_ns+[long]$data.whole_artifact_hash_recheck_ns)
            private_after_open=[long]$data.memory_after_open.private_bytes;working_set_after_open=[long]$data.memory_after_open.working_set_bytes
            private_after_query=[long]$data.memory_after_queries.private_bytes;working_set_after_query=[long]$data.memory_after_queries.working_set_bytes
            artifact_sha256=$data.artifact_sha256;output_rows_sha256=$rowsDigest;matches_source_build=($rowsDigest -eq $goldDigest)
            builder_calls=[int]$data.builder_calls_during_open;whole_hash_rechecked=[bool]$data.whole_artifact_hash_rechecked_after_open
        }
    }
    $mapped+= [pscustomobject]@{
        arm=$arm;samples=@($runs);sample_count=@($runs).Count
        whole_hash_before_ns=Range ([double[]]@($runs|%{$_.hash_before_ns}))
        open_ns=Range ([double[]]@($runs|%{$_.open_ns}))
        whole_hash_recheck_ns=Range ([double[]]@($runs|%{$_.hash_recheck_ns}))
        total_integrity_and_open_ns=Range ([double[]]@($runs|%{$_.total_integrity_and_open_ns}))
        private_after_open=Range ([double[]]@($runs|%{$_.private_after_open}))
        working_set_after_open=Range ([double[]]@($runs|%{$_.working_set_after_open}))
        private_after_query=Range ([double[]]@($runs|%{$_.private_after_query}))
        working_set_after_query=Range ([double[]]@($runs|%{$_.working_set_after_query}))
        exact_result_match=@($runs|?{-not $_.matches_source_build}).Count -eq 0
        all_builder_calls_zero=@($runs|?{$_.builder_calls -ne 0}).Count -eq 0
        all_whole_hashes_rechecked=@($runs|?{-not $_.whole_hash_rechecked}).Count -eq 0
        artifact_sha256=$build.artifact_sha256;source_build_query_result_digest=$build.query_result_digest
    }
}
$bytes=@()
foreach($arm in @('c0','a1p')){
    $runs=foreach($i in 1..6){$tag='b{0:D2}' -f $i;Get-Content -LiteralPath (Join-Path $base "scale100k-native-$arm-$tag.json") -Raw|ConvertFrom-Json}
    $bytes+=[pscustomobject]@{
        arm=$arm;sample_count=6
        read_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.read_ns}))
        open_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.open_ns}))
        total_read_and_open_ns=Range ([double[]]@($runs|%{$_.fresh_process_open.read_ns+$_.fresh_process_open.open_ns}))
        private_at_open_peak=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_open.private_bytes}))
        working_set_at_open_peak=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_open.working_set_bytes}))
        private_after_buffer_release=Range ([double[]]@($runs|%{$_.fresh_process_open.memory_after_input_release.private_bytes}))
    }
}
$doc=[ordered]@{
    schema='genesis.refinery.rf04-rf05.mapped-open-comparison/v2'
    method='Warm-cache fresh-process comparison on identical artifact; mapped path has three independent runs per arm and streams whole-file SHA-256 before and after opening; byte path has six runs per arm and reads bytes before open. Percentile summaries are min/median/max; elapsed nanoseconds.'
    population='scale100k-mixed-seed102';source_sha256='76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef'
    generation_manifest_sha256='06ff7bf840f1d20f6f4a9cb35c874fc855aeb8edd0110f34c1fba5a1ac257f08'
    artifact_sha256='d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c';artifact_bytes=282103911
    mapped=@($mapped);byte_buffer=@($bytes)
    median_private_peak_avoided_c0_bytes=([double]$bytes[0].private_at_open_peak.median-[double]$mapped[0].private_after_open.median)
    median_private_peak_avoided_a1p_bytes=([double]$bytes[1].private_at_open_peak.median-[double]$mapped[1].private_after_open.median)
    mapped_total_time_ratio_vs_byte_c0=([double]$mapped[0].total_integrity_and_open_ns.median/[double]$bytes[0].total_read_and_open_ns.median)
    mapped_total_time_ratio_vs_byte_a1p=([double]$mapped[1].total_integrity_and_open_ns.median/[double]$bytes[1].total_read_and_open_ns.median)
    limitations=@('The production mapped API has no expected whole-artifact digest parameter; this local diagnostic streams the expected digest before open and repeats it after open, but it does not bind hashing and mapping to one file handle.','The mapped view is released after restore; the decoded serving state remains owned.','Filesystem cache was warm; no cold-storage qualification.')
}
$out=Join-Path $base 'mapped-open-comparison-v02.json';$doc|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $out -Encoding utf8;Get-FileHash -LiteralPath $out -Algorithm SHA256|Format-List Path,Hash; $loaded=Get-Content -LiteralPath $out -Raw|ConvertFrom-Json; $loaded|Select-Object schema,population,artifact_bytes,median_private_peak_avoided_c0_bytes,median_private_peak_avoided_a1p_bytes,mapped_total_time_ratio_vs_byte_c0,mapped_total_time_ratio_vs_byte_a1p|Format-List; $loaded.mapped|Select-Object arm,sample_count,exact_result_match,all_builder_calls_zero,total_integrity_and_open_ns,private_after_open,private_after_query|Format-List
