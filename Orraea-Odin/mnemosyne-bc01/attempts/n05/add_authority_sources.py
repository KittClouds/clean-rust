import hashlib
import json
from pathlib import Path

D = Path(__file__).resolve().parent
P = D / "HOLDOUT-AND-SPLIT-MAP.json"
j = json.loads(P.read_text(encoding="utf-8-sig"))

sources = [
    {
        "path": r"C:\code land\northstar-singular-authority\docs\NORTHSTAR_SINGULAR_AUTHORITY.md",
        "sha256": "0a4b4814ad2d74071aba98d720e1c343226c4b7753ee11d8f4618592c9593f4a",
        "citations": ["L1-L9", "L20-L33"],
        "claim": "Canonical repository authority; MT5 remains producer and behavioral authority; learning runtime is a consumer and may not redefine semantics.",
    },
    {
        "path": r"C:\code land\clean-rust\index-fund-prototype\research\auction-parity\PHASE12_CHECKPOINT.md",
        "sha256": "0275657d4540868bde6fb572fc10258f3dbacf1c0bb10351af6404a4d08bec49",
        "citations": ["L20-L23", "L61-L63"],
        "claim": "20 admitted runs share the sealed corpus digest; prior checkpoint says the reserved holdout was not accessed.",
    },
    {
        "path": r"C:\code land\clean-rust\index-fund-prototype\research\auction-parity\proof\rg2_corpus_parity.json",
        "sha256": "f77a87b3052f347cb75415800069880866a1dffa57d1236af657b41cb1e78de2",
        "citations": ["L2-L10"],
        "claim": "PASS corpus parity receipt binds the 20-run canonical corpus digest and totals.",
    },
]
for s in sources:
    b = Path(s["path"]).read_bytes()
    if hashlib.sha256(b).hexdigest() != s["sha256"]:
        raise SystemExit("source hash changed: " + s["path"])
existing = {x["path"] for x in j["source_evidence"]}
j["source_evidence"].extend(x for x in sources if x["path"] not in existing)
j["authority_document_resolution"] = {
    "requested_path": r"C:\code land\clean-rust\index-fund-prototype\docs\NORTHSTAR_SINGULAR_AUTHORITY.md",
    "requested_path_exists": False,
    "resolution": "Used the canonical NORTHSTAR_SINGULAR_AUTHORITY.md in northstar-singular-authority; Phase 12 and RG2 corpus parity evidence were read at the requested index-fund-prototype path.",
    "canonical_path": sources[0]["path"],
    "canonical_sha256": sources[0]["sha256"],
}
P.write_text(json.dumps(j, sort_keys=True, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(hashlib.sha256(P.read_bytes()).hexdigest())
