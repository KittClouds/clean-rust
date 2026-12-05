"""GEN-V4-SCALE-S1b: build the S1b artifacts from the raw timing outputs.

Inputs (raw/timing/):
  s1b_r23_c0_rep{1,2}.json, s1b_r23_c1_rep{1,2}.json
  s1b_scale_{rare,moderate,mixed,ubiquitous}_{c0,c1}.json
Historical references (read-only, NOT merged with the new titled measurements):
  ../gen-v4-01b/raw/timing/timing_r23.json   (title-stripped R23)
  ../gen-v4-01b/raw/v4_01b_verify_final.json (titled R23 correctness battery)
  raw/s0c_work_r23.json                       (S0 titled work counters, A0-A2)

Outputs (gen-v4-scale-s1/):
  V4_SCALE_S1B_INPUT_IDENTITY_V01.json
  V4_SCALE_S1B_STAGE_BOUNDARIES_V01.json
  V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json
  V4_SCALE_S1B_WORK_COUNTS_V01.json
  V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json
  V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json

Usage: python -I s1b_build_artifacts.py
"""
import datetime
import hashlib
import json
import os
import statistics

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GEN = os.path.dirname(HERE)
TIM = os.path.join(HERE, "raw", "timing")
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
ARMS = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"]
STAGES = ["prefix_parse_and_groups", "posting_traversal_and_winner_accumulation",
          "eligibility_and_candidate_construction", "structural_scoring_bound_and_competition",
          "acquisition_sort", "structural_finish_and_ordering", "flush_and_tail"]


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def dump(obj, name):
    with open(os.path.join(HERE, name), "w", encoding="utf-8", newline="\n") as f:
        json.dump(obj, f, indent=2)
        f.write("\n")


def sha_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


def fnv_passages(docs):
    h = 0xcbf29ce484222325
    for t, x in docs:
        for b in t.encode() + bytes([0x1F]) + x.encode() + bytes([0x1E]):
            h ^= b
            h = (h * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def arm_stats(t, arm_name):
    arm = next(a for a in t["arms"] if a["arm"] == arm_name)
    return arm


def regime_block(build_docs):
    """build_docs: list of (label, c0_doc, c1_doc or None) -> summary per arm."""
    out = {}
    return out


def summarize_arm(arm, marks):
    d = {
        "cold_first_query_us": arm["cold_first_query_us"],
        "acquire": arm["acquire"], "end_to_end": arm["end_to_end"],
        "select_menu": arm["select_menu"], "pack": arm["pack"],
        "acquire_repeat_p50_us": arm["acquire_repeat_p50_us"],
        "candidate_count_sum": arm["candidate_count_sum"],
    }
    if marks and arm.get("stage_totals_us"):
        st = arm["stage_totals_us"]
        d["stage_absolute_us"] = {s: st[s] for s in STAGES}
        d["stage_paired_share_of_acquire"] = {s: st[s + "_paired_share_of_acquire"] for s in STAGES}
        d["unassigned_paired_share_of_acquire"] = st["unassigned_paired_share_of_acquire"]
    return d


def main():
    # ---------- R23 (titled) replicates ----------
    c0 = [load(os.path.join(TIM, f"s1b_r23_c0_rep{r}.json")) for r in (1, 2)]
    c1 = [load(os.path.join(TIM, f"s1b_r23_c1_rep{r}.json")) for r in (1, 2)]
    corpus_path = os.path.join(GEN, "gate4-v02", "selection_v02", "G4V2_CORPUS_V01.json")
    q_path = os.path.join(GEN, "gate4-v02", "questions_v02", "QUESTION_SET_R23_FROZEN.json")
    corpus = load(corpus_path)
    questions = load(q_path)
    docs = [(d.get("title", ""), d.get("text", "")) for d in corpus["docs"]]
    qtexts = [(q["query_id"], q["query_text"]) for q in questions["questions"]]
    py_digest = fnv_passages(docs)

    # ---------- input identity ----------
    identity = {
        "schema": "genesis_v4_scale_s1b.input_identity/v1",
        "generated_utc": NOW,
        "corpus": {"path": "experiments/genesis-gen-04/gen-engine/gate4-v02/selection_v02/G4V2_CORPUS_V01.json",
                   "file_sha256": sha_file(corpus_path), "docs": len(docs),
                   "docs_with_nonempty_title": sum(1 for t, _ in docs if t),
                   "title_field_sha256": hashlib.sha256("\n".join(t for t, _ in docs).encode("utf-8")).hexdigest(),
                   "text_field_sha256": hashlib.sha256("\n".join(x for _, x in docs).encode("utf-8")).hexdigest(),
                   "document_order": "index order as in file; passage id = index"},
        "questions": {"path": "experiments/genesis-gen-04/gen-engine/gate4-v02/questions_v02/QUESTION_SET_R23_FROZEN.json",
                      "file_sha256": sha_file(q_path), "count": len(qtexts),
                      "query_id_and_text_sha256": hashlib.sha256("\n".join(f"{a}\t{b}" for a, b in qtexts).encode("utf-8")).hexdigest(),
                      "order": "file order"},
        "passage_digest_fnv64": {"python_recomputed": py_digest,
                                 "timing_harness_c0": c0[0]["input"]["passage_digest_fnv64"],
                                 "timing_harness_c1": c1[0]["input"]["passage_digest_fnv64"],
                                 "equal": py_digest == c0[0]["input"]["passage_digest_fnv64"] == c1[0]["input"]["passage_digest_fnv64"]},
        "correctness_verifier_input": "v4_01b_verify.rs docs_of reads title and text from the same corpus file; S0-A verified the same document set with titles (verify_titled reproduces the verifier counts)",
        "scoring_and_index_configuration": {
            "constructors": ["V3Config::v3_a()", "V3Config::v3_ab()", "V3Config::v3_ab() with structural_depth = usize::MAX"],
            "multi_field": True, "acquisition_capacity": 150, "menu_depth": 24,
            "delivery_budget": {"items": 24, "bytes": 32768, "tokens": 1500},
            "competitive_k": {"A3": 10, "A4": 24}, "bound_contract": "V4-01B-BC-02 (inventory-relative)",
        },
        "timing_build_identity": {"c0": "gen-engine-scale-s1b-bound, default features (no s1_timers)",
                                  "c1": "gen-engine-scale-s1b-bound, --features s1_timers"},
        "titled_vs_historical": "Historical V4-01B R23 timing used title-stripped passages (src/bin/v4_01b_timing.rs:156-159). These measurements use the titled corpus and are not merged with it.",
    }
    dump(identity, "V4_SCALE_S1B_INPUT_IDENTITY_V01.json")

    # ---------- work counts ----------
    s0 = load(os.path.join(GEN, "gen-v4-scale-s0", "raw", "s0c_work_r23.json")) if os.path.exists(os.path.join(GEN, "gen-v4-scale-s0", "raw", "s0c_work_r23.json")) else None
    if s0 is None:
        s0 = load(os.path.join(GEN, "gen-v4-scale-s0", "raw", "s0c_work_r23.json"))
    verify = load(os.path.join(GEN, "gen-v4-01b", "raw", "v4_01b_verify_final.json"))["batteries"]["R23"]
    verify_counts = {a: sum(len(r[k]["snapshot"]) for r in verify if not r.get("refusal"))
                     for a, k in zip(ARMS[:3], ["A0", "A1", "A2"])}
    verify_counts["A3_competitive_k10"] = sum(r["A3"]["cert"]["evaluated"] for r in verify if not r.get("refusal"))
    verify_counts["A4_competitive_k24"] = sum(r["A4"]["cert"]["evaluated"] for r in verify if not r.get("refusal"))
    s1_counts = {a["arm"]: a["candidate_count_sum"] for a in c0[0]["timing"]["arms"]}
    work = {
        "schema": "genesis_v4_scale_s1b.work_counts/v1",
        "generated_utc": NOW,
        "dataset": "R23_titled",
        "per_arm_candidate_count_sum_titled_timing": s1_counts,
        "per_arm_candidate_count_sum_verifier_titled": verify_counts,
        "agree": all(s1_counts[a] == verify_counts[a] for a in ARMS),
        "per_query_candidate_counts_c0_rep1": {a["arm"]: a["candidate_count_per_query"] for a in c0[0]["timing"]["arms"]},
        "S0_physical_coordinates_A0_A2_from_work_probe": {
            a["arm"]: {"P_posting_visits": sum(r["counters"]["posting_visits"] for r in a["rows"] if not r.get("refusal")),
                       "W_winner_updates": sum(r["counters"]["winner_updates"] for r in a["rows"] if not r.get("refusal")),
                       "H_occupied_slots": sum(r["counters"]["occupied_slots"] for r in a["rows"] if not r.get("refusal"))}
            for a in s0["arms"]},
        "not_measured_in_S1b": ["per-candidate identity lists (S1a parity covers identity equality)", "R/F split for A3/A4 beyond candidate counts"],
        "allocation": "NOT_MEASURED in S1b: the S1b harness does not run the counting allocator. Historical V4-01B allocation counts (title-stripped) are not re-reported here.",
    }
    dump(work, "V4_SCALE_S1B_WORK_COUNTS_V01.json")

    # ---------- R23 titled baseline (C0) ----------
    base_arms = []
    for i, arm_name in enumerate(ARMS):
        reps = [arm_stats(t["timing"], arm_name) for t in c0]
        base_arms.append({
            "arm": arm_name,
            "replicate_1": summarize_arm(reps[0], False),
            "replicate_2": summarize_arm(reps[1], False),
            "acquire_p50_us_replicates": [r["acquire"]["p50_us"] for r in reps],
            "end_to_end_p50_us_replicates": [r["end_to_end"]["p50_us"] for r in reps],
            "pooled_acquire_p50_us": statistics.median([r["acquire"]["p50_us"] for r in reps]),
        })
    hist = load(os.path.join(GEN, "gen-v4-01b", "raw", "timing", "timing_r23.json"))["timing"]
    hist_map = {a["arm"]: {"acquire_p50_us": a["acquire"]["p50_us"], "end_to_end_p50_us": a["end_to_end"]["p50_us"],
                           "structurally_scored_per_sweep": a["structurally_scored_per_sweep"]} for a in hist["arms"]}
    baseline = {
        "schema": "genesis_v4_scale_s1b.r23_titled_baseline/v1",
        "generated_utc": NOW,
        "classification": "TITLED_R23_BASELINE (C0 clean build, two replicates, rotated arms, 5 x 31 sweeps)",
        "arms": base_arms,
        "historical_title_stripped_reference_NOT_MERGED": {
            "source": "gen-engine/gen-v4-01b/raw/timing/timing_r23.json",
            "classification": "TITLE_STRIPPED_R23_HISTORICAL",
            "arms": hist_map,
        },
        "delivery_note": "Competitive arms return scalar prefixes. Delivery is measured with the same menu and pack path for every arm; matched-delivery performance is not claimed.",
    }
    dump(baseline, "V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json")

    # ---------- stage measurements (C1 builds, all datasets) ----------
    datasets = {
        "R23_titled": {"c0": c0, "c1": c1},
    }
    for regime in ("rare", "moderate", "mixed", "ubiquitous"):
        datasets[f"SCALE_10K_{regime.upper()}_G8"] = {
            "c0": [load(os.path.join(TIM, f"s1b_scale_{regime}_c0.json"))],
            "c1": [load(os.path.join(TIM, f"s1b_scale_{regime}_c1.json"))],
        }
    stage_out = {}
    overhead_out = {}
    for name, builds in datasets.items():
        stage_out[name] = {}
        overhead_out[name] = {}
        for arm_name in ARMS:
            c1_arms = [arm_stats(t["timing"], arm_name) for t in builds["c1"]]
            c0_arms = [arm_stats(t["timing"], arm_name) for t in builds["c0"]]
            stage_out[name][arm_name] = summarize_arm(c1_arms[0], True)
            overhead_out[name][arm_name] = {
                "c0_acquire_p50_us": [a["acquire"]["p50_us"] for a in c0_arms],
                "c1_acquire_p50_us": [a["acquire"]["p50_us"] for a in c1_arms],
                "c0_acquire_p95_us": [a["acquire"]["p95_us"] for a in c0_arms],
                "c1_acquire_p95_us": [a["acquire"]["p95_us"] for a in c1_arms],
                "c0_end_to_end_p50_us": [a["end_to_end"]["p50_us"] for a in c0_arms],
                "c1_end_to_end_p50_us": [a["end_to_end"]["p50_us"] for a in c1_arms],
                "c0_end_to_end_p95_us": [a["end_to_end"]["p95_us"] for a in c0_arms],
                "c1_end_to_end_p95_us": [a["end_to_end"]["p95_us"] for a in c1_arms],
                "acquire_p50_difference_c1_minus_c0_us": c1_arms[0]["acquire"]["p50_us"] - c0_arms[0]["acquire"]["p50_us"],
                "acquire_p95_difference_c1_minus_c0_us": c1_arms[0]["acquire"]["p95_us"] - c0_arms[0]["acquire"]["p95_us"],
                "end_to_end_p50_difference_c1_minus_c0_us": c1_arms[0]["end_to_end"]["p50_us"] - c0_arms[0]["end_to_end"]["p50_us"],
                "acquire_repeat_p50_range_c0_us": [min(c0_arms[0]["acquire_repeat_p50_us"]), max(c0_arms[0]["acquire_repeat_p50_us"])],
                "acquire_repeat_p50_range_c1_us": [min(c1_arms[0]["acquire_repeat_p50_us"]), max(c1_arms[0]["acquire_repeat_p50_us"])],
                "replicates_available": {"c0": len(builds["c0"]), "c1": len(builds["c1"])},
            }
    meas = {
        "schema": "genesis_v4_scale_s1b.stage_measurements/v1",
        "generated_utc": NOW,
        "method": ("Stage shares are computed per paired sample (stage interval divided by that sample's acquisition time), then summarized. "
                   "Stage absolute times are per-sample interval medians. Stages are mutually exclusive consecutive intervals between marks; unassigned time is the per-sample remainder."),
        "classification": "C1 stage-timed build; overhead reported separately",
        "datasets": stage_out,
        "not_measured": ["sub-stage split inside posting traversal and accumulation (not separable without per-posting timing)",
                         "allocation calls and bytes in this harness", "hardware counters"],
    }
    dump(meas, "V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json")
    boundaries = {
        "schema": "genesis_v4_scale_s1b.stage_boundaries/v1",
        "generated_utc": NOW,
        "marks": [
            {"mark": 0, "where": "search_into_impl entry (after out_ids clear); scratch.s1_mark_start()", "source": "src/direct_runtime.rs: search_into_impl"},
            {"mark": 1, "where": "before the posting accumulation loop", "source": "src/direct_runtime.rs: search_into_impl, accumulation loop start"},
            {"mark": 2, "where": "after accumulation, before the V3 candidate construction call (v3_build_pool)", "source": "src/direct_runtime.rs: search_into_impl"},
            {"mark": 3, "where": "before the bound and structural scoring setup (BoundAudit reset)", "source": "src/direct_runtime.rs: search_into_impl"},
            {"mark": 4, "where": "after structural/competitive scoring and multiplier setup, before the rank-key selection", "source": "src/direct_runtime.rs: search_into_impl (match competitive_k)"},
            {"mark": 5, "where": "after the pool sort, before v3_finish_scoring", "source": "src/direct_runtime.rs: search_into_impl"},
            {"mark": 6, "where": "after v3_finish_scoring, before flush", "source": "src/direct_runtime.rs: search_into_impl"},
            {"mark": 7, "where": "after flush, before select_menu_from_scored", "source": "src/direct_runtime.rs: search_into_impl"},
        ],
        "stages": [
            {"name": STAGES[0], "interval": "mark0 -> mark1"},
            {"name": STAGES[1], "interval": "mark1 -> mark2"},
            {"name": STAGES[2], "interval": "mark2 -> mark3"},
            {"name": STAGES[3], "interval": "mark3 -> mark4"},
            {"name": STAGES[4], "interval": "mark4 -> mark5"},
            {"name": STAGES[5], "interval": "mark5 -> mark6"},
            {"name": STAGES[6], "interval": "mark6 -> mark7"},
        ],
        "harness_level_stages": {"select_menu": "Instant around ScoredCandidates::select_menu", "pack": "Instant around SelectedMenu::pack", "acquire": "Instant around acquire_score plus candidate_count"},
        "not_separately_marked": "the menu-selection block inside search_into_impl runs only when run_menu is set; the acquisition path in this harness does not set it",
    }
    dump(boundaries, "V4_SCALE_S1B_STAGE_BOUNDARIES_V01.json")
    overhead = {
        "schema": "genesis_v4_scale_s1b.instrumentation_overhead/v1",
        "generated_utc": NOW,
        "method": "C0 (no stage marks) and C1 (stage marks) builds of the same harness, run in the same sequential matrix on the same host.",
        "datasets": overhead_out,
        "caveat": ("Replicate counts differ by dataset: titled R23 has two replicates per build; SCALE has one per build. "
                   "Differences smaller than the replicate range or the C0 run-to-run spread are not overhead evidence."),
        "result": "INSTRUMENTATION_OVERHEAD_CHARACTERIZED (descriptive, single-host)",
    }
    dump(overhead, "V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json")
    print("S1b artifacts written; R23 counts agree:", work["agree"], "identity equal:", identity["passage_digest_fnv64"]["equal"])


if __name__ == "__main__":
    main()
