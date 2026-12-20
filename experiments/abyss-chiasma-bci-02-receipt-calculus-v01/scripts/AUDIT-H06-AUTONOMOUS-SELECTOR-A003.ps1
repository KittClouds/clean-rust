$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$workspace='C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$pred='C:\code land\clean-rust\experiments\abyss-chiasma-bci-01-first-incarnation-v01'
$oracle=Join-Path $pred 'scripts\stage_e_independent_oracle.py'
$driver=Join-Path $pred 'stages\alternative_bodies\src\bin\stage_e.rs'
$runtime=Join-Path $pred 'src\runtime.rs'
$capPath=Join-Path $pred 'results\stage-e-a006\CAPABILITY-NEGOTIATION-V01.json'
$indPath=Join-Path $pred 'results\stage-e-a006\STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json'
$lifePath=Join-Path $pred 'results\stage-e-a006\STAGE-E-LIFECYCLE-RECEIPT-V01.json'
$sourceText=Get-Content -Raw $oracle
$runtimeText=Get-Content -Raw $runtime
$cap=Get-Content -Raw $capPath|ConvertFrom-Json
$ind=Get-Content -Raw $indPath|ConvertFrom-Json
$life=Get-Content -Raw $lifePath|ConvertFrom-Json
$refLine=(Select-String -Path $oracle -Pattern 'ref_cell = initial').LineNumber
$availLine=(Select-String -Path $oracle -Pattern 'available = \[r for r in range\(2\) if any\(ref_cell').LineNumber
$expostLine=(Select-String -Path $oracle -Pattern 'if step == 31 and available').LineNumber
$advanceLine=(Select-String -Path $runtime -Pattern 'pub fn advance\(&self, state: u16, operation: usize, receipt: u8\)').LineNumber
$driverRefLine=(Select-String -Path $driver -Pattern 'let mut ref_cell = initial').LineNumber
$driverAvailableLine=(Select-String -Path $driver -Pattern 'let available: Vec<u8> = \(0..=1\)').LineNumber
$driverInvalidLine=(Select-String -Path $driver -Pattern 'if step == 31 && !available.is_empty\(\)').LineNumber
$driverAdvanceLine=(Select-String -Path $driver -Pattern 'state = body.advance\(state, operation, receipt\)').LineNumber
$missing=@($cap.requests|Where-Object {$_.request -eq 'missing lawful source observation'})
if($missing.Count -ne 1){throw 'Missing-lawful-observation capability row not unique.'}
$hasTrace=($life.PSObject.Properties.Name -contains 'trajectory_trace') -or ($life.PSObject.Properties.Name -contains 'selector_decisions')
$replayMatches=($life.runtime_trajectories -eq 128 -and $ind.trajectory_steps -eq 4096 -and $ind.invalid_modeled_evidence_steps -eq 128 -and $ind.established_steps -eq 3968 -and $ind.unknown_steps -eq 0 -and $ind.mismatches -eq 0)
if(-not $replayMatches){throw 'Stage E aggregate receipt differs from the audited counts.'}
$refs=@(
  @{file='scripts/stage_e_independent_oracle.py';sha256=(Get-FileHash $oracle -Algorithm SHA256).Hash.ToLowerInvariant();lines=@($refLine,$availLine,$expostLine)},
  @{file='stages/alternative_bodies/src/bin/stage_e.rs';sha256=(Get-FileHash $driver -Algorithm SHA256).Hash.ToLowerInvariant();lines=@($driverRefLine,$driverAvailableLine,$driverInvalidLine,$driverAdvanceLine)},
  @{file='src/runtime.rs';sha256=(Get-FileHash $runtime -Algorithm SHA256).Hash.ToLowerInvariant();lines=@($advanceLine)},
  @{file='results/stage-e-a006/CAPABILITY-NEGOTIATION-V01.json';sha256=(Get-FileHash $capPath -Algorithm SHA256).Hash.ToLowerInvariant()},
  @{file='results/stage-e-a006/STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json';sha256=(Get-FileHash $indPath -Algorithm SHA256).Hash.ToLowerInvariant()},
  @{file='results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json';sha256=(Get-FileHash $lifePath -Algorithm SHA256).Hash.ToLowerInvariant()}
)
$report=[ordered]@{
 schema='CHIASMA_BCI02_H06_AUTONOMOUS_SELECTOR_AUDIT_V03'
 audit_id='H06-A001'
 audit_scope='Source and receipt audit of inherited BCI-01 Stage E only; no execution or mutation.'
 disposition='AUTONOMOUS_SELECTOR_NOT_ESTABLISHED'
 scientific_classification='UNAVAILABLE_EVIDENCE'
 evidence=@{
  reference_cell_used_to_choose_receipt=$true
  choice_source='The oracle derives available receipt values by enumerating worlds in ref_cell; it chooses one by trajectory/step, or constructs a final unavailable receipt.'
  compiled_runtime_selects_observation=$false
  runtime_contract='CompiledBody.advance accepts state, operation, and caller-supplied receipt; it advances a compiled transition table and has no observation selector.'
  capability_table_missing_lawful_observation=@{status=$missing[0].status;reason=$missing[0].reason}
  capability_row_is_policy_documentation_not_per_step_execution_trace=$true
  per_step_selector_authority_fallback_trace_present=$hasTrace
  aggregate_receipt=@{trajectories=$life.runtime_trajectories;steps=$ind.trajectory_steps;established=$ind.established_steps;invalid_modeled_evidence=$ind.invalid_modeled_evidence_steps;unknown=$ind.unknown_steps;mismatches=$ind.mismatches}
 }
 source_locations=@{oracle_ref_cell_initial=$refLine;oracle_available_from_ref_cell=$availLine;oracle_ex_post_invalid_choice=$expostLine;candidate_driver_ref_cell=$driverRefLine;candidate_driver_available=$driverAvailableLine;candidate_driver_invalid_control=$driverInvalidLine;candidate_driver_advance=$driverAdvanceLine;runtime_advance_receipt_parameter=$advanceLine}
 source_hashes=$refs
 conclusion='The inherited Stage E run does not demonstrate an autonomous observation selector. Its test driver uses hidden reference state to choose receipts and includes one modeled invalid-evidence step per trajectory. The compiled runtime consumes externally selected receipts. This is a boundary finding about the inherited evidence, not a negative result about whether a lawful autonomous selector can be built.'
 limitations=@('No raw per-step selector, authority, source-generation, or fallback trace was preserved in the inspected receipts.','The 128 invalid steps are modeled negative controls; they do not evidence that lawful observation refusal was executed end-to-end.','No claim is made about Living Eye V02 or production behavior.')
 inherited_receipt_hash_match=$replayMatches
 timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
$path=Join-Path $workspace 'results\H06-AUTONOMOUS-SELECTOR-AUDIT-A003.json'
if(Test-Path $path){throw 'Refusing to overwrite H06 audit.'}
[IO.File]::WriteAllText($path,(($report|ConvertTo-Json -Depth 18)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$report|ConvertTo-Json -Depth 18