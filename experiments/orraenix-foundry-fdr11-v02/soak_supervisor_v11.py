#!/usr/bin/env python
"""Supervise an isolated 24-hour Foundry R11 R2 soak. Never touches live Workbench."""
import argparse, datetime as dt, hashlib, importlib.util, json, os, pathlib, subprocess, sys, time, traceback

ROOT = pathlib.Path(r"C:\\code land\\clean-rust\\experiments\\orraenix-foundry-fdr11-v02")
HOST = pathlib.Path(r"C:\\foundry-fdr11-v02-target\\release\\foundry-host-v11.exe")
WRAPPER = ROOT / "workbench-rc" / "workbench_fdr11_rc.py"
EXPECTED = {
 "host": "84d6cc139ad0c9819e85a02afa2498e51302c070e4da6c8e2201895e400632ae",
 "desktop": "1d56ae83d0a4e26085207490d52d3e35f3020d5e86969089e8897bb441c08758",
}

def sha(path):
 h=hashlib.sha256()
 with path.open("rb") as f:
  for b in iter(lambda:f.read(1024*1024),b""): h.update(b)
 return h.hexdigest()

def write(path, obj):
 tmp=path.with_suffix(path.suffix+".tmp")
 tmp.write_text(json.dumps(obj,indent=2)+"\n",encoding="utf-8")
 os.replace(tmp,path)

def main():
 ap=argparse.ArgumentParser()
 ap.add_argument("--state-dir",default=r"C:\\foundry-fdr11-v02-soak-20261214")
 ap.add_argument("--hours",type=float,default=24)
 ap.add_argument("--interval-seconds",type=int,default=60)
 a=ap.parse_args()
 state=pathlib.Path(a.state_dir); state.mkdir(parents=True,exist_ok=True)
 out=state/"soak"; out.mkdir(exist_ok=True)
 if sha(HOST)!=EXPECTED["host"]: raise SystemExit("Frozen host hash mismatch")
 desktop=pathlib.Path(r"C:\\foundry-fdr11-v02-desktop-target\\release\\phoenix-library-shell.exe")
 if sha(desktop)!=EXPECTED["desktop"]: raise SystemExit("Frozen desktop hash mismatch")
 ep=state/"foundry-endpoint.json"
 if ep.exists(): raise SystemExit("Endpoint already exists. Inspect state directory before reusing.")
 cmd=[str(HOST),"--serve",str(ep),"--state-dir",str(state),"--experiments-root","none","--watch","--use-live-jina"]
 # default four admitted roots are frozen into this host build.
 proc=subprocess.Popen(cmd,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=(out/"host.stderr.log").open("ab"),creationflags=subprocess.CREATE_NO_WINDOW)
 try:
  deadline=time.time()+900
  while not ep.exists() and proc.poll() is None and time.time()<deadline: time.sleep(1)
  if not ep.exists(): raise RuntimeError("host failed to publish endpoint within 15 minutes")
  info=json.loads(ep.read_text(encoding="utf-8"))
  if int(info.get("pid",-1))!=proc.pid: raise RuntimeError("endpoint PID does not match launched host")
  if info.get("semantic_dimension")!=768 or info.get("semantic_backend")!="live_jina_768_gpu": raise RuntimeError("live 768-dim Jina not active")
  spec=importlib.util.spec_from_file_location("fdr11_workbench_rc",WRAPPER); mod=importlib.util.module_from_spec(spec); sys.modules[spec.name]=mod; spec.loader.exec_module(mod)
  client=mod.SharedFoundryV11Client(ep,"local-engineering")
  started=time.time(); deadline=started+a.hours*3600; seq=0; failures=0
  meta={"campaign":"orraenix-foundry-fdr11-v02-soak","started_local":dt.datetime.now().astimezone().isoformat(),"duration_hours":a.hours,"interval_seconds":a.interval_seconds,"host_pid":proc.pid,"host_sha256":sha(HOST),"desktop_sha256":sha(desktop),"endpoint":str(ep),"semantic_backend":info.get("semantic_backend"),"semantic_dimension":info.get("semantic_dimension"),"status":"running"}
  write(out/"SOAK-START.json",meta)
  with (out/"samples.jsonl").open("a",encoding="utf-8",buffering=1) as log:
   while time.time()<deadline:
    now=dt.datetime.now().astimezone().isoformat(); seq+=1; row={"seq":seq,"time":now,"elapsed_seconds":round(time.time()-started,1),"ok":True,"checks":[]}
    if proc.poll() is not None: row.update(ok=False,error=f"host exited {proc.returncode}")
    else:
     try:
      probes=[("codebase_status",{}),("codebase_search",{"query":"FoundryRuntimeV11","mode":"adaptive","limit":5}),("implementation_lookup",{"symbol":"FoundryRuntimeV11","limit":5}),("call_graph",{"symbol":"FoundryRuntimeV11","direction":"outgoing","max_depth":2,"limit":20}),("codebase_read",{"repository":"orraea","path":"orraea-foundation/src/lib.rs","start_line":1,"max_lines":16})]
      for tool,args in probes:
       r=client.call(tool,args); ok=bool(r.get("ok"))
       if tool=="codebase_search": ok=ok and any(k in r for k in ("results","hits","items"))
       if tool=="codebase_read": ok=ok and not bool(r.get("error"))
       row["checks"].append({"tool":tool,"ok":ok,"generation":r.get("generation"),"error":r.get("error")})
       if not ok: raise RuntimeError(f"{tool} failed: {r.get('error','empty/invalid response')}")
     except Exception as e: row["ok"]=False; row["error"]=str(e); failures+=1
    log.write(json.dumps(row,separators=(",",":"))+"\n")
    if not row["ok"]: write(out/"CURRENT-STATUS.json",{"status":"failed","failure":row,"completed_samples":seq,"failures":failures})
    else: write(out/"CURRENT-STATUS.json",{"status":"running","started_local":meta["started_local"],"elapsed_seconds":row["elapsed_seconds"],"samples":seq,"failures":failures,"host_pid":proc.pid})
    if not row["ok"]: raise RuntimeError(row["error"])
    time.sleep(min(a.interval_seconds,max(0,deadline-time.time())))
  final={"status":"completed","started_local":meta["started_local"],"ended_local":dt.datetime.now().astimezone().isoformat(),"duration_seconds":round(time.time()-started,2),"samples":seq,"failures":failures,"host_pid":proc.pid,"host_sha256":sha(HOST),"desktop_sha256":sha(desktop)}
  write(out/"FINAL-RECEIPT.json",final); write(out/"CURRENT-STATUS.json",final)
 except Exception as e:
  write(out/"CURRENT-STATUS.json",{"status":"failed","error":str(e),"traceback":traceback.format_exc(),"time":dt.datetime.now().astimezone().isoformat()})
  raise
 finally:
  if proc.poll() is None: proc.terminate()
if __name__=="__main__": main()
