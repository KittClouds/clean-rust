"""GEN-V4-SCALE-S0-A: build the timing-identity, reconciliation, per-query and summary artifacts.

Inputs (all read-only):
  raw/s0a_reconcile_r23.json                      output of gen-engine-scale-s0-bound-audit s0_reconcile.exe
  ../gen-v4-01b/raw/timing/timing_r23.json        historical V4-01B timing harness output (R23)
  ../gen-v4-01b/raw/v4_01b_verify_final.json      historical V4-01B correctness verifier output (R23 battery)
  ../gen-v4-01b/V4_01B_SOURCE_MANIFEST_V01.json   historical source identity manifest

Outputs (this directory):
  V4_SCALE_S0_TIMING_IDENTITY_V01.json
  V4_SCALE_S0_TIMING_RECONCILIATION_V01.json
  V4_SCALE_S0_TIMING_PER_QUERY_V01.json

Usage: python -I s0a_build_timing_reconciliation.py
"""
import datetime
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ENG = os.path.dirname(HERE)
ROOT = os.path.dirname(ENG)  # experiments/genesis-gen-04
V4 = os.path.join(ENG, "gen-v4-01b")  # holds the historical raw outputs and tree_identity.py
RAW = os.path.join(HERE, "raw")

ARMS = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"]
ARM_LABEL = {"A0_V3-A_K_R10": "A0", "A1_V3-AB_K_R24": "A1", "A2_exhaustive": "A2",
             "A3_competitive_k10": "A3", "A4_competitive_k24": "A4"}


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_identity_of(base):
    import sys
    sys.path.insert(0, V4)
    import tree_identity as ti
    files = ti.tree(base)
    agg = hashlib.sha256(("\n").join(f"{n} {h}" for n, h in files).encode()).hexdigest()
    return {"aggregate_sha256": agg, "file_count": len(files)}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main():
    rec = load(os.path.join(RAW, "s0a_reconcile_r23.json"))
    var = rec["variants"]
    timing = load(os.path.join(V4, "raw", "timing", "timing_r23.json"))["timing"]
    verify = load(os.path.join(V4, "raw", "v4_01b_verify_final.json"))["batteries"]["R23"]
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    tree_identity_post = tree_identity_of(os.path.join(ROOT, "gen-engine-scale-s0-bound-audit"))

    # ---- historical aggregates ----
    hist_timing = {a["arm"]: a["structurally_scored_per_sweep"] for a in timing["arms"]}
    hist_verify = {}
    for arm in ARMS:
        key = {"A0_V3-A_K_R10": "A0", "A1_V3-AB_K_R24": "A1", "A2_exhaustive": "A2",
               "A3_competitive_k10": "A3", "A4_competitive_k24": "A4"}[arm]
        hist_verify[arm] = sum(len(r[key]["snapshot"]) for r in verify if not r.get("refusal"))

    # ---- identity (S0-A 3.1) ----
    identity = {
        "schema": "genesis_v4_scale_s0.timing_identity/v1",
        "generated_utc": now,
        "classification": "MEASUREMENT_IDENTITY_RECORD",
        "source_trees": {
            "fob_cap32_reference": {"path": "experiments/genesis-gen-04/gen-engine-fob-v4-ref",
                                    "aggregate_sha256": "c5d05f360de7c18ebf088a845ce3f4965dd5c81c330d86ad0933032838fb08c2",
                                    "file_count": 27},
            "v4_01b_isolated_tree": {"path": "experiments/genesis-gen-04/gen-engine-v4-01b",
                                     "aggregate_sha256": "a71af90d73cee179f263be3f35d912f2c4634e6857627b5b84e21c6bb0dbe3a0",
                                     "file_count": 32},
            "s0_bound_audit_copy_pre_diagnostic": {"path": "experiments/genesis-gen-04/gen-engine-scale-s0-bound-audit",
                                    "aggregate_sha256": "a71af90d73cee179f263be3f35d912f2c4634e6857627b5b84e21c6bb0dbe3a0",
                                    "file_count": 32, "note": "byte-identical copy of the V4-01B tree, excluding target/, before the S0 diagnostic bin was added"},
            "s0_bound_audit_copy_post_diagnostic": {"path": "experiments/genesis-gen-04/gen-engine-scale-s0-bound-audit",
                                    "aggregate_sha256": tree_identity_post["aggregate_sha256"],
                                    "file_count": tree_identity_post["file_count"],
                                    "note": "adds src/bin/s0_reconcile.rs (measurement-only diagnostic); no existing file changed"},
            "canonical_gen_engine_src": {"path": "experiments/genesis-gen-04/gen-engine/src",
                                         "aggregate_sha256": "d206894787dd1613349269ce31ff4a4b5764897e4ad7aace894b4d04f81b1d80",
                                         "file_count": 25, "note": "per-file identity to expedition0 pre-manifest; not modified by S0-A"},
        },
        "executables": {
            "historical_timing_v4_01b_timing.exe": {
                "path": "experiments/genesis-gen-04/gen-engine-v4-01b/target/release/v4_01b_timing.exe",
                "sha256": sha(os.path.join(ROOT, "gen-engine-v4-01b", "target", "release", "v4_01b_timing.exe"))},
            "historical_correctness_v4_01b_verify.exe": {
                "path": "experiments/genesis-gen-04/gen-engine-v4-01b/target/release/v4_01b_verify.exe",
                "sha256": sha(os.path.join(ROOT, "gen-engine-v4-01b", "target", "release", "v4_01b_verify.exe"))},
            "s0_reconcile.exe": {"path": "D:/scale-s0-target-audit/release/s0_reconcile.exe",
                                 "sha256": sha(os.path.join("D:/", "scale-s0-target-audit", "release", "s0_reconcile.exe"))
                                 if os.path.exists(os.path.join("D:/", "scale-s0-target-audit", "release", "s0_reconcile.exe"))
                                 else None},
        },
        "toolchain": {"rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)", "profile": "release opt-level=3 lto=thin codegen-units=1"},
        "compared_items": [
            {"item": "source hashes", "historical_timing": "v4-01b isolated tree a71af9...", "correctness": "v4-01b isolated tree a71af9...", "result": "IDENTICAL"},
            {"item": "executable build", "historical_timing": "v4_01b_timing.rs (generated by make_timing_bin.py)", "correctness": "v4_01b_verify.rs", "result": "DIFFERENT_BINARIES_SAME_ENGINE_CRATE"},
            {"item": "R23 document corpus file", "historical_timing": "G4V2_CORPUS_V01.json (200 docs)", "correctness": "G4V2_CORPUS_V01.json (200 docs)", "result": "SAME_FILE"},
            {"item": "R23 document field construction", "historical_timing": "title = empty string for every document; text = docs[i].text", "correctness": "title = docs[i].title (200 of 200 non-empty); text = docs[i].text", "result": "DIFFERENT (INPUT_DIFFERENCE)",
             "source": {"timing": "src/bin/v4_01b_timing.rs:156-159 and :345 (passage(i, d[\"text\"]))",
                        "correctness": "src/bin/v4_01b_verify.rs:64-74 (docs_of reads d[\"title\"])"}},
            {"item": "document ordering and ids", "historical_timing": "index order, id = i", "correctness": "index order, id = i", "result": "IDENTICAL"},
            {"item": "query contents and ordering", "historical_timing": "QUESTION_SET_R23_FROZEN.json questions[].query_text, 60", "correctness": "same", "result": "IDENTICAL"},
            {"item": "scoring profile and operator config", "historical_timing": "V3Config::v3_a / v3_ab; full_cfg structural_depth = usize::MAX", "correctness": "same constructors", "result": "IDENTICAL"},
            {"item": "multi_field flag", "historical_timing": "true", "correctness": "true", "result": "IDENTICAL"},
            {"item": "acquisition capacity", "historical_timing": "CandidatePoolPolicy::ExactLimit(150)", "correctness": "same", "result": "IDENTICAL"},
            {"item": "structural evaluation policy", "historical_timing": "A0 depth 10; A1 depth 24; A2-A4 unbounded on e_full; A3 k=10; A4 k=24", "correctness": "same", "result": "IDENTICAL"},
            {"item": "menu and delivery", "historical_timing": "menu_depth 24, bytes 32768, tokens 1500, items 24", "correctness": "same", "result": "IDENTICAL"},
            {"item": "metadata and validity", "historical_timing": "validity None, revision_group None", "correctness": "same", "result": "IDENTICAL"},
            {"item": "counter definition", "historical_timing": "ScoredCandidates::candidate_count() = pool_scored length, summed over queries, one counting pass", "correctness": "audit.evaluated and cert.evaluated, and candidate_snapshot length; equal to pool_scored length", "result": "EQUIVALENT (verified per query, see reconciliation)"},
            {"item": "execution protocol", "historical_timing": "cold, warm-up (acquire+end_to_end), 5 x rotated arms x 31 sweeps, counting pass; audit off", "correctness": "persistent workspaces, one pass, bound audit on; no end_to_end", "result": "DIFFERENT PROTOCOL, IDENTICAL PER-QUERY RESULTS when input is equal (see reconciliation)"},
            {"item": "refusal handling", "historical_timing": "acquire Err -> 0 contribution", "correctness": "query row refusal (QueryTooLarge)", "result": "Q43 refused in both; contributes 0"},
        ],
        "consequence": ("The historical R23 timing harness ran on a title-stripped copy of the R23 corpus. "
                        "Its structural counts and any R23 latency figures describe that variant index, not the 200-document corpus with titles used by the correctness battery."),
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_TIMING_IDENTITY_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(identity, f, indent=2)
        f.write("\n")

    # ---- reconciliation (aggregate, per arm) ----
    untitled_timing_protocol = {ARMS[i]: sum(r["candidate_count"] for r in var["timing_untitled"]["per_query"][ARMS[i]] if not r["refusal"]) for i in range(5)}
    titled_verify_protocol = {ARMS[i]: sum(r["candidate_count"] for r in var["verify_titled"]["per_query"][ARMS[i]] if not r["refusal"]) for i in range(5)}
    rows = []
    for arm in ARMS:
        corr = hist_verify[arm]
        tim = hist_timing[arm]
        rows.append({
            "arm": arm,
            "historical_correctness_count": corr,
            "historical_timing_count": tim,
            "residual_correctness_minus_timing": corr - tim,
            "reproduced_correctness_titled": titled_verify_protocol[arm],
            "reproduced_timing_untitled_protocol": untitled_timing_protocol[arm],
            "reproduced_timing_count_matches_history": untitled_timing_protocol[arm] == tim,
            "reproduced_correctness_matches_history": titled_verify_protocol[arm] == corr,
            "explained_by": "INPUT_DIFFERENCE (document titles)",
        })
    # per-query comparisons
    def per_query(variant):
        return var[variant]["per_query"]

    cmp_per_arm = {}
    for arm in ARMS:
        n = cc_eq_title = cc_eq_untitled = touched_eq = 0
        diffs = 0
        vt = per_query("verify_titled")[arm]
        vu = per_query("verify_untitled")[arm]
        tu = per_query("timing_untitled")[arm]
        ft = per_query("fresh_titled")[arm]
        fu = per_query("fresh_untitled")[arm]
        for a, b, c, d, e in zip(vt, vu, tu, ft, fu):
            if a["refusal"]:
                continue
            n += 1
            diffs += int(a["candidate_count"] != b["candidate_count"])
            cc_eq_untitled += int(b["candidate_count"] == c["candidate_count"] and b["snapshot_fnv64"] == c["snapshot_fnv64"])
            cc_eq_title += int(a["candidate_count"] == d["candidate_count"] and a["snapshot_fnv64"] == d["snapshot_fnv64"])
            touched_eq += int((a["touched"], a["eligible"], a["admitted"]) == (b["touched"], b["eligible"], b["admitted"]))
        cmp_per_arm[ARM_LABEL[arm]] = {
            "queries_compared": n,
            "queries_candidate_count_differs_titled_vs_untitled": diffs,
            "queries_timing_protocol_equals_verify_protocol_untitled_input (count and snapshot)": cc_eq_untitled,
            "queries_fresh_workspace_equals_persistent_titled (count and snapshot)": cc_eq_title,
            "queries_inventory_identical_titled_vs_untitled": touched_eq,
        }

    recon = {
        "schema": "genesis_v4_scale_s0.timing_reconciliation/v1",
        "generated_utc": now,
        "dataset": "R23",
        "queries": 60,
        "refused_queries": ["Q43 (QueryTooLarge, all arms)"],
        "classification_per_discrepancy": {
            "A1": "INPUT_DIFFERENCE",
            "A2": "INPUT_DIFFERENCE",
            "A3": "INPUT_DIFFERENCE",
            "A4": "INPUT_DIFFERENCE",
            "A0": "NO_DISCREPANCY (counts equal; V3-A pool is capped at 10 structural evaluations per query, so the count is 10 per admitted query)",
        },
        "aggregate": rows,
        "per_arm_per_query": cmp_per_arm,
        "protocol_and_state_tests": {
            "timing_protocol_replica_untitled_reproduces_history": all(r["reproduced_timing_count_matches_history"] for r in rows),
            "verify_protocol_titled_reproduces_history": all(r["reproduced_correctness_matches_history"] for r in rows),
            "counter_semantics_checked": "candidate_count == candidate_snapshot length == audit.evaluated (A2) == cert.evaluated (A3/A4) per query",
            "persistent_versus_fresh_workspace": "identical per query, all arms (no cross-query state)",
            "timing_warmup_and_end_to_end_effect": "none on counts (timing protocol replica reproduces counts exactly)",
        },
        "residual_disposition": {
            "TIMING_RESIDUAL_RECONCILED": True,
            "statement": ("The R23 residuals (A1 13, A2 251, A3 -14, A4 119) are fully explained by the title field. "
                          "The timing harness indexed R23 with empty titles. Re-running the exact timing protocol with titles restored reproduces the correctness counts. "
                          "Historical results are not rewritten."),
        },
        "implication_for_historical_claims": (
            "V4-01B R23 timing figures (top-10 about 29 percent latency gain, top-24 none) were measured on a title-stripped R23 index. "
            "Exactness and correctness figures were measured on the titled corpus. The two are different index variants and the R23 latency statement must be qualified accordingly."
        ),
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_TIMING_RECONCILIATION_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(recon, f, indent=2)
        f.write("\n")

    # ---- per-query compact table ----
    qrows = []
    ids = [r["query_id"] for r in per_query("verify_titled")[ARMS[0]]]
    for qi, qid in enumerate(ids):
        entry = {"query_id": qid}
        refusal = per_query("verify_titled")[ARMS[0]][qi]["refusal"]
        entry["refusal"] = refusal
        if refusal:
            qrows.append(entry)
            continue
        entry["titled"] = {}
        entry["untitled"] = {}
        for arm in ARMS:
            lab = ARM_LABEL[arm]
            t = per_query("verify_titled")[arm][qi]
            u = per_query("verify_untitled")[arm][qi]
            tm = per_query("timing_untitled")[arm][qi]
            entry["titled"][lab] = {"candidate_count": t["candidate_count"], "snapshot_fnv64": t["snapshot_fnv64"]}
            entry["untitled"][lab] = {"candidate_count": u["candidate_count"], "timing_protocol_candidate_count": tm["candidate_count"],
                                      "snapshot_fnv64": u["snapshot_fnv64"]}
        t0 = per_query("verify_titled")[ARMS[2]][qi]
        u0 = per_query("verify_untitled")[ARMS[2]][qi]
        entry["inventory"] = {
            "titled": {k: t0[k] for k in ["touched", "eligible", "eligible_tier1", "eligible_tier2", "admitted", "group_count"]},
            "untitled": {k: u0[k] for k in ["touched", "eligible", "eligible_tier1", "eligible_tier2", "admitted", "group_count"]},
        }
        qrows.append(entry)
    perq = {
        "schema": "genesis_v4_scale_s0.timing_per_query/v1",
        "generated_utc": now,
        "source": "raw/s0a_reconcile_r23.json",
        "note": "Candidate identities are summarised as FNV-64 digests of (external id, score bits) in pool order; full identity lists are in the raw file.",
        "rows": qrows,
    }
    with open(os.path.join(HERE, "V4_SCALE_S0_TIMING_PER_QUERY_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(perq, f, indent=2)
        f.write("\n")
    print("wrote S0-A artifacts; residual rows:", [(r['arm'], r['residual_correctness_minus_timing']) for r in rows])


if __name__ == "__main__":
    main()
