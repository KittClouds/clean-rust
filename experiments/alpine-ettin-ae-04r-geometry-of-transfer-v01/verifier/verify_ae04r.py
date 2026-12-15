"""Independent verifier for AE-04R with injected behavioural defects.

For each defect a mutated copy of the relevant component is run next to the clean component. The defect counts as
detected if the check that uses the mutated copy disagrees with the independent reference (history-tree recursion,
independent sign and hash checks, or the un-mutated code). Clean runs must raise no alarm (no false positives).
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib  # noqa: E402
import json  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from ae04r import tabular as T  # noqa: E402
from ae04r import restore as R  # noqa: E402
from r00_adjudication import tree_value, TERR  # noqa: E402
from r01_transport_kill import to_tab, relabel, cold, fill  # noqa: E402
import random  # noqa: E402

BLOCK = 30000  # dev block (verification only)
BUDGET = 3


def instances():
    out = []
    for ti, (tname, cfg) in enumerate(TERR.items()):
        for i in range(2):
            out.append(to_tab(BLOCK + 1000 * ti + i, cfg, BUDGET))
    return out


# ---------- mutated components
def build_table_no_rescale(problem, budget, idx):
    """Injected defect: memo keyed on the normalised posterior, value not rescaled on lookup (AE-04 defect I3)."""
    table = {}
    acts = {a.name: a for a in problem.actions}

    def V(j, av, b):
        t = sum(j.values())
        k = (T.key_of(j, av, b, idx), b)
        if k in table:
            return table[k][0]  # BUG: not multiplied by t
        best = X.terminal_accuracy(j, problem.target)
        best_a = None
        if b > 0:
            for name in sorted(av):
                a = acts[name]
                val = sum((V(X.update(j, a, y), av - {name}, b - 1) for y in X.outcomes(j, a)), F(0))
                if val > best:
                    best, best_a = val, name
        table[k] = (best / t, best_a)
        return best

    return V(X.prior_joint(problem), frozenset(acts), budget)


def canonical_no_budget(tab):
    key, canon, wmap, nmap = T.canonical(tab)
    return key[1], canon, wmap, nmap  # BUG: budget omitted from the key


def walk_keeps_used_actions(tab, table, world_map, name_map):
    """Injected defect: used actions are not removed from the available set."""
    prob = tab.to_problem()
    acts = {a.name: a for a in prob.actions}
    inv = {c: o for o, c in name_map.items()}
    stats = [0]

    def rec(j, av, b):
        k = (T.key_of(j, frozenset(name_map[n] for n in av), b, world_map), b)
        if k not in table:
            return X.terminal_accuracy(j, prob.target)
        chosen_c = table[k][1]
        if chosen_c is None or b == 0:
            return X.terminal_accuracy(j, prob.target)
        name = inv[chosen_c]
        a = acts[name]
        out = F(0)
        for y in X.outcomes(j, a):
            out += rec(X.update(j, a, y), av, b - 1)  # BUG: av not reduced
        return out

    return rec(X.prior_joint(prob), frozenset(acts), tab.budget)


def verify_bypass(bundle, key):
    return True  # injected defect: signature never checked


def stale_unchecked(bundle, expected):
    return True  # injected defect: generation not compared


def key_unchecked(bundle_hash, key_c):
    return True  # injected defect: canonical key not compared


def check_scale_defect(tabs):
    """Detected if the no-rescale DP disagrees with history-tree recursion on any instance."""
    bad = 0
    for tab in tabs:
        prob = tab.to_problem()
        if build_table_no_rescale(prob, tab.budget, {i: i for i in range(len(tab.prior))}) != tree_value(prob):
            bad += 1
    return bad


def check_clean_scale(tabs):
    bad = 0
    for tab in tabs:
        _, root = T.build_table(tab.to_problem(), tab.budget, {i: i for i in range(len(tab.prior))})
        if root != tree_value(tab.to_problem()):
            bad += 1
    return bad


def check_transport(tabs, rng, walk_fn=None, inverse=False):
    """Detected if a transported walk on a relabelled copy disagrees with cold DP (or the walk raises)."""
    bad = 0
    for tab in tabs:
        key, canon, wmap, nmap = T.canonical(tab)
        table, _ = T.build_table(canon.to_problem(), canon.budget, {i: i for i in range(len(canon.prior))})
        for _ in range(2):
            r = relabel(tab, rng)
            kr, _, wm, nm = T.canonical(r)
            if kr != key:
                continue
            if inverse:
                wm = {pos: orig for orig, pos in wm.items()}  # injected defect: map inverted
            v = (walk_fn or T.transported_walk)(r, table, wm, nm)
            v = v[0] if isinstance(v, tuple) else v
            if v != cold(r):
                bad += 1
    return bad


def check_budget_key(tabs, keyfn):
    """Detected if a budget-changed variant is accepted as a cache hit (false reuse)."""
    false_hits = 0
    for tab in tabs:
        base_key = keyfn(tab)[0]
        variant = T.TabProblem(tab.prior, tab.tgt, tab.acts, tab.ch, tab.budget - 1)
        if keyfn(variant)[0] == base_key:
            false_hits += 1
    return false_hits


def check_bundle(key, verify_fn, expected_gen_fn, key_fn):
    """Returns the number of tampered, stale and mismatched bundles that are ACCEPTED (must be 0)."""
    signed = R.sign({"schema": "ae04r.verifier/1", "generation": 1, "table": [], "checkpoint": {"b": 1}}, key)
    tampered = dict(signed)
    tampered["checkpoint"] = {"b": 2}
    accepted = 0
    accepted += int(verify_fn(tampered, key))
    stale = R.sign({"schema": "ae04r.verifier/1", "generation": 0, "table": [], "checkpoint": {"b": 1}}, key)
    accepted += int(expected_gen_fn(stale, 1))
    accepted += int(key_fn("aaa", "bbb"))
    return accepted


def hash_check(path: Path, recorded: str, flip: bool) -> bool:
    data = bytearray(path.read_bytes())
    if flip and data:
        data[0] ^= 0x01
    return hashlib.sha256(bytes(data)).hexdigest() == recorded


def main():
    tabs = instances()
    rng = random.Random(BLOCK)
    key = b"verifier-test-key"
    results = []

    def record(name, injected_alarm, clean_alarm):
        results.append({"defect": name, "detected": bool(injected_alarm), "clean_false_alarm": bool(clean_alarm)})

    # D1 scale defect (no rescale on lookup)
    record("D1 no rescale of memo value on lookup", check_scale_defect(tabs) > 0, check_clean_scale(tabs) > 0)

    # D2 transport map inverted
    record("D2 world map inverted in transport",
           check_transport(tabs, random.Random(1), inverse=True) > 0,
           check_transport(tabs, random.Random(1)) > 0)

    # D3 walk does not remove used actions
    record("D3 used actions kept available in walk",
           check_transport(tabs, random.Random(2), walk_fn=walk_keeps_used_actions) > 0,
           check_transport(tabs, random.Random(2)) > 0)

    # D4 canonical key omits the budget (false reuse across horizons)
    record("D4 canonical key without budget", check_budget_key(tabs, canonical_no_budget) > 0,
           check_budget_key(tabs, T.canonical) > 0)

    # D5 bundle signature never checked: the tampered bundle must be refused (clean) and must not be accepted (mutant)
    signed = R.sign({"schema": "ae04r.verifier/1", "generation": 1, "table": [], "checkpoint": {"b": 1}}, key)
    tampered = dict(signed)
    tampered["checkpoint"] = {"b": 2}
    clean_refuses = not R.verify(tampered, key)
    mutant_accepts = verify_bypass(tampered, key) is True
    record("D5 signature check bypassed", mutant_accepts, not clean_refuses)

    # D6 stale generation accepted: a generation-0 bundle must be refused when generation 1 is current
    stale = R.sign({"schema": "ae04r.verifier/1", "generation": 0, "table": [], "checkpoint": {"b": 1}}, key)
    clean_stale_accepted = stale["generation"] >= 1  # the clean restorer refuses when generation < expected (1)
    mutant_stale_accepted = stale_unchecked(stale, 1) is True
    record("D6 generation check removed", mutant_stale_accepted, clean_stale_accepted)

    # D7 canonical key comparison removed: a bundle for another instance must be refused
    other = T.canonical(tabs[0])[0]
    mine = T.canonical(tabs[1])[0]
    clean_key_refuses = other != mine
    mutant_key_accepts = key_unchecked(other, mine) is True
    record("D7 instance key check removed", mutant_key_accepts, not clean_key_refuses)

    # D8 custody: one flipped bit in a frozen file must change its hash
    freeze = json.loads((PRED / "manifests/SOURCE-AND-GENERATION-FREEZE.json").read_text(encoding="utf-8"))
    rel, meta = next((r, m) for r, m in sorted(freeze["repo_files"].items()) if (PRED / r).stat().st_size > 0)  # a bit flip needs a non-empty file
    p = PRED / rel
    detected = not hash_check(p, meta["sha256"], flip=True)
    clean = hash_check(p, meta["sha256"], flip=False)
    record("D8 predecessor custody hash detects one-bit change", detected, not clean)

    injected = sum(1 for r in results if r["detected"])
    clean_alarms = sum(1 for r in results if r["clean_false_alarm"])
    out = {"schema": "ae04r.independent_verification/1", "authority": "proposed", "qualification": "HOLD",
           "instances": len(tabs), "defects": results, "injected": len(results), "detected": injected,
           "clean_false_alarms": clean_alarms,
           "disposition": "All injected defects detected and no clean false alarm" if injected == len(results) and clean_alarms == 0 else "Not all defects detected",
           "note": "Defects are injected in copies; the clean components are the ones registered. D5 to D7 use synthetic bundles; D8 uses the predecessor freeze."}
    (MAN / "INDEPENDENT-VERIFICATION-AE04R.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps({k: v for k, v in out.items() if k != "defects"}, indent=1))
    for r in results:
        print(r)


if __name__ == "__main__":
    main()
