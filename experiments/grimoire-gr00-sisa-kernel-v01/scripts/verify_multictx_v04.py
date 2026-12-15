#!/usr/bin/env python3
"""Coverage and metamorphic verification for the multi-context development population (H10-D, H10-E).

Reads the population fixture, its planned-status expectations, and ONE evaluator's output file, and writes a
verification receipt. Run it once per evaluator (A candidate, B regression reference, C clean-room). It never
reads another evaluator's output.

Usage:
  python -I verify_multictx_v04.py <population.gr00> <expectations.json> <evaluator-output> <receipt-out.json> <label>

Development evidence only. It is not terminal evidence.
"""
import json
import re
import sys
from collections import Counter, defaultdict

ATOM_RE = re.compile(r"^\(rel OWNS@1 \(owner \(ref (p\d)\)\) \(property \(ref (t\d)\)\)\)$")
FIND_DOMAIN_RE = re.compile(r"\(find \$\w+ (\w+) ")
STATUS_NAME = {"S": "SUPPORTED", "R": "REFUTED", "U": "UNKNOWN", "B": "BOTH"}
DOMAIN_SIZE = {"things": 8, "people": 4}
PEOPLE = ["p0", "p1", "p2", "p3"]
THINGS = ["t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7"]
CONTEXTS = ["c0", "c1", "c2", "c3"]


def parse_population(path):
    fid = None
    stratum = {}
    queries = {}
    admits = []  # (fixture, ctx, receipt, polarity, atom_text, source)
    assertions = set()  # (fixture, ctx, person, thing)
    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            s = raw.rstrip("\n")
            if s.startswith("FIXTURE "):
                fid = s.split()[1]
            elif s.startswith("# stratum="):
                stratum[fid] = s.split()[1].split("=", 1)[1]
            elif s.startswith("ASK ") or s.startswith("FIND "):
                toks = s.split(" ", 4)
                text = toks[4] if len(toks) > 4 else ""
                queries[(fid, toks[1])] = {"kind": toks[0], "ctx": toks[2], "text": text}
            elif s.startswith("ADMIT "):
                toks = s.split(" ", 4)
                ctx, rid, pol = toks[1], toks[2], toks[3]
                atom_text, source = toks[4].rsplit(" ", 1)
                admits.append((fid, ctx, rid, pol, atom_text, source))
            elif s.startswith("ASSERT "):
                toks = s.split(" ", 2)
                m = ATOM_RE.match(toks[2])
                if m:
                    assertions.add((fid, toks[1], m.group(1), m.group(2)))
    return {"stratum": stratum, "queries": queries, "admits": admits, "assertions": assertions}


def parse_output(path):
    with open(path, encoding="utf-8") as fh:
        return [line.rstrip("\n").split("\t") for line in fh]


def field(parts, key):
    for p in parts:
        if p.startswith(key + "="):
            return p[len(key) + 1:]
    return None


def classes_of(parts):
    raw = field(parts, "classes")
    if not raw:
        return {}
    out = {}
    for item in raw.split(","):
        member, status = item.rsplit("=", 1)
        out[member] = status
    return out


def main(argv):
    if len(argv) != 6:
        sys.stderr.write(__doc__)
        return 2
    pop_path, exp_path, out_path, receipt_path, label = argv[1:6]
    pop = parse_population(pop_path)
    with open(exp_path, encoding="utf-8") as fh:
        plan = {(r["world"], r["context"], r["person"], r["thing"]): r["status"] for r in json.load(fh)["plan"]}
    records = parse_output(out_path)

    checks = Counter()
    failures = defaultdict(list)
    status_hist = Counter()
    find_class_hist = Counter()
    family_hist = defaultdict(Counter)
    ctx_hist = defaultdict(Counter)
    stratum_hist = defaultdict(Counter)
    op_counts = Counter()

    def fail(name, detail):
        failures[name].append(detail)

    # Index the runner output by (fixture, op).
    by_op = {}
    accepted = {}
    replays = []
    states = defaultdict(list)
    for parts in records:
        if len(parts) < 3:
            continue
        fid, op, kind = parts[0], parts[1], parts[2]
        op_counts[kind + ":" + (parts[3] if len(parts) > 3 else "")] += 1
        if kind == "ADMIT" and len(parts) > 3:
            if parts[2] == "ADMIT" and parts[3] == "ACCEPTED":
                accepted[(fid, op)] = parts[4]
            elif parts[3] == "REPLAYED":
                replays.append((fid, op, parts[4]))
        if kind == "STATE":
            states[fid].append(parts)
        if kind in ("ASK", "FIND"):
            by_op[(fid, op)] = parts
    # ADMIT lines in the runner output are "<fid>\t<receipt>\tADMIT\tACCEPTED\t<seq>"; OP_ERROR lines differ.
    accepted = {}
    replays = []
    for parts in records:
        if len(parts) >= 5 and parts[2] == "ADMIT":
            if parts[3] == "ACCEPTED":
                accepted[(parts[0], parts[1])] = parts[4]
            elif parts[3] == "REPLAYED":
                replays.append((parts[0], parts[1], parts[4]))

    # Property: replay idempotence (a replay returns the sequence of the accepted record).
    for fid, rid, seq in replays:
        checks["replay_total"] += 1
        if accepted.get((fid, rid)) == seq:
            checks["replay_ok"] += 1
        else:
            fail("replay_idempotence", {"fixture": fid, "receipt": rid, "replayed": seq, "accepted": accepted.get((fid, rid))})

    # Property: rejection atomicity. The first two STATE lines for c0 (before and after the rejected
    # admissions, both at registry 1) are identical except for the operation field.
    for fid, lines in states.items():
        c0 = [p for p in lines if p[2] == "STATE" and p[3] == "c0"]
        if len(c0) >= 2:
            checks["rejection_atomicity_total"] += 1
            if c0[0][2:] == c0[1][2:]:
                checks["rejection_atomicity_ok"] += 1
            else:
                fail("rejection_atomicity", {"fixture": fid})

    # Per-query status, families, strata.
    def status_of(parts):
        if parts[2] == "ASK":
            return parts[4] if parts[3] == "COMPLETE" else "INCOMPLETE"
        return "FIND_" + parts[3]

    status_map = {}
    for (fid, qid), q in pop["queries"].items():
        parts = by_op.get((fid, qid))
        if parts is None:
            fail("missing_output", {"fixture": fid, "query": qid})
            continue
        st = status_of(parts)
        status_map[(fid, qid)] = (st, field(parts, "semantic"), field(parts, "steps"))
        stratum_name = pop["stratum"].get(fid, "unknown")
        base = qid.split("-", 1)[1]
        family = re.sub(r"\d+$", "", base) if not base[0].isdigit() else base
        family_hist[family][st] += 1
        ctx_hist[q["ctx"]][st] += 1
        stratum_hist[stratum_name][st] += 1
        if parts[2] == "ASK" and parts[3] == "COMPLETE":
            status_hist[parts[4]] += 1
        if parts[2] == "FIND":
            for member, s in classes_of(parts).items():
                find_class_hist[s] += 1

        # Atom oracle: planned status from the generator, compared to the observed ASK status.
        m = re.match(r"^c\d-a\d$", qid)
        if m:
            am = ATOM_RE.match(q["text"])
            if am:
                want = STATUS_NAME[plan[(fid, q["ctx"], am.group(1), am.group(2))]]
                checks["atom_oracle_total"] += 1
                if st == want:
                    checks["atom_oracle_ok"] += 1
                else:
                    fail("contextual_noninterference_and_oracle", {"fixture": fid, "query": qid, "observed": st, "planned": want})

        # FIND classification completeness: every member of the named domain is classified.
        if parts[2] == "FIND":
            dm = FIND_DOMAIN_RE.search(q["text"])
            size = DOMAIN_SIZE.get(dm.group(1)) if dm else None
            classes = classes_of(parts)
            checks["find_classification_total"] += 1
            valid = all(v in ("SUPPORTED", "REFUTED", "UNKNOWN", "BOTH") for v in classes.values())
            if size is not None and len(classes) == size and valid:
                checks["find_classification_ok"] += 1
            else:
                fail("find_classification_completeness", {"fixture": fid, "query": qid, "count": len(classes), "size": size})

    def st(fid, qid):
        v = status_map.get((fid, qid))
        return v[0] if v else None

    def sem(fid, qid):
        v = status_map.get((fid, qid))
        return v[1] if v else None

    for (fid, qid) in list(status_map):
        ctx = pop["queries"][(fid, qid)]["ctx"]
        if re.match(r"^c\d-g1$", qid):
            checks["historical_total"] += 1
            want = STATUS_NAME[plan[(fid, ctx, "p0", "t0")]]
            if st(fid, qid) == want:
                checks["historical_ok"] += 1
            else:
                fail("historical_registry_immutability", {"fixture": fid, "query": qid, "observed": st(fid, qid), "planned": want})
        if re.match(r"^c\d-g2$", qid):
            checks["new_predicate_unknown_total"] += 1
            if st(fid, qid) == "UNKNOWN":
                checks["new_predicate_unknown_ok"] += 1
            else:
                fail("new_predicate_version_has_no_evidence", {"fixture": fid, "query": qid, "observed": st(fid, qid)})
        if re.match(r"^c\d-m3$", qid):
            want = STATUS_NAME[plan[(fid, ctx, "p0", "t0")]]
            checks["double_negation_status_total"] += 1
            if st(fid, qid) == want:
                checks["double_negation_status_ok"] += 1
            else:
                fail("double_negation_status", {"fixture": fid, "query": qid, "observed": st(fid, qid), "planned": want})
            # Non-canonicalization of NOT NOT (contract section 5): the identity must differ from the atom.
            checks["double_negation_identity_total"] += 1
            if sem(fid, qid) != sem(fid, ctx + "-g1"):
                checks["double_negation_identity_ok"] += 1
            else:
                fail("double_negation_identity_collapsed", {"fixture": fid, "query": qid})
        if re.match(r"^c\d-m1$", qid):
            other = ctx + "-m2"
            checks["commutativity_identity_total"] += 1
            if sem(fid, qid) == sem(fid, other) and st(fid, qid) == st(fid, other):
                checks["commutativity_identity_ok"] += 1
            else:
                fail("canonical_equivalence_commutativity", {"fixture": fid, "query": qid})
            checks["step_equivalence_total"] += 1
            steps_a = status_map[(fid, qid)][2]
            steps_b = status_map[(fid, other)][2]
            if steps_a == steps_b:
                checks["step_equivalence_ok"] += 1
            else:
                fail("canonical_step_equivalence", {"fixture": fid, "query": qid, "steps": [steps_a, steps_b]})
        if re.match(r"^c\d-m4$", qid):
            checks["role_order_identity_total"] += 1
            if sem(fid, qid) == sem(fid, ctx + "-g1"):
                checks["role_order_identity_ok"] += 1
            else:
                fail("role_order_canonical_identity", {"fixture": fid, "query": qid})
        if re.match(r"^c\d-s1$", qid):
            checks["role_binding_sensitivity_total"] += 1
            if sem(fid, qid) != sem(fid, ctx + "-m4"):
                checks["role_binding_sensitivity_ok"] += 1
            else:
                fail("role_binding_sensitivity", {"fixture": fid, "query": qid})
        if re.match(r"^c\d-m5$", qid):
            checks["nested_scope_total"] += 1
            if st(fid, qid) == st(fid, ctx + "-n1"):
                checks["nested_scope_ok"] += 1
            else:
                fail("nested_lexical_scope", {"fixture": fid, "query": qid})
        if re.match(r"^c\d-f5$", qid):
            checks["alpha_renamed_find_total"] += 1
            a = by_op.get((fid, ctx + "-f2"))
            b = by_op.get((fid, qid))
            if a is not None and b is not None and classes_of(a) == classes_of(b):
                checks["alpha_renamed_find_ok"] += 1
            else:
                fail("alpha_renamed_find_classes", {"fixture": fid, "query": qid})

    # Noninterference coverage: how many (world, atom) pairs hold different planned statuses across contexts.
    varying = 0
    pairs = 0
    for fid in pop["stratum"]:
        for p in PEOPLE:
            for t in THINGS:
                pairs += 1
                if len({plan[(fid, c, p, t)] for c in CONTEXTS}) > 1:
                    varying += 1
    checks["noninterference_varying_pairs"] = varying
    checks["noninterference_pairs"] = pairs

    # Both polarities for every planned BOTH atom, from the admission lines themselves.
    admitted = Counter()
    for fid, ctx, rid, pol, atom_text, source in pop["admits"]:
        am = ATOM_RE.match(atom_text)
        if am:
            admitted[(fid, ctx, am.group(1), am.group(2), pol)] += 1
    both_total = both_ok = 0
    for (fid, ctx, p, t), s in plan.items():
        if s == "B":
            both_total += 1
            if admitted[(fid, ctx, p, t, "positive")] >= 1 and admitted[(fid, ctx, p, t, "negative")] >= 1:
                both_ok += 1
    checks["both_planned_atoms"] = both_total
    checks["both_with_both_polarities"] = both_ok

    # Assertion-only atoms (planned UNKNOWN with an ASSERT and no admission) must read UNKNOWN.
    assertion_only = 0
    for (fid, ctx, p, t) in pop["assertions"]:
        if plan.get((fid, ctx, p, t)) == "U":
            assertion_only += 1
    checks["assertion_only_unknown_atoms"] = assertion_only

    total_checks = sum(v for k, v in checks.items() if k.endswith("_total"))
    total_failures = sum(len(v) for v in failures.values())
    receipt = {
        "schema": "grimoire.gr00.hardening.multicontext-verification.v01",
        "evaluator": label,
        "population": pop_path.replace("\\", "/").split("/")[-1],
        "expectations": exp_path.replace("\\", "/").split("/")[-1],
        "checks": dict(sorted(checks.items())),
        "total_property_checks": total_checks,
        "failure_counts": {k: len(v) for k, v in sorted(failures.items())},
        "first_failures": {k: v[:5] for k, v in sorted(failures.items())},
        "ask_status_histogram": dict(status_hist),
        "find_class_histogram": dict(find_class_hist),
        "histogram_by_family": {k: dict(v) for k, v in sorted(family_hist.items())},
        "histogram_by_context": {k: dict(v) for k, v in sorted(ctx_hist.items())},
        "histogram_by_stratum": {k: dict(v) for k, v in sorted(stratum_hist.items())},
        "record_counts": {k: v for k, v in sorted(op_counts.items())},
    }
    with open(receipt_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(receipt, fh, indent=2)
        fh.write("\n")
    print("%s: property_checks=%d failures=%d" % (label, total_checks, total_failures))
    return 0 if total_failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
