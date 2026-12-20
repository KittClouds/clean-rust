from pathlib import Path
p=Path(r"C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01\phase-h-a003-a002\scripts\Run-A002-Guarded.ps1")
t=p.read_text(encoding="utf-8")
t=t.replace("[int]$MaxProcesses=1","[int]$MaxProcesses=1,[switch]$TimingBlock")
start=t.index("try{$samples=@(Get-Counter")
end=t.index("$env:CARGO_BUILD_JOBS='1'",start)
block="""if($TimingBlock){
 try{$samples=@(Get-Counter '\\Processor(_Total)\\% Processor Time' -SampleInterval 1 -MaxSamples 3|ForEach-Object{[math]::Round($_.CounterSamples[0].CookedValue,2)})}catch{$samples=@()}
 if($samples.Count -ne 3){$guard='QUIET_HOST_METROLOGY_UNAVAILABLE';throw 'Quiet-host telemetry unavailable'}
 $samplePass=(($samples|Measure-Object -Maximum).Maximum -le 15)
 if(-not $samplePass){$guard='HOST_BACKGROUND_CPU_PREFLIGHT';throw 'Quiet-host preflight exceeded 15 percent'}
}else{$samples=@();$samplePass=$null}
"""
t=t[:start]+block+t[end:]
t=t.replace("$env:CARGO_BUILD_JOBS='1'","$env:CARGO_BUILD_JOBS='1'\nif($TimingBlock){$env:F01R_A002_TIMING_BLOCK='1'}else{$env:F01R_A002_TIMING_BLOCK='0'}")
old="""if($exit -eq 0 -and -not $guard -and $res.HostCpuSamples -ge 1 -and $res.MaxBackgroundCpuPercent -le 15){$status='SUCCEEDED'}elseif($res.HostCpuSamples -lt 1){$guard='QUIET_HOST_DURING_RUN_UNVERIFIED';$status='ABORTED_QUIET_HOST'}elseif($res.MaxBackgroundCpuPercent -gt 15){$guard='HOST_BACKGROUND_CPU';$status='ABORTED_QUIET_HOST'}else{$status='FAILED'}"""
new="""if($exit -eq 0 -and -not $guard -and (-not $TimingBlock -or ($res.HostCpuSamples -ge 1 -and $res.MaxBackgroundCpuPercent -le 15))){$status='SUCCEEDED'}elseif($TimingBlock -and $res.HostCpuSamples -lt 1){$guard='QUIET_HOST_DURING_RUN_UNVERIFIED';$status='ABORTED_QUIET_HOST'}elseif($TimingBlock -and $res.MaxBackgroundCpuPercent -gt 15){$guard='HOST_BACKGROUND_CPU';$status='ABORTED_QUIET_HOST'}else{$status='FAILED'}"""
if old not in t: raise SystemExit("success condition not found")
t=t.replace(old,new)
t=t.replace("quiet_host_samples=$samples;quiet_host_preflight_pass=$samplePass","quiet_host_samples=$samples;quiet_host_preflight_pass=$samplePass;timing_block=[bool]$TimingBlock")
out=p.with_name("Run-A002-Guarded-V02.ps1")
out.write_text(t,encoding="utf-8")
print(out)