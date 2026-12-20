from __future__ import annotations
import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
checks=[]
def verify(rel,size,digest):
    b=(ROOT/rel).read_bytes()
    actual=hashlib.sha256(b).hexdigest()
    ok=len(b)==size and actual==digest
    checks.append({"path":rel,"bytes":len(b),"expected_bytes":size,"sha256":actual,"expected_sha256":digest,"passed":ok})
    if not ok: raise SystemExit(f"custody mismatch: {rel}")
notebooks={
"abyss-living-eye-basecamp-01-charter-v01":(3871,"0a901545667180eba75f2ccab7f60396a17b3d593efd48e3a84922c24576b694"),
"abyss-chiasma-bci01-mathematical-pass-i-v01":(3478,"0d374ba65c91732fc8c24011a6d451f1263641a374f5290ba1c01888ed124d6b"),
"abyss-chiasma-bci01-mathematical-pass-ii-v01":(3230,"c4077d7b98ba7261536caca46f28ebd73b6843f101918adb186bfa1af352227e"),
"abyss-chiasma-bci01-mathematical-pass-iii-v01":(3778,"16522886104da1685bf61f39d0cd246d8f88a0bf54e8dedc2336ab709b829644"),
"abyss-chiasma-bci01-mathematical-pass-iv-v01":(3806,"f32e3a2fda02210c845aabfcc0a6c9ee059e47ddec9884549da05413a6e3d86d"),
"abyss-chiasma-bci01-mathematical-pass-v-v01":(3588,"9ad71df3910fbb6851e01b99c8eb7c3c278e769d26bc6b6b65d8258118d4575c"),
"abyss-chiasma-firefly-fpi-mathematical-inheritance-v01":(3570,"bf7c536dbccc9390cd696f43d82daa0b99847d3457929cb925d60325fd206e4d"),
"abyss-chiasma-codex-continuitatis-reading-v01":(2799,"83317c19bae1a0e588cafa083d394f37d861a82ee1083a9608b6a6092263bb10"),
"abyss-chiasma-bci00r-scientific-review-v01":(2905,"cb8b6780a0a67ae60f82f66c7f45525fdac049a74890aa70aa75ef1007c53863"),
"abyss-chiasma-bci01-first-incarnation-research-v01":(3568,"7663fd58be00c0caa2f6d0670aaba09c7e6b40748a15800fd06cceb2c7df8b6f")}
for local,(size,digest) in notebooks.items(): verify(f"sources/notebook/{local}.md",size,digest)
verify("sources/inherited/CHIASMA-BCI01-MATHEMATICAL-PASSES-V01.zip",12061,"b7863ea1ff82243dfeb9e6b3c1481cbf0369f0ff81dc4bf5e8cd4d3e0a6becc4")
verify("sources/inherited/CHIASMA-BCI01-replay-supplement-v01.zip",24262,"cfb503045fa41c3a1c74a7f1c1eb579b4992fc124fcd335321c84e06d66a0822")
replay=json.loads((ROOT/"results/REFERENCE-REPLAY-RECEIPT-V01.json").read_text(encoding="utf-8"))
assert len(replay["arms"])==5 and all(a["status"]=="passed" and a["semantic_mismatch_count"]==0 for a in replay["arms"])
control=json.loads((ROOT/"results/FOUR-WORLD-INHERITANCE-RECEIPT-V01.json").read_text(encoding="utf-8"))
assert control["conflict_graph_chromatic_number"]==3 and control["minimum_closed_disjoint_world_partition_blocks"]==4
assert control["full_powerset_quotient_classes"]==16 and len(control["reachable_feasible_cells"])==5
pop=json.loads((ROOT/"results/FROZEN-POPULATION-MANIFEST-V01.json").read_text(encoding="utf-8"))
models=json.loads((ROOT/"data/FROZEN-EXPLICIT-MODELS-V01.json").read_text(encoding="utf-8"))
assert pop["candidate_evaluation_started"] is False and len(models["models"])==64
assert all(m["world_count"]==8 for m in models["models"])
rot=json.loads((ROOT/"data/ROTATING-EYE-CONTROLS-V01.json").read_text(encoding="utf-8"))
assert sum(x["feasible_cells"] for x in rot["families"])==508 and all(x["all_subsets_distinguished"] for x in rot["families"])
resource=json.loads((ROOT/"results/RESOURCE-AND-HOST-RECEIPT-V01.json").read_text(encoding="utf-8"))
assert resource["admission"]["status"]=="RESOURCE_LIMIT_BUILD_VOLUME" and resource["admission"]["cargo_target_directory"].startswith("G:")
receipt={"schema":"CHIASMA-BCI01-CUSTODY-VERIFICATION-RECEIPT-V01","notebook_source_checks":len(notebooks),"archive_checks":2,"exact_source_hash_mismatches":0,"inherited_replay_arms":5,"inherited_replay_semantic_mismatches":0,"four_world_controls":"passed","frozen_explicit_models":64,"explicit_feasible_cells":16384,"rotating_eye_feasible_cells":508,"candidate_evaluation_started":False,"native_build":"blocked by G volume admission gate","checks":checks}
out=ROOT/"results/CUSTODY-VERIFICATION-RECEIPT-V01.json"
out.write_text(json.dumps(receipt,indent=2)+"\n",encoding="utf-8")
print(json.dumps(receipt,indent=2))
