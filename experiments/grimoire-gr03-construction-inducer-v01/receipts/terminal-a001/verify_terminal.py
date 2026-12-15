import hashlib
import json
from pathlib import Path

camp = Path(r"C:\code land\clean-rust\experiments\grimoire-gr03-construction-inducer-v01")
exp = camp.parent

freeze = json.loads((camp / "manifests/terminal/GR03-TERMINAL-FREEZE.json").read_text(encoding="utf-8"))
man_lines = (camp / "manifests/terminal/GR03-SOURCE-MANIFEST.sha256").read_text(encoding="utf-8").splitlines()
mismatches = []
for line in man_lines:
    if not line.strip():
        continue
    h, sz, rel = line.split(None, 2)
    actual = hashlib.sha256((exp / rel).read_bytes()).hexdigest()
    if actual != h:
        mismatches.append((rel, h, actual))

bin_actual = hashlib.sha256((camp / freeze["release_binary"]).read_bytes()).hexdigest()

a_path = camp / "receipts/terminal-a001/GR03-TERMINAL-RUN.json"
b_path = camp / "receipts/terminal-replay-a001/GR03-TERMINAL-RUN.json"
a = json.loads(a_path.read_text(encoding="utf-8"))
b = json.loads(b_path.read_text(encoding="utf-8"))

def strip(d):
    if isinstance(d, dict):
        return {k: strip(v) for k, v in d.items() if k not in ("f8_resource_costs", "synthesis_ns", "restriction_ns", "k0_ns", "application_ns")}
    if isinstance(d, list):
        return [strip(x) for x in d]
    return d

sa = strip(a)
sb = strip(b)

out = {
    "manifest_files_checked": len(man_lines),
    "manifest_mismatches": len(mismatches),
    "binary_hash_match": bin_actual == freeze["release_binary_sha256"],
    "replay_exact_match": sa == sb,
    "normalized_replay_sha256": hashlib.sha256(json.dumps(sa, sort_keys=True).encode()).hexdigest(),
    "terminal_run_json_sha256": hashlib.sha256(a_path.read_bytes()).hexdigest(),
    "terminal_summary_md_sha256": hashlib.sha256((camp / "receipts/terminal-a001/GR03-TERMINAL-RUN-SUMMARY.md").read_bytes()).hexdigest(),
    "taxonomy": a["f1_coverage"]["taxonomy_counts"],
    "by_stratum": {k: f"{v['k']}/{v['n']} [{v['ci95_low']:.3f}, {v['ci95_high']:.3f}]" for k, v in a["f1_coverage"]["by_stratum"].items()},
    "by_family": {k: f"{v['k']}/{v['n']} [{v['ci95_low']:.3f}, {v['ci95_high']:.3f}]" for k, v in a["f1_coverage"]["by_family"].items()},
    "oos_by_variant": a["f4_out_of_space"]["by_variant"],
    "transfer_by_kind_conditional": {k: f"{v['k']}/{v['n']}" for k, v in a["f6_compositional_transfer"]["by_kind_conditional"].items()},
    "interference_base_regression": a["f7_registry_interference"]["base_regression_counts"],
    "interference_full_regression": a["f7_registry_interference"]["full_bank_regression_counts"],
    "p1_by_kind": a["p1_replay"]["transfer_by_kind"],
    "p2_composed_by_kind": a["p2_composed_replay"]["transfer_by_kind"],
    "k0_calls_total": a["f8_resource_costs"]["total_k0_calls"],
    "transductions_total": a["f8_resource_costs"]["total_transductions"],
}
print(json.dumps(out, indent=2))
if mismatches or not out["binary_hash_match"] or not out["replay_exact_match"]:
    raise SystemExit(1)
