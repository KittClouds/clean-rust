$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$workspace='C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$pred='C:\code land\clean-rust\experiments\abyss-chiasma-bci-01-first-incarnation-v01'
$atlasPath=Join-Path $pred 'results\stage-cd-a003\GEOMETRIC-NATIVE-ATLAS-V01.json'
$populationPath=Join-Path $pred 'data\FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json'
$sourcePath=Join-Path $pred 'stages\alternative_bodies\src\geometry.rs'
$manifestPath=Join-Path $pred 'results\SOURCE-MANIFEST-V02.json'
$oraclePath=Join-Path $pred 'scripts\stage_cd_independent_oracle.py'
$ledgerPath=Join-Path $workspace 'results\H05-RAW-REJECTION-LEDGER-A003.json'
$atlas=Get-Content -Raw $atlasPath|ConvertFrom-Json
$population=Get-Content -Raw $populationPath|ConvertFrom-Json
$manifest=Get-Content -Raw $manifestPath|ConvertFrom-Json
$ledger=Get-Content -Raw $ledgerPath|ConvertFrom-Json
$srcHash=(Get-FileHash $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
$manifestPin=$manifest.native_sources|Where-Object {$_.path -eq 'stages/alternative_bodies/src/geometry.rs'}
$modelRows=@()
for($i=0;$i -lt $atlas.model_results.Count;$i++){
  $r=$atlas.model_results[$i]
  $n=@($population.models[$i].components).Count
  $modelRows += [pscustomobject]@{model_index=$i;model_id=$r.model_id;components=$n;expected_rejections=2*$n;reported_rejections=$r.corruption_rejections;matches=($r.corruption_rejections -eq 2*$n)}
}
$perModelOk=($modelRows.Count -eq 192 -and @($modelRows|Where-Object {-not $_.matches}).Count -eq 0 -and (($modelRows|Measure-Object reported_rejections -Sum).Sum) -eq 760)
$casePairs=@($ledger.cases|Group-Object {"$($_.model_index):$($_.component_index)"})
$ledgerOk=($ledger.status -eq 'PASS_DERIVED_CASE_LEVEL_AUDIT' -and $ledger.counts.components -eq 380 -and $ledger.cases.Count -eq 760 -and $ledger.counts.raw_rejections -eq 760 -and $ledger.counts.raw_acceptances -eq 0 -and $ledger.counts.original_certificates_rejected -eq 0 -and $casePairs.Count -eq 380 -and @($casePairs|Where-Object {$_.Count -ne 2}).Count -eq 0)
$sourcePinOk=($null -ne $manifestPin -and $manifestPin.sha256 -eq $srcHash -and $manifestPin.bytes -eq (Get-Item $sourcePath).Length)
$all=($perModelOk -and $ledgerOk -and $sourcePinOk -and $atlas.corruption_rejections -eq 760)
$report=[ordered]@{
 schema='CHIASMA_BCI02_H05_REJECTION_AUDIT_RECONCILIATION_V01'
 status=if($all){'SCOPED_AUDIT_COMPLETE__CANDIDATE_BUILD_IDENTITY_UNAVAILABLE'}else{'MISMATCH_RECORDED'}
 scope='Geometric certificate rejection controls inherited from BCI-01 Stage C/D.'
 evidence_class='Current source plus frozen receipt, with a separately derived independent exact case ledger; not a reconstructed historical binary trace.'
 candidate_source=@{path='stages/alternative_bodies/src/geometry.rs';sha256=$srcHash;source_manifest_sha256=(Get-FileHash $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant();current_source_manifest_pin_matches=$sourcePinOk;relevant_lines=@{component_loop=363;negative_multiplier_control=404;negative_multiplier_verification=410;alternate_status_or_upper=414;alternate_verification=420;aggregate_packet_output=423}}
 native_receipt=@{atlas_sha256=(Get-FileHash $atlasPath -Algorithm SHA256).Hash.ToLowerInvariant();native_execution_receipt_sha256=(Get-FileHash (Join-Path $pred 'results\stage-cd-a003\STAGE-CD-NATIVE-EXECUTION-RECEIPT-V01.json') -Algorithm SHA256).Hash.ToLowerInvariant();models=$atlas.model_results.Count;components=$population.models|ForEach-Object {$_.components.Count}|Measure-Object -Sum|ForEach-Object Sum;reported_rejections=$atlas.corruption_rejections;per_model_counts_match_two_per_component=$perModelOk;per_model=$modelRows}
 independent_exact_case_audit=@{ledger_sha256=(Get-FileHash $ledgerPath -Algorithm SHA256).Hash.ToLowerInvariant();original_certificates_checked=$ledger.counts.original_certificates_checked;original_certificates_rejected=$ledger.counts.original_certificates_rejected;mutated_cases=$ledger.cases.Count;independently_rejected=$ledger.counts.raw_rejections;independently_accepted=$ledger.counts.raw_acceptances;unique_model_component_pairs=$casePairs.Count;two_cases_per_pair=(@($casePairs|Where-Object {$_.Count -ne 2}).Count -eq 0);all_case_checks_pass=$ledgerOk}
 historical_python_oracle=@{source_sha256=(Get-FileHash $oraclePath -Algorithm SHA256).Hash.ToLowerInvariant();source_lines=@{component_loop=280;aggregate_assertion=300;first_corruption_test=301;second_corruption_test=304};actual_explicit_independent_mutation_checks=384;note='The Python oracle performs the two direct verifier mutations after the component loop, once per model, and asserts the native aggregate count. It is not a per-component raw ledger.'}
 boundary=@{candidate_per_case_acceptance_reason_rows='UNAVAILABLE';build_time_executable_sha256='UNAVAILABLE';current_executable_snapshot_is_not_retrospective_build_identity=$true;what_is_established='Current pinned source loops over every component and increments the aggregate only when verify_component returns false. The frozen atlas reports two rejections per component, and the independent exact checker rejects both mutated inputs per component.';claim_limit='Historical candidate-binary outcomes cannot be independently bound to the exact build without build-time binary hashes or raw candidate responses.'}
 qualification='HOLD'
 timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
$path=Join-Path $workspace 'results\H05-REJECTION-AUDIT-RECONCILIATION-A001.json'
if(Test-Path $path){throw 'Refusing to overwrite H05 reconciliation.'}
[IO.File]::WriteAllText($path,(($report|ConvertTo-Json -Depth 24)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$report|Select-Object schema,status,evidence_class,candidate_source,independent_exact_case_audit,historical_python_oracle,boundary,qualification,timestamp_utc|ConvertTo-Json -Depth 12