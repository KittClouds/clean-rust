from __future__ import annotations
import hashlib,json,shutil,zipfile
from pathlib import Path,PurePosixPath
ROOT=Path(__file__).resolve().parents[1]
ARCHIVE=Path(r"D:\1Download\CHIASMA-BCI01-alternative-bodies-reference-v01.zip")
EXPECTED_ARCHIVE_SHA="e67a5fce0365f42330c36318f8f447576d3b12936fed380546bdff30819c47a2"
EXPECTED={
"chiasma_bci01_symbolic_study.py":(6281,"5f721124851f6da30f60e3d7923a45060ca2bd812a60e979c68d641d2852cad5"),
"chiasma_bci01_symbolic_study_results.json":(987,"19c859524bd35a4a91ceda12648ba9f906ec0570a8ce0a764c33c9acefd430ac"),
"chiasma_bci01_geometric_study.py":(4487,"13175f20cab8a4753859fd99c4d48610d4725ca3a7593a8ff990f9e94fc8bce7"),
"chiasma_bci01_geometric_study_results.json":(5283,"8a6e29a58b11185523bb930e5803206f637ff42c7a92d72493a9c20e4e197669"),
"chiasma_pass_v.py":(17693,"1582ff618ce0962c2ea982094e6e27ac0f9e29c17dbd09440b235d02abcc6705")}
def sha(b):return hashlib.sha256(b).hexdigest()
raw=ARCHIVE.read_bytes()
if sha(raw)!=EXPECTED_ARCHIVE_SHA:raise SystemExit("archive SHA mismatch; no extraction performed")
with zipfile.ZipFile(ARCHIVE) as zf:
    infos=zf.infolist(); names=[i.filename for i in infos]
    if len(names)!=6 or len(set(names))!=6:raise SystemExit("member count or duplicate-name failure")
    if any(PurePosixPath(n).name!=n or ".." in PurePosixPath(n).parts or n.startswith(("/","\\")) for n in names):raise SystemExit("unsafe member path")
    if "MANIFEST.json" not in names:raise SystemExit("manifest missing")
    manifest_bytes=zf.read("MANIFEST.json"); manifest=json.loads(manifest_bytes)
    declared={x["name"]:(x["bytes"],x["sha256"]) for x in manifest["files"]}
    if declared!=EXPECTED:raise SystemExit("manifest names or pinned hashes differ")
    if set(names)!=(set(EXPECTED)|{"MANIFEST.json"}):raise SystemExit("unexpected or missing archive member")
    rows=[]
    payloads={}
    for name,(size,digest) in EXPECTED.items():
        data=zf.read(name); payloads[name]=data
        actual=sha(data)
        if len(data)!=size or actual!=digest:raise SystemExit(f"member verification failed: {name}")
        rows.append({"name":name,"bytes":len(data),"sha256":actual,"matches_manifest":True,"matches_pinned_record":True})
# The preserved Pass V donor must be the same original already in the inherited replay supplement.
donor=(ROOT/"sources/inherited/chiasma_pass_v.py").read_bytes()
if sha(donor)!=EXPECTED["chiasma_pass_v.py"][1] or donor!=payloads["chiasma_pass_v.py"]:raise SystemExit("Pass V donor identity mismatch")
local_archive=ROOT/"sources/inherited/CHIASMA-BCI01-alternative-bodies-reference-v01.zip"
if local_archive.exists():raise SystemExit("refusing to overwrite an existing admitted archive")
source_dir=ROOT/"sources/inherited/alternative-body-reference-v01"
if source_dir.exists():raise SystemExit("refusing to overwrite existing extracted references")
local_archive.write_bytes(raw)
source_dir.mkdir(parents=True)
for name,data in payloads.items():(source_dir/name).write_bytes(data)
receipt={"schema":"CHIASMA-BCI01-ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01","source_path":str(ARCHIVE),"local_archive":"sources/inherited/CHIASMA-BCI01-alternative-bodies-reference-v01.zip","archive_bytes":len(raw),"archive_sha256":sha(raw),"manifest_sha256":sha(manifest_bytes),"member_count":len(names),"verified_members":rows,"pass_v_donor_byte_identical_to_original_supplement":True,"extracted_only_after_all_hashes_passed":True,"execution_started":False}
out=ROOT/"results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json"
if out.exists():raise SystemExit("refusing to overwrite archive-admission receipt")
out.write_text(json.dumps(receipt,indent=2)+"\n",encoding="utf-8")
print(json.dumps(receipt,indent=2))
