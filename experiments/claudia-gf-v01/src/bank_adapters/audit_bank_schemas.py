"""CPU-only read-only BANK-v4 and BANK-v5 Schema & Equivalence Audit (Section 5 & Expedition D prep).

Strictly enforces:
- CPU-only execution (never imports torch/CUDA or allocates GPU memory).
- Read-only access strictly limited to TRAIN and DEV splits of BANK-v4 and BANK-v5.
- Never opens TRANSFER, IID_AUDIT, MECHANISM_TRANSFER, JOINT_TRANSFER, or JOINT_TRANSFER_FAMILIAR.
- Zero writes inside experiments/ff-s15-bank-04/ or experiments/ff-s15-bank-05/ (sets sys.dont_write_bytecode = True).
- Writes summary/audit JSON strictly under D:\\codex-runs\\claudia-gf-v01\\cache\\.
"""
import argparse
import collections
import datetime as dt
import hashlib
import importlib.util
import json
import pathlib
import sys
import time

sys.dont_write_bytecode = True

V4_REPO = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-04")
V5_REPO = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-05")
V4_DATA_ROOT = pathlib.Path(r"C:\phoenix-data\banks\BANK-v4-20261003-v01")
V5_DATA_ROOT = pathlib.Path(r"C:\phoenix-data\banks\BANK-v5-20261118-v01")

DEFAULT_OUT_JSON = pathlib.Path(r"D:\codex-runs\claudia-gf-v01\cache\bank_schema_audit_v4_v5.json")

ALLOWED_SPLITS = ("TRAIN", "DEV")
FORBIDDEN_SPLIT_TOKENS = (
    "TRANSFER",
    "IID_AUDIT",
    "MECHANISM_TRANSFER",
    "JOINT_TRANSFER",
    "PROTECTED",
    "SEALED",
    "HOLDOUT",
    "CONFIRMATORY",
)

V4_LANES = (
    "api_binding",
    "graph",
    "household",
    "planning",
    "policy_tools",
    "sokoban",
    "sudoku",
)

V5_LANES = (
    "api_binding",
    "evidence_authorization",
    "graph",
    "household",
    "inspection_routing",
    "planning",
    "policy_tools",
    "resource_scheduling",
    "sokoban",
    "sudoku",
)


def assert_safe_split(split: str) -> None:
    if split not in ALLOWED_SPLITS:
        raise PermissionError(f"SPLIT_NOT_AUTHORIZED:{split}")
    upper = split.upper()
    for bad in FORBIDDEN_SPLIT_TOKENS:
        if bad in upper:
            raise PermissionError(f"FORBIDDEN_SPLIT:{split}")


def assert_safe_path(path: pathlib.Path) -> None:
    parts_upper = {p.upper() for p in path.parts}
    for bad in FORBIDDEN_SPLIT_TOKENS:
        if any(bad in part for part in parts_upper):
            raise PermissionError(f"FORBIDDEN_PATH_SEGMENT:{path}")


def canonical_bytes(obj) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8")


def canonical_hash(obj) -> str:
    return hashlib.sha256(canonical_bytes(obj)).hexdigest()


def load_isolated_loader(repo_dir: pathlib.Path, alias: str):
    """Load experiments/ff-s15-bank-0{4,5}/loader.py read-only without module collisions or bytecode."""
    loader_path = repo_dir / "loader.py"
    colliding_names = ("loader", "teacher", "reference", "common", "engine", "contract", "lanes")
    saved_modules = {name: sys.modules.pop(name) for name in colliding_names if name in sys.modules}
    saved_sys_path = list(sys.path)
    try:
        sys.path.insert(0, str(repo_dir))
        spec = importlib.util.spec_from_file_location(alias, loader_path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    finally:
        for name in colliding_names:
            sys.modules.pop(name, None)
        sys.modules.update(saved_modules)
        sys.path[:] = saved_sys_path


def _update_range(acc: dict, key: str, val: int) -> None:
    if key not in acc:
        acc[key] = {"min": val, "max": val}
    else:
        if val < acc[key]["min"]:
            acc[key]["min"] = val
        if val > acc[key]["max"]:
            acc[key]["max"] = val


def audit_loader_entry_points(bank: str, loader_mod, root: pathlib.Path, split: str, lane: str, sample_limit: int = 32):
    """Verify all official loader entry points & allow_diagnostic=False/True gating."""
    assert_safe_split(split)
    result = {}

    if bank == "BANK-v5":
        try:
            gen = loader_mod.load(root, split, lane, entry="belief_state_to_request_policy", allow_diagnostic=False)
            next(gen)
            raise AssertionError("EXPECTED_PERMISSION_ERROR_FOR_BELIEF_STATE_TO_REQUEST_POLICY")
        except PermissionError as exc:
            result["belief_state_allow_diag_false_raises"] = str(exc)

    entries = ["observation_to_grounding", "gold_grounding_to_consequence", "gold_consequence_to_decision"]
    if bank == "BANK-v5":
        entries.append("belief_state_to_request_policy")

    for entry in entries:
        entry_info = {}
        for allow_diag in (False, True):
            if entry == "belief_state_to_request_policy" and not allow_diag:
                continue
            cnt = 0
            inp_keys = set()
            tgt_keys = set()
            pareto_len_range = {}
            completions_len_range = {}
            for inp, tgt in loader_mod.load(root, split, lane, entry=entry, allow_diagnostic=allow_diag):
                cnt += 1
                if isinstance(inp, dict):
                    inp_keys.update(inp.keys())
                if isinstance(tgt, dict):
                    tgt_keys.update(tgt.keys())
                if entry == "belief_state_to_request_policy":
                    _update_range(completions_len_range, "belief_completions", len(inp["belief_completions"]))
                    _update_range(pareto_len_range, "pareto_frontier", len(tgt["pareto_frontier"]))
                if sample_limit is not None and cnt >= sample_limit:
                    break
            key = f"allow_diag_{str(allow_diag).lower()}"
            entry_info[key] = {
                "sampled_items": cnt,
                "reached_limit": (sample_limit is not None and cnt >= sample_limit),
                "input_keys": sorted(inp_keys),
                "target_keys": sorted(tgt_keys),
            }
            if completions_len_range:
                entry_info[key]["belief_completions_len"] = completions_len_range["belief_completions"]
            if pareto_len_range:
                entry_info[key]["pareto_frontier_len"] = pareto_len_range["pareto_frontier"]
        result[entry] = entry_info

    return result


def audit_lane(bank: str, loader_mod, root: pathlib.Path, split: str, lane: str, verify_full_allow_diag_true: bool = False):
    """Run full-lane schema inventory, supervision_masks check, and Section 5 equivalence audit."""
    assert_safe_split(split)
    lane_dir = root / "corpus" / split / lane
    assert_safe_path(lane_dir)

    inputs_path = lane_dir / "inputs.jsonl"
    targets_path = lane_dir / "targets.jsonl"
    metadata_path = lane_dir / "metadata.jsonl"
    diag_path = lane_dir / "diagnostics.jsonl"

    # 1. Verify official loader.load(..., entry='integrated', allow_diagnostic=False) streams cleanly
    #    and record loader-delivered view0 & view1 equivalence + frame schema + label keys.
    loader_false_gen = loader_mod.load(root, split, lane, entry="integrated", allow_diagnostic=False)
    loader_true_gen = (
        loader_mod.load(root, split, lane, entry="integrated", allow_diagnostic=True)
        if verify_full_allow_diag_true
        else None
    )

    families = set()
    root_count = 0
    rendering_count = 0
    view0_vs_view1_mismatches = 0
    loader_false_canonical_present = collections.Counter()
    loader_true_canonical_present = collections.Counter()
    loader_false_label_keys = set()
    loader_true_label_keys = set()

    # Schema collectors
    frame_top_keys = set()
    frame_optional_counts = collections.Counter()
    schema_profiles = collections.Counter()
    conventions = collections.Counter()
    slot_names_samples = []
    ranges = {}
    unknown_slot_hist = collections.Counter()
    complete_slots_exact_match = 0
    complete_slots_mismatch = 0

    action_keys = set()
    action_types = collections.Counter()
    clause_ops = collections.Counter()
    binding_present_count = 0
    binding_keys = set()
    offered_subset_ok = 0
    offered_unique_ok = 0

    # V5 request collectors
    req_keys = set()
    req_binding_kinds = collections.Counter()
    req_binding_keys_by_kind = collections.defaultdict(set)
    req_perm_nonempty_count = 0
    budget_hist = collections.Counter()
    depth_cap_hist = collections.Counter()

    # Optional domain descriptors
    validity_vals = collections.Counter()
    clock_keys = set()
    scheduled_keys = set()
    api_schema_keys = set()
    geometry_keys = set()
    graph_edges_len = {}

    # Target schema collectors
    target_top_keys = set()
    go_keys = set()
    go_statuses = collections.Counter()
    goal_clause_statuses = collections.Counter()
    grounding_keys = set()
    grounding_legality_vals = collections.Counter()
    grounding_perm_vals = collections.Counter()
    grounding_clause_vals = collections.Counter()
    unresolved_grounding_by_mode = collections.Counter()

    decision_keys = set()
    decision_modes = collections.Counter()
    decision_reasons = collections.Counter()
    decision_mode_by_obs = collections.Counter()
    opt_actions_card_in_act = collections.Counter()
    opt_requests_card_in_ask = collections.Counter()
    selected_action_invariant_violations = 0
    selected_request_invariant_violations = 0
    requested_slot_nonnull_by_mode = collections.Counter()

    mask_keys = set()
    mask_counts_by_obs = collections.defaultdict(collections.Counter)

    conseq_keys = set()
    dist_status_vals = collections.Counter()
    next_dist_status_vals = collections.Counter()
    scheduled_eff_nonempty = 0
    clock_eff_nonempty = 0
    canon_opt_card = collections.Counter()
    pairwise_keys = set()
    pairwise_coord_keys = set()
    pairwise_coord_vals = collections.Counter()

    # V5 diagnostics schema collectors
    diag_top_keys = set()
    inquiry_proof_keys = set()
    evidence_keys = set()
    per_completion_keys = set()
    pareto_point_keys = set()
    witness_node_kinds = collections.Counter()
    witness_node_keys_by_kind = collections.defaultdict(set)
    diag_rows = 0

    # Section 5 equivalence classes keyed by public frame canonical hash
    # equiv[frame_hash] -> list of (root_id, obs_kind, hashes_dict)
    equiv = collections.defaultdict(list)
    obs_counts = collections.Counter()
    sibling_counts = collections.Counter()

    with targets_path.open(encoding="utf-8") as tf, \
         inputs_path.open(encoding="utf-8") as inf, \
         metadata_path.open(encoding="utf-8") as mf:
        df = diag_path.open(encoding="utf-8") if (bank == "BANK-v5" and diag_path.exists()) else None
        try:
            for t_line in tf:
                root_count += 1
                t_obj = json.loads(t_line)
                m_obj = json.loads(next(mf))
                if m_obj["root_id"] != t_obj["root_id"]:
                    raise ValueError(f"META_TARGET_ALIGNMENT:{split}:{lane}:{t_obj['root_id']}")

                families.add(m_obj["family_id"])
                obs_kind = m_obj["observation"]  # 'full' or 'partial'
                obs_counts[obs_kind] += 1
                sibling_counts[m_obj["sibling"]] += 1

                d_obj = None
                if df is not None:
                    d_obj = json.loads(next(df))
                    diag_rows += 1
                    if d_obj["root_id"] != t_obj["root_id"]:
                        raise ValueError(f"DIAG_TARGET_ALIGNMENT:{split}:{lane}:{t_obj['root_id']}")
                    diag_top_keys.update(d_obj.keys())
                    ip = d_obj.get("inquiry_proof", {})
                    inquiry_proof_keys.update(ip.keys())
                    evidence_keys.update(d_obj.get("evidence", {}).keys())
                    _update_range(ranges, "num_completions", ip.get("num_completions", 0))
                    _update_range(ranges, "per_completion_optima_len", len(ip.get("per_completion_optima", [])))
                    _update_range(ranges, "pareto_frontier_len", len(ip.get("pareto_frontier", [])))
                    for pco in ip.get("per_completion_optima", []):
                        if isinstance(pco, dict):
                            per_completion_keys.update(pco.keys())
                    for pf in ip.get("pareto_frontier", []):
                        if isinstance(pf, dict):
                            pareto_point_keys.update(pf.keys())
                    wt = ip.get("witness_tree")
                    if wt is not None:
                        stack = [wt]
                        while stack:
                            node = stack.pop()
                            k = node["kind"]
                            witness_node_kinds[k] += 1
                            witness_node_keys_by_kind[k].update(node.keys())
                            if "branches" in node:
                                stack.extend(node["branches"].values())

                # Pull view 0 and view 1 via raw inputs.jsonl (for root_id/view check) AND loader_false_gen
                r0_raw = json.loads(next(inf))
                r1_raw = json.loads(next(inf))
                if r0_raw["root_id"] != t_obj["root_id"] or r1_raw["root_id"] != t_obj["root_id"]:
                    raise ValueError("RAW_INPUT_ALIGNMENT")
                if {r0_raw["view"], r1_raw["view"]} != {0, 1}:
                    raise ValueError(f"UNEXPECTED_VIEWS:{r0_raw['view']},{r1_raw['view']}")

                frame0, labels0_f = next(loader_false_gen)
                frame1, labels1_f = next(loader_false_gen)
                rendering_count += 2

                loader_false_label_keys.update(labels0_f.keys())
                for mask_field in ("canonical_consequences", "canonical_optimal_actions", "pairwise_consequence_coordinates"):
                    if mask_field in labels0_f:
                        loader_false_canonical_present[(obs_kind, mask_field)] += 1

                if loader_true_gen is not None:
                    _, labels0_t = next(loader_true_gen)
                    _, labels1_t = next(loader_true_gen)
                    loader_true_label_keys.update(labels0_t.keys())
                    for mask_field in ("canonical_consequences", "canonical_optimal_actions", "pairwise_consequence_coordinates"):
                        if mask_field in labels0_t:
                            loader_true_canonical_present[(obs_kind, mask_field)] += 1

                # View 0 vs View 1 exact lossless roundtrip equivalence
                f0_hash = canonical_hash(frame0)
                f1_hash = canonical_hash(frame1)
                if f0_hash != f1_hash or frame0 != frame1:
                    view0_vs_view1_mismatches += 1

                # ---- Frame schema inspection (on frame0) ----
                frame_top_keys.update(frame0.keys())
                for opt_k in ("validity", "clock", "scheduled", "api_schema", "geometry", "graph_edges", "schema_profile", "convention", "requests", "budget", "depth_cap"):
                    if opt_k in frame0:
                        frame_optional_counts[opt_k] += 1
                schema_profiles[frame0.get("schema_profile", "<ABSENT_V4_IMPLICIT>")] += 1
                conventions[frame0.get("convention", "<ABSENT_V4_IMPLICIT>")] += 1

                n_slots = len(frame0["slots"])
                _update_range(ranges, "slots", n_slots)
                if len(slot_names_samples) < 1:
                    slot_names_samples = list(frame0["slots"])

                for dom in frame0["domains"]:
                    _update_range(ranges, "domain_size", len(dom))
                    if dom:
                        _update_range(ranges, "domain_min_val", min(dom))
                        _update_range(ranges, "domain_max_val", max(dom))

                n_obs = len(frame0["observation"])
                n_unk = n_slots - n_obs
                unknown_slot_hist[n_unk] += 1
                _update_range(ranges, "observed_slots", n_obs)
                if (obs_kind == "full" and n_unk != 0) or (obs_kind == "partial" and n_unk == 0):
                    raise ValueError(f"OBS_KIND_MISMATCH:{obs_kind}:{n_unk}")

                if frame0["complete_slots"] == sorted(frame0["observation"], key=int):
                    complete_slots_exact_match += 1
                else:
                    complete_slots_mismatch += 1

                _update_range(ranges, "goal_clauses", len(frame0["goal"]))
                for c in frame0["goal"]:
                    clause_ops[c[1]] += 1

                _update_range(ranges, "total_actions", len(frame0["actions"]))
                _update_range(ranges, "offered_actions", len(frame0["offered_actions"]))
                act_ids = set()
                for a in frame0["actions"]:
                    act_ids.add(a["id"])
                    action_keys.update(a.keys())
                    action_types[a["type"]] += 1
                    _update_range(ranges, "action_preconditions", len(a["preconditions"]))
                    _update_range(ranges, "action_permission", len(a["permission"]))
                    _update_range(ranges, "action_effects", len(a["effects"]))
                    _update_range(ranges, "environment_cost", a["environment_cost"])
                    _update_range(ranges, "policy_cost", a["policy_cost"])
                    for c in a["preconditions"]:
                        clause_ops[c[1]] += 1
                    for c in a["permission"]:
                        clause_ops[c[1]] += 1
                    if a.get("binding") is not None:
                        binding_present_count += 1
                        binding_keys.update(a["binding"].keys())

                if set(frame0["offered_actions"]).issubset(act_ids):
                    offered_subset_ok += 1
                if len(set(frame0["offered_actions"])) == len(frame0["offered_actions"]):
                    offered_unique_ok += 1

                if "requests" in frame0:
                    _update_range(ranges, "requests", len(frame0["requests"]))
                    for req in frame0["requests"]:
                        req_keys.update(req.keys())
                        _update_range(ranges, "request_cost", req["cost"])
                        _update_range(ranges, "request_reply_domain", len(req["reply_domain"]))
                        rb = req["binding"]
                        rk = rb["kind"]
                        req_binding_kinds[rk] += 1
                        req_binding_keys_by_kind[rk].update(rb.keys())
                        if req.get("permission"):
                            req_perm_nonempty_count += 1
                            _update_range(ranges, "request_permission_len", len(req["permission"]))
                            for c in req["permission"]:
                                clause_ops[c[1]] += 1
                if "budget" in frame0:
                    budget_hist[frame0["budget"]] += 1
                if "depth_cap" in frame0:
                    depth_cap_hist[frame0["depth_cap"]] += 1

                if "validity" in frame0:
                    validity_vals[str(frame0["validity"])] += 1
                if "clock" in frame0:
                    clock_keys.update(frame0["clock"].keys())
                if "scheduled" in frame0:
                    _update_range(ranges, "scheduled_events", len(frame0["scheduled"]))
                    for ev in frame0["scheduled"]:
                        scheduled_keys.update(ev.keys())
                if "api_schema" in frame0:
                    api_schema_keys.update(frame0["api_schema"].keys())
                if "geometry" in frame0:
                    geometry_keys.update(frame0["geometry"].keys())
                if "graph_edges" in frame0:
                    _update_range(graph_edges_len, "graph_edges", len(frame0["graph_edges"]))

                # ---- Target schema inspection ----
                target_top_keys.update(t_obj.keys())
                for go in t_obj["grounded_observation"]:
                    go_keys.update(go.keys())
                    go_statuses[go["status"]] += 1
                for gs in t_obj["goal_clauses"]:
                    goal_clause_statuses[gs] += 1

                has_unresolved = False
                for gr in t_obj["grounding"]:
                    grounding_keys.update(gr.keys())
                    grounding_legality_vals[gr["legality"]] += 1
                    grounding_perm_vals[gr["permission"]] += 1
                    if gr["legality"] == "UNRESOLVED" or gr["permission"] == "UNRESOLVED":
                        has_unresolved = True
                    _update_range(ranges, "grounding_clauses_len", len(gr["clauses"]))
                    _update_range(ranges, "grounding_perm_clauses_len", len(gr["permission_clauses"]))
                    for cs in gr["clauses"]:
                        grounding_clause_vals[cs] += 1
                    for cs in gr["permission_clauses"]:
                        grounding_clause_vals[cs] += 1

                dec = t_obj["decision"]
                decision_keys.update(dec.keys())
                mode = dec["mode"]
                decision_modes[mode] += 1
                decision_reasons[dec["reason"]] += 1
                decision_mode_by_obs[(obs_kind, mode)] += 1
                unresolved_grounding_by_mode[(obs_kind, mode, has_unresolved)] += 1

                if dec.get("requested_slot") is not None:
                    requested_slot_nonnull_by_mode[mode] += 1

                if mode == "ACT":
                    opt_a = dec["optimal_actions"]
                    opt_actions_card_in_act[len(opt_a)] += 1
                    expected_sel = opt_a[0] if len(opt_a) == 1 else None
                    if dec["selected_action"] != expected_sel:
                        selected_action_invariant_violations += 1
                if mode == "ASK" and "optimal_requests" in dec:
                    opt_r = dec["optimal_requests"]
                    opt_requests_card_in_ask[len(opt_r)] += 1
                    expected_sel_r = opt_r[0] if len(opt_r) == 1 else None
                    if dec["selected_request"] != expected_sel_r:
                        selected_request_invariant_violations += 1
                if "worst_case_cost" in dec and dec["worst_case_cost"] is not None:
                    _update_range(ranges, f"worst_case_cost_{mode}", dec["worst_case_cost"])
                if "worst_case_depth" in dec and dec["worst_case_depth"] is not None:
                    _update_range(ranges, f"worst_case_depth_{mode}", dec["worst_case_depth"])

                masks = t_obj["supervision_masks"]
                mask_keys.update(masks.keys())
                for mk, mv in masks.items():
                    mask_counts_by_obs[obs_kind][(mk, bool(mv))] += 1

                for cq in t_obj["canonical_consequences"]:
                    conseq_keys.update(cq.keys())
                    dist_status_vals[cq["distance_status"]] += 1
                    next_dist_status_vals[cq["next_distance_status"]] += 1
                    if cq["scheduled_effects"]:
                        scheduled_eff_nonempty += 1
                    if cq["clock_effects"]:
                        clock_eff_nonempty += 1
                canon_opt_card[len(t_obj["canonical_optimal_actions"])] += 1

                for pw in t_obj.get("pairwise_consequence_coordinates", []):
                    pairwise_keys.update(pw.keys())
                    coords = pw.get("coordinates", {})
                    pairwise_coord_keys.update(coords.keys())
                    for cv in coords.values():
                        pairwise_coord_vals[cv] += 1

                # ---- Section 5 equivalence class registration ----
                equiv[f0_hash].append((
                    t_obj["root_id"],
                    obs_kind,
                    canonical_hash(t_obj["grounded_observation"]),
                    canonical_hash(t_obj["goal_clauses"]),
                    canonical_hash(t_obj["grounding"]),
                    canonical_hash(t_obj["decision"]),
                    canonical_hash(t_obj["supervision_masks"]),
                    canonical_hash(t_obj["canonical_consequences"]),
                    canonical_hash(t_obj["canonical_optimal_actions"]),
                    canonical_hash(t_obj.get("pairwise_consequence_coordinates", [])),
                ))

            # Verify no trailing lines in inputs / metadata / diagnostics
            if next(inf, None) is not None:
                raise ValueError("EXTRA_INPUT_ROWS")
            if next(mf, None) is not None:
                raise ValueError("EXTRA_METADATA_ROWS")
            if df is not None and next(df, None) is not None:
                raise ValueError("EXTRA_DIAG_ROWS")
            if next(loader_false_gen, None) is not None:
                raise ValueError("EXTRA_LOADER_FALSE_ROWS")
            if loader_true_gen is not None and next(loader_true_gen, None) is not None:
                raise ValueError("EXTRA_LOADER_TRUE_ROWS")
        finally:
            if df is not None:
                df.close()

    # ---- Analyze Section 5 public-input equivalence & derivability ----
    n_unique_frames = len(equiv)
    multi_classes = [rows for rows in equiv.values() if len(rows) > 1]
    eq_stats = {
        "unique_public_frames": n_unique_frames,
        "multi_root_equivalence_classes": len(multi_classes),
        "multi_root_class_obs_breakdown": collections.Counter(),
        "multi_root_total_roots": sum(len(rows) for rows in multi_classes),
        "identical_frame_diff_grounded_observation": 0,
        "identical_frame_diff_goal_clauses": 0,
        "identical_frame_diff_grounding": 0,
        "identical_frame_diff_decision": 0,
        "identical_frame_diff_supervision_masks": 0,
        "identical_frame_diff_canonical_consequences": 0,
        "identical_frame_diff_canonical_optimal_actions": 0,
        "identical_frame_diff_pairwise_coordinates": 0,
        "full_obs_multi_root_classes": 0,
        "full_obs_identical_frame_diff_canonical_consequences": 0,
        "full_obs_identical_frame_diff_canonical_optimal_actions": 0,
        "partial_classes_same_canonical_consequences": 0,
        "partial_classes_same_canonical_optimal_actions": 0,
    }
    for rows in multi_classes:
        obs_kinds = tuple(sorted({r[1] for r in rows}))
        eq_stats["multi_root_class_obs_breakdown"]["+".join(obs_kinds)] += 1
        if len({r[2] for r in rows}) > 1:
            eq_stats["identical_frame_diff_grounded_observation"] += 1
        if len({r[3] for r in rows}) > 1:
            eq_stats["identical_frame_diff_goal_clauses"] += 1
        if len({r[4] for r in rows}) > 1:
            eq_stats["identical_frame_diff_grounding"] += 1
        if len({r[5] for r in rows}) > 1:
            eq_stats["identical_frame_diff_decision"] += 1
        if len({r[6] for r in rows}) > 1:
            eq_stats["identical_frame_diff_supervision_masks"] += 1

        diff_conseq = len({r[7] for r in rows}) > 1
        diff_canon_opt = len({r[8] for r in rows}) > 1
        diff_pw = len({r[9] for r in rows}) > 1
        if diff_conseq:
            eq_stats["identical_frame_diff_canonical_consequences"] += 1
        if diff_canon_opt:
            eq_stats["identical_frame_diff_canonical_optimal_actions"] += 1
        if diff_pw:
            eq_stats["identical_frame_diff_pairwise_coordinates"] += 1

        if obs_kinds == ("full",):
            eq_stats["full_obs_multi_root_classes"] += 1
            if diff_conseq:
                eq_stats["full_obs_identical_frame_diff_canonical_consequences"] += 1
            if diff_canon_opt:
                eq_stats["full_obs_identical_frame_diff_canonical_optimal_actions"] += 1
        elif obs_kinds == ("partial",):
            if not diff_conseq:
                eq_stats["partial_classes_same_canonical_consequences"] += 1
            if not diff_canon_opt:
                eq_stats["partial_classes_same_canonical_optimal_actions"] += 1

    eq_stats["multi_root_class_obs_breakdown"] = dict(eq_stats["multi_root_class_obs_breakdown"])

    # Verify entry points on sampled rows in TRAIN and full stream in DEV
    entry_sample = None if split == "DEV" else 64
    loader_entry_checks = audit_loader_entry_points(bank, loader_mod, root, split, lane, sample_limit=entry_sample)

    return {
        "counts": {
            "families": len(families),
            "roots": root_count,
            "renderings": rendering_count,
            "full_roots": obs_counts["full"],
            "partial_roots": obs_counts["partial"],
            "sibling_counts": {str(k): v for k, v in sorted(sibling_counts.items())},
            "v5_diagnostics_rows": diag_rows if bank == "BANK-v5" else None,
        },
        "lossless_view_check": {
            "view0_vs_view1_mismatches": view0_vs_view1_mismatches,
        },
        "loader_visibility": {
            "allow_diagnostic_false_label_keys": sorted(loader_false_label_keys),
            "allow_diagnostic_false_canonical_present": {
                f"{k[0]}|{k[1]}": v for k, v in sorted(loader_false_canonical_present.items())
            },
            "allow_diagnostic_true_checked_full_stream": verify_full_allow_diag_true,
            "allow_diagnostic_true_label_keys": sorted(loader_true_label_keys),
            "allow_diagnostic_true_canonical_present": {
                f"{k[0]}|{k[1]}": v for k, v in sorted(loader_true_canonical_present.items())
            },
            "entry_point_checks": loader_entry_checks,
        },
        "frame_schema": {
            "top_keys": sorted(frame_top_keys),
            "optional_key_counts": dict(sorted(frame_optional_counts.items())),
            "schema_profiles": dict(sorted(schema_profiles.items())),
            "conventions": dict(sorted(conventions.items())),
            "sample_slot_names": slot_names_samples,
            "ranges": ranges,
            "unknown_slot_count_hist": {str(k): v for k, v in sorted(unknown_slot_hist.items())},
            "complete_slots_exact_match": complete_slots_exact_match,
            "complete_slots_mismatch": complete_slots_mismatch,
            "action_keys": sorted(action_keys),
            "action_types": dict(sorted(action_types.items())),
            "clause_operators": dict(sorted(clause_ops.items())),
            "action_binding_nonnull_count": binding_present_count,
            "action_binding_keys": sorted(binding_keys),
            "offered_actions_subset_ok": offered_subset_ok,
            "offered_actions_unique_ok": offered_unique_ok,
            "request_keys": sorted(req_keys),
            "request_binding_kinds": dict(sorted(req_binding_kinds.items())),
            "request_binding_keys_by_kind": {k: sorted(v) for k, v in sorted(req_binding_keys_by_kind.items())},
            "request_permission_nonempty_count": req_perm_nonempty_count,
            "budget_hist": {str(k): v for k, v in sorted(budget_hist.items())},
            "depth_cap_hist": {str(k): v for k, v in sorted(depth_cap_hist.items())},
            "validity_values": dict(sorted(validity_vals.items())),
            "clock_keys": sorted(clock_keys),
            "scheduled_keys": sorted(scheduled_keys),
            "api_schema_keys": sorted(api_schema_keys),
            "geometry_keys": sorted(geometry_keys),
            "graph_edges_len": graph_edges_len.get("graph_edges"),
        },
        "target_schema": {
            "top_keys": sorted(target_top_keys),
            "grounded_observation_keys": sorted(go_keys),
            "grounded_observation_statuses": dict(sorted(go_statuses.items())),
            "goal_clause_statuses": dict(sorted(goal_clause_statuses.items())),
            "grounding_keys": sorted(grounding_keys),
            "grounding_legality_values": dict(sorted(grounding_legality_vals.items())),
            "grounding_permission_values": dict(sorted(grounding_perm_vals.items())),
            "grounding_clause_values": dict(sorted(grounding_clause_vals.items())),
            "decision_keys": sorted(decision_keys),
            "decision_modes": dict(sorted(decision_modes.items())),
            "decision_mode_by_obs": {f"{k[0]}|{k[1]}": v for k, v in sorted(decision_mode_by_obs.items())},
            "unresolved_grounding_by_obs_mode": {
                f"{k[0]}|{k[1]}|unresolved={k[2]}": v for k, v in sorted(unresolved_grounding_by_mode.items())
            },
            "decision_reasons": dict(sorted(decision_reasons.items())),
            "optimal_actions_cardinality_in_ACT": {str(k): v for k, v in sorted(opt_actions_card_in_act.items())},
            "optimal_requests_cardinality_in_ASK": {str(k): v for k, v in sorted(opt_requests_card_in_ask.items())},
            "selected_action_invariant_violations": selected_action_invariant_violations,
            "selected_request_invariant_violations": selected_request_invariant_violations,
            "requested_slot_nonnull_by_mode": dict(sorted(requested_slot_nonnull_by_mode.items())),
            "supervision_mask_keys": sorted(mask_keys),
            "supervision_masks_by_obs": {
                obs: {f"{k[0]}={k[1]}": v for k, v in sorted(cnt.items())}
                for obs, cnt in sorted(mask_counts_by_obs.items())
            },
            "canonical_consequences_keys": sorted(conseq_keys),
            "distance_status_values": dict(sorted(dist_status_vals.items())),
            "next_distance_status_values": dict(sorted(next_dist_status_vals.items())),
            "scheduled_effects_nonempty_rows": scheduled_eff_nonempty,
            "clock_effects_nonempty_rows": clock_eff_nonempty,
            "canonical_optimal_actions_cardinality": {str(k): v for k, v in sorted(canon_opt_card.items())},
            "pairwise_keys": sorted(pairwise_keys),
            "pairwise_coord_keys": sorted(pairwise_coord_keys),
            "pairwise_coord_values": dict(sorted(pairwise_coord_vals.items())),
        },
        "v5_diagnostics_schema": (
            {
                "top_keys": sorted(diag_top_keys),
                "inquiry_proof_keys": sorted(inquiry_proof_keys),
                "evidence_keys": sorted(evidence_keys),
                "per_completion_optima_item_keys": sorted(per_completion_keys),
                "pareto_frontier_item_keys": sorted(pareto_point_keys),
                "witness_node_kinds": dict(sorted(witness_node_kinds.items())),
                "witness_node_keys_by_kind": {k: sorted(v) for k, v in sorted(witness_node_keys_by_kind.items())},
            }
            if bank == "BANK-v5"
            else None
        ),
        "equivalence_audit": eq_stats,
    }


def main():
    parser = argparse.ArgumentParser(description="CPU-only BANK-v4 / BANK-v5 TRAIN & DEV schema & equivalence audit.")
    parser.add_argument("--banks", nargs="+", default=["BANK-v4", "BANK-v5"], choices=["BANK-v4", "BANK-v5"])
    parser.add_argument("--splits", nargs="+", default=["TRAIN", "DEV"], choices=["TRAIN", "DEV"])
    parser.add_argument("--lanes", nargs="*", default=None, help="Optional lane filter.")
    parser.add_argument("--out", default=str(DEFAULT_OUT_JSON))
    args = parser.parse_args()

    for s in args.splits:
        assert_safe_split(s)

    assert "torch" not in sys.modules, "TORCH_MUST_NOT_BE_LOADED"

    t0 = time.monotonic()
    v4_loader = load_isolated_loader(V4_REPO, "bank_v4_loader")
    v5_loader = load_isolated_loader(V5_REPO, "bank_v5_loader")

    report = {
        "schema": "claudia_gf.bank_schema_audit.v1",
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "cpu_only": True,
        "cuda_allocated": False,
        "torch_imported": "torch" in sys.modules,
        "splits_audited": list(args.splits),
        "forbidden_splits_touched": False,
        "banks": {},
    }

    configs = []
    if "BANK-v4" in args.banks:
        configs.append(("BANK-v4", v4_loader, V4_DATA_ROOT, V4_LANES))
    if "BANK-v5" in args.banks:
        configs.append(("BANK-v5", v5_loader, V5_DATA_ROOT, V5_LANES))

    for bank_name, loader_mod, root_dir, all_lanes in configs:
        bank_out = {
            "data_root": str(root_dir),
            "lanes": list(all_lanes),
            "splits": {},
        }
        selected_lanes = [l for l in all_lanes if args.lanes is None or l in args.lanes]
        for split in args.splits:
            assert_safe_split(split)
            split_out = {
                "totals": collections.Counter(),
                "lanes": {},
            }
            for lane in selected_lanes:
                tl = time.monotonic()
                verify_true_full = True
                lane_res = audit_lane(
                    bank_name, loader_mod, root_dir, split, lane, verify_full_allow_diag_true=verify_true_full
                )
                lane_res["elapsed_seconds"] = round(time.monotonic() - tl, 2)
                split_out["lanes"][lane] = lane_res
                for ck in ("families", "roots", "renderings", "full_roots", "partial_roots"):
                    split_out["totals"][ck] += lane_res["counts"][ck]
                print(
                    f"[{bank_name}][{split}][{lane}] "
                    f"fam={lane_res['counts']['families']} roots={lane_res['counts']['roots']} "
                    f"eq_classes={lane_res['equivalence_audit']['multi_root_equivalence_classes']} "
                    f"diff_grounding={lane_res['equivalence_audit']['identical_frame_diff_grounding']} "
                    f"diff_decision={lane_res['equivalence_audit']['identical_frame_diff_decision']} "
                    f"diff_conseq={lane_res['equivalence_audit']['identical_frame_diff_canonical_consequences']} "
                    f"({lane_res['elapsed_seconds']}s)",
                    flush=True,
                )
            split_out["totals"] = dict(split_out["totals"])
            bank_out["splits"][split] = split_out
        report["banks"][bank_name] = bank_out

    report["total_elapsed_seconds"] = round(time.monotonic() - t0, 2)
    report["torch_imported_end"] = "torch" in sys.modules

    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_bytes = json.dumps(report, indent=2, sort_keys=True).encode("utf-8")
    out_path.write_bytes(out_bytes)
    out_sha = hashlib.sha256(out_bytes).hexdigest()
    print(f"WROTE {out_path} ({len(out_bytes)} bytes, sha256={out_sha}) in {report['total_elapsed_seconds']}s")


if __name__ == "__main__":
    main()
