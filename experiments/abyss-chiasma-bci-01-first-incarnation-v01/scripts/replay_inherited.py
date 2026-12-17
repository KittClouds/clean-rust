from __future__ import annotations
import hashlib, json, shutil, subprocess, sys, time, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "sources" / "inherited" / "CHIASMA-BCI01-replay-supplement-v01.zip"
REPLAY = ROOT / "replay" / "inherited"
OUT = ROOT / "results" / "REFERENCE-REPLAY-RECEIPT-V01.json"
EXPECTED_ZIP = "cfb503045fa41c3a1c74a7f1c1eb579b4992fc124fcd335321c84e06d66a0822"
EXPECTED_MANIFEST = "c2b5cfc114b0088ed3ebd0bda0e543cb7a5537173f0f11bc9cc46f58d2992fe2"

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def semantic_diff(a, b, path="$"):
    if type(a) is not type(b):
        return [(path, a, b)]
    if isinstance(a, dict):
        diffs=[]
        for key in sorted(set(a)|set(b)):
            if key not in a or key not in b:
                diffs.append((f"{path}.{key}", a.get(key, "<missing>"), b.get(key, "<missing>")))
            else:
                diffs.extend(semantic_diff(a[key], b[key], f"{path}.{key}"))
        return diffs
    if isinstance(a, list):
        if len(a)!=len(b): return [(path, f"len={len(a)}", f"len={len(b)}")]
        diffs=[]
        for i,(x,y) in enumerate(zip(a,b)): diffs.extend(semantic_diff(x,y,f"{path}[{i}]"))
        return diffs
    return [] if a==b else [(path,a,b)]

zip_bytes=SRC.read_bytes()
if sha(zip_bytes)!=EXPECTED_ZIP: raise SystemExit("supplement ZIP SHA mismatch")
REPLAY.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(SRC) as zf:
    names=set(zf.namelist())
    if "MANIFEST.json" not in names: raise SystemExit("missing source manifest")
    manifest_bytes=zf.read("MANIFEST.json")
    if sha(manifest_bytes)!=EXPECTED_MANIFEST: raise SystemExit("supplement manifest SHA mismatch")
    manifest=json.loads(manifest_bytes)
    all_payloads={}
    for item in manifest["files"]:
        name=item["name"]
        if Path(name).name!=name or name not in names: raise SystemExit(f"unsafe or missing member: {name}")
        raw=zf.read(name)
        if len(raw)!=item["bytes"] or sha(raw)!=item["sha256"]: raise SystemExit(f"member custody mismatch: {name}")
        all_payloads[name]=raw
        (ROOT/"sources"/"inherited"/name).write_bytes(raw)

arms=[
    ("pass_ii","chiasma_pass_ii.py","chiasma_pass_ii_results.json"),
    ("pass_iii","chiasma_pass_iii.py","chiasma_pass_iii_results.json"),
    ("pass_iv","chiasma_pass_iv.py","chiasma_pass_iv_results.json"),
    ("pass_v","chiasma_pass_v.py","chiasma_pass_v_results.json"),
    ("firefly_fpi","chiasma_closet_linear.py","chiasma_closet_linear_results.json"),
]
rows=[]
for arm,script_name,result_name in arms:
    wd=REPLAY/arm
    wd.mkdir(parents=True,exist_ok=True)
    original=all_payloads[script_name].decode("utf-8")
    frozen=all_payloads[result_name]
    (wd/"expected-original.json").write_bytes(frozen)
    script_text=original
    routing="unchanged"
    if arm=="pass_ii":
        old="open('/mnt/data/chiasma_pass_ii_results.json','w')"
        new="open(Path(__file__).with_name('chiasma_pass_ii_results.json'),'w')"
        if script_text.count(old)!=1: raise SystemExit("Pass II output route did not match exact expected site")
        script_text="from pathlib import Path\n"+script_text.replace(old,new,1)
        routing="single output-path derivative; original retained unchanged"
    script_path=wd/script_name
    script_path.write_text(script_text,encoding="utf-8",newline="\n")
    started=time.perf_counter()
    run=subprocess.run([sys.executable,str(script_path)],cwd=wd,capture_output=True,text=True,timeout=1800)
    elapsed=time.perf_counter()-started
    (wd/"stdout.txt").write_text(run.stdout,encoding="utf-8")
    (wd/"stderr.txt").write_text(run.stderr,encoding="utf-8")
    produced=wd/result_name
    status="passed" if run.returncode==0 and produced.exists() else "failed"
    differences=[]
    if produced.exists():
        try:
            expected=json.loads(frozen)
            actual=json.loads(produced.read_bytes())
            differences=semantic_diff(expected,actual)
        except Exception as exc:
            differences=[("$parse",str(exc),"invalid JSON")]
    if differences: status="semantic_mismatch"
    rows.append({"arm":arm,"script_sha256_original":sha(all_payloads[script_name]),"script_sha256_executed":sha(script_path.read_bytes()),"result_sha256_expected":sha(frozen),"result_sha256_replayed":sha(produced.read_bytes()) if produced.exists() else None,"returncode":run.returncode,"semantic_mismatch_count":len(differences),"first_mismatches":[{"path":p,"expected":str(x)[:240],"actual":str(y)[:240]} for p,x,y in differences[:8]],"routing":routing,"wall_seconds":round(elapsed,6),"status":status})
    if run.returncode!=0: raise SystemExit(f"{arm} failed; see {wd/'stderr.txt'}")

receipt={"schema":"CHIASMA-BCI01-REFERENCE-REPLAY-RECEIPT-V01","source_archive_sha256":EXPECTED_ZIP,"source_manifest_sha256":EXPECTED_MANIFEST,"execution":"Python assertions enabled; isolated copies; no predecessor source modified","arms":rows,"alternative_body_references":{"symbolic":"UNAVAILABLE_EVIDENCE: exact alternative-body archive and scripts not recovered locally; Notebook research record preserves reported hashes only","geometric":"UNAVAILABLE_EVIDENCE: exact alternative-body archive and scripts not recovered locally; Notebook research record preserves reported hashes only"}}
OUT.write_text(json.dumps(receipt,indent=2)+"\n",encoding="utf-8")
print(json.dumps(receipt,indent=2))
