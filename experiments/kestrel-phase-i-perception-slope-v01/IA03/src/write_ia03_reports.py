"""Render IA03 human-readable reports from the immutable aggregate receipt."""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
IA03 = ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA03"
AGG = json.loads((IA03 / "IA03-AGGREGATE-METRICS.json").read_text(encoding="utf-8"))
LABEL = {"P0": "P0 incumbent", "P1": "P1 weighted marginal", "P2": "P2 factorized"}


def pct(x: float) -> str:
    return f"{100*x:.2f}%"


def metric(model: str, key: str) -> str:
    x = AGG["models"][model]["seed_mean_range"][key]
    return f"{x['mean']:.4f} ({x['min']:.4f}–{x['max']:.4f})"


def write_once(path: Path, text: str) -> None:
    if path.exists():
        if path.read_text(encoding="utf-8") != text:
            raise FileExistsError(f"refusing to replace existing report: {path}")
    else:
        path.write_text(text, encoding="utf-8", newline="\n")


def main() -> None:
    rows = [
        "| Candidate | Exact typed span F1 | Existence AP | Gold-boundary type accuracy | Top-10 candidate coverage | Local boundary rank 1 | Coreference B³ F1 | Directed relation F1 | Event F1 | Complete-record F1 |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for m in ("P0", "P1", "P2"):
        rows.append("| " + LABEL[m] + " | " + " | ".join([
            metric(m, "typed_f1"), metric(m, "existence_ap"),
            metric(m, "gold_boundary_type_accuracy"), metric(m, "top10_coverage"),
            metric(m, "local_boundary_rank1"), metric(m, "coreference_b_cubed"),
            metric(m, "relation_directed"), metric(m, "event_detection"),
            metric(m, "complete_record")]) + " |")
    family_rows = ["| Family | P0 mention F1 | P1 mention F1 | P2 mention F1 | P0 directed F1 | P1 directed F1 | P2 directed F1 |",
                   "|---|---:|---:|---:|---:|---:|---:|"]
    for f in (f"B{i}" for i in range(1, 9)):
        vals = []
        for m in ("P0", "P1", "P2"):
            r = AGG["models"][m]["family_results"][f]["seed_mean"]
            vals.extend([f"{r['mention_f1']:.3f}"])
        rels = [f"{AGG['models'][m]['family_results'][f]['seed_mean']['directed_f1']:.3f}" for m in ("P0", "P1", "P2")]
        family_rows.append(f"| {f} | " + " | ".join(vals + rels) + " |")
    atlas = """# IA03 Perception Capability Atlas

**Status:** developmental DEV measurement; not qualification.  
**Population:** 640 documents, 160 roots, 8 families, repeated for three seeds per candidate.  
**Training:** frozen cached final-layer features; no encoder forward and no backbone update.  
**Gold-upstream diagnostics:** not run; native end-to-end predictions are reported below.

## Candidate comparison

Values are mean (minimum–maximum) across the three trained seeds. Candidate metrics and downstream metrics are kept separate.

""" + "\n".join(rows) + """

## Per-family view

Family cells are seed means over the same 80 DEV documents per family. Seed repetitions do not increase the independent family count.

""" + "\n".join(family_rows) + """

## Capability and failure interpretation

- **Mention discovery and typing:** exact typed-span F1 stayed near 0.56 for all three candidates. P1 did not improve the incumbent mean. P2 raised mean existence AP to 0.6566 from 0.6313 and local boundary rank 1 to 0.9351 from 0.9288, while its exact typed-span F1 was 0.5643 versus P0 0.5650 and varied substantially by seed (0.5341–0.6057). This is a useful ranking signal, not a reliable overall extraction gain.
- **Candidate availability:** P2 top-10 gold coverage was 0.7646 (0.7406–0.7936). About one quarter of exact gold mentions were outside this shortlist on average. Nested-mention recall remained about 0.10–0.18.
- **Coreference:** B³ was high in aggregate (0.85–0.91 across candidates and seeds), but pairwise results and false-merge burden varied. It does not rescue complete-record extraction.
- **Relations and events:** directed relation F1 remained very low (P2 mean 0.0512, with several families at zero); symmetric and reciprocal relation F1 were zero in all scored runs. Event F1 was at most 0.0294 for P0 and 0.0142 for P2. Sparse conditional event-role or attribute accuracies have small denominators and are not general extraction evidence.
- **Polarity/modality, attribution and temporal state:** per-record conditional scores are descriptive only (for example, P2 polarity 138/200 and attribution-entity 28/200); the record population itself is sparse and badly selected. Unresolved-participant recall was zero across candidates.
- **Complete records:** complete-record F1 was below 0.0064 in every seed. Exact complete-document totals were P0 3/1,920, P1 3/1,920 and P2 3/1,920 repeated document-seed evaluations; no four-document counterfactual root was complete for any seed. These repeated rows are not independent trials.
- **Stability and cost:** each candidate used 1,609,082 trainable parameters. Cold native scoring of 640 documents took a median approximately 5.6 minutes per run (range 4.95–6.52 minutes) and peaked near 58 MB CUDA allocation. Host private-memory peaks were not instrumented as a formal metric. Three-seed intervals are descriptive, not population confidence intervals.

## Disposition

P0 remains the stable historical reference. P2 is retained as a Pareto alternative for existence ranking and local-boundary discrimination, not promoted as the overall winner. P1 is retained as a negative/contrastive architecture. No matched random-weight or from-scratch attribution comparison was run; no pretrained-substrate advantage is established. No layer-mixing P3 was run. The scoring artifacts and prediction locks are bound in `IA03-AGGREGATE-METRICS.json` and `IA03-CHECKPOINT-MANIFEST.json`.
"""
    write_once(IA03 / "IA03-PERCEPTION-CAPABILITY-ATLAS.md", atlas)

    pipe = """# IA03 Native Pipeline Reintegration Report

**Status:** developmental and repeated DEV exposure; no qualification claim.  
The nine committed runs contain native full-pipeline predictions scored with the unchanged R13 v04 scorer. No gold-upstream inputs were used. P0's three predictions exactly reproduce the historical IA01 locks. All scored documents were structurally valid, but semantic completeness remained weak.

""" + "\n".join(rows) + """

## Preservation, errors and limits

- P0 exact full-document records: 3/1,920 repeated seed-document evaluations; strict four-document counterfactual roots: 0/160 per seed.
- P1 exact full-document records: 3/1,920; strict roots: 0/160 per seed.
- P2 exact full-document records: 3/1,920; strict roots: 0/160 per seed.
- False merges averaged approximately 68.7 per P0 run, 128 per P1 run, and 24 per P2 run. This is a major downstream identity-risk difference even though P2 does not improve complete records.
- The perception change does not isolate a causal downstream regression: P1/P2 also alter which mention candidates survive, so relation/event candidate availability and decoder distributions change together.
- Gold-upstream scoring remains paused. Therefore this report cannot separate upstream mention loss from downstream relation/event decoding limits.
- DEV was opened after all prediction hashes were committed and remains developmental. No threshold or architecture was selected on DEV.

## Interpretation

The factorized P2 head is useful where lower false-merge burden and stronger existence ranking matter, while P0 remains the continuity baseline. None currently qualifies as a callable semantic extractor: relation/event recovery, complete-record exactness and strict counterfactual completion are insufficient. The next bounded development route is IA04 Route A, a local boundary verifier over P2's cached span representation and label-blind competing-boundary score features. This is motivated by high local ranking with incomplete global shortlist coverage; it is not evidence that ranking alone causes the misses.
"""
    write_once(IA03 / "IA03-PIPELINE-REINTEGRATION-REPORT.md", pipe)

    print(json.dumps({"atlas": str(IA03 / "IA03-PERCEPTION-CAPABILITY-ATLAS.md"),
                      "pipeline_report": str(IA03 / "IA03-PIPELINE-REINTEGRATION-REPORT.md")}, sort_keys=True))


if __name__ == "__main__":
    main()
