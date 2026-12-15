using namespace System.Numerics
using namespace System.Globalization
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

function R([object]$value) {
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
function A($x,$y){return (R ([BigInteger]::Add([BigInteger]::Multiply($x.n,$y.d),[BigInteger]::Multiply($y.n,$x.d)).ToString()+ '/' + [BigInteger]::Multiply($x.d,$y.d).ToString()))}
function M($x,$y){return (R ([BigInteger]::Multiply($x.n,$y.n).ToString()+ '/' + [BigInteger]::Multiply($x.d,$y.d).ToString()))}
function E($x,$y){return ([BigInteger]::Multiply($x.n,$y.d).CompareTo([BigInteger]::Multiply($y.n,$x.d)) -eq 0)}
function LE($x,$y){return ([BigInteger]::Multiply($x.n,$y.d).CompareTo([BigInteger]::Multiply($y.n,$x.d)) -le 0)}
function Dot2($x0,$x1,$y0,$y1){return (A (M $x0 $y0) (M $x1 $y1))}
function Verify([object[]]$rows,[object[]]$v,[object]$packet) {
  try {
    $lam=@($packet.multipliers); if($lam.Count -ne $rows.Count){return $false}
    $lx=R '0';$ly=R '0';$rhs=R '0'
    for($i=0;$i -lt $rows.Count;$i++){
      $l=R $lam[$i];if($l.n.Sign -lt 0){return $false}
      $lx=A $lx (M (R $rows[$i][0]) $l)
      $ly=A $ly (M (R $rows[$i][1]) $l)
      $rhs=A $rhs (M (R $rows[$i][2]) $l)
    }
    if([string]$packet.status -eq 'EMPTY'){return ((E $lx (R '0')) -and (E $ly (R '0')) -and $rhs.n.Sign -lt 0)}
    if($null -eq $packet.point -or $null -eq $packet.upper -or @($packet.point).Count -ne 2){return $false}
    $x=R $packet.point[0];$y=R $packet.point[1];$upper=R $packet.upper
    foreach($row in $rows){if(-not(LE (Dot2 (R $row[0]) (R $row[1]) $x $y) (R $row[2]))){return $false}}
    return ((E (Dot2 (R $v[0]) (R $v[1]) $x $y) $upper) -and
      (E $lx (R $v[0])) -and (E $ly (R $v[1])) -and (E $rhs $upper))
  } catch {return $false}
}

$root='C:\code land\clean-rust\experiments\abyss-chiasma-bci-01-first-incarnation-v01'
$pop=Get-Content -Raw (Join-Path $root 'data\FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json')|ConvertFrom-Json
$atlas=Get-Content -Raw (Join-Path $root 'results\stage-cd-a003\GEOMETRIC-NATIVE-ATLAS-V01.json')|ConvertFrom-Json
$model=$pop.models[0];$native=$atlas.model_results[0];$m=$model.matrix;$d=$model.offset;$r=$model.post_receipt;$u=$model.direction
$pull=@(($r[0]*$m[0][0]+$r[1]*$m[1][0]),($r[0]*$m[0][1]+$r[1]*$m[1][1]),($r[2]-$r[0]*$d[0]-$r[1]*$d[1]))
$v=@(($u[0]*$m[0][0]+$u[1]*$m[1][0]),($u[0]*$m[0][1]+$u[1]*$m[1][1]))
$list=[Collections.Generic.List[object]]::new();foreach($row in $model.components[0].constraints){$list.Add($row)};$list.Add($pull);$rows=$list.ToArray();$packet=$native.components[0].certificate;$lam=@($packet.multipliers)
Write-Output "rows=$($rows.Count) lambda=$($lam.Count) status=$($packet.status) pull=$($pull -join ',') v=$($v -join ',')"
Write-Output "r1=$((R '1'|ConvertTo-Json -Compress)) r0=$((R '0'|ConvertTo-Json -Compress)) add=$((A (R '0') (M (R '1') (R '1'))|ConvertTo-Json -Compress))"
$lx=R '0';$ly=R '0';$rhs=R '0'
for($i=0;$i -lt $rows.Count;$i++){$l=R $lam[$i];$x=R $rows[$i][0];$y=R $rows[$i][1];$z=R $rows[$i][2];$lx=A $lx (M $x $l);$ly=A $ly (M $y $l);$rhs=A $rhs (M $z $l);Write-Output "i=$i row=$($rows[$i] -join ',') l=$($lam[$i]) lx=$($lx.n)/$($lx.d) ly=$($ly.n)/$($ly.d) rhs=$($rhs.n)/$($rhs.d)"}
Write-Output "lxzero=$(E $lx (R '0')) lyzero=$(E $ly (R '0')) rhsneg=$($rhs.n.Sign -lt 0) verify=$(Verify $rows $v $packet)"