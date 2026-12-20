"""One synthetic network audit with identical probe logic in two principals."""
from __future__ import annotations
import hashlib,json,socket,subprocess,time
from pathlib import Path

REPO=Path(r"C:\code land\clean-rust")
BIN=Path(r"D:\codex-runs\rp02-network-audit-20261102-target\release")
WORK=Path(r"C:\rp02-network-audit-work-20261102-v2")
ROOT=Path(r"C:\rp02-network-audit-20261102-v2")
PLAN=REPO/"program-infrastructure/governance/inbox/20261021/rp02-projection-boundary-v2/RUNTIME-PLAN-v3.json"

def raw(value):return json.dumps(value,sort_keys=True,separators=(",",":"),ensure_ascii=False).encode()
def sha(value):return "sha256:"+hashlib.sha256(value).hexdigest()
def write(path,data):
    with path.open("xb") as stream:stream.write(data)
def run(name,args):
    print("START",name,flush=True)
    p=subprocess.run([str(x) for x in args],cwd=WORK,capture_output=True,timeout=90,
                     creationflags=subprocess.CREATE_NO_WINDOW)
    write(WORK/(name+".stdout"),p.stdout);write(WORK/(name+".stderr"),p.stderr)
    print(name,"exit",p.returncode,flush=True)
    if p.returncode:raise RuntimeError(name+" failed; preserved logs")
    return p.stdout
def main():
    if WORK.exists() or ROOT.exists():raise RuntimeError("create-only destination exists")
    WORK.mkdir()
    probe_before=sha((BIN/"network-probe.exe").read_bytes())
    source_paths=sorted([*Path(__file__).parent.joinpath("src").rglob("*.rs"),
                        Path(__file__),Path(__file__).parent/"Cargo.toml",Path(__file__).parent/"Cargo.lock"])
    sources=[{"path":str(p),"sha256":sha(p.read_bytes())} for p in source_paths]
    write(WORK/"SOURCES.json",raw(sources))
    compiler=subprocess.run(["rustc","-vV"],capture_output=True,timeout=10,check=True).stdout
    write(WORK/"compiler.txt",compiler)
    audit=subprocess.run([r"C:\Windows\System32\auditpol.exe","/get",
        "/subcategory:{0CCE9226-69AE-11D9-BED3-505054503030}","/r"],capture_output=True,timeout=10)
    write(WORK/"audit-query.stdout",audit.stdout);write(WORK/"audit-query.stderr",audit.stderr)
    audit_record={"exit_code":audit.returncode,"stdout_sha256":sha(audit.stdout),
        "stderr_sha256":sha(audit.stderr),"observer":"UNAVAILABLE" if audit.returncode else "QUERY_ONLY_NO_EVENT_EVIDENCE"}
    sockets=[]
    try:
        for family,kind in [(socket.AF_INET,socket.SOCK_STREAM),(socket.AF_INET6,socket.SOCK_STREAM),
                            (socket.AF_INET,socket.SOCK_DGRAM),(socket.AF_INET6,socket.SOCK_DGRAM)]:
            s=socket.socket(family,kind);s.settimeout(3)
            s.bind(("127.0.0.1" if family==socket.AF_INET else "::1",0))
            if kind==socket.SOCK_STREAM:s.listen(2)
            sockets.append(s)
        ports=[str(s.getsockname()[1]) for s in sockets]
        positive_raw=run("positive",[BIN/"network-probe.exe","positive",*ports])
        positive=json.loads(positive_raw)
        host_received=[]
        for index,s in enumerate(sockets):
            if index<2:
                child,_=s.accept();child.close();host_received.append(True)
            else:
                data,_=s.recvfrom(1);host_received.append(data==b"\0")
        if (positive["winsock_startup"]!=0 or not all(host_received)
            or any(x["verdict"]!="CONNECTION_ALLOWED" for x in positive["results"])):
            raise RuntimeError("positive control unavailable")
        fixtures=WORK/"fixtures"
        run("fixtures",[BIN/"synthetic-fixtures.exe",fixtures])
        paths=[Path(x["path"]) for x in json.loads(PLAN.read_bytes())["images"]]
        for path in (Path(r"C:\Windows\System32\apphelp.dll"),Path(r"C:\Windows\System32\profext.dll")):
            if str(path).casefold() not in {str(x).casefold() for x in paths}:paths.append(path)
        images=[]
        for path in paths:
            data=path.read_bytes();images.append({"path":str(path),"bytes":len(data),"sha256":sha(data)})
        allowlist=WORK/"runtime.json"
        write(allowlist,raw({"schema":"RP02_SYNTHETIC_RUNTIME_ALLOWLIST_V1","images":images}))
        run("setup",[BIN/"boundary.exe","setup","--root",ROOT,"--fixture-root",fixtures,
            "--collector-exe",BIN/"collector.exe","--signer-exe",BIN/"signer.exe",
            "--verifier-exe",BIN/"verifier.exe","--consumer-exe",BIN/"network-probe.exe",
            "--runtime-allowlist",allowlist])
        installed=sha((ROOT/"bin/consumer.exe").read_bytes())
        if installed!=probe_before:raise RuntimeError("probe binary identity mismatch")
        setup=sha((ROOT/"setup-receipt.json").read_bytes())
        scope=sha(b"RP02_SYNTHETIC_NETWORK_AUDIT_20261102")
        transport=WORK/"transport.json"
        transport_raw=raw({"schema":"RP02_SYNTHETIC_WINDOWS_EXECUTION_TRANSPORT_V1",
            "engineering_scope_id":scope,"setup_id":setup,"synthetic_execution_authorized":True})
        write(transport,transport_raw)
        broker=run("restricted",[BIN/"network-broker.exe",ROOT,setup,transport,sha(transport_raw),scope,*ports])
        if b"SYNTHETIC_LPAC_VALIDATED=true" not in broker:raise RuntimeError("token validation absent")
        restricted=json.loads((ROOT/"reports/network.json").read_bytes())
        if restricted["restricted"] is not True:raise RuntimeError("wrong principal mode")
        received=[]
        for index,s in enumerate(sockets):
            s.settimeout(.15)
            try:
                if index<2:child,_=s.accept();child.close()
                else:s.recvfrom(1)
                received.append(True)
            except socket.timeout:received.append(False)
        identities=[]
        for name in ("network-probe.exe","network-broker.exe","boundary.exe"):
            data=(BIN/name).read_bytes();identities.append({"name":name,"bytes":len(data),"sha256":sha(data)})
        report={"schema":"RP02_NETWORK_TESTABILITY_AUDIT_V1","positive":positive,
            "positive_host_received":host_received,"restricted":restricted,
            "restricted_host_received":received,"binaries":identities,
            "same_probe_binary":installed==probe_before==sha((BIN/"network-probe.exe").read_bytes())==sha((ROOT/"bin/consumer.exe").read_bytes()),
            "probe_sha256_before":probe_before,"installed_probe_sha256_before":installed,
            "setup_sha256":setup,"transport_sha256":sha(transport_raw),
            "runtime_allowlist_sha256":sha(allowlist.read_bytes()),
            "token_and_launch_receipt_sha256":sha(broker),"source_inventory_sha256":sha(raw(sources)),
            "compiler_version_receipt_sha256":sha(compiler),
            "dependency_lock_sha256":sha((Path(__file__).parent/"Cargo.lock").read_bytes()),
            "full_transitive_runtime_closure_verified":False,
            "audit_policy_query":audit_record,"network_qualification_pass":False,
            "historical_access":False,"production_promotion":False}
        if not report["same_probe_binary"]:raise RuntimeError("probe changed during execution")
        if any(sha(p.read_bytes())!=row["sha256"] for p,row in zip(source_paths,sources)):
            raise RuntimeError("source changed during execution")
        write(WORK/"NETWORK-AUDIT.json",raw(report))
        print(json.dumps({"positive_control":"PASS","restricted_startup":restricted["winsock_startup"],
            "restricted_verdicts":[x["verdict"] for x in restricted["results"]],"qualification":"NOT_ESTABLISHED"}))
    finally:
        for s in sockets:s.close()
if __name__=="__main__":main()
