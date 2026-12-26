"""The specification quotes results of earlier Python experiments. Their code was not delivered and was not found on
this machine, so they cannot be rerun. This script sets each quoted figure beside the native gate that asks the same
question, and rebuilds two of the experiments where the quoted numbers pin the population down well enough.
Usage: inherited.py gates.json"""
import itertools, json, random, sys
G = {g["gate"]: g["measured"] for g in json.load(open(sys.argv[1], encoding="utf-8"))["gates"]}

def identification(worlds, tests, runs, seed):
    """Binary tests of unit cost must name the world. Best adaptive worst case against best fixed set."""
    r, done, adaptive, fixed = random.Random(seed), 0, 0, 0
    for _ in range(runs):
        t = [r.getrandbits(worlds) for _ in range(tests)]
        full = (1 << worlds) - 1; memo = {}
        def cost(s):
            if s & (s - 1) == 0: return 0
            if s not in memo:
                memo[s] = 99
                memo[s] = min([1 + max(cost(s & x), cost(s & ~x)) for x in t if s & x and s & ~x], default=99)
            return memo[s]
        a = cost(full)
        if a >= 99: continue
        for k in range(1, tests + 1):
            if any(len({tuple(x >> w & 1 for x in c) for w in range(worlds)}) == worlds for c in itertools.combinations(t, k)): break
        done += 1; adaptive += a; fixed += k
    return done, adaptive, fixed

scan = [dict(worlds=w, tests=m, identifiable=d, adaptive=a, fixed=f) for w in (6, 7, 8) for m in (7, 8, 9, 10) for d, a, f in [identification(w, m, 300, 5)]]
near = min(scan, key=lambda x: abs(x["identifiable"] - 293) + abs(x["adaptive"] - 889) / 4 + abs(x["fixed"] - 1127) / 4)

def track(steps, seed, runs):
    """Four hidden bits, parity probes, at most one wrong reading and one move to anywhere. How often is a bit open?"""
    r, still, total = random.Random(seed), 0, 0
    par = lambda v: bin(v).count("1") & 1
    for _ in range(runs):
        x, lied, moved = r.randrange(16), False, False
        now = {(s, 0, 0) for s in range(16)}
        for _ in range(steps):
            m = r.randrange(1, 16); o = par(m & x)
            if not lied and r.random() < .08: lied, o = True, 1 - o
            now = {(s, f + (par(m & s) != o), c) for s, f, c in now if f + (par(m & s) != o) <= 1}
            now |= {(t, f, 1) for s, f, c in now if c == 0 for t in range(16)}
            if not moved and r.random() < .08: moved, x = True, r.randrange(16)
            total += 1; still += len({s & 1 for s, _, _ in now}) == 2
    return total, still
amb = track(10, 3, 250)
row = lambda gate, quoted, key, verdict, note="": dict(gate=gate, quoted=quoted, native={k: G[gate][k] for k in key}, standing=verdict, note=note)
out = dict(note="No inherited code or receipts were available. 'same finding' means the native gate supports the same conclusion on its own population, not that the figure was reproduced.", rows=[
    row("G02", "linear observability, 4,000 trials", ["systems", "differences__rank__state__against_rebuild__after_window"], "same finding"),
    row("G07", "quotient planning, 600 menus", ["menus_against_all_subsets", "differences__sweep__dijkstra__meet__automatic"], "same finding"),
    row("G03", "provenance, 2,000 systems", ["systems", "wrong_classifications", "invalid_certificates"], "same finding"),
    row("G11", "target protection, 16,128 exhaustive tests, 0 incorrect", ["exhaustive_decodings", "incorrect_decisions"], "same finding"),
    row("G14", "fortification, exact 2,702 against greedy 3,033 (ratio 0.891)", ["total_cost__greedy__greedy_with_repair__exact"], "same finding", "the native greedy rule with its repair step comes closer to the exact cost than the plain one"),
    row("G10", "syndrome decoding, 1,500 systems", ["systems", "disagreements__fault_patterns__states__automatic"], "same finding"),
    row("G15", "nonlinear decisions, 1,000 resolved, 0 false", ["resolved", "false_certifications"], "same finding"),
    row("G16", "instrument cost BIT 3,230, WITNESS 3,116, GLOBAL 3,120", ["cost__one_bit__witness__global"], "same order against BIT", "quoted WITNESS and GLOBAL are level; here GLOBAL is a little cheaper"),
    row("G19", "calibration, 1,000", ["recovered_from_n_plus_1_inputs__and_with_10_more"], "same finding"),
    row("G20", "gauge symmetry, 64,000 checks", ["equal_readings_checked__unequal"], "same finding"),
    row("G21", "METAPRISM, 600 pairs", ["machine_pairs__equivalent__different", "wrong__product_search__partition_refinement"], "same finding"),
    row("G25", "EPHEMERIS, 2,500 updates, 2,492 ambiguous", ["one_fault_and_one_change_allowed__readings_1_to_10", "one_fault_and_one_change_allowed"], "same finding for short histories", f"the figure depends on how long each history runs: over readings 7 to 16 far fewer stay open. A plain Python rebuild gives {amb[1]} open of {amb[0]} in 10-step histories"),
    row("G22", "31 adversarial sequence fixtures", ["combination_locks__wrong__longest_word"], "same finding"),
    row("G23", "adaptive 889 against fixed 1,127 over 293 identifiable worlds (ratio 0.789)", ["still_worlds__identifiable__hopeless", "worst_case_cost__adaptive_exact__fixed_exact__greedy__two_ahead"], "direction agrees, size differs", f"the native worlds use unequal prices, three-valued tests and shared labels, where adapting saves less. Unit prices, binary tests and one label per world give a saving of the quoted size: {near}"),
], identification_scan=scan)
print(json.dumps(out, indent=1))
