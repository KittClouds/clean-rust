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
    foreach($row in $rows){if(-not(LEqual-Rational (Dot-Rational2 (Get-Rational $row[0]) (Get-Rational $row[1]) $x $y) (Get-Rational $row[2]))){return $false}}
    return ((Equal-Rational (Dot-Rational2 (Get-Rational $v[0]) (Get-Rational $v[1]) $x $y) $upper) -and
      (Equal-Rational $lx (Get-Rational $v[0])) -and (Equal-Rational $ly (Get-Rational $v[1])) -and (Equal-Rational $rhs $upper))
  } catch {return $false}
}

$root='C:\code land\clean-rust\experiments\abyss-chiasma-bci-01-first-incarnation-v01';$pop=Get-Content -Raw (Join-Path $root 'data\FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json')|ConvertFrom-Json;$atlas=Get-Content -Raw (Join-Path $root 'results\stage-cd-a003\GEOMETRIC-NATIVE-ATLAS-V01.json')|ConvertFrom-Json
$by=@{};$first=$null
for($mi=0;$mi -lt $pop.models.Count;$mi++){$model=$pop.models[$mi];$native=$atlas.model_results[$mi];$m=$model.matrix;$d=$model.offset;$rec=$model.post_receipt;$u=$model.direction;$pull=@(($rec[0]*$m[0][0]+$rec[1]*$m[1][0]),($rec[0]*$m[0][1]+$rec[1]*$m[1][1]),($rec[2]-$rec[0]*$d[0]-$rec[1]*$d[1]));$v=@(($u[0]*$m[0][0]+$u[1]*$m[1][0]),($u[0]*$m[0][1]+$u[1]*$m[1][1]));for($ci=0;$ci -lt $model.components.Count;$ci++){$list=[Collections.Generic.List[object]]::new();foreach($row in $model.components[$ci].constraints){$list.Add($row)};$list.Add($pull);$rows=$list.ToArray();$packet=$native.components[$ci].certificate;$s=[string]$packet.status;if(-not $by.ContainsKey($s)){$by[$s]=[pscustomobject]@{checked=0;failed=0}};$by[$s].checked++;$ok=Verify-Geom $rows $v $packet;if(-not $ok){$by[$s].failed++;if($null -eq $first){$first=[pscustomobject]@{model=$mi;component=$ci;status=$s;direction=$v;pullback=$pull;constraints=$rows;packet=$packet}}}}}
'FIRST';$first|ConvertTo-Json -Depth 12;'BY_STATUS';$by|ConvertTo-Json -Depth 5