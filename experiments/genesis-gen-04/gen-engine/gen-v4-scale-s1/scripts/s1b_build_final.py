"""GEN-V4-SCALE-S1b: build the S1b artifacts from raw/final (C0 clean, C1 stage-timed, C2 physical counters).

Outputs (gen-v4-scale-s1/):
  V4_SCALE_S1B_INPUT_IDENTITY_V01.json
  V4_SCALE_S1B_STAGE_BOUNDARIES_V01.json
  V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json
  V4_SCALE_S1B_WORK_COUNTS_V01.json
  V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json
  V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json
  V4_SCALE_S1B_PARITY_V01.json

Usage: python -I s1b_build_final.py
"""
import datetime
import hashlib
import json
import os

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))   # gen-v4-scale-s1
GEN = os.path.dirname(HERE)                                          # gen-engine
FIN = os.path.join(HERE, "raw", "final")
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
ARMS = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"]
STAGES = ["prefix_parse_and_groups", "posting_traversal_and_winner_accumulation",
          "eligibility_and_candidate_construction", "structural_scoring_bound_and_competition",
          "acquisition_sort", "structural_finish_and_ordering", "flush_and_tail"]
BUILDS = {"c0": "C0_clean", "c1": "C1_stage_timed", "c2": "C2_physical_counters"}


def load(name):
    with open(os.path.join(FIN, name), encoding="utf-8") as f:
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


def arm_of(doc, name):
    return next(a for a in doc["timing"]["arms"] if a["arm"] == name)


def pick(stats, keys):
    return {k: stats[k] for k in keys}


POP = {
    # name: (file stem list per build, replicate count per build)
    "R23_titled": {"c0": ["r23_c0_rep1.json", "r23_c0_rep2.json"], "c1": ["r23_c1_rep1.json", "r23_c1_rep2.json"],
                   "c2": ["r23_c2_rep1.json", "r23_c2_rep2.json"]},
    "S01_titled": {"c0": ["s01_c0.json"], "c1": ["s01_c1.json"], "c2": ["s01_c2.json"]},
    "LONGPROSE_DEV_V01": {"c0": ["longprose_c0.json"], "c1": ["longprose_c1.json"], "c2": ["longprose_c2.json"]},
    "SCALE_10K_RARE_G8": {"c0": ["scale10k_rare_c0.json"], "c1": ["scale10k_rare_c1.json"], "c2": ["scale10k_rare_c2.json"]},
    "SCALE_10K_MODERATE_G8": {"c0": ["scale10k_moderate_c0.json"], "c1": ["scale10k_moderate_c1.json"], "c2": ["scale10k_moderate_c2.json"]},
    "SCALE_10K_MIXED_G8": {"c0": ["scale10k_mixed_c0.json"], "c1": ["scale10k_mixed_c1.json"], "c2": ["scale10k_mixed_c2.json"]},
    "SCALE_10K_UBIQUITOUS_G8": {"c0": ["scale10k_ubiquitous_c0.json"], "c1": ["scale10k_ubiquitous_c1.json"], "c2": ["scale10k_ubiquitous_c2.json"]},
    "SCALE_100K_MIXED_PREFLIGHT": {"c0": ["scale100k_mixed_preflight_c0.json"], "c1": ["scale100k_mixed_preflight_c1.json"], "c2": ["scale100k_mixed_preflight_c2.json"]},
}


def main():
    docs = {p: {b: [load(f) for f in files] for b, files in builds.items()} for p, builds in POP.items()}

    # ---------- input identity ----------
    corpus_path = os.path.join(GEN, "gate4-v02", "selection_v02", "G4V2_CORPUS_V01.json")
    q_path = os.path.join(GEN, "gate4-v02", "questions_v02", "QUESTION_SET_R23_FROZEN.json")
    corpus = json.load(open(corpus_path, encoding="utf-8"))
    questions = json.load(open(q_path, encoding="utf-8"))
    titles = [d.get("title", "") for d in corpus["docs"]]
    texts = [d.get("text", "") for d in corpus["docs"]]
    identity = {
        "schema": "genesis_v4_scale_s1b.input_identity/v1",
        "generated_utc": NOW,
        "R23_titled": {
            "corpus_file": "experiments/genesis-gen-04/gen-engine/gate4-v02/selection_v02/G4V2_CORPUS_V01.json",
            "corpus_file_sha256": sha_file(corpus_path),
            "docs": len(corpus["docs"]),
            "docs_with_nonempty_title": sum(1 for t in titles if t),
            "title_field_sha256": hashlib.sha256("\n".join(titles).encode("utf-8")).hexdigest(),
            "text_field_sha256": hashlib.sha256("\n".join(texts).encode("utf-8")).hexdigest(),
            "question_file_sha256": sha_file(q_path),
            "queries": len(questions["questions"]),
            "query_id_text_sha256": hashlib.sha256("\n".join(f"{q['query_id']}\t{q['query_text']}" for q in questions["questions"]).encode("utf-8")).hexdigest(),
            "passage_digest_fnv64_recorded_by_harness": docs["R23_titled"]["c0"][0]["input"]["passage_digest_fnv64"],
            "titled_docs_in_harness": docs["R23_titled"]["c0"][0]["input"]["titled_docs"],
            "ordering": "file order; passage id = index",
            "loader": "titles and texts read from the same file as the correctness verifier (v4_01b_verify.rs docs_of)",
            "Q43": "QueryTooLarge refusal preserved; counted as refused in all arms",
        },
        "populations": {p: {"passage_digest_fnv64": {b: [d["input"]["passage_digest_fnv64"] for d in docs[p][b]] for b in docs[p]},
                            "docs": docs[p]["c0"][0]["input"]["docs"],
                            "queries": docs[p]["c0"][0]["input"]["queries"],
                            "meta": docs[p]["c0"][0]["meta"]} for p in POP},
        "build_identity": {
            "source_tree": "experiments/genesis-gen-04/gen-engine-scale-s1b-bound (V4-01B tree a71af90d… plus S1b feature-gated marks and counters; no change when features are off)",
            "C0": "default features (no s1_timers, no s1_counters)",
            "C1": "--features s1_timers",
            "C2": "--features s1_counters",
            "outputs_identical_across_builds": "checked per query in V4_SCALE_S1B_PARITY_V01.json",
        },
        "historical_title_stripped_not_merged": "gen-engine/gen-v4-01b/raw/timing/timing_r23.json (title-stripped, unchanged)",
    }
    dump(identity, "V4_SCALE_S1B_INPUT_IDENTITY_V01.json")

    # ---------- parity across builds (per query retrieval digests) ----------
    parity = {"schema": "genesis_v4_scale_s1b.parity/v1", "generated_utc": NOW, "populations": {}, "all_equal": True}
    for p in POP:
        c0 = docs[p]["c0"]
        res = {"rows_compared": 0, "mismatched_rows": 0, "arms": {}}
        for arm in ARMS:
            rows = {b: [r for d in docs[p][b] for r in arm_of(d, arm)["counting_pass_rows"]] for b in ("c0", "c1", "c2")}
            n = len(rows["c0"])
            mism = 0
            for i in range(n):
                a = rows["c0"][i]
                for b in ("c1", "c2"):
                    x = rows[b][i]
                    keys = ("snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count")
                    if any(a[k] != x[k] for k in keys):
                        mism += 1
            res["rows_compared"] += n
            res["mismatched_rows"] += mism
            res["arms"][arm] = {"rows": n, "mismatched_rows_c1_or_c2_vs_c0": mism}
        parity["populations"][p] = res
        if res["mismatched_rows"]:
            parity["all_equal"] = False
    dump(parity, "V4_SCALE_S1B_PARITY_V01.json")

    # ---------- work counts (C2 build) ----------
    work = {"schema": "genesis_v4_scale_s1b.work_counts/v1", "generated_utc": NOW, "populations": {},
            "coordinates": "P posting visits; T touched first-events; H occupied slots; W winner updates; E eligible; A admitted; R structural attempts (exhaustive arm None-branch only); F structural exclusions (None-branch only); S scored",
            "not_measured": "R and F for A3/A4 (competitive scheduler) are not exported by this harness; candidate counts S are."}
    for p in POP:
        pop = {}
        for arm in ARMS:
            rows = arm_of(docs[p]["c2"][0], arm)["counting_pass_rows"]
            if len(docs[p]["c2"]) > 1:
                other = arm_of(docs[p]["c2"][1], arm)["counting_pass_rows"]
                assert [{k: v for k, v in r.items() if k != "counters"} for r in rows] == [{k: v for k, v in r.items() if k != "counters"} for r in other], "counting pass differs between replicates"
                assert [r.get("counters") for r in rows] == [r.get("counters") for r in other], "counters differ between replicates"
            # a refused query (candidate_count 0, empty snapshot, no menu) runs no acquisition; its engine
            # diagnostic fields are stale from the previous query, so it is excluded from every sum
            ok = [r for r in rows if "counters" in r and not (r["candidate_count"] == 0 and r["snapshot_fnv64"] == 0 and r["menu_len"] == 0)]
            def tot(k):
                return sum(r["counters"][k] for r in ok)
            E = tot("E_eligible")
            A = tot("A_admitted")
            S = tot("S_scored")
            pop[arm] = {
                "queries": len(ok),
                "replicates_identical_counting_pass": len(docs[p]["c2"]) > 1,
                "P": tot("P_posting_visits"), "T": tot("T_touched_first"), "H": tot("H_occupied_slots"),
                "W": tot("W_winner_updates"), "E": E, "A": A, "S": S,
                "R_structural_attempts": tot("R_structural_attempts") if arm in ARMS[:3] else "NOT_MEASURED",
                "F_structural_excluded": tot("F_structural_excluded") if arm in ARMS[:3] else "NOT_MEASURED",
                "W_additive_accumulations": tot("W_additive_accumulations"),
                "W_max_replacements": tot("W_max_replacements"),
                "W_initial_max_assignments": tot("W_initial_max_assignments"),
                "groups": tot("groups"), "singleton_groups": tot("singleton_groups"),
                "singleton_posting_visits": tot("singleton_posting_visits"),
                "derived": {
                    "T_over_N": (tot("T_touched_first") / (len(ok) * docs[p]["c0"][0]["input"]["docs"])) if ok else None,
                    "A_over_E": (A / E) if E else None,
                    "H_over_W": (tot("H_occupied_slots") / tot("W_winner_updates")) if tot("W_winner_updates") else None,
                    "singleton_posting_fraction": (tot("singleton_posting_visits") / tot("P_posting_visits")) if tot("P_posting_visits") else None,
                },
            }
        work["populations"][p] = pop
    dump(work, "V4_SCALE_S1B_WORK_COUNTS_V01.json")

    # ---------- stage measurements (C1 build) ----------
    def arms_summary(doc, with_stage):
        out = {}
        for arm in ARMS:
            a = arm_of(doc, arm)
            entry = {
                "acquire": pick(a["acquire"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                "end_to_end": pick(a["end_to_end"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                "select_menu": pick(a["select_menu"], ["p50_us", "p95_us", "p99_us", "mean_us"]),
                "pack": pick(a["pack"], ["p50_us", "p95_us", "p99_us", "mean_us"]),
                "cold_first_query_us": a["cold_first_query_us"],
                "candidate_count_sum": a["candidate_count_sum"],
                "acquire_repeat_p50_us": a["acquire_repeat_p50_us"],
            }
            if with_stage and a.get("stage_totals_us"):
                st = a["stage_totals_us"]
                entry["stage_absolute_us_per_sample"] = {s: pick(st[s], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]) for s in STAGES}
                entry["stage_paired_share_of_acquire"] = {s: pick(st[s + "_paired_share_of_acquire"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]) for s in STAGES}
                entry["unassigned_paired_share_of_acquire"] = pick(st["unassigned_paired_share_of_acquire"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"])
            out[arm] = entry
        return out

    stage_m = {"schema": "genesis_v4_scale_s1b.stage_measurements/v1", "generated_utc": NOW,
               "method": "Stage shares are computed per paired sample (interval divided by that sample's acquisition time) and then summarized; absolute values are per-sample interval distributions. Intervals are mutually exclusive consecutive marks; unassigned time is the per-sample remainder.",
               "source_build": "C1 (stage-timed); clean end-to-end reference is C0 in V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json",
               "populations": {p: arms_summary(docs[p]["c1"][0], True) for p in POP},
               "not_measured": ["sub-stage split inside posting traversal and accumulation",
                                "allocation calls and bytes (counting allocator not enabled in the S1b harness)",
                                "hardware counters (see V4_SCALE_S1B_HARDWARE_CONTEXT_V01.json)"]}
    dump(stage_m, "V4_SCALE_S1B_STAGE_MEASUREMENTS_V01.json")

    # ---------- stage boundaries ----------
    bounds = {"schema": "genesis_v4_scale_s1b.stage_boundaries/v1", "generated_utc": NOW,
              "marks": [
                  {"mark": 0, "where": "search_into_impl entry", "source": "src/direct_runtime.rs search_into_impl: scratch.s1_mark_start()"},
                  {"mark": 1, "where": "before the posting accumulation loop", "source": "src/direct_runtime.rs search_into_impl: s1_mark(1)"},
                  {"mark": 2, "where": "after accumulation, before v3_build_pool", "source": "src/direct_runtime.rs search_into_impl: s1_mark(2)"},
                  {"mark": 3, "where": "before bound and scoring setup (BoundAudit reset)", "source": "src/direct_runtime.rs search_into_impl: s1_mark(3)"},
                  {"mark": 4, "where": "after structural or competitive scoring, before rank-key sorting", "source": "src/direct_runtime.rs search_into_impl: s1_mark(4)"},
                  {"mark": 5, "where": "after the pool sort, before v3_finish_scoring", "source": "src/direct_runtime.rs search_into_impl: s1_mark(5)"},
                  {"mark": 6, "where": "after v3_finish_scoring, before flush", "source": "src/direct_runtime.rs search_into_impl: s1_mark(6)"},
                  {"mark": 7, "where": "after flush", "source": "src/direct_runtime.rs search_into_impl: s1_mark(7)"}],
              "stages": [{"name": STAGES[i], "interval": f"mark{i} -> mark{i+1}"} for i in range(7)],
              "harness_level": {"select_menu": "Instant around ScoredCandidates::select_menu", "pack": "Instant around SelectedMenu::pack",
                                "acquire": "Instant around acquire_score plus candidate_count"},
              "mapping_to_directive_stages": {
                  "query parsing and group construction": STAGES[0],
                  "workspace preparation and reset": "inside stage 0 (reset of touched and scratch fields) and stage 1 (first-touch reset, not separable)",
                  "posting traversal and accumulation": STAGES[1] + " (combined: not separable without per-posting timers)",
                  "eligibility and candidate construction": STAGES[2],
                  "acquisition sorting and truncation": STAGES[4] + " (truncation is inside stage 2/5, not separated)",
                  "structural evaluation": STAGES[3],
                  "final ranking": STAGES[5],
                  "menu selection": "harness-level select_menu",
                  "packing and delivery": "harness-level pack"},
              "not_separated": ["workspace reset versus group construction", "posting traversal versus accumulation", "truncation versus sort"]}
    dump(bounds, "V4_SCALE_S1B_STAGE_BOUNDARIES_V01.json")

    # ---------- instrumentation overhead ----------
    over = {"schema": "genesis_v4_scale_s1b.instrumentation_overhead/v1", "generated_utc": NOW,
            "method": "Same harness and protocol in three builds (C0, C1, C2). Differences are C1 minus C0 and C2 minus C0 on the same population and arm, with replicate ranges reported.",
            "populations": {}}
    for p in POP:
        over["populations"][p] = {}
        for arm in ARMS:
            per = {}
            for b in ("c0", "c1", "c2"):
                reps = [arm_of(d, arm) for d in docs[p][b]]
                per[b] = {
                    "acquire_p50_us": [r["acquire"]["p50_us"] for r in reps],
                    "acquire_p95_us": [r["acquire"]["p95_us"] for r in reps],
                    "acquire_p99_us": [r["acquire"]["p99_us"] for r in reps],
                    "end_to_end_p50_us": [r["end_to_end"]["p50_us"] for r in reps],
                    "end_to_end_p95_us": [r["end_to_end"]["p95_us"] for r in reps],
                    "end_to_end_p99_us": [r["end_to_end"]["p99_us"] for r in reps],
                    "replicates": len(reps),
                }
            c0a = per["c0"]["acquire_p50_us"][0]
            diff = lambda b: {
                "acquire_p50_diff_us": per[b]["acquire_p50_us"][0] - c0a,
                "acquire_p50_diff_pct": 100.0 * (per[b]["acquire_p50_us"][0] - c0a) / c0a,
                "acquire_p95_diff_us": per[b]["acquire_p95_us"][0] - per["c0"]["acquire_p95_us"][0],
                "end_to_end_p50_diff_us": per[b]["end_to_end_p50_us"][0] - per["c0"]["end_to_end_p50_us"][0],
                "end_to_end_p50_diff_pct": 100.0 * (per[b]["end_to_end_p50_us"][0] - per["c0"]["end_to_end_p50_us"][0]) / per["c0"]["end_to_end_p50_us"][0],
            }
            spread = None
            if len(per["c0"]["acquire_p50_us"]) > 1:
                v = per["c0"]["acquire_p50_us"]
                spread = {"c0_replicate_p50_spread_us": max(v) - min(v), "c0_replicate_p50_spread_pct": 100.0 * (max(v) - min(v)) / min(v)}
            over["populations"][p][arm] = {"per_build": per, "C1_minus_C0": diff("c1"), "C2_minus_C0": diff("c2"),
                                           "c0_replicate_spread": spread}
    over["result"] = "INSTRUMENTATION_OVERHEAD_CHARACTERIZED (descriptive, single host; replicate spread is the noise floor where available; single-replicate populations have no measured noise floor)"
    dump(over, "V4_SCALE_S1B_INSTRUMENTATION_OVERHEAD_V01.json")

    # ---------- R23 titled baseline (C0 clean, two replicates) ----------
    base = {"schema": "genesis_v4_scale_s1b.r23_titled_baseline/v1", "generated_utc": NOW,
            "classification": "TITLED_R23_BASELINE (C0 clean build; two replicates; rotated arms; 5 repeats x 31 sweeps)",
            "arms": {}}
    hist = json.load(open(os.path.join(GEN, "gen-v4-01b", "raw", "timing", "timing_r23.json"), encoding="utf-8"))["timing"]
    hist_arms = {a["arm"]: a for a in hist["arms"]}
    for arm in ARMS:
        reps = [arm_of(d, arm) for d in docs["R23_titled"]["c0"]]
        base["arms"][arm] = {
            "replicate_1": {"acquire": pick(reps[0]["acquire"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                            "end_to_end": pick(reps[0]["end_to_end"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                            "cold_first_query_us": reps[0]["cold_first_query_us"]},
            "replicate_2": {"acquire": pick(reps[1]["acquire"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                            "end_to_end": pick(reps[1]["end_to_end"], ["p50_us", "p95_us", "p99_us", "mean_us", "n"]),
                            "cold_first_query_us": reps[1]["cold_first_query_us"]},
            "candidate_count_sum": reps[0]["candidate_count_sum"],
            "delivery": "menu and pack identical across arms; competitive arms return scalar prefixes; matched-delivery performance not claimed",
        }
    base["historical_title_stripped_reference_NOT_MERGED"] = {
        "source": "gen-engine/gen-v4-01b/raw/timing/timing_r23.json",
        "classification": "TITLE_STRIPPED_R23_HISTORICAL",
        "arms": {a: {"acquire_p50_us": v["acquire"]["p50_us"], "end_to_end_p50_us": v["end_to_end"]["p50_us"],
                     "structurally_scored_per_sweep": v["structurally_scored_per_sweep"]} for a, v in hist_arms.items()},
    }
    dump(base, "V4_SCALE_S1B_R23_TITLED_BASELINE_V01.json")

    print("S1b final artifacts written; retrieval parity all equal:", parity["all_equal"])


if __name__ == "__main__":
    main()
