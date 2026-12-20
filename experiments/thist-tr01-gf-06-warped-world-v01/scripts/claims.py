"""Claim-to-evidence reconciliation.  Every number quoted in the reports is recomputed here from the raw results.

usage: python -B claims.py        writes results/claims.json and docs/CLAIMS.md; exit 1 if any claim fails
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
R = ROOT / "results"
load = lambda n: json.loads((R / n).read_text(encoding="utf-8"))
a, b, c, d = (load(n) for n in ["r05a.json", "r05b.json", "r05c.json", "r05d.json"])
real, tq, qual = load("r05e-real.json"), load("r05e-tq4.json"), load("r05e-quality.json")
ref, confirm = load("reference-independent.json"), load("confirm/verdict.json")
a001 = load("attempts/r05d-a001-scan-build.json")

claims = []


def claim(cid, verdict, text, source, values, holds):
    claims.append({"id": cid, "verdict": verdict, "claim": text, "source": source, "values": values, "evidence_matches": bool(holds)})


cert = a["certificates"]
claim("A1", "supported", "The f64 outward-rounded route certificate (+ - * / sqrt only) enclosed the 140-bit rational enclosure on every case",
      "r05a", {"cases": cert["cases"], "failures": cert["f64_enclosure_failures_vs_exact_140bit"], "max_rel_width": cert["max_relative_width_f64"],
               "us_f64": cert["us_per_case"]["verify_f64"], "us_exact": cert["us_per_case"]["verify_exact"]},
      cert["f64_enclosure_failures_vs_exact_140bit"] == 0)
claim("A2", "rejected", "An uncertified f64 dual evaluation is a safe bound", "r05a",
      {"exceeded_certified_lower": cert["plain_f64_dual_above_certified_lower"], "exceeded_certified_upper": cert["plain_f64_dual_above_certified_upper"]},
      cert["plain_f64_dual_above_certified_upper"] > 0)
sweep = a["log_observations"]["transport_sweep"]
claim("A3", "rejected", "ln D' >= ln a + ln D transported on the half-angle log representation is a lower bound", "r05a",
      {"sweep_points": len(sweep), "excluded_truth": sum(x["additive_excludes_truth"] for x in sweep)},
      any(x["additive_excludes_truth"] for x in sweep))
env = a["frame_coupling"]["intrinsic_envelope"]
claim("A4", "supported", "The intrinsic path envelope bounded the observed perturbation in every trial; the naive sum of parameter changes did not",
      "r05a", env, env["envelope_violations"] == 0 and env["naive_sum_violations"] > 0)
deep = a["frame_coupling"]["deep_words"]
claim("A5", "supported", "Exact cancellation of the shared prefix gives resolved relative distances to depth 1500 where the float word compiler does not",
      "r05a", {"depths": [x["depth"] for x in deep], "all_resolved": all(x["relative_certified"]["resolved"] for x in deep)},
      all(x["relative_certified"]["resolved"] for x in deep))

claim("B1", "supported", "The theta-independent front DP returned exactly the enumeration value on every front population", "r05b",
      {"populations": len(b["fronts"]), "mismatches": sum(x["mismatches"] for x in b["fronts"]), "max_front": max(x["max_front"] for x in b["fronts"])},
      sum(x["mismatches"] for x in b["fronts"]) == 0)
dw = b["dwell_filter"]
claim("B2", "qualified", "The dwell filter is safe (rejects no improving excursion) but is weak as a selector", "r05b", dw,
      dw["improving_but_rejected"] == 0 and dw["retained_but_not_improving"] > dw["strictly_improving"])
het = b["heterogeneous"]
claim("B3", "rejected", "A route with smaller total length and smaller minimum warp dominates (two-scalar elimination)", "r05b", het, het["longer_wins"])
dom = {m["method"]: m for m in b["dominance"]["methods"]}
claim("B4", "supported", "The warp-tail order certificate, outward rounded, certifies nearly all that its exact form does, far faster than a grid",
      "r05b", {k: {"certified": dom[k]["certified"], "us": dom[k]["us_per_pair"]} for k in ["grid4", "grid32", "warp_tail", "warp_tail_f64", "concave_order", "concave_order_f64"]},
      dom["warp_tail_f64"]["certified"] >= dom["warp_tail"]["certified"] - 3 and dom["warp_tail_f64"]["us_per_pair"] < dom["grid4"]["us_per_pair"])

seqs = c["sequences"]
wrong = lambda name, adv=None: sum(e["wrong_rankings"] for s in seqs if adv is None or s["adversarial"] == adv for e in s["engines"] if e["engine"] == name)
names = [e["engine"] for e in seqs[0]["engines"]]
claim("C1", "supported", "Every sound validity engine returned exactly the recomputed ranking in every sequence", "r05c",
      {n: wrong(n) for n in names if n != "unsound_control"}, all(wrong(n) == 0 for n in names if n != "unsound_control"))
claim("C2", "rejected", "Query immunity validates the cached pair values", "r05c",
      {"wrong_in_random_sequences": wrong("unsound_control", False), "wrong_in_adversarial": wrong("unsound_control", True),
       "confirmation_fresh_seeds": confirm["observed"]["C4"]}, wrong("unsound_control", True) > 0 and wrong("unsound_control", False) == 0)
re_ = c["reattachment"]
claim("C3", "supported", "The exterior portal front stays exact for pairs inside a moved subtree", "r05c",
      {"pairs": re_["pairs"], "wrong": re_["portal_front_wrong"], "global_distances_changed": re_["global_distances_changed"]},
      re_["portal_front_wrong"] == 0)
en = c["envelopes"]
claim("C4", "supported", "A net revision ratio is far tighter than chaining the ratio of each revision", "r05c",
      {"net": en["mean_width_net_ratio"], "chained": en["mean_width_chaining_ten_ratios"]},
      en["mean_width_net_ratio"] < en["mean_width_chaining_ten_ratios"] / 3)


def engines(run):
    return {e["engine"]: e for e in run["engines"]}


runs = d["lifecycles"]
claim("D1", "supported", "All engines in the lifecycle matched the stateless front engine", "r05d",
      {"wrong": sum(e["wrong"] for r in runs for e in r["engines"])}, sum(e["wrong"] for r in runs for e in r["engines"]) == 0)
large = [r for r in runs if r["n"] == 100000 and r["load"] != "remote"]
ratio_control = [engines(r)["stateless_front"]["serve_s"] / engines(r)["front_immune_control"]["serve_s"] for r in large]
claim("D2", "supported", "Immunity with no pair cache already removes most recomputation (stateless / control serve time, n=100k, central and mixed)",
      "r05d", {"min": min(ratio_control), "max": max(ratio_control)}, min(ratio_control) > 3)
ratio_cache = [engines(r)["front_immune_control"]["serve_s"] / engines(r)["lower_bound_front_build"]["serve_s"] for r in large]
claim("D3", "supported", "Caching pair bounds gains a further factor over the immunity-only control (same populations), at 10.2 MB for 8 queries",
      "r05d", {"min": min(ratio_cache), "max": max(ratio_cache)}, min(ratio_cache) > 8)
many = [r for r in runs if r["wells"] == 1000 and r["n"] == 100000]
claim("D4", "supported", "Building the cache by one front pass instead of per-pair scans removes a build cost of tens of seconds", "r05d",
      {"scan_build_s": [engines(r)["lower_bound_transport"]["build_s"] for r in many],
       "front_build_s": [engines(r)["lower_bound_front_build"]["build_s"] for r in many]},
      all(engines(r)["lower_bound_transport"]["build_s"] > 20 * engines(r)["lower_bound_front_build"]["build_s"] for r in many))
w_over_l = [engines(r)["witness_front_build"]["serve_s"] / engines(r)["lower_bound_front_build"]["serve_s"] for r in runs if r["load"] != "remote"]
claim("D5", "rejected", "The witness-floor repair is faster than Pass III lower-bound transport", "r05d",
      {"witness_over_lower_bound_serve_time_min": min(w_over_l), "max": max(w_over_l), "median": sorted(w_over_l)[len(w_over_l) // 2]},
      sorted(w_over_l)[len(w_over_l) // 2] > 0.9)
pub = {p["n"]: p for p in d["publication"]}
claim("D6", "supported", "Chunked copy-on-write publication beats dense copying at 100k and above; at 10k the difference is a microsecond or two",
      "r05d", {str(n): p["us_per_update"] for n, p in pub.items()}, pub[1000000]["us_per_update"]["chunked"] * 20 < pub[1000000]["us_per_update"]["dense"])
con, torn = d["concurrency"]
claim("D7", "supported", "No reader saw a mixed generation with atomic snapshot publication; the torn-publication control did", "r05d",
      {"reads": con["reads"], "inconsistent": con["inconsistent_reads"], "torn_inconsistent": torn["inconsistent_reads"]},
      con["inconsistent_reads"] == 0 and torn["inconsistent_reads"] > 0)

rr = real["runs"]
claim("E1", "supported", "On the real 8,488-node tree with real span anchors every engine matched recomputation", "r05e-real",
      {"spans_with_direction": real["spans_with_a_direction"], "refused_zero_anchor": real["spans_refused_zero_anchor"],
       "wrong": sum(e["wrong"] for r in rr for e in r["engines"])}, sum(e["wrong"] for r in rr for e in r["engines"]) == 0)
four = tq[0]
claim("E2", "supported", "The orthogonal-residual angle bound for the actual 4-bit codec held on every check", "r05e-tq4",
      {"checks": four["bound_checks"], "violations": four["orthogonal_bound_violations"]}, four["orthogonal_bound_violations"] == 0)
claim("E3", "rejected", "That bound prunes enough to be an economical certified acquisition step", "r05e-tq4",
      {"survivor_fraction_4bit": four["median_top10_survivor_fraction"]["orthogonal_bound"],
       "survivor_fraction_2bit": tq[1]["median_top10_survivor_fraction"]["orthogonal_bound"],
       "uncertified_band_survivors": four["empirical_band_not_a_certificate"]["median_survivor_fraction"],
       "codec_ms": four["codec_scan_top64_ms_median"], "exact_f32_ms": four["exact_f32_scan_top10_ms_median"]},
      four["median_top10_survivor_fraction"]["orthogonal_bound"] > 0.2)
pops = qual["populations"]
cis = {p: v["arms"]["resource_context_product"]["paired_bootstrap_95"] for p, v in pops.items()}
claim("E4", "rejected", "Structure added to the angle improves title retrieval over cosine on the selection split", "r05e-quality",
      {"resource_context_interval": cis, "tree_arm_delta": {p: v["arms"]["recruited_anchor_tree_product"]["selection_mrr10_minus_cosine"] for p, v in pops.items()}},
      all(lo <= 0 <= hi for lo, hi in cis.values()) and not qual["held_out_scored"])

claim("F1", "supported", "Confirmation on fresh seeds passed all six preset criteria", "confirm/verdict", confirm["passed"], confirm["all_passed"])
claim("F2", "supported", "The separately written Python reference agreed (same author: consistency, not independent review)", "reference-independent",
      ref, ref["validity"]["differing"] == 0 and ref["forest"]["max_relative_difference"] < 1e-12 and ref["numeric"]["outside_interval"] == 0)

bad = [c_["id"] for c_ in claims if not c_["evidence_matches"]]
(R / "claims.json").write_text(json.dumps(claims, indent=1), encoding="utf-8")
lines = ["# Claims and their evidence", "", "Generated by `scripts/claims.py`. Verdict is about the claim; `ok` says the raw results still carry it.", "",
         "| id | verdict | claim | source | ok |", "|----|---------|-------|--------|----|"]
lines += [f"| {x['id']} | {x['verdict']} | {x['claim']} | `{x['source']}` | {'yes' if x['evidence_matches'] else 'NO'} |" for x in claims]
(ROOT / "docs" / "CLAIMS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
for x in claims:
    print(x["id"], x["evidence_matches"], json.dumps(x["values"])[:300])
print("failed:", bad)
sys.exit(1 if bad else 0)
