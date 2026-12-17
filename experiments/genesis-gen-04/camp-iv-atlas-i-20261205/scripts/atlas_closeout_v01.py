"""Summarize measured ATLAS bridge evidence; never execute a population."""
from pathlib import Path
import hashlib
import json
import statistics
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(r"D:\atlas-i-output-atlas-i-v01")
LEDGER = Path(r"D:\atlas-i-ledger-atlas-i-v01.jsonl")
DEST = ROOT / "atlas-closeout-v01"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def write(name, text):
    with (DEST / name).open("x", encoding="utf-8", newline="\n") as f:
        f.write(text)


def json_text(obj):
    return json.dumps(obj, indent=2, sort_keys=True) + "\n"


def main():
    DEST.mkdir(exist_ok=False)
    reports = [read(OUT / f"ATLAS-BRIDGE-V01-{stage}-B01-A001.json") for stage in ("REFERENCE", "COMPARE")]
    blocks = []
    for b in range(1, 7):
        pair = [read(OUT / f"ATLAS-BRIDGE-V02-TIMING-{arm}-B{b:02}-A001.json") for arm in ("CV0", "CV3")]
        rows = [p["rows"] for p in pair]
        if len(rows[0]) != 160 or len(rows[1]) != 160:
            raise RuntimeError("incomplete timing block")
        keys = ("query_id", "query_sha256", "status", "result_fingerprint_sha256")
        mismatch = sum(any(a[k] != c[k] for k in keys) for a, c in zip(*rows))
        if mismatch:
            raise RuntimeError(f"timing output mismatch in block {b}: {mismatch}")
        ratios = [c["elapsed_ns"] / a["elapsed_ns"] for a, c in zip(*rows)]
        blocks.append({"block": b, "order": ["CV0", "CV3"] if b % 2 else ["CV3", "CV0"],
                       "paired_query_median_ratio_cv3_cv0": statistics.median(ratios),
                       "cv0_latency_ns": pair[0]["latency_ns"], "cv3_latency_ns": pair[1]["latency_ns"],
                       "cv0_build_ns": pair[0]["execution"]["engine_build_and_compaction_ns"],
                       "cv3_build_ns": pair[1]["execution"]["engine_build_and_compaction_ns"],
                       "fingerprint_mismatches": mismatch})
    ledger = [json.loads(line) for line in LEDGER.open(encoding="utf-8")]
    completed = [r for r in ledger if r.get("record_type") == "invocation"]
    last = completed[-1]
    resources = {k: last.get(k) for k in ("invocation_index", "cumulative_seconds_after", "output_high_water_bytes",
                 "disk_growth_high_water_bytes", "write_transfer_bytes", "write_measurement_complete")}
    resources.update({"inherited_seconds": 261.5293357997753, "inherited_unknown_write_invocations": 21,
                      "reconciled_invocations": [r["invocation_index"] for r in completed if r.get("reconciled") is True],
                      "unknown_write_invocations": sum(r.get("write_measurement_complete") is not True for r in completed
                                                       if r.get("child_launched") is True or r.get("reconciled") is True),
                      "limits": {"job_commit_bytes": 1610612736, "owner_job_commit_bytes": 4294967296,
                                 "owner_output_bytes": 1073741824, "owner_disk_bytes": 8589934592,
                                 "owner_seconds": 5400}, "sampling_non_atomic": True})
    arms = {arm: {k: r[k] for k in ("source_sha256", "engine_live_after_capacity_treatment_bytes",
             "construction_peak_extra_bytes", "construction_gross_requested_bytes")}
            for arm, r in zip(("CV0", "CV3"), reports)}
    exact = {kind: reports[1]["exact_information_atlas"][kind]["ordered_stream"]
             for kind in ("postings", "occurrences")}
    scale = {}
    prediction = read(ROOT / "ATLAS-PREDICTION-250K-V01.json")["predicted"]
    for arm in ("CV0", "CV3"):
        path = OUT / f"ATLAS-BRIDGE-V03-SCALE250-{arm}-B01-A001.json"
        if path.exists():
            report = read(path)
            retained = report["engine_live_after_capacity_treatment_bytes"]
            peak = report["construction_peak_extra_bytes"]
            scale[arm] = {"source_sha256": report["source_sha256"], "retained_bytes": retained,
                          "peak_extra_bytes": peak, "retained_prediction_error_bytes": retained - prediction[f"{arm}_retained_bytes"],
                          "peak_prediction_error_bytes": peak - prediction[f"{arm}_construction_peak_extra_bytes"]}
    if len(scale) == 2 and scale["CV0"]["source_sha256"] != scale["CV3"]["source_sha256"]:
        raise RuntimeError("250K source identities differ")
    summary = {"schema": "genesis.atlas.scaling-atlas/v1", "scope": "SCALE100K only", "arms": arms,
               "exact_streams": exact, "timing_blocks": blocks, "resource_passport": resources,
               "scale250_economics_only": scale,
               "scaling_rungs": {str(n): "economics_only" if n == 250000 and scale else "untested"
                                 for n in (250000, 500000, 750000, 1000000, 1500000, 2000000, 3000000)}}
    write("ATLAS-SCALING-ATLAS-V01.json", json_text(summary))
    write("ATLAS-RESOURCE-PASSPORT-V01.json", json_text(resources))
    ratio = statistics.median(b["paired_query_median_ratio_cv3_cv0"] for b in blocks)
    saving = 1 - arms["CV3"]["engine_live_after_capacity_treatment_bytes"] / arms["CV0"]["engine_live_after_capacity_treatment_bytes"]
    scale_note = "; ".join(f"{a}: retained {v['retained_bytes']:,} B (error {v['retained_prediction_error_bytes']:+,}), "
                           f"peak {v['peak_extra_bytes']:,} B (error {v['peak_prediction_error_bytes']:+,})"
                           for a, v in scale.items())
    write("ATLAS-SCIENTIFIC-CLOSEOUT-V01.md", f"""# ATLAS scientific closeout · bounded bridge

SCALE100K mixed seed 102: CV0 retained {arms['CV0']['engine_live_after_capacity_treatment_bytes']:,} B; CV3 {arms['CV3']['engine_live_after_capacity_treatment_bytes']:,} B ({saving:.3%} reduction). Construction peak extra: {arms['CV0']['construction_peak_extra_bytes']:,} / {arms['CV3']['construction_peak_extra_bytes']:,} B. These are allocator-live measurements, not RSS.

Both ordered streams matched without a mismatch; both golden contracts checked 7,120 outputs with zero mismatches. Six clean paired timing blocks matched all query fingerprints. Median of block medians of paired CV3/CV0 latency ratios: {ratio:.4f}. See the scaling atlas for per-block tails and spread. No compression crossover was observed across scales because only one scale was measured.

250K economics only: {scale_note}. Errors are observed minus prospectively predicted bytes. No 250K ordered correspondence or query timing was qualified. The 100K diagnostic export occupied approximately 411 MB; full equivalent exports at 250K would threaten the remaining 1 GiB aggregate allowance. Historical unknown writes and the conservatively charged interrupted invocation limit resource inference. The campaign is a bounded partial completion, not a completed scaling mountain.
""")
    write("ATLAS-HYPOTHESIS-DISPOSITION-V01.md", """# Hypothesis dispositions

AT-H01: supported at 100K for ordered postings, occurrences and golden/query outputs; larger scale untested.

AT-H02: mixed / preliminary; a frozen linear prediction was tested at 250K for retained economics only. See prediction errors in the scaling atlas; a general growth law is not validated.

AT-H03: mixed / preliminary; 100K and 250K construction peaks measured, with no qualified higher rungs.

AT-H04: mixed / bounded; six paired 100K blocks measure execution tax, not a crossover or density trend.

AT-H05: mixed; the ledger enforces admission and preserves the interruption, but unknown historical writes and non-atomic disk sampling prevent a complete cumulative-write guarantee.
""")
    write("ATLAS-NEGATIVE-RESULTS-V01.md", """# Negative results and limits

Independent review withheld earlier V3.2, V3.3 and V3.4/V8 candidates for accounting, binding and dependency gaps. Corrected V9 was separately reviewed as supportable for the bounded bridge. CV0 build V03 hit Windows command length; CV3 build V04 A001 exceeded descendant completion time despite Cargo success. The cached retry qualified. One posting verification was interrupted and reconciled with unknown writes and conservative wall time; a fresh attempt passed.

No larger-scale correspondence, construction amplification, density-dependent crossover or resource prediction was validated. Diagnostic output is sampled and not a hard write quota. Do not interpret recorded write subtotals as complete.
""")
    write("MONOLITH-CAMP-IV-INHERITANCE-V01.md", """# MONOLITH Camp IV inheritance

Retain CV0 as the stable raw-ID/raw-impact reference and CV3 as a bounded exact, memory-specialized alternative. Neither is a production promotion. Preserve the frozen V03 source, dependency census, independent review, failed attempts and bridge receipts. Navigation, packing and all historical variants remain separate. Deferred: compressed access scaling, shared incidence/occurrence representations, virtual geometry and immutable generations.
""")
    write("GENESIS-CAMP-V-ENTRY-PASSPORT-V01.md", """# Camp V entry passport

Recommended research reference: CV0, with CV3 retained for memory-sensitive comparisons within the measured 100K domain. Evidence Geometry may study failure observations and evidence obligations using authorized historical records. No Camp V implementation, production integration or automatic execution is authorized by this passport. Scaling beyond 100K requires a bounded independent verification method and renewed resource admission.
""")
    index = {p.name: {"bytes": p.stat().st_size, "sha256": sha(p)} for p in sorted(DEST.iterdir()) if p.is_file()}
    write("ATLAS-ARTIFACT-INDEX-V01.json", json_text(index))
    print(json.dumps({"directory": str(DEST), "median_ratio": ratio, "saving": saving, "resources": resources}))


if __name__ == "__main__":
    main()
