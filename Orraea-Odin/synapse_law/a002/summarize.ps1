param([string]$Attempt='r2')
$ErrorActionPreference='Stop'
$t="C:\orraea-odin-target\synapse_law\a002\$Attempt"
function Get-MedianValue($values) {
 $v=@($values|Sort-Object)
 if($v.Count -eq 0){throw 'missing observations'}
 $mid=$v.Count -shr 1
 if($v.Count%2){return $v[$mid]}
 return ($v[$mid-1]+$v[$mid])/2
}
$windows=@()
$data=@()
foreach($file in Get-ChildItem "$t/paired-*.txt"){
 $lines=@(Get-Content $file)
 $h=$lines[0].Split(' ')
 $windows+=@{file=$file.Name;status=$h[0];cpu_basis_points=@($h[1..([math]::Min(2,$h.Count-1))]|ForEach-Object {[int]$_})}
 if($h[0] -eq 'QUIET_HOST_BLOCKED'){continue}
 if($h[0] -ne 'PASS' -or $lines.Count -ne 13 -or [int]$h[1] -gt 1500 -or [int]$h[2] -gt 1500){throw $file}
 for($i=1;$i -lt 13;$i+=2){
  $orig=$lines[$i].Split(' ')
  $opt=$lines[$i+1].Split(' ')
  if($orig[0] -ne $opt[0] -or $orig[1] -ne '0' -or $opt[1] -ne '1'){throw 'arm mismatch'}
  $data+=[pscustomobject]@{file=$file.Name;kernel=$orig[0];old50=[int]$orig[-2];new50=[int]$opt[-2];old95=[int]$orig[-1];new95=[int]$opt[-1];ratio=[int]$orig[-2]/[int]$opt[-2]}
 }
}
$results=foreach($group in $data|Group-Object kernel){
 $g=$group.Group
 [pscustomobject]@{kernel=$group.Name;windows=$g.Count;old50=Get-MedianValue $g.old50;new50=Get-MedianValue $g.new50;old95=Get-MedianValue $g.old95;new95=Get-MedianValue $g.new95;paired_speedup=[math]::Round((Get-MedianValue $g.ratio),3);wins=@($g|Where-Object ratio -gt 1).Count}
}
$results|Format-Table
@{windows=$windows;observations=$data;results=$results}|ConvertTo-Json -Depth 6|Set-Content "$t/paired-summary.json"
$receipt=Get-Content "$t/SYNAPSE-LAW-A002-RECEIPT.json" -Raw|ConvertFrom-Json
$standalone=foreach($r in $receipt.timing){
 if(!$r.valid){continue}
 $old=Get-Content "$t/timing-$($r.round)-old.log"|Where-Object {$_ -match 'p50_ns'}
 $new=Get-Content "$t/timing-$($r.round)-new.log"|Where-Object {$_ -match 'p50_ns'}
 for($i=0;$i -lt 6;$i++){
  $a=$old[$i] -split ' +|='
  $b=$new[$i] -split ' +|='
  if($a[0] -ne $b[0]){throw 'kernel'}
  [pscustomobject]@{round=$r.round;kernel=$a[0];old50=[int]$a[2];new50=[int]$b[2];old95=[int]$a[4];new95=[int]$b[4]}
 }
}
if($standalone){
 $standalone|Format-Table
 $standalone|ConvertTo-Json -AsArray|Set-Content "$t/direct-summary.json"
}
