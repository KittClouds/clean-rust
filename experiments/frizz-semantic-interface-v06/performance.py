"""Opened data only: cold inference, warm service, peak RSS, correct-decision cost."""
import subprocess,time,statistics
from common import *
from ancestor import call
def monitor(command):
    metrics=call('schema','historical','frizz02_metrics06','winmetrics.py');start=time.perf_counter();peak=0
    p=subprocess.Popen(list(map(str,command)),stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,creationflags=subprocess.CREATE_NO_WINDOW)
    while p.poll() is None:
        peak=max(peak,sum(metrics.rss(pid) for pid in metrics.process_tree(p.pid)));time.sleep(.05)
    out,err=p.communicate()
    if p.returncode:raise RuntimeError(err+out)
    return dict(seconds=time.perf_counter()-start,sampled_tree_peak_rss_bytes=peak,stdout=out,stderr=err,returncode=p.returncode)
def run(dest):
    root=PACKAGE/dest;root.mkdir(parents=True)
    ins=list(lines(V05/'independent-corpus/inputs.jsonl'))
    wanted=[i for i in ins if i['case_id'] in {'planning-v5-valid-'+str(n).zfill(2) for n in range(24)}|{'policy_tools-v5-valid-'+str(n).zfill(2) for n in range(24)}]
    assert len(wanted)==48
    jsonl(root/'inputs.jsonl',wanted)
    r=monitor([PYTHON,'-B','-u',SOURCE/'evaluate.py','infer',root/'inputs.jsonl',dest+'/cold-batch'])
    write(root/'COLD-BATCH.json',r);inf=read(root/'cold-batch/INFERENCE.json')
    metrics=call('schema','historical','frizz02_metrics06b','winmetrics.py');start=time.perf_counter()
    p=subprocess.Popen([str(PYTHON),'-B','-u',str(SOURCE/'wrapper.py'),'stream','-',str(root/'stream'),'--compact'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,creationflags=subprocess.CREATE_NO_WINDOW)
    latency=[];results=[];peak=0
    for inp in wanted[:12]:
        t=time.perf_counter();p.stdin.write(json.dumps(inp['envelope'])+'\n');p.stdin.flush();result=loads(p.stdout.readline());results.append(result)
        latency.append(time.perf_counter()-t);peak=max(peak,sum(metrics.rss(pid) for pid in metrics.process_tree(p.pid)))
    p.stdin.close();p.wait(timeout=60);stderr=p.stderr.read();assert p.returncode==0,stderr
    ds=list(lines(root/'cold-batch/RESULTS.jsonl'))[:12]
    projected=[dict(interpretation_status=d['compiler']['interpretation_status'],execution_status=d['compiler']['execution_status'],decision=d['decision_result']['decision'] if d['decision_result'] else None,
        unresolved_slots=d['world_clarification']['unresolved_slots'] if d['world_clarification'] else [],authority=d['authority']) for d in ds]
    assert results==projected
    jsonl(root/'STREAM.jsonl',results)
    write(root/'PERFORMANCE.json',dict(opened_data_only=True,cases=48,cold_batch_wall_seconds=r['seconds'],inference_seconds=inf['seconds'],
        model=inf['model'],CPU_tree_peak_rss_bytes=r['sampled_tree_peak_rss_bytes'],GPU_used=False,
        stream=dict(requests=12,first_ms=latency[0]*1000,warm_median_ms=statistics.median(latency[1:])*1000,warm_p95_ms=max(latency[1:])*1000,
            seconds=time.perf_counter()-start,sampled_tree_peak_rss_bytes=peak,byte_projection_parity=True,stderr=stderr),
        interpretation='Cost per correct admitted decision is reconciled with the scoring receipt, not rejection throughput.'))
    print(read(root/'PERFORMANCE.json'),flush=True)
if __name__=='__main__':run(sys.argv[1])
