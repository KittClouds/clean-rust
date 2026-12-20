"""Register 15B-v2 (a086) in ORRÆNIX Workbench R02 (website-agent.json only)."""
from __future__ import annotations
import sys
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01")
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from manifests.workbench_helper import register_attempt

V2 = Path(r"c:\code land\clean-rust\experiments\c15-15b-v2")
res = register_attempt(
    campaign="lg-c01",
    run_slug="c15-15b-v2-seam3-repair",
    attempt="a086",
    status="completed",
    title="LG-C01 Commission 15 15B-v2 Seam 3 Parity Repair (a086)",
    summary_text=(
        "15B-v2 completed within 0.080h cap (15B-omega stays HOLD). 244-LOC Rust arc_hybrid_v2_rs (Zhang-Nivre 2011 + dynamic oracle) "
        "passed 50-sent exact parity (6954/6954 steps, 50/50 arcs/robust). 6-epoch fit + Perceptron UPOS + UD tokenizer: Gold UAS/LAS "
        "0.7765/0.7577 (EWT dev), 0.7751/0.7552 (EWT test), 0.7502/0.7321 (GUM dev); Raw aligned 82.01% EWT / 91.24% GUM, UPOS 93.37%/94.22%. "
        "LemmaValidatedFST morphology 0.9833 EWT / 0.9870 GUM test. Downward-monotone NatLog (no local WordNet): MED cov 47.83% (acc 0.7613, "
        "322/432 downward), FraCaS cov 15.76% (acc 0.7586). Luz 10-seam unavailable. 2674/2674 custody intact. Qual=HOLD."
    ),
    artifact_paths=[
        ("lib.rs", str(V2 / "arc_hybrid_v2_rs" / "src" / "lib.rs")),
        ("15B-V2-PARITY-A001.json", str(V2 / "results" / "15B-V2-PARITY-A001.json")),
        ("15B-V2-MORPHOLOGY-A001.json", str(V2 / "results" / "15B-V2-MORPHOLOGY-A001.json")),
        ("15B-V2-RESULTS-A001.json", str(V2 / "results" / "15B-V2-RESULTS-A001.json")),
        ("C15-15B-V2-LEDGER-V01.json", str(V2 / "results" / "C15-15B-V2-LEDGER-V01.json")),
        ("15B-V2-NEGATIVE-RESULTS.md", str(V2 / "reports" / "15B-V2-NEGATIVE-RESULTS.md")),
    ],
    related_refs=["research-run-lg-c01-c15-15b-rs-a085"],
)
print(
    f"a086 (c15-15b-v2-seam3-repair): workbench_status={res['workbench_status']} | "
    f"verified={res['library_register']['data'].get('verified')} | "
    f"commit={res['library_record_checks'][0]['current']['data']['created_commit_id']}"
)
