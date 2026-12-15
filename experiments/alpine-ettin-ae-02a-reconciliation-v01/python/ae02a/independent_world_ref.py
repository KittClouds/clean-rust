"""Independent clean-room finite-world semantic engine and denotation verifier for AE-02A.

Implements WORLD-AND-EPISODE-SCHEMA.md directly in Python with zero calls to
AE-01's Rust binary or AE-01 Python evaluation helpers, checking:
1. Hidden-mapping & hidden-composite execution soundness vs `expected_world_states` & `multiworld_probes`.
2. Condition (`always`, `if_empty`, `unless_empty`, `if_holds`, `unless_holds`), `negated` NO-OP,
   `otherwise` fallback, and temporal clause ordering (`Before` vs `After`/`First..then`).
3. Clean-room 24-bijection L0 version space & bounded formal-op BFS quotient enumerator
   vs `evaluator_only.expected_world_states` and `expected_relational_label` across all
   AE-DEV (800), AE-SELECT (800), AE-STRESS (600), and exposed AE-CONFIRM (1,200) episodes.
"""

from __future__ import annotations

import itertools
import json
import math
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, Iterable, List, Mapping, Optional, Sequence, Tuple

from .common import AE01_BANK, AE01_EXPOSED_CONFIRM_PATH, AE02A_ROOT, load_exposed_ae01_confirm, load_jsonl

PRIMS_4 = ("COPY", "MOVE", "SWAP", "CLEAR")
PERM_24: Tuple[Tuple[str, ...], ...] = tuple(itertools.permutations(PRIMS_4))
PRIM_ARITY = {"CLEAR": 1, "COPY": 2, "MOVE": 2, "SWAP": 2}
SYM_VALUES = (0, 1, 2, 3, 4, 5, 6)

# Four canonical probes on 4 slots matching finite-world distinguishability
CANON_PROBES = (
    (1, 2, 3, 4),
    (0, 1, 2, 3),
    (2, 0, 1, 3),
    (1, 1, 2, 0),
)


class WorldSemanticError(ValueError):
    """Raised on invalid operand or arity under atomic execution."""


def apply_prim(state: List[int], op_kind: str, args: Sequence[int]) -> None:
    """Mutate `state` in place for one primitive op, or raise WorldSemanticError before mutating."""
    n = len(state)
    if op_kind == "CLEAR":
        if len(args) != 1 or not (0 <= args[0] < n):
            raise WorldSemanticError(f"Invalid CLEAR args {args} for n={n}")
        state[args[0]] = 0
        return
    if len(args) != 2:
        raise WorldSemanticError(f"Invalid {op_kind} arity {args}")
    a, b = args[0], args[1]
    if not (0 <= a < n and 0 <= b < n) or a == b:
        raise WorldSemanticError(f"Invalid {op_kind} args ({a}, {b}) for n={n}")
    if op_kind == "COPY":
        state[b] = state[a]
    elif op_kind == "MOVE":
        v = state[a]
        state[a] = 0
        state[b] = v
    elif op_kind == "SWAP":
        state[a], state[b] = state[b], state[a]
    else:
        raise WorldSemanticError(f"Unknown primitive op {op_kind}")


def parse_formal_op(fop_dict: Mapping[str, Any]) -> Tuple[str, Tuple[int, ...]]:
    """Decode serialized Rust FormalOp JSON {'Copy':[0,1]} / {'Clear':0}."""
    if "Clear" in fop_dict:
        return ("CLEAR", (int(fop_dict["Clear"]),))
    for k, name in (("Copy", "COPY"), ("Move", "MOVE"), ("Swap", "SWAP")):
        if k in fop_dict:
            ab = fop_dict[k]
            return (name, (int(ab[0]), int(ab[1])))
    raise WorldSemanticError(f"Unrecognized FormalOp JSON: {fop_dict}")


def eval_condition_clean(state: Sequence[int], cond: Mapping[str, Any]) -> bool:
    """Clean-room guard evaluator supporting all 5 condition kinds."""
    kind = cond["kind"]
    if kind == "always":
        return True
    h = int(cond["handle"])
    if not (0 <= h < len(state)):
        raise WorldSemanticError(f"Condition handle {h} out of bounds")
    if kind == "if_empty":
        return state[h] == 0
    if kind == "unless_empty":
        return state[h] != 0
    sym = int(cond["sym"])
    if not (0 <= sym <= 6):
        raise WorldSemanticError(f"Condition sym {sym} out of bounds")
    if kind == "if_holds":
        return state[h] == sym
    if kind == "unless_holds":
        return state[h] != sym
    raise WorldSemanticError(f"Unknown condition kind {kind}")


def execute_program_clean(
    state: List[int],
    prog: Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]],
    concrete_args: Sequence[int],
) -> None:
    """Execute a formal program `(arity, ops)` instantiated with `concrete_args`."""
    arity, ops = prog
    if len(concrete_args) != arity:
        raise WorldSemanticError(f"Arity mismatch: expected {arity}, got {len(concrete_args)}")
    for arg in concrete_args:
        if not (0 <= arg < len(state)):
            raise WorldSemanticError(f"Arg {arg} out of bounds for n={len(state)}")
    for op_kind, slot_args in ops:
        mapped_args = tuple(concrete_args[s] for s in slot_args)
        apply_prim(state, op_kind, mapped_args)


def execute_ast_clean(
    initial_state: Sequence[int],
    ast: Mapping[str, Any],
    mapping: Mapping[str, Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]]],
) -> Tuple[int, ...]:
    """Atomically execute a clean-room AST on `initial_state` under `mapping`."""
    scratch = list(initial_state)
    for cl in ast["clauses"]:
        act = cl["action"] if eval_condition_clean(scratch, cl["condition"]) else cl.get("otherwise")
        if act is None:
            continue
        for arg in act["args"]:
            if not (0 <= int(arg) < len(scratch)):
                raise WorldSemanticError(f"Action arg {arg} out of bounds")
        if act.get("negated", False):
            continue
        verb = act["verb"]
        if verb not in mapping:
            raise WorldSemanticError(f"Unknown verb {verb}")
        execute_program_clean(scratch, mapping[verb], [int(a) for a in act["args"]])
    return tuple(scratch)


def expand_partial_obs_clean(obs: Sequence[int]) -> List[Tuple[int, ...]]:
    """Expand `-1 = Unknown` into concrete world states."""
    unknowns = [i for i, v in enumerate(obs) if v == -1]
    if len(unknowns) > 4:
        raise WorldSemanticError(f"Too many unknowns: {len(unknowns)}")
    worlds: List[Tuple[int, ...]] = [()]
    for v in obs:
        if v != -1:
            worlds = [w + (int(v),) for w in worlds]
        else:
            worlds = [w + (s,) for w in worlds for s in SYM_VALUES]
    return worlds


def obs_matches_state(obs: Sequence[int], state: Sequence[int]) -> bool:
    return len(obs) == len(state) and all(o == -1 or o == s for o, s in zip(obs, state))


def eval_relational_clean(candidates: Sequence[Sequence[int]], handle: int, sym: int) -> str:
    if not candidates:
        return "UNKNOWN"
    vals = {w[handle] for w in candidates}
    if vals == {sym}:
        return "ENTAILED"
    if sym not in vals:
        return "CONTRADICTED"
    return "UNKNOWN"


def prim_program(kind: str) -> Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]]:
    if kind == "CLEAR":
        return (1, (("CLEAR", (0,)),))
    return (2, ((kind, (0, 1)),))


def canonical_ops(arity: int) -> List[Tuple[str, Tuple[int, ...]]]:
    ops: List[Tuple[str, Tuple[int, ...]]] = []
    for a in range(arity):
        ops.append(("CLEAR", (a,)))
    for a in range(arity):
        for b in range(arity):
            if a != b:
                ops.append(("COPY", (a, b)))
    for a in range(arity):
        for b in range(arity):
            if a != b:
                ops.append(("MOVE", (a, b)))
    for a in range(arity):
        for b in range(a + 1, arity):
            ops.append(("SWAP", (a, b)))
    return ops


def program_denotation_sig(prog: Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]]) -> Tuple[Tuple[int, ...], ...]:
    """Canonical multi-probe finite denotation signature across 4 distinguishing world states."""
    arity = prog[0]
    args = tuple(range(arity))
    outs: List[Tuple[int, ...]] = []
    for probe in CANON_PROBES:
        st = list(probe[:arity])
        execute_program_clean(st, prog, args)
        outs.append(tuple(st))
    return tuple(outs)


_ENUM_CACHE: Dict[Tuple[int, int, int], List[Tuple[Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]], Tuple[Tuple[int, ...], ...]]]] = {}


def enumerate_denotation_classes_clean(arity: int, max_len: int = 8, search_cap: int = 100_000):
    """Exact BFS quotient enumeration cached cleanly by `(arity, max_len, search_cap)`."""
    key = (arity, max_len, search_cap)
    if key in _ENUM_CACHE:
        return _ENUM_CACHE[key]
    single = canonical_ops(arity)
    seen: Dict[Tuple[Tuple[int, ...], ...], Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]]] = {}
    frontier: List[Tuple[int, Tuple[Tuple[str, Tuple[int, ...]], ...]]] = []
    examined = 0
    for depth in range(1, max_len + 1):
        next_frontier = []
        if depth == 1:
            for op in single:
                if examined >= search_cap:
                    break
                examined += 1
                prog = (arity, (op,))
                sig = program_denotation_sig(prog)
                if sig not in seen:
                    seen[sig] = prog
                    next_frontier.append(prog)
        else:
            for prefix in frontier:
                for op in single:
                    if examined >= search_cap:
                        break
                    examined += 1
                    prog = (arity, prefix[1] + (op,))
                    sig = program_denotation_sig(prog)
                    if sig not in seen:
                        seen[sig] = prog
                        next_frontier.append(prog)
                if examined >= search_cap:
                    break
        frontier = next_frontier
        if not frontier or examined >= search_cap:
            break
    classes = [(prog, sig) for sig, prog in seen.items()]
    _ENUM_CACHE[key] = classes
    return classes


def build_ambiguous_ast_variants(
    ast: Mapping[str, Any],
    containers_meta: Sequence[Mapping[str, Any]],
    prompt_text: str,
) -> List[Dict[str, Any]]:
    """Expand ambiguous surface handles (`Oak` without `'s <role_tag>`) across colliding handles."""
    by_surface: Dict[str, List[int]] = defaultdict(list)
    for cm in containers_meta:
        by_surface[cm["surface"]].append(int(cm["handle"]))
    colliding = {s: hs for s, hs in by_surface.items() if len(hs) > 1}
    if not colliding:
        return [dict(ast)]

    amb_handles: Dict[int, List[int]] = {}
    for cm in containers_meta:
        h = int(cm["handle"])
        surf = cm["surface"]
        role = cm["role_tag"]
        if surf in colliding:
            # Disambiguated form always mentions "<surf>'s <role>"
            if f"{surf}'s {role}" not in prompt_text and surf in prompt_text:
                amb_handles[h] = colliding[surf]
    if not amb_handles:
        return [dict(ast)]

    # Collect handles referenced in AST that belong to colliding un-disambiguated surface
    ref_positions: List[Tuple[int, str, int, List[int]]] = []
    for ci, cl in enumerate(ast["clauses"]):
        c = cl["condition"]
        if "handle" in c and int(c["handle"]) in amb_handles:
            ref_positions.append((ci, "cond", -1, amb_handles[int(c["handle"])]))
        for ai, a in enumerate(cl["action"]["args"]):
            if int(a) in amb_handles:
                ref_positions.append((ci, "act", ai, amb_handles[int(a)]))
        if cl.get("otherwise"):
            for ai, a in enumerate(cl["otherwise"]["args"]):
                if int(a) in amb_handles:
                    ref_positions.append((ci, "oth", ai, amb_handles[int(a)]))

    if not ref_positions:
        return [dict(ast)]

    # Expand Cartesian product over ambiguous occurrences
    variants: List[Dict[str, Any]] = []
    choices = [rp[3] for rp in ref_positions]
    for tup in itertools.product(*choices):
        import copy
        v_ast = copy.deepcopy(dict(ast))
        for val, (ci, kind, ai, _) in zip(tup, ref_positions):
            cl = v_ast["clauses"][ci]
            if kind == "cond":
                cl["condition"]["handle"] = val
            elif kind == "act":
                cl["action"]["args"][ai] = val
            else:
                cl["otherwise"]["args"][ai] = val
        variants.append(v_ast)
    return variants


def collect_arities(events: Sequence[Mapping[str, Any]], query: Mapping[str, Any]) -> Dict[str, int]:
    ar: Dict[str, int] = {}
    for item in list(events) + [query]:
        ast = item.get("parsed_hint_d3_ast") or {}
        for cl in ast.get("clauses", []):
            ar[cl["action"]["verb"]] = max(ar.get(cl["action"]["verb"], 0), len(cl["action"]["args"]))
            if cl.get("otherwise"):
                ar[cl["otherwise"]["verb"]] = max(ar.get(cl["otherwise"]["verb"], 0), len(cl["otherwise"]["args"]))
    return ar


def verify_episode_clean(ep: Mapping[str, Any]) -> Dict[str, Any]:
    """Verify hidden oracle soundness and clean-room denotation agreement for one episode."""
    ev_only = ep["evaluator_only"]
    hidden_raw = ev_only.get("hidden_mapping") or {}
    comp_raw = ev_only.get("hidden_composite_def")

    hidden_map: Dict[str, Any] = {}
    for verb, name in hidden_raw.items():
        if name in PRIMS_4:
            hidden_map[verb] = prim_program(name)
        elif name == "COMPOSITE" and comp_raw is not None:
            fops = tuple(parse_formal_op(op) for op in comp_raw["ops"])
            hidden_map[verb] = (int(comp_raw["arity"]), fops)

    # Check multiworld_probes against clean-room hidden AST execution
    probes_ok = True
    for pr in ev_only.get("multiworld_probes") or []:
        init_st = [int(x) for x in pr["initial_state"]]
        exp_st = tuple(int(x) for x in pr["expected_world"])
        # multiworld probes evaluate composite or query AST; check hidden_composite_def if present
        if comp_raw is not None:
            prog = (int(comp_raw["arity"]), tuple(parse_formal_op(op) for op in comp_raw["ops"]))
            # Probe may test query AST or formal prog over first `arity` containers; inspect query AST first
            st = list(init_st)
            try:
                out_ast = execute_ast_clean(init_st, ep["query"]["parsed_hint_d3_ast"], hidden_map)
                if out_ast != exp_st:
                    execute_program_clean(st, prog, list(range(prog[0])))
                    if tuple(st) != exp_st:
                        probes_ok = False
            except WorldSemanticError:
                probes_ok = False

    # Reconstruct delivered lawful support stream (including delayed feedback) & track explicit CONFLICT
    fb_by_id = {fb["event_id"]: fb["final_obs"] for fb in ep.get("feedback_events") or []}
    lawful_obs: List[Tuple[List[Mapping[str, Any]], List[Tuple[int, ...]], Sequence[int]]] = []
    noisy_obs: List[Tuple[List[Mapping[str, Any]], List[Tuple[int, ...]], Sequence[int]]] = []
    has_conflict = False
    for ev in ep["support_events"]:
        auth = ev.get("source_authority")
        if auth == "CONFLICT":
            has_conflict = True
            continue
        if auth not in ("LAWFUL_OBSERVED", "NOISY_OBS"):
            continue
        fin = ev.get("final_obs")
        if fin is None:
            fin = fb_by_id.get(ev["event_id"])
        if fin is None:
            continue
        asts = build_ambiguous_ast_variants(ev["parsed_hint_d3_ast"], ep["containers_meta"], ev["prompt_text"])
        inits = expand_partial_obs_clean(ev["initial_obs"])
        if auth == "LAWFUL_OBSERVED":
            lawful_obs.append((asts, inits, fin))
        else:
            noisy_obs.append((asts, inits, fin))

    # Temporal sanity check: verify `Before ` swaps clause order vs first-action appearance
    q_prompt = ep["query"]["prompt_text"]
    q_ast = ep["query"]["parsed_hint_d3_ast"]
    temporal_order_ok = True
    if q_prompt.lower().startswith("before ") and len(q_ast["clauses"]) == 2:
        # First clause verb appears AFTER second clause verb in "Before <verb_after>, <verb_before>"
        v0 = q_ast["clauses"][0]["action"]["verb"]
        v1 = q_ast["clauses"][1]["action"]["verb"]
        if v0 != v1:
            p_low = q_prompt.lower()
            pos0 = p_low.find(v0[:4])
            pos1 = p_low.find(v1[:4])
            if pos0 != -1 and pos1 != -1 and pos0 < pos1:
                temporal_order_ok = False

    # Check hidden oracle soundness (skipped if conflicting support has 0 expected worlds or noisy flips)
    exp_worlds = [tuple(w) for w in (ev_only.get("expected_world_states") or [])]
    q_asts = build_ambiguous_ast_variants(q_ast, ep["containers_meta"], q_prompt)
    q_inits = expand_partial_obs_clean(ep["query"]["initial_obs"])
    oracle_sound = True
    if exp_worlds and len(hidden_map) >= len(collect_arities(ep["support_events"], ep["query"])):
        hidden_outs = set()
        for qa in q_asts:
            for w in q_inits:
                try:
                    hidden_outs.add(execute_ast_clean(w, qa, hidden_map))
                except WorldSemanticError:
                    pass
        if not any(o in exp_worlds for o in hidden_outs):
            oracle_sound = False

    # Check version space / clean-room ExactS0 agreement for lawful deterministic episodes
    arities = collect_arities(ep["support_events"], ep["query"])
    verbs = ep["nonce_verbs"]
    max_arity = max(arities.values(), default=0)

    def ast_arity_ok(a: Mapping[str, Any], mapping: Mapping[str, Any]) -> bool:
        return all(
            (cl["action"]["verb"] in mapping and len(cl["action"]["args"]) == mapping[cl["action"]["verb"]][0])
            and (cl.get("otherwise") is None or (cl["otherwise"]["verb"] in mapping and len(cl["otherwise"]["args"]) == mapping[cl["otherwise"]["verb"]][0]))
            for cl in a["clauses"]
        )

    def obs_ok(obs_tuple, mapping) -> bool:
        asts, inits, fin = obs_tuple
        for a in asts:
            if not ast_arity_ok(a, mapping):
                continue
            for w in inits:
                try:
                    out = execute_ast_clean(w, a, mapping)
                except WorldSemanticError:
                    continue
                if obs_matches_state(fin, out):
                    return True
        return False

    hyps: List[Tuple[Dict[str, Any], float]] = []
    if has_conflict:
        hyps = []
    elif noisy_obs and max_arity <= 2:
        eps = float(ep.get("eps_noise", 0.10)) or 0.10
        lls = []
        for idx_p, perm in enumerate(PERM_24):
            m = {v: prim_program(perm[i]) for i, v in enumerate(verbs[:4])}
            # Must satisfy any lawful obs
            if any(not obs_ok(o, m) for o in lawful_obs):
                continue
            tot_ll = 0.0
            valid = True
            for asts, inits, fin in noisy_obs:
                best = -1e18
                found = False
                for a in asts:
                    if not ast_arity_ok(a, m):
                        continue
                    for w in inits:
                        try:
                            out = execute_ast_clean(w, a, m)
                        except WorldSemanticError:
                            continue
                        found = True
                        ll = 0.0
                        for o_val, s_val in zip(fin, out):
                            if o_val == -1:
                                continue
                            ll += math.log(1.0 - eps) if o_val == s_val else math.log(eps / 6.0)
                        if ll > best:
                            best = ll
                if not found:
                    valid = False
                    break
                tot_ll += best
            if valid:
                lls.append((m, tot_ll))
        if lls:
            max_ll = max(x[1] for x in lls)
            ws = [(m, math.exp(ll - max_ll)) for m, ll in lls]
            s_w = sum(w for _, w in ws)
            hyps = [(m, w / s_w) for m, w in ws if w / s_w > 1e-12]
    else:
        # Try L0/L2 24 bijections if max_arity <= 2
        l0_hyps = []
        if max_arity <= 2 and len(verbs) <= 4:
            for perm in PERM_24:
                m = {v: prim_program(perm[i]) for i, v in enumerate(verbs[:4])}
                if all(obs_ok(o, m) for o in lawful_obs):
                    l0_hyps.append((m, 1.0))
        if l0_hyps or (comp_raw is None and ep["level"] != "L1"):
            hyps = l0_hyps
        else:
            # Composite search (clean-room bounded formal-op BFS up to depth 8, cap 100k)
            comp_cands = sorted((v, a) for v, a in arities.items() if a >= 3)
            if not comp_cands:
                comp_cands = sorted((v, a) for v, a in arities.items() if a == 2)
            seen_sigs = set()
            for comp_v, comp_a in comp_cands:
                classes = enumerate_denotation_classes_clean(comp_a, max_len=8, search_cap=100_000)
                rem_verbs = [v for v in verbs if v != comp_v]
                prim_maps = []
                if not rem_verbs:
                    prim_maps.append({})
                else:
                    seen_pm = set()
                    for perm in PERM_24:
                        ok = True
                        pm = {}
                        sig_parts = []
                        for i, rv in enumerate(rem_verbs):
                            pk = perm[i]
                            if rv in arities and arities[rv] != PRIM_ARITY[pk]:
                                ok = False
                                break
                            pm[rv] = prim_program(pk)
                            sig_parts.append(f"{rv}:{pk}")
                        sig_pm = ";".join(sig_parts)
                        if ok and sig_pm not in seen_pm:
                            seen_pm.add(sig_pm)
                            if all(
                                obs_ok(o, pm)
                                for o in lawful_obs
                                if not any(cl["action"]["verb"] == comp_v or (cl.get("otherwise") and cl["otherwise"]["verb"] == comp_v) for a in o[0] for cl in a["clauses"])
                            ):
                                prim_maps.append(pm)
                for pm in prim_maps:
                    for prog, sig in classes:
                        fm = dict(pm)
                        fm[comp_v] = prog
                        if all(obs_ok(o, fm) for o in lawful_obs):
                            full_sig = (comp_v, sig, tuple(sorted((k, program_denotation_sig(v)) for k, v in pm.items())))
                            if full_sig not in seen_sigs:
                                seen_sigs.add(full_sig)
                                hyps.append((fm, 1.0))

    # Aggregate final denotation set
    dist: Dict[Tuple[int, ...], float] = defaultdict(float)
    for m, w in hyps:
        valid_asts = [
            a for a in q_asts
            if all(
                (cl["action"]["verb"] in m and len(cl["action"]["args"]) == m[cl["action"]["verb"]][0])
                and (cl.get("otherwise") is None or (cl["otherwise"]["verb"] in m and len(cl["otherwise"]["args"]) == m[cl["otherwise"]["verb"]][0]))
                for cl in a["clauses"]
            )
        ]
        if not valid_asts or not q_inits:
            continue
        br = w / float(len(valid_asts) * len(q_inits))
        for qa in valid_asts:
            for qi in q_inits:
                try:
                    out = execute_ast_clean(qi, qa, m)
                    dist[out] += br
                except WorldSemanticError:
                    pass

    pred_worlds = sorted(dist.keys())
    map1_match = (max(dist.items(), key=lambda kv: kv[1])[0] in exp_worlds) if dist else (not exp_worlds)
    exact_set_match = (pred_worlds == sorted(exp_worlds))

    rel_match = True
    exp_rel = ev_only.get("expected_relational_label")
    if ep["query"]["query_kind"] == "RELATIONAL" and exp_rel is not None:
        tr = ep["query"]["target_relation"]
        pred_rel = eval_relational_clean(pred_worlds, int(tr["handle"]), int(tr["sym"]))
        rel_match = (pred_rel == exp_rel)

    return {
        "episode_id": ep["episode_id"],
        "level": ep["level"],
        "stratum": ep.get("stratum", "standard"),
        "noisy": bool(noisy_obs),
        "probes_ok": probes_ok,
        "temporal_order_ok": temporal_order_ok,
        "oracle_sound": oracle_sound,
        "exact_set_match": exact_set_match,
        "map1_match": map1_match,
        "rel_match": rel_match,
    }


def run_audit() -> Dict[str, Any]:
    t0 = time.perf_counter()
    splits = [
        ("AE-DEV", load_jsonl(AE01_BANK / "populations" / "ae_dev.jsonl")),
        ("AE-SELECT", load_jsonl(AE01_BANK / "populations" / "ae_select.jsonl")),
        ("AE-STRESS", load_jsonl(AE01_BANK / "populations" / "ae_stress.jsonl")),
        ("AE-CONFIRM_EXPOSED_REGRESSION", load_exposed_ae01_confirm()),
    ]
    summary_by_split: Dict[str, Any] = {}
    all_total = 0
    all_set_ok = 0
    all_map1_ok = 0
    all_rel_ok = 0
    all_oracle_ok = 0
    all_probes_ok = 0
    all_temp_ok = 0
    noiseless_total = 0
    noiseless_set_ok = 0
    noiseless_rel_ok = 0

    for split_name, eps in splits:
        n = len(eps)
        res = [verify_episode_clean(e) for e in eps]
        set_ok = sum(r["exact_set_match"] for r in res)
        map1_ok = sum(r["map1_match"] for r in res)
        rel_total = sum(1 for e in eps if e["query"]["query_kind"] == "RELATIONAL" and e["evaluator_only"].get("expected_relational_label") is not None)
        rel_ok = sum(r["rel_match"] for r in res if True)  # defaults True for EXECUTION
        oracle_ok = sum(r["oracle_sound"] for r in res)
        probes_ok = sum(r["probes_ok"] for r in res)
        temp_ok = sum(r["temporal_order_ok"] for r in res)
        nl_res = [r for r in res if not r["noisy"]]
        noisy_res = [r for r in res if r["noisy"]]

        all_total += n
        all_set_ok += set_ok
        all_map1_ok += map1_ok
        all_rel_ok += sum(1 for r, e in zip(res, eps) if e["query"]["query_kind"] == "RELATIONAL" and e["evaluator_only"].get("expected_relational_label") is not None and r["rel_match"])
        all_oracle_ok += oracle_ok
        all_probes_ok += probes_ok
        all_temp_ok += temp_ok
        noiseless_total += len(nl_res)
        noiseless_set_ok += sum(r["exact_set_match"] for r in nl_res)
        noiseless_rel_ok += sum(1 for r, e in zip(res, eps) if not r["noisy"] and e["query"]["query_kind"] == "RELATIONAL" and e["evaluator_only"].get("expected_relational_label") is not None and r["rel_match"])

        summary_by_split[split_name] = {
            "total": n,
            "noiseless_total": len(nl_res),
            "noiseless_exact_set_match": sum(r["exact_set_match"] for r in nl_res),
            "noisy_total": len(noisy_res),
            "noisy_map1_match": sum(r["map1_match"] for r in noisy_res),
            "exact_world_set_match": set_ok,
            "map1_match": map1_ok,
            "rel_total": rel_total,
            "rel_exact_match": rel_total - sum(1 for r in res if not r["rel_match"]),
            "hidden_oracle_soundness": oracle_ok,
            "multiworld_probes_ok": probes_ok,
            "temporal_before_order_ok": temp_ok,
            "mismatches_sample": [r for r in res if not r["exact_set_match"] or not r["rel_match"] or not r["oracle_sound"] or not r["probes_ok"]][:10],
        }

    elapsed = round(time.perf_counter() - t0, 3)
    out = {
        "schema": "ae02a.independent_exact_reference_audit/1",
        "elapsed_s": elapsed,
        "cleanroom_implementation": "pure_python_zero_rust_cli_calls",
        "overall": {
            "total_episodes": all_total,
            "noiseless_episodes": noiseless_total,
            "noiseless_exact_set_match": noiseless_set_ok,
            "noiseless_agreement_rate": noiseless_set_ok / max(1, noiseless_total),
            "overall_map1_match": all_map1_ok,
            "hidden_oracle_soundness": all_oracle_ok,
            "multiworld_probes_ok": all_probes_ok,
            "temporal_before_order_ok": all_temp_ok,
        },
        "by_split": summary_by_split,
    }
    out_path = AE02A_ROOT / "manifests" / "INDEPENDENT-EXACT-REFERENCE-AUDIT.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out["overall"], indent=2))
    for k, v in summary_by_split.items():
        print(f"  {k}: total={v['total']} noiseless_set={v['noiseless_exact_set_match']}/{v['noiseless_total']} map1={v['map1_match']}/{v['total']} rel={v['rel_exact_match']}/{v['rel_total']} oracle={v['hidden_oracle_soundness']}/{v['total']}")
    return out


if __name__ == "__main__":
    run_audit()
