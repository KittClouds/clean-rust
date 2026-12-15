"""Score the confirmation run against docs/CONFIRMATION-CONTRACT.md (criteria K1-K7). Written before the run."""
import json, statistics as st, collections
from pathlib import Path
R = Path("results/confirm")
L = lambda n: json.loads((R / n).read_text(encoding="utf-8"))
obs, ok = {}, {}
# K1 exactness
s = L("search.json"); fb = L("fb.json"); sc = L("scope.json")
floor_bad_search = sum(not a["floor_ok"] for r in s["rows"] for a in r["arms"])
fb_exact = [a for r in fb["rows"] for a in r["arms"] if a["arm"] != "fb_approx32"]
fb_bad = sum(not a["same"] for a in fb_exact) + sum(not a["floor_ok"] for a in fb_exact)
sc_exact = [a for r in sc["rows"] for a in r["arms"] if a["arm"] != "fb_postfilter512"]
sc_bad = sum(not a["same"] for a in sc_exact) + sum(not a["floor_ok"] for a in sc_exact)
obs["K1"] = {"search_mismatches": s["mismatches"], "search_floor_violations": floor_bad_search, "fb_exact_failures": fb_bad, "scope_exact_failures": sc_bad,
             "checked_arm_runs": sum(len(r["arms"]) for r in s["rows"]) + len(fb_exact) + len(sc_exact)}
ok["K1"] = s["mismatches"] == 0 and floor_bad_search == 0 and fb_bad == 0 and sc_bad == 0
# K2 First Breath bound
viol = sum(x["row_violations"] for x in fb["specs"]); checks = sum(x["row_checks"] for x in fb["specs"])
live = [x["live_payload_check"] for x in fb["specs"] if x["live_payload_check"]]
obs["K2"] = {"row_checks": checks, "violations": viol, "live": live}
ok["K2"] = viol == 0 and live and all(x["bitwise_equal"] == x["rows_compared"] for x in live)
# K3 persistence
p = L("persist.json")
eng = lambda r, n: next(x for x in r["engines"] if x["engine"] == n)
core_bad = sum(eng(r, n)["wrong_reads"] + eng(r, n)["floor_violations"] for r in p["lifecycle"] for n in ("stateless", "immune", "frontier"))
mot_bad = sum(m["wrong"] + m["floor_violations"] for m in p["motion"])
nonremote = [r for r in p["lifecycle"] if r["regime"] != "remote"]
stale_cells = sum(eng(r, "frontier_stale")["wrong_reads"] > 0 for r in nonremote)
latest_cells = sum(eng(r, "immune_latest")["wrong_reads"] > 0 for r in p["lifecycle"] if r["cadence"] < 1)
steps = p["stale_outsider"]["steps"]
so = steps[-1]["frontier_ok"] and not steps[-1]["stale_ok"]
obs["K3"] = {"core_wrong_or_floor": core_bad, "motion_wrong_or_floor": mot_bad, "motion_reused": sum(m["reused"] for m in p["motion"]),
             "stale_caught_cells": stale_cells, "nonremote_cells": len(nonremote), "latest_caught_cells": latest_cells, "stale_outsider_ok": so}
ok["K3"] = core_bad == 0 and mot_bad == 0 and stale_cells * 2 >= len(nonremote) and latest_cells >= 1 and so
# K4 planner regret
g = collections.defaultdict(lambda: collections.defaultdict(list))
for r in s["rows"]:
    for a in r["arms"]:
        g[(r["spec"], r["e"])][a["arm"]].append(a["ms"])
reg = [st.median(v["planner25"]) / min(st.median(v["relaxed"]), st.median(v["ball"])) for v in g.values()]
rel = [st.median(v["planner25"]) / st.median(v["relaxed"]) for v in g.values()]
obs["K4"] = {"cells": len(reg), "median_regret": st.median(reg), "max_regret": max(reg), "max_over_relaxed": max(rel)}
ok["K4"] = st.median(reg) <= 1.25 and max(rel) <= 2.0
# K5 frontier economy
cells = [r for r in p["lifecycle"] if r["regime"] in ("local", "mixed") and r["e"] == 0.05]
win = sum(eng(r, "frontier")["lifecycle_s"] <= eng(r, "immune")["lifecycle_s"] for r in cells)
obs["K5"] = {"cells": len(cells), "frontier_not_slower": win}
ok["K5"] = win >= 0.75 * len(cells)
# K6 typed
t = L("typed.json")["typed"]["automata"]
obs["K6"] = [{k: a[k] for k in ("automaton", "tasks", "distance_agreement", "dijkstra_states", "astar_states", "beam_bridge_found", "beam_bridge_wanted")} for a in t]
ok["K6"] = all(a["distance_agreement"] == a["tasks"] and a["astar_states"] <= a["dijkstra_states"] and a["beam_bridge_found"] < 0.5 * a["beam_bridge_wanted"] for a in t)
# K7 tests
tl = (R / "tests.log").read_text(encoding="utf-8", errors="replace")
passed = [l for l in tl.splitlines() if l.startswith("test result:")]
obs["K7"] = {"result_lines": passed}
ok["K7"] = bool(passed) and all("FAILED" not in l and " 0 failed" in l for l in passed) and "error" not in tl.lower().replace("error_", "")
out = {"criteria": ok, "observed": obs, "all_passed": all(ok.values())}
(R / "verdict.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
print(json.dumps(out, indent=1))
