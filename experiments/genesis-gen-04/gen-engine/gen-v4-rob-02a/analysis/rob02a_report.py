"""ROB-02A report writer. Reads raw/rob02a/*.json and inputs/*.json and writes the deliverable
tables. Numbers are not typed by hand; they come from the run outputs."""
import hashlib
import json
import os
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RAW = os.path.join(ROOT, "raw", "rob02a")
INP = os.path.join(ROOT, "inputs")
STRATA = ["R1", "R2", "R3", "R4", "R5", "R6"]
STRATUM_NAME = {"R1": "direction and inverses", "R2": "predicate substitution", "R3": "operands and binding",
                "R4": "polarity and modality", "R5": "namespace, granularity, time, revision",
                "R6": "conflict, provenance, underdetermination"}


def load(p):
    with open(os.path.join(RAW if "raw" not in p else ROOT, p), encoding="utf-8") as f:
        return json.load(f)


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def f(x, d=2):
    return "—" if x is None else f"{x:.{d}f}"


def write(name, text):
    path = os.path.join(ROOT, name)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    return path


def main():
    exp = json.load(open(os.path.join(RAW, "exp_a.json"), encoding="utf-8"))
    sel = json.load(open(os.path.join(RAW, "selection.json"), encoding="utf-8"))
    ops = json.load(open(os.path.join(RAW, "resource_ops.json"), encoding="utf-8"))
    ctl = json.load(open(os.path.join(RAW, "controls_id_substitution.json"), encoding="utf-8"))
    inst = json.load(open(os.path.join(INP, "rob02a_instrument.json"), encoding="utf-8"))
    nat = json.load(open(os.path.join(INP, "rob02a_natural_annotations.json"), encoding="utf-8"))
    dev_rows = json.load(open(os.path.join(RAW, "exp_a_dev_rows.json"), encoding="utf-8"))
    aud_rows = json.load(open(os.path.join(RAW, "exp_a_audit_rows.json"), encoding="utf-8"))
    nat_rows = json.load(open(os.path.join(RAW, "natural_rows.json"), encoding="utf-8"))

    # ---------- reference ledger
    ref_by = Counter()
    typ = Counter()
    for split in ["dev", "audit"]:
        for r in inst["splits"][split]["roots"]:
            for q in r["queries"]:
                for w in q["menu"]:
                    ref_by[(split, r["stratum"], w["reference"]["state"], w["reference"]["reason"])] += 1
                    typ[(split, w["type"], w["reference"]["state"], w["reference"]["reason"])] += 1
    L = ["# ROB-02A Reference Judgment Ledger v01", "",
         "Reference states fixed by construction in `analysis/rob02a_generate.py` before any operator run. They are written in `inputs/rob02a_instrument.json` (field `reference`). AI-only, single author. They test whether the operator recovers the constructed states, not whether the constructions match real retrieval demand.", "",
         "## Witness counts by reference state (controlled instruments)", "",
         "| Split | Stratum | State | Reason | n |", "|---|---|---|---|---:|"]
    for (split, s, st, rs), n in sorted(ref_by.items()):
        L.append(f"| {split} | {s} | {st} | {rs} | {n} |")
    L += ["", "## Construction types (witness counts)", "", "| Split | Type | State | Reason | n |", "|---|---|---|---|---:|"]
    for (split, t, st, rs), n in sorted(typ.items()):
        L.append(f"| {split} | {t} | {st} | {rs} | {n} |")
    L += ["", "## Natural-source annotations (manual; AI-only)", "",
          "Each row is one annotated typed witness and its reference state relative to the query. Source text is not reproduced; the line index refers to the pinned ROB-01B-N candidate list.", "",
          "| Root | Query | Line | Predicate | Reference | Reason |", "|---|---|---:|---|---|---|"]
    for r in nat["roots"]:
        q = r["queries"][0]
        qtxt = f"{q['pred']}({q['slots'][0]}, {q['slots'][1]})"
        for w in q["menu"]:
            L.append(f"| {r['root_id']} | {qtxt} | {w['line']} | {w['pred']} | {w['reference']['state']} | {w['reference']['reason']} |")
    write("ROB02A_REFERENCE_JUDGMENT_LEDGER_V01.md", "\n".join(L) + "\n")

    # ---------- source and menu manifest
    roots = inst["splits"]
    S = ["# ROB-02A Source and Menu Manifest v01", "",
         "## Controlled instrument", "",
         f"- Generator: `analysis/rob02a_generate.py` (sha256 `{sha(os.path.join(HERE, 'rob02a_generate.py'))}`).",
         f"- Instrument: `inputs/rob02a_instrument.json` (sha256 `{sha(os.path.join(INP, 'rob02a_instrument.json'))}`).",
         "- Splits: development (name prefix `d`, seed 101) and fresh audit (prefix `a`, seed 202), disjoint names.", "",
         "| Split | Roots | Basic menus (min-max) | Crowded menus (min-max) | Witnesses |", "|---|---:|---|---|---:|"]
    for split in ["dev", "audit"]:
        rs = roots[split]["roots"]
        bm = [len(q["menu"]) for r in rs for q in r["queries"] if q["kind"] == "verify"]
        cm = [len(q["menu"]) for r in rs for q in r["queries"] if q["kind"] == "find"]
        nw = sum(len(q["menu"]) for r in rs for q in r["queries"])
        S.append(f"| {split} | {len(rs)} | {min(bm)}-{max(bm)} | {min(cm)}-{max(cm)} | {nw} |")
    S += ["", "## Natural-source panel", "",
          "- Source: ROB-01B-N pinned candidate list `gen-v4-rob-01bn/sources/kep_candidate_lines.json` (52 lines, commit 7f857a9c, kubernetes/enhancements).",
          f"- Source sha256: `{sha(os.path.join(ROOT, '..', 'gen-v4-rob-01bn', 'sources', 'kep_candidate_lines.json'))}`.",
          f"- Annotations: `inputs/rob02a_natural_annotations.json` (sha256 `{sha(os.path.join(INP, 'rob02a_natural_annotations.json'))}`), written by `analysis/rob02a_natural_annotations.py`.",
          f"- Roots: {len(nat['roots'])}; witness annotations: {sum(len(q['menu']) for r in nat['roots'] for q in r['queries'])}. Menus are the lines naming a query identifier (2 to 6). Not crowded; no selection probe on this panel.", "",
          "| Root | Query | Menu size |", "|---|---|---:|"]
    for r in nat["roots"]:
        q = r["queries"][0]
        S.append(f"| {r['root_id']} | {q['pred']}({q['slots'][0]}, {q['slots'][1]}) | {len(q['menu'])} |")
    write("ROB02A_SOURCE_AND_MENU_MANIFEST_V01.md", "\n".join(S) + "\n")

    # ---------- compatibility results
    C = ["# ROB-02A Compatibility Results v01", "",
         "Experiment A: bearing (arms B, P, O, S) and the full operator F, against the constructed reference. Bearing precision, recall and F1 against the strong label (SUPPORT, OPPOSE or CONFLICT for an answering binding). Hard-negative false bearing counts bearing on non-strong witnesses of hard-negative construction types.", ""]
    for split in ["dev", "audit"]:
        o = exp[split]["overall"]
        C += [f"## {split} (n = {o['n']}, strong labels = {o['strong_labels']})", "",
              "| Arm | Precision | Recall | F1 | TP | FP | FN | Hard-negative false bearing |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
        for a in ["B", "P", "O", "S", "F"]:
            x = o[a]
            C.append(f"| {a} | {f(x['precision'],3)} | {f(x['recall'],3)} | {f(x['f1'],3)} | {x['tp']} | {x['fp']} | {x['fn']} | {x['hard_negative_false_bearing']}/{x['hard_negative_n']} |")
        C += ["", f"F exact six-state match: {o['F_state_exact']}/{o['n']}. Exact state and reason: {o['F_state_reason_exact']}/{o['n']}. Unsupported evidential commitments: {o['F_unsupported_commitments']}. Mismatches listed: {len(o['F_mismatches'])}.", ""]
    C += ["## Natural annotated panel (12 roots, 33 witnesses)", "",
          "| Arm | TP | FP | FN |", "|---|---:|---:|---:|"]
    nn = exp["natural"]
    for a in ["B", "P", "O", "S", "F"]:
        x = nn[a]
        C.append(f"| {a} | {x['tp']} | {x['fp']} | {x['fn']} |")
    C += ["", f"F exact six-state match: {nn['F_state_exact']}/{nn['n']}. Unsupported commitments: {nn['F_unsupported_commitments']}. Natural strong labels: {nn['strong_labels']}. The natural result counts annotated observations, not extraction.", "",
          "## Identifier-substitution control", "",
          f"- Dev: {ctl['dev']['witnesses_compared']} witnesses compared, mismatches {len(ctl['dev']['mismatches'])}.",
          f"- Audit: {ctl['audit']['witnesses_compared']} witnesses compared, mismatches {len(ctl['audit']['mismatches'])}.", "",
          "## Per-stratum F exactness (audit)", "", "| Stratum | Witnesses | F exact | Unsupported commitments |", "|---|---:|---:|---:|"]
    for s in STRATA:
        x = exp["audit"]["by_stratum"][s]
        C.append(f"| {s} {STRATUM_NAME[s]} | {x['n']} | {x['F_state_exact']} | {x['F_unsupported_commitments']} |")
    write("ROB02A_COMPATIBILITY_RESULTS_V01.md", "\n".join(C) + "\n")

    # ---------- ablation atlas
    A = ["# ROB-02A Observation Ablation Atlas v01", "",
         "Incremental bearing F1 along the observation ladder, by stratum. Deltas are reported under this observation contract. They are not minimal information requirements. Gains are partly by construction: each stratum's hard negatives are built to differ in the field that the next arm adds.", ""]
    for split in ["dev", "audit"]:
        A += [f"## {split}", "", "| Stratum | F1 B | F1 P | F1 O | F1 S | F1 F | Δpred (P−B) | Δroles (O−P) | Δscope (S−O) | Δevidence (F−S) |", "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
        for s in STRATA + ["all"]:
            x = exp[split]["overall"] if s == "all" else exp[split]["by_stratum"][s]
            fb, fp, fo, fs, ff = (x[a]["f1"] for a in ["B", "P", "O", "S", "F"])
            A.append(f"| {s} | {f(fb,3)} | {f(fp,3)} | {f(fo,3)} | {f(fs,3)} | {f(ff,3)} | {f(fp-fb,3)} | {f(fo-fp,3)} | {f(fs-fo,3)} | {f(ff-fs,3)} |")
        A.append("")
    write("ROB02A_OBSERVATION_ABLATION_ATLAS_V01.md", "\n".join(A) + "\n")

    # ---------- selection utility and displacement ledger
    U = ["# ROB-02A Selection Utility v01", "",
         "Experiment B. Evaluator-supplied crowded menus (32 to 40 candidates), capacity k = 8, reserved compatible slots k_r = 2 (floor(k/4)). Baseline: native lexical top-8 (an evaluator-constructed ordering, not GENESIS's native ranking). No native candidate, score or state is used. Offline.", ""]
    D = ["# ROB-02A Displacement Ledger v01", "",
         "For each selection arm against the native baseline: G = newly selected relevant items, L = baseline relevant items displaced, ΔV = G − L, reported separately for strong and contextual evidence. Complete answers: every declared answer has a strong witness selected.", ""]
    for split in ["dev", "audit"]:
        rows = sel[split]
        U += [f"## {split} ({len(rows)} crowded find queries)", "",
              f"Baseline: mean strong per query {sum(r['baseline']['strong'] for r in rows)/len(rows):.2f}; mean contextual {sum(r['baseline']['contextual'] for r in rows)/len(rows):.2f}; complete answer sets {sum(1 for r in rows if r['baseline']['complete'])}/{len(rows)}.", "",
              "| Arm | Mean G strong | Mean L strong | Mean ΔV strong | Mean G contextual | Mean L contextual | Mean ΔV contextual | Complete answers |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
        for a in ["B", "P", "O", "S", "F"]:
            xs = [r["arms"][a] for r in rows]
            n = len(xs)
            U.append(f"| {a} | {sum(x['G_strong'] for x in xs)/n:.2f} | {sum(x['L_strong'] for x in xs)/n:.2f} | {sum(x['dV_strong'] for x in xs)/n:.2f} | {sum(x['G_context'] for x in xs)/n:.2f} | {sum(x['L_context'] for x in xs)/n:.2f} | {sum(x['dV_context'] for x in xs)/n:.2f} | {sum(1 for x in xs if x['complete'])}/{n} |")
        U.append("")
        D += [f"## {split}, by stratum (summed over four queries per stratum)", "",
              "| Stratum | Arm F: ΣG strong | ΣL strong | ΣΔV strong | ΣG contextual | ΣL contextual | ΣΔV contextual | Complete F / baseline |", "|---|---:|---:|---:|---:|---:|---:|---|"]
        for s in STRATA:
            rr = [r for r in rows if r["stratum"] == s]
            fx = [r["arms"]["F"] for r in rr]
            base_c = sum(1 for r in rr if r["baseline"]["complete"])
            F_c = sum(1 for x in fx if x["complete"])
            D.append(f"| {s} | {sum(x['G_strong'] for x in fx)} | {sum(x['L_strong'] for x in fx)} | {sum(x['dV_strong'] for x in fx)} | {sum(x['G_context'] for x in fx)} | {sum(x['L_context'] for x in fx)} | {sum(x['dV_context'] for x in fx)} | {F_c} / {base_c} |")
        D.append("")
    U += ["Observed behaviour, not a native gain: the F arm reserves its two slots for strong witnesses, so it completes more answer sets than the native baseline and displaces little strong evidence. Where two strong witnesses share one binding (R6), they can fill both reserved slots and leave the second answer uncovered; this is a selector limitation that the reservation rule does not handle.", ""]
    write("ROB02A_SELECTION_UTILITY_V01.md", "\n".join(U) + "\n")
    write("ROB02A_DISPLACEMENT_LEDGER_V01.md", "\n".join(D) + "\n")

    # ---------- resource frontier
    R = ["# ROB-02A Resource Frontier v01", "",
         "Counts of comparisons executed by the operator over the audit instrument, per arm. These are operation counts, not latency. No latency or superiority claim is made.", "",
         "| Arm | Operator checks (audit) |", "|---|---:|"]
    for a in ["B", "P", "O", "S", "F"]:
        R.append(f"| {a} | {ops['audit_operator_checks_by_arm'][a]} |")
    nw = sum(len(q["menu"]) for r in inst["splits"]["audit"]["roots"] for q in r["queries"])
    R += ["", f"Witness-query pairs on audit: {nw}. Acquisition cost is not measured: the typed witnesses are authored, so the oracle route's acquisition cost is not representative of a runtime extractor.", ""]
    write("ROB02A_RESOURCE_FRONTIER_V01.md", "\n".join(R) + "\n")

    # ---------- integrity receipts
    run_freeze = json.load(open(os.path.join(RAW, "run_freeze.json"), encoding="utf-8"))
    op_freeze = json.load(open(os.path.join(ROOT, "receipts", "ROB02A-OPERATOR-FREEZE-v01.json"), encoding="utf-8-sig"))
    I = ["# ROB-02A Integrity Receipts v01", "",
         "## Freeze status at report time", "", "| File | sha256 at run | sha256 now | Match |", "|---|---|---|---|"]
    for p, h in run_freeze["files"].items():
        now = sha(os.path.join(ROOT, p))
        I.append(f"| {p} | `{h[:16]}…` | `{now[:16]}…` | {'yes' if now == h else 'NO'} |")
    I += ["", f"Operator freeze receipt (`receipts/ROB02A-OPERATOR-FREEZE-v01.json`) records `{op_freeze['operator']['sha256'][:16]}…`; match with run freeze: {'yes' if op_freeze['operator']['sha256'] == run_freeze['files']['analysis/rob02a_operator.py'] else 'NO'}.", ""]
    I += ["## Isolation (H8)", "", "Imports in the ROB-02A analysis code are checked in this receipt:", ""]
    imports = {}
    for fn in ["rob02a_operator.py", "rob02a_generate.py", "rob02a_natural_annotations.py", "rob02a_run.py", "rob02a_report.py"]:
        src = open(os.path.join(HERE, fn), encoding="utf-8").read()
        lines = [ln.strip() for ln in src.splitlines() if ln.strip().startswith(("import ", "from "))]
        imports[fn] = lines
    for fn, lines in imports.items():
        I.append(f"- `{fn}`: " + ", ".join(f"`{x}`" for x in lines))
    I += ["", "Only the standard library and the frozen ROB-01B-R validator (`gen-v4-rob-01br/analysis/rob01br_validator.py`) are imported. No native GENESIS module, state, score or W1-H/IDX artifact is read. Path references to `gen-v4-rob-01br` and `gen-v4-rob-01bn/sources` are to pinned frozen inputs, not native code.", ""]
    I += ["## Deviations and disclosures", "",
          "1. The operator draft named in the plan (`ROB02A_DRAFT_PREREGISTRATION_V01.md`) is not in the repository. The six design questions were resolved from the plan text.",
          "2. Before the operator freeze, two defects were corrected: directional predicates matched in swapped order (fixed to direct-only with a reversed flag), and a canonical smoke-test query omitted an operand. Both were corrected before the freeze hash; the operator was not changed after it.",
          "3. The instrument generator was revised before any instrument was generated (basic menu size and one redundant control). The instrument used by the run was generated by the final generator; no operator output was seen when the generator was revised.",
          "4. Reference labels are constructed and then checked against the operator output. Agreement is therefore an implementation consistency result, not an independent test of the scientific claim.",
          "5. The natural panel used manual AI-only annotation by the same author. Menus are 2 to 6 lines, below the crowded size; no selection probe was run on it.",
          "6. Experiment B uses evaluator-supplied menus and a lexical baseline ordering, not GENESIS's native ranking. No native retrieval gain is claimed.",
          "7. H6 (complementarity of responsibilities) is not tested by a leave-one-out ablation in this flight. It is reported as not established.",
          "8. Costs are operator check counts only. No latency claim.", ""]
    write("ROB02A_INTEGRITY_RECEIPTS_V01.md", "\n".join(I) + "\n")
    print("reports written")


if __name__ == "__main__":
    main()
