param(
    [Parameter(Mandatory=$true)][ValidateSet('seed','open-only','measure','refresh','refresh-cycles','gateway-cold')][string]$Mode,
    [Parameter(Mandatory=$true)][string]$ProfilerExe,
    [Parameter(Mandatory=$true)][string]$StoreDir,
    [Parameter(Mandatory=$true)][string]$SqlitePath,
    [Parameter(Mandatory=$true)][string]$RepoRoot,
    [Parameter(Mandatory=$true)][string]$ModelRoot,
    [Parameter(Mandatory=$true)][string]$LiveStoreDir,
    [Parameter(Mandatory=$true)][string]$QuerySet,
    [Parameter(Mandatory=$true)][string]$OutputJson,
    [Parameter(Mandatory=$true)][string]$RunDir,
    [int]$IdleSeconds = 60
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
$marker = Join-Path $RunDir 'phase.txt'
$samplesPath = Join-Path $RunDir 'process-memory.csv'
$mappedPath = Join-Path $RunDir 'mapped-residency.jsonl'
$stdoutPath = Join-Path $RunDir 'profile.stdout.log'
$stderrPath = Join-Path $RunDir 'profile.stderr.log'
Remove-Item -LiteralPath $marker,$samplesPath,$mappedPath,$stdoutPath,$stderrPath -ErrorAction SilentlyContinue

if (-not ('Stage0MapProbe' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class Stage0MapProbe {
    [StructLayout(LayoutKind.Sequential)] private struct MBI64 {
        public ulong BaseAddress, AllocationBase;
        public uint AllocationProtect;
        public ushort PartitionId;
        public ulong RegionSize;
        public uint State, Protect, Type;
    }
    [StructLayout(LayoutKind.Sequential)] private struct WsExInfo {
        public IntPtr VirtualAddress, Attributes;
    }
    private sealed class Acc {
        public string File;
        public string RegionType;
        public long MappedBytes, ResidentBytes, Regions, Pages, FailedPages;
    }
    [DllImport("kernel32.dll", SetLastError=true)] private static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError=true)] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", SetLastError=true)] private static extern UIntPtr VirtualQueryEx(IntPtr process, IntPtr address, out MBI64 info, UIntPtr length);
    [DllImport("psapi.dll", CharSet=CharSet.Unicode, SetLastError=true)] private static extern uint GetMappedFileNameW(IntPtr process, IntPtr address, StringBuilder name, uint size);
    [DllImport("psapi.dll", SetLastError=true)] private static extern bool QueryWorkingSetEx(IntPtr process, [In, Out] WsExInfo[] info, int length);

    public static Dictionary<string, object>[] Snapshot(int pid) {
        const uint MEM_COMMIT=0x1000, MEM_PRIVATE=0x20000, MEM_MAPPED=0x40000;
        const ulong MAX_USER_ADDRESS=0x00007FFFFFFEFFFFUL;
        const int BATCH=8192;
        int pageSize=Environment.SystemPageSize;
        IntPtr process=OpenProcess(0x0400|0x0010, false, pid);
        if (process==IntPtr.Zero) throw new InvalidOperationException("OpenProcess failed: "+Marshal.GetLastWin32Error());
        Dictionary<string,Acc> totals=new Dictionary<string,Acc>(StringComparer.OrdinalIgnoreCase);
        try {
            int mbiSize=Marshal.SizeOf(typeof(MBI64));
            ulong address=0;
            while(address<MAX_USER_ADDRESS) {
                MBI64 mbi;
                UIntPtr returned=VirtualQueryEx(process,new IntPtr(unchecked((long)address)),out mbi,new UIntPtr((uint)mbiSize));
                if(returned==UIntPtr.Zero) break;
                ulong next=mbi.BaseAddress+mbi.RegionSize;
                if(next<=address) break;
                if(mbi.State==MEM_COMMIT && (mbi.Type==MEM_MAPPED || mbi.Type==MEM_PRIVATE) && mbi.RegionSize>0) {
                    StringBuilder name=new StringBuilder(32768);
                    uint chars=GetMappedFileNameW(process,new IntPtr(unchecked((long)mbi.BaseAddress)),name,(uint)name.Capacity);
                    if(chars>0) {
                        string file=Path.GetFileName(name.ToString());
                        if(String.IsNullOrEmpty(file)) file="mapped-file";
                        string regionType=mbi.Type==MEM_MAPPED?"MEM_MAPPED":"MEM_PRIVATE";
                        string key=regionType+"|"+file;
                        Acc acc;
                        if(!totals.TryGetValue(key,out acc)){acc=new Acc();acc.File=file;acc.RegionType=regionType;totals.Add(key,acc);}
                        acc.MappedBytes+=checked((long)mbi.RegionSize); acc.Regions++;
                        ulong cursor=mbi.BaseAddress,end=mbi.BaseAddress+mbi.RegionSize;
                        while(cursor<end) {
                            int count=0; WsExInfo[] batch=new WsExInfo[BATCH]; ulong current=cursor;
                            while(count<BATCH && current<end){batch[count].VirtualAddress=new IntPtr(unchecked((long)current));count++;current+=(ulong)pageSize;}
                            int bytes=count*Marshal.SizeOf(typeof(WsExInfo));
                            if(QueryWorkingSetEx(process,batch,bytes)) {
                                for(int i=0;i<count;i++){acc.Pages++;if((batch[i].Attributes.ToInt64()&1L)!=0)acc.ResidentBytes+=pageSize;}
                            } else acc.FailedPages+=count;
                            cursor=current;
                        }
                    }
                }
                address=next;
            }
        } finally { CloseHandle(process); }
        List<Dictionary<string,object>> result=new List<Dictionary<string,object>>();
        foreach(Acc a in totals.Values) result.Add(new Dictionary<string,object>{{"file",a.File},{"region_type",a.RegionType},{"region_bytes",a.MappedBytes},{"resident_bytes",a.ResidentBytes},{"regions",a.Regions},{"queried_pages",a.Pages},{"failed_pages",a.FailedPages}});
        result.Sort((a,b)=>StringComparer.OrdinalIgnoreCase.Compare((string)a["file"],(string)b["file"]));
        return result.ToArray();
    }
}
'@
}

function Quote-Argument([string]$Value) { '"' + $Value.Replace('"','\"') + '"' }
$argValues = @('--mode',$Mode,'--marker',$marker,'--output',$OutputJson,'--store',$StoreDir,'--sqlite',$SqlitePath,'--repo-root',$RepoRoot,'--model-root',$ModelRoot,'--live-store',$LiveStoreDir,'--query-set',$QuerySet,'--idle-seconds',[string]$IdleSeconds)
$psi=[System.Diagnostics.ProcessStartInfo]::new()
$psi.FileName=(Resolve-Path -LiteralPath $ProfilerExe).Path
if($Mode -eq 'gateway-cold') {
    $serverArgs=@('--bind','127.0.0.1:4198','--data-dir',$StoreDir,'--public-origin','http://127.0.0.1:4198','--no-v3-bridge','--no-bootstrap-local','--no-default-phoenix-vault','--no-live-library','--no-live-hybrid-refresh')
    $psi.Arguments=(($serverArgs | ForEach-Object { Quote-Argument ([string]$_) }) -join ' ')
} else {
    $psi.Arguments=(($argValues | ForEach-Object { Quote-Argument ([string]$_) }) -join ' ')
}
$psi.WorkingDirectory=(Get-Location).Path
$psi.EnvironmentVariables['KAMMI_STAGE0_PHASE_MARKER']=$marker
$psi.UseShellExecute=$false; $psi.CreateNoWindow=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
$proc=[System.Diagnostics.Process]::Start($psi)
$stdoutTask=$proc.StandardOutput.ReadToEndAsync(); $stderrTask=$proc.StandardError.ReadToEndAsync()
$samples=[System.Collections.Generic.List[object]]::new()
$lastPhase=''; $lastMapAt=[DateTime]::MinValue; $sampleClock=[System.Diagnostics.Stopwatch]::StartNew(); $gatewayReady=$false; $gatewayHealth=$null; $intentionalStop=$false
while(-not $proc.HasExited) {
    if($Mode -eq 'gateway-cold') {
        if(-not $gatewayReady) { try {$gatewayHealth=Invoke-RestMethod -Uri 'http://127.0.0.1:4198/health' -TimeoutSec 2; $gatewayReady=$true} catch {} }
        $phaseName=if($gatewayReady){'gateway_cold_lexical_only_idle'}else{'gateway_startup'}
    } else {
        $phaseText=if(Test-Path -LiteralPath $marker){(Get-Content -LiteralPath $marker -Raw).Trim()}else{'starting'}
        $parts=$phaseText -split "`t",2; $phaseName=if($parts.Count -gt 1){$parts[1]}else{$phaseText}
    }
    try {
        $memory=Get-Process -Id $proc.Id -ErrorAction Stop
        $samples.Add([pscustomobject]@{elapsed_ms=$sampleClock.Elapsed.TotalMilliseconds;phase=$phaseName;private_bytes=[long]$memory.PrivateMemorySize64;working_set_bytes=[long]$memory.WorkingSet64;peak_private_bytes=[long]$memory.PeakPagedMemorySize64;peak_working_set_bytes=[long]$memory.PeakWorkingSet64})
        $now=[DateTime]::UtcNow
        if($phaseName -ne $lastPhase -or ($now-$lastMapAt).TotalSeconds -ge 15) {
            try {
                $row=[ordered]@{captured_utc=$now.ToString('o');elapsed_ms=$sampleClock.Elapsed.TotalMilliseconds;phase=$phaseName;mapped_files=[Stage0MapProbe]::Snapshot($proc.Id)}
                Add-Content -LiteralPath $mappedPath -Value (ConvertTo-Json -InputObject $row -Depth 8 -Compress)
            } catch {
                Add-Content -LiteralPath $mappedPath -Value (ConvertTo-Json -InputObject ([ordered]@{captured_utc=$now.ToString('o');phase=$phaseName;error=$_.Exception.Message}) -Compress)
            }
            $lastPhase=$phaseName; $lastMapAt=$now
        }
    } catch { }
    if($Mode -eq 'gateway-cold' -and $gatewayReady -and $sampleClock.Elapsed.TotalSeconds -ge $IdleSeconds) {
        $owned=Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $proc.Id) -ErrorAction SilentlyContinue
        $expectedImage=(Resolve-Path -LiteralPath $ProfilerExe).Path
        if($owned -and $owned.Name -eq [System.IO.Path]::GetFileName($expectedImage) -and $owned.CommandLine.Contains($expectedImage) -and $owned.CommandLine.Contains('127.0.0.1:4198') -and $owned.CommandLine.Contains($StoreDir) -and $owned.CommandLine.Contains('--no-live-hybrid-refresh')) {
            Stop-Process -Id $proc.Id -Force
            $intentionalStop=$true
            break
        }
        throw 'Cold gateway process identity check failed; it was left running for review.'
    }
    Start-Sleep -Milliseconds 100
}
$proc.WaitForExit(); $stdoutText=$stdoutTask.Result; $stderrText=$stderrTask.Result
Set-Content -LiteralPath $stdoutPath -Value $stdoutText -Encoding UTF8
Set-Content -LiteralPath $stderrPath -Value $stderrText -Encoding UTF8
if($samples.Count -gt 0){$samples | Export-Csv -LiteralPath $samplesPath -NoTypeInformation -Encoding UTF8}
$peakPrivate=($samples|Measure-Object -Property private_bytes -Maximum).Maximum
$peakWorking=($samples|Measure-Object -Property working_set_bytes -Maximum).Maximum
$report=if(Test-Path -LiteralPath $OutputJson){Get-Content -LiteralPath $OutputJson -Raw|ConvertFrom-Json}else{$null}
if($Mode -eq 'gateway-cold') {
    $coldReport=[ordered]@{schema='kammi-gateway-memory-stage0-cold-gateway/v1';started_with_hybrid=$false;library_enabled=if($gatewayHealth){$gatewayHealth.library_enabled}else{$null};library_indexed_files=if($gatewayHealth){$gatewayHealth.library_indexed_files}else{$null};library_indexed_bytes=if($gatewayHealth){$gatewayHealth.library_indexed_bytes}else{$null};gateway_health_status=if($gatewayHealth){$gatewayHealth.status}else{'unavailable'};terminated_by_profiler=$intentionalStop;queue_or_watchers_enabled=$false}
    Set-Content -LiteralPath $OutputJson -Value (ConvertTo-Json -InputObject $coldReport -Depth 8) -Encoding UTF8
    $report=[pscustomobject]$coldReport
}
[pscustomobject]@{mode=$Mode;pid=$proc.Id;exit_code=$proc.ExitCode;terminated_by_profiler=$intentionalStop;samples=$samples.Count;peak_private_bytes_sampled=$peakPrivate;peak_working_set_bytes_sampled=$peakWorking;report_path=$OutputJson;samples_path=$samplesPath;mapped_residency_path=$mappedPath;stderr_nonempty=(-not [string]::IsNullOrWhiteSpace($stderrText));report_schema=if($report){$report.schema}else{$null};current_generation=if($report){$report.current_loaded_generation_id}else{$null}}|Format-List
if($Mode -ne 'gateway-cold' -and $proc.ExitCode -ne 0){throw "Stage0 profiler exited with code $($proc.ExitCode); inspect $stderrPath"}
