from __future__ import annotations
import hashlib,json,shutil,subprocess,sys,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SRC=ROOT/"sources/inherited/alternative-body-reference-v01"
BASE=ROOT/"replay/alternative-reference-v01"
OUT=ROOT/"results/ALTERNATIVE-BODY-REPLAY-RECEIPT-V01.json"
ARMS=[
 ("symbolic","chiasma_bci01_symbolic_study.py","chiasma_bci01_symbolic_study_results.json",None),
 ("geometric","chiasma_bci01_geometric_study.py","chiasma_bci01_geometric_study_results.json","chiasma_pass_v.py")]
def sha(b):return hashlib.sha256(b).hexdigest()
def diff(a,b,path="$"):
 if type(a) is not type(b):return [(path,a,b)]
 if isinstance(a,dict):
  out=[]
  for k in sorted(set(a)|set(b)):
   if k not in a or k not in b:out.append((f"{path}.{k}",a.get(k,"<missing>"),b.get(k,"<missing>")))
   else:out.extend(diff(a[k],b[k],f"{path}.{k}"))
  return out
 if isinstance(a,list):
  if len(a)!=len(b):return [(path,f"len={len(a)}",f"len={len(b)}")]
  out=[]
  for i,(x,y) in enumerate(zip(a,b)):out.extend(diff(x,y,f"{path}[{i}]"))
  return out
 return [] if a==b else [(path,a,b)]
if OUT.exists() or BASE.exists():raise SystemExit("refusing to overwrite an existing alternative replay")
BASE.mkdir(parents=True)
rows=[]
for arm,script,result,donor in ARMS:
 wd=BASE/arm;wd.mkdir()
 original=(SRC/script).read_bytes();expected=(SRC/result).read_bytes()
 (wd/script).write_bytes(original)
 if donor:(wd/donor).write_bytes((SRC/donor).read_bytes())
 (wd/"expected-original.json").write_bytes(expected)
 started=time.perf_counter()
 run=subprocess.run([sys.executable,"-B",str(wd/script)],cwd=wd,capture_output=True,text=True,timeout=1800)
 elapsed=time.perf_counter()-started
 (wd/"stdout.txt").write_text(run.stdout,encoding="utf-8")
 (wd/"stderr.txt").write_text(run.stderr,encoding="utf-8")
 produced=wd/result
 if run.returncode!=0 or not produced.exists():raise SystemExit(f"{arm} replay failed; inspect {wd/'stderr.txt'}")
 exp=json.loads(expected);got=json.loads(produced.read_bytes());differences=diff(exp,got)
 rows.append({"arm":arm,"original_script_sha256":sha(original),"executed_script_sha256":sha((wd/script).read_bytes()),"expected_result_sha256":sha(expected),"replayed_result_sha256":sha(produced.read_bytes()),"returncode":run.returncode,"semantic_mismatch_count":len(differences),"first_mismatches":[{"path":p,"expected":str(x)[:240],"actual":str(y)[:240]} for p,x,y in differences[:8]],"donor_sha256":sha((wd/donor).read_bytes()) if donor else None,"wall_seconds":round(elapsed,6),"assertions":"enabled (Python -B; not -O)","status":"passed" if not differences else "semantic_mismatch"})
receipt={"schema":"CHIASMA-BCI01-ALTERNATIVE-BODY-REPLAY-RECEIPT-V01","archive_admission_receipt":"results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json","runs":rows,"total_semantic_mismatches":sum(x["semantic_mismatch_count"] for x in rows),"original_files_unchanged":True,"candidate_evaluation_started":False}
OUT.write_text(json.dumps(receipt,indent=2)+"\n",encoding="utf-8")
print(json.dumps(receipt,indent=2))
