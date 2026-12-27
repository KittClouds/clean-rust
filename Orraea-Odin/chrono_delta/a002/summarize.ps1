$ErrorActionPreference='Stop'
$t='C:/orraea-odin-target/chrono_delta/a002'
$windows=@()
$good=@()
foreach($log in Get-ChildItem "$t/race-*.log"){
 $file=[IO.Path]::ChangeExtension($log.FullName,'csv')
 $text=Get-Content -Raw $log.FullName
 $ok=$text -notmatch 'QUIET_HOST_BLOCKED' -and $text -match 'post_bp='
 $windows+=@{name=$log.BaseName;quiet=$ok;log=$text}
 if($ok){$good+=$file}
}
$files=$good
if(!$good.Count){$files=@("$t/race-0.csv")}
$rows=@()
foreach($file in $files){
 $data=Get-Content $file | ConvertFrom-Csv -Header id,i,a,b,c,d,e
 if($data.Count -ne 287){throw 'rows'}
 $rows+=$data
}
function Get-Series($group,$key){
 return @($rows|Where-Object id -eq "$group"|ForEach-Object {[int]$_.$key})
}
function Get-Stats($series,$base){
 $v=@($series|Sort-Object)
 $p=[int][math]::Floor($v.Count/2)
 $ratios=@(for($i=0;$i -lt $series.Count;$i++){$base[$i]/$series[$i]})
 return [ordered]@{p50_ns=$v[$p];p95_ns=$v[[math]::Ceiling($v.Count*0.95)-1];paired_speedup=[math]::Round(($ratios|Sort-Object)[$p],3)}
}
$results=[ordered]@{}
$keys='a','b','c','d','e'
for($i=0;$i -lt 5;$i++){
 $n=@(32,128,317,512,1024)[$i]
 $scan=[ordered]@{}
 for($k=0;$k -lt 5;$k++){
  $s=Get-Series $i $keys[$k]
  $base=Get-Series $i $(if($k -lt 2){'a'}else{'c'})
  $scan[@('original_seq','optimized_seq','original_parallel','optimized_parallel','reused_parallel')[$k]]=Get-Stats $s $base
 }
 $results["scan_$n"]=$scan
 $b=Get-Series 5 $keys[$i]
 $o=Get-Series 6 $keys[$i]
 $results[@('trap','lift','rank4','matrix','cryo')[$i]]=@{original=Get-Stats $b $b;optimized=Get-Stats $o $b}
}
[ordered]@{qualification='HOLD';quiet_windows=$good.Count;scope=$(if($good.Count){'quiet'}else{'QUIET_HOST_BLOCKED_DIAGNOSTIC_ONLY'});samples=41*$files.Count;inputs=$files;results=$results;windows=$windows}|ConvertTo-Json -Depth 8|Set-Content "$t/PAIRED-A002.json"
