using namespace System.Numerics
using namespace System.Globalization
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

function Get-Rational([object]$value) {
  $s=[Convert]::ToString($value,[CultureInfo]::InvariantCulture); $p=$s.Split('/')
  if($p.Count -eq 1){$n=[BigInteger]::Parse($p[0],[CultureInfo]::InvariantCulture);$d=[BigInteger]::One}
  elseif($p.Count -eq 2){$n=[BigInteger]::Parse($p[0],[CultureInfo]::InvariantCulture);$d=[BigInteger]::Parse($p[1],[CultureInfo]::InvariantCulture)}
  else{throw "invalid rational $s"}
  if($d.IsZero){throw 'zero denominator'}
  if($d.Sign -lt 0){$n=[BigInteger]::Negate($n);$d=[BigInteger]::Negate($d)}
  $g=[BigInteger]::GreatestCommonDivisor([BigInteger]::Abs($n),$d)
  if($g.CompareTo([BigInteger]::One) -gt 0){$n=[BigInteger]::Divide($n,$g);$d=[BigInteger]::Divide($d,$g)}
  return [pscustomobject]@{n=$n;d=$d}
}
function Sum-Rational($x,$y){return (Get-Rational ([BigInteger]::Add([BigInteger]::Multiply($x.n,$y.d),[BigInteger]::Multiply($y.n,$x.d)).ToString()+ '/' + [BigInteger]::Multiply($x.d,$y.d).ToString()))}
function Product-Rational($x,$y){return (Get-Rational ([BigInteger]::Multiply($x.n,$y.n).ToString()+ '/' + [BigInteger]::Multiply($x.d,$y.d).ToString()))}
function Equal-Rational($x,$y){return ([BigInteger]::Multiply($x.n,$y.d).CompareTo([BigInteger]::Multiply($y.n,$x.d)) -eq 0)}
function LessEqual-Rational($x,$y){return ([BigInteger]::Multiply($x.n,$y.d).CompareTo([BigInteger]::Multiply($y.n,$x.d)) -le 0)}
function Dot-Rational2($x0,$x1,$y0,$y1){return (Sum-Rational (Product-Rational $x0 $y0) (Product-Rational $x1 $y1))}
function Verify-Geom([object[]]$rows,[object[]]$v,[object]$packet) {
  try {
    $lam=@($packet.multipliers); if($lam.Count -ne $rows.Count){return $false}
    $lx=Get-Rational '0';$ly=Get-Rational '0';$rhs=Get-Rational '0'
    for($i=0;$i -lt $rows.Count;$i++){
      $l=Get-Rational $lam[$i];if($l.n.Sign -lt 0){return $false}
      $lx=Sum-Rational $lx (Product-Rational (Get-Rational $rows[$i][0]) $l)
      $ly=Sum-Rational $ly (Product-Rational (Get-Rational $rows[$i][1]) $l)
      $rhs=Sum-Rational $rhs (Product-Rational (Get-Rational $rows[$i][2]) $l)
    }
    if([string]$packet.status -eq 'EMPTY'){return ((Equal-Rational $lx (Get-Rational '0')) -and (Equal-Rational $ly (Get-Rational '0')) -and $rhs.n.Sign -lt 0)}
    if($null -eq $packet.point -or $null -eq $packet.upper -or @($packet.point).Count -ne 2){return $false}
    $x=Get-Rational $packet.point[0];$y=Get-Rational $packet.point[1];$upper=Get-Rational $packet.upper
    foreach($row in $rows){if(-not(LessEqual-Rational (Dot-Rational2 (Get-Rational $row[0]) (Get-Rational $row[1]) $x $y) (Get-Rational $row[2]))){return $false}}
    return ((Equal-Rational (Dot-Rational2 (Get-Rational $v[0]) (Get-Rational $v[1]) $x $y) $upper) -and
      (Equal-Rational $lx (Get-Rational $v[0])) -and (Equal-Rational $ly (Get-Rational $v[1])) -and (Equal-Rational $rhs $upper))
  } catch {return $false}
}

$root='C:\code land\clean-rust\experiments\abyss-chiasma-bci-01-first-incarnation-v01'
$popPath=Join-Path $root 'data\FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json'
$atlasPath=Join-Path $root 'results\stage-cd-a003\GEOMETRIC-NATIVE-ATLAS-V01.json'
$oraclePath=Join-Path $root 'scripts\stage_cd_independent_oracle.py'
$pop=Get-Content -Raw $popPath|ConvertFrom-Json;$atlas=Get-Content -Raw $atlasPath|ConvertFrom-Json
if($pop.models.Count -ne 192 -or $atlas.model_results.Count -ne 192){throw 'model-count mismatch'}
$cases=[Collections.Generic.List[object]]::new();$checked=0;$invalidOriginal=0;$reject=0;$accept=0;$components=0
for($mi=0;$mi -lt $pop.models.Count;$mi++){
  $model=$pop.models[$mi];$native=$atlas.model_results[$mi];$m=$model.matrix;$d=$model.offset;$r=$model.post_receipt;$u=$model.direction
  $pull=@(($r[0]*$m[0][0]+$r[1]*$m[1][0]),($r[0]*$m[0][1]+$r[1]*$m[1][1]),($r[2]-$r[0]*$d[0]-$r[1]*$d[1]))
  $v=@(($u[0]*$m[0][0]+$u[1]*$m[1][0]),($u[0]*$m[0][1]+$u[1]*$m[1][1]))
  if(@($model.components).Count -ne @($native.components).Count){throw "component mismatch model $mi"}
  for($ci=0;$ci -lt $model.components.Count;$ci++){
    $components++;$list=[Collections.Generic.List[object]]::new()
    foreach($row in $model.components[$ci].constraints){$list.Add($row)};$list.Add($pull);$rows=$list.ToArray()
    $packet=$native.components[$ci].certificate;$checked++
    if(-not(Verify-Geom $rows $v $packet)){$invalidOriginal++}
    $point=$null;$upper=$null
    if($packet.PSObject.Properties['point']){$point=$packet.point}
    if($packet.PSObject.Properties['upper']){$upper=$packet.upper}
    $originalJson=ConvertTo-Json -InputObject $packet -Depth 12 -Compress
    $originalHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($originalJson))).ToLowerInvariant()
    $negative=[ordered]@{multipliers=@($packet.multipliers);status=$packet.status;point=$point;upper=$upper}
    if($negative.multipliers.Count -eq 0){$negative.multipliers=@('-1')}else{$negative.multipliers[0]='-1'}
    $wrong=[ordered]@{multipliers=@($packet.multipliers);status=$packet.status;point=$point;upper=$upper}
    if([string]$packet.status -eq 'SUPPORT'){$wrong.upper='999999';$wrongKind='INCORRECT_UPPER';$wrongReason='upper changed to 999999'}
    else{$wrong.status='SUPPORT';$wrongKind='EMPTY_TO_SUPPORT_MISSING_POINT';$wrongReason='status changed EMPTY to SUPPORT'}
    $tests=@(
      [pscustomobject]@{kind='NEGATIVE_MULTIPLIER';reason='first multiplier changed to -1';body=$negative},
      [pscustomobject]@{kind=$wrongKind;reason=$wrongReason;body=$wrong}
    )
    foreach($test in $tests){
      $ok=Verify-Geom $rows $v $test.body;if($ok){$accept++}else{$reject++}
      $json=ConvertTo-Json -InputObject $test.body -Depth 12 -Compress
      $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($json))).ToLowerInvariant()
      $cases.Add([ordered]@{model_index=$mi;component_index=$ci;certificate_sha256=$originalHash;corruption_case=$test.kind;mutation=$test.reason;mutated_packet=$test.body;mutated_packet_sha256=$hash;accepted=$ok;rejected=(-not $ok)})
    }
  }
}
$status=if($components -eq 380 -and $checked -eq 380 -and $invalidOriginal -eq 0 -and $cases.Count -eq 760 -and $reject -eq 760 -and $accept -eq 0){'PASS_DERIVED_CASE_LEVEL_AUDIT'}else{'MISMATCH_RECORDED'}
$report=[ordered]@{
 schema='CHIASMA_BCI02_H05_RAW_REJECTION_AUDIT_V03';evidence_class='DERIVED_AUDIT_REPLAY_NOT_HISTORICAL_LEDGER';status=$status
 verifier='Independent PowerShell exact-rational checker using System.Numerics.BigInteger; checks certificate inequalities and equalities.'
 provenance=@{predecessor_workspace=$root;population_sha256=(Get-FileHash $popPath -Algorithm SHA256).Hash.ToLowerInvariant();native_atlas_sha256=(Get-FileHash $atlasPath -Algorithm SHA256).Hash.ToLowerInvariant();historical_oracle_sha256=(Get-FileHash $oraclePath -Algorithm SHA256).Hash.ToLowerInvariant();historical_oracle_source='stage_cd_independent_oracle.py:verify_geom_certificate/geometric_oracle';native_reported_aggregate=$atlas.corruption_rejections}
 counts=@{models=$pop.models.Count;components=$components;original_certificates_checked=$checked;original_certificates_rejected=$invalidOriginal;raw_mutation_cases=$cases.Count;raw_rejections=$reject;raw_acceptances=$accept;native_reported_aggregate=$atlas.corruption_rejections}
 limitations=@('Derived per-case audit, not recovery of contemporaneous historical raw rows.','Audited only the two frozen mutation families.','Does not establish general malformed-proof coverage, build-time executable identity, or scientific qualification.')
 cases=@($cases);timestamp_utc=[DateTime]::UtcNow.ToString('o')
}
$workspace='C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$path=Join-Path $workspace 'results\H05-RAW-REJECTION-LEDGER-A003.json'
if(Test-Path $path){throw 'refusing to overwrite ledger'}
[IO.File]::WriteAllText($path,(($report|ConvertTo-Json -Depth 24)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$report|Select-Object schema,evidence_class,status,provenance,counts,limitations,timestamp_utc|ConvertTo-Json -Depth 12