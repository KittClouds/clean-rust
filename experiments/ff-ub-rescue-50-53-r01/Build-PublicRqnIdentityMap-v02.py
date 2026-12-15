"""Build the frozen R/Q/N initial-state identity map without reading truth files."""
from __future__ import annotations

import hashlib
import itertools
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(r"C:\phoenix-target-overgraph\ff-ub-53-20261018-v02")
OUT = Path(__file__).resolve().parent
MAP_PATH = OUT / "RQN-PUBLIC-INITIAL-IDENTITY-MAP-v02.jsonl"
REPORT_PATH = OUT / "RQN-PUBLIC-JOIN-VERIFICATION-v02.json"
MANIFEST_PATH = ROOT / "RUN-MANIFEST.json"
INCIDENT_REF = "R1-PRETRUTH-ACCESS-INCIDENT-v01.json"
CONDITIONS = ("original", "contains", "passive", "mixed")
ENTITY = re.compile(r"Entity([0-9]+)")
QUESTION = "Which premise gives the immediate container of Entity{current}? The goal is Entity{goal}."


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path):
    with path.open("r", encoding="utf-8") as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def sha_text(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def canonical_sha(value) -> str:
    encoded = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(encoded.encode("utf-8")).hexdigest()


def stable(value) -> int:
    return int(hashlib.sha256(str(value).encode("utf-8")).hexdigest()[:16], 16)


def render_fact(child: int, parent: int, form: str) -> str:
    if form == "original":
        return f"Entity{child} is immediately inside Entity{parent}."
    if form == "contains":
        return f"Entity{parent} immediately contains Entity{child}."
    if form == "passive":
        return f"Entity{child} is immediately contained by Entity{parent}."
    raise ValueError(f"Unexpected candidate form: {form}")


def surface_mapping(row, current: int, surface: str, selection):
    if surface == "LEGACY":
        order = list(dict.fromkeys([current, row["goal"]] + list(range(40))))
        return {entity: f"Entity{index}" for index, entity in enumerate(order)}

    match = re.fullmatch(r"C([0-9]+)_N([0-9]+)", surface)
    if match is None:
        raise ValueError(f"Unrecognized surface: {surface}")
    current_alias, neighbor_alias = map(int, match.groups())
    partner = row["paired_entity"] if current != row["paired_entity"] else row["start"]
    if current == row["goal"] or partner in (current, row["goal"]):
        raise ValueError("Fresh surface role collision")

    other = [value for value in range(40) if value not in (current, partner, row["goal"])]
    rotation = stable(["FF-UB-53-GOAL-INVARIANT-ARBITRATION-20261018-v02",
                       "background", row["family_id"]]) % 37
    background = selection["background_aliases"]
    rotated = background[rotation:] + background[:rotation]
    mapping = {current: f"Entity{current_alias}", partner: f"Entity{neighbor_alias}",
               row["goal"]: "Entity1"}
    mapping.update({entity: f"Entity{alias}" for entity, alias in zip(other, rotated)})
    if len(mapping) != 40 or len(set(mapping.values())) != 40:
        raise ValueError("Fresh identifier mapping is not one-to-one")
    return mapping


def packet_projection(feature_id, catalog, expected_fact, expected_current, expected_goal):
    if feature_id is None:
        return None
    item = catalog.get(feature_id)
    if item is None or item["feature_id"] != feature_id:
        raise ValueError(f"Unknown feature id {feature_id}")
    expected_question = QUESTION.format(current=expected_current, goal=expected_goal)
    expected_text = f"Premise: {expected_fact}\nQuestion: {expected_question}"
    if item["fact"] != expected_fact or item["question"] != expected_question or item["text"] != expected_text:
        raise ValueError(f"Feature {feature_id} does not match expected exact rendered packet")
    return sha_text(item["text"])


def menu_key(row):
    return (row["domain"], row["case_id"], row["surface"], row["condition"], row["current"])


def main():
    if MAP_PATH.exists() or REPORT_PATH.exists():
        raise FileExistsError("Preserve existing attempt; create a new version for any rerun")

    manifest = read_json(MANIFEST_PATH)
    selection = read_json(ROOT / "ALIAS-SELECTION.json")
    fresh = list(read_jsonl(ROOT / "PUBLIC.jsonl"))
    regression = list(read_jsonl(ROOT / "REGRESSION-PUBLIC.jsonl"))
    for row in fresh:
        row["domain"] = "FRESH"
    public_rows = fresh + regression

    public_index = {}
    duplicate_public_keys = 0
    for row in public_rows:
        identity = (row["domain"], row["case_id"])
        if identity in public_index:
            duplicate_public_keys += 1
        public_index[identity] = row

    catalog = {}
    duplicate_catalog_ids = 0
    duplicate_catalog_texts = 0
    catalog_text_ids = defaultdict(list)
    for item in read_jsonl(ROOT / "EVAL-CATALOG.jsonl"):
        fid = int(item["feature_id"])
        projected = {key: item[key] for key in ("feature_id", "fact", "question", "text")}
        if fid in catalog:
            duplicate_catalog_ids += 1
        catalog[fid] = projected
        catalog_text_ids[item["text"]].append(fid)
    duplicate_catalog_texts = sum(len(ids) - 1 for ids in catalog_text_ids.values() if len(ids) > 1)

    surfaces_by_domain = {
        "FRESH": [f"C{current}_N{neighbor}"
                  for current, neighbor in itertools.product(selection["currents"], selection["neighbors"])],
    }
    for row in regression:
        surfaces_by_domain.setdefault(row["domain"], ["LEGACY"])

    expected_keys = set()
    for row in public_rows:
        for surface in surfaces_by_domain[row["domain"]]:
            for condition in CONDITIONS:
                expected_keys.add((row["domain"], row["case_id"], surface, condition, row["start"]))

    menu_index = {}
    duplicate_menu_keys = 0
    initial_menus = []
    for menu in read_jsonl(ROOT / "REQUEST-MENUS.jsonl"):
        identity = menu_key(menu)
        if identity in menu_index:
            duplicate_menu_keys += 1
        menu_index[identity] = menu
        row = public_index.get((menu["domain"], menu["case_id"]))
        if row is not None and menu["current"] == row["start"]:
            initial_menus.append(menu)

    request_index = {}
    duplicate_request_keys = 0
    for request in read_jsonl(ROOT / "REQUESTS.jsonl"):
        identity = menu_key(request)
        if identity in request_index:
            duplicate_request_keys += 1
        request_index[identity] = request

    feature_mapping_errors = Counter()
    candidate_set_mismatches = 0
    ambiguous_candidate_mappings = 0
    score_alignment_errors = Counter()
    output_rows = []
    mapped_keys = set()
    by_domain = Counter()
    matched_by_domain = Counter()
    output_policies = Counter()

    for menu in initial_menus:
        feature_errors_before = sum(feature_mapping_errors.values())
        row_alignment_ok = True
        identity = menu_key(menu)
        row = public_index.get((menu["domain"], menu["case_id"]))
        if row is None:
            candidate_set_mismatches += 1
            continue
        mapped_keys.add(identity)
        facts = row["facts"]
        candidates = menu["candidates"]
        candidate_ids = [int(candidate["premise_id"]) for candidate in candidates]
        public_ids = [int(fact["premise_id"]) for fact in facts]
        if len(candidates) != len(facts) or candidate_ids != public_ids or len(set(candidate_ids)) != len(candidate_ids):
            candidate_set_mismatches += 1
            continue

        aliases = surface_mapping(row, int(menu["current"]), menu["surface"], selection)
        current_alias = int(aliases[int(menu["current"])][6:])
        goal_alias = int(aliases[int(row["goal"])][6:])
        neutral_goal = int(menu["neutral_goal"])
        candidate_map = []
        for candidate, fact_record in zip(candidates, facts):
            premise_id = int(candidate["premise_id"])
            if int(fact_record["premise_id"]) != premise_id:
                candidate_set_mismatches += 1
                break
            form = candidate["form"]
            if menu["condition"] == "mixed":
                expected_form = row["public_statement_forms"][premise_id]
            else:
                expected_form = menu["condition"]
            if form != expected_form:
                candidate_set_mismatches += 1
                break

            child_alias = int(aliases[int(fact_record["child"])][6:])
            parent_alias = int(aliases[int(fact_record["parent"])][6:])
            base_fact = render_fact(child_alias, parent_alias, form)
            base_id = int(candidate["base_feature_id"])
            base_hash = packet_projection(base_id, catalog, base_fact, current_alias, goal_alias)

            names = ENTITY.findall(base_fact)
            if len(names) != 2 or len(set(names)) != 2:
                feature_mapping_errors["non_unique_fact_entities"] += 1
                continue
            if str(current_alias) in names:
                other_alias = int(names[1] if names[0] == str(current_alias) else names[0])
                incidence = True
            else:
                other_alias = None
                incidence = False

            q_id = candidate["q_alternate_feature_id"]
            n_current_id = candidate["n_current_feature_id"]
            n_alt_id = candidate["n_alternate_feature_id"]
            if bool(candidate["incidence_eligible"]) != incidence:
                feature_mapping_errors["incidence_flag"] += 1
            if not incidence:
                if any(value is not None for value in (q_id, n_current_id, n_alt_id)):
                    feature_mapping_errors["ineligible_has_feature"] += 1
                q_hash = n_current_hash = n_alt_hash = None
            else:
                q_hash = packet_projection(int(q_id), catalog, base_fact, other_alias, goal_alias)
                n_current_hash = packet_projection(int(n_current_id), catalog, base_fact, current_alias, neutral_goal)
                n_alt_hash = packet_projection(int(n_alt_id), catalog, base_fact, other_alias, neutral_goal)

            candidate_map.append({
                "premise_id": premise_id,
                "public_occurrence_key": f"{row['case_id']}#premise:{premise_id}",
                "semantic_child": int(fact_record["child"]),
                "semantic_parent": int(fact_record["parent"]),
                "form": form,
                "exact_premise_text_sha256": sha_text(base_fact),
                "incidence_eligible": incidence,
                "base_feature_id": base_id,
                "base_packet_text_sha256": base_hash,
                "q_alternate_feature_id": q_id,
                "q_alternate_packet_text_sha256": q_hash,
                "n_current_feature_id": n_current_id,
                "n_current_packet_text_sha256": n_current_hash,
                "n_alternate_feature_id": n_alt_id,
                "n_alternate_packet_text_sha256": n_alt_hash,
            })

        if len(candidate_map) != len(candidates):
            continue
        request = request_index.get(identity)
        if request is None:
            score_alignment_errors["missing_request"] += 1
            row_alignment_ok = False
            request_shapes = None
        else:
            n = len(candidates)
            arrays = {
                "base_feature_ids": (request.get("feature_ids"), [candidate["base_feature_id"] for candidate in candidates]),
                "q_alternate_feature_ids": (request.get("q_alternate_feature_ids"), [candidate["q_alternate_feature_id"] for candidate in candidates]),
                "n_current_feature_ids": (request.get("n_current_feature_ids"), [candidate["n_current_feature_id"] for candidate in candidates]),
                "n_alternate_feature_ids": (request.get("n_alternate_feature_ids"), [candidate["n_alternate_feature_id"] for candidate in candidates]),
                "incidence_eligible": (request.get("incidence_eligible"), [candidate["incidence_eligible"] for candidate in candidates]),
            }
            for label, (actual, expected) in arrays.items():
                if actual != expected:
                    score_alignment_errors[label] += 1
                    row_alignment_ok = False
            if len(request.get("scores", [])) != n + 1:
                score_alignment_errors["raw_score_plus_stop_length"] += 1
                row_alignment_ok = False
            if len(request.get("q_contrasts", [])) != n:
                score_alignment_errors["q_contrast_length"] += 1
                row_alignment_ok = False
            if len(request.get("n_contrasts", [])) != n:
                score_alignment_errors["n_contrast_length"] += 1
                row_alignment_ok = False
            if set(request.get("choices", {}).keys()) != {"R", "Q", "N"}:
                score_alignment_errors["policy_choice_names"] += 1
                row_alignment_ok = False
            request_shapes = {"raw_scores_including_stop": len(request.get("scores", [])),
                              "q_contrasts": len(request.get("q_contrasts", [])),
                              "n_contrasts": len(request.get("n_contrasts", [])),
                              "stop_index": n,
                              "policy_outputs": ["R", "Q", "N"]}
            output_policies.update((menu["domain"], policy) for policy in ("R", "Q", "N"))

        public_question_root = {
            "case_id": row["case_id"],
            "semantic_current": int(row["start"]),
            "semantic_goal": int(row["goal"]),
            "surface": menu["surface"],
            "condition": menu["condition"],
        }
        canonical_public_question = QUESTION.format(current=int(row["start"]), goal=int(row["goal"]))
        record = {
            "domain": menu["domain"],
            "case_id": row["case_id"],
            "family_id": row.get("family_id"),
            "split": row.get("split"),
            "public_current_id": int(row["start"]),
            "public_goal_id": int(row["goal"]),
            "surface": menu["surface"],
            "condition": menu["condition"],
            "neutral_goal_id": neutral_goal,
            "public_question_root": public_question_root,
            "canonical_public_question": canonical_public_question,
            "canonical_public_question_sha256": sha_text(canonical_public_question),
            "candidate_count": len(candidates),
            "candidate_order": candidate_ids,
            "candidate_identity_map": candidate_map,
            "candidate_inventory_sha256": canonical_sha(candidate_map),
            "canonical_join_key_sha256": canonical_sha([menu["domain"], row["case_id"], int(row["start"]),
                int(row["goal"]), menu["surface"], menu["condition"], candidate_ids]),
            "stop_sentinel": {"kind": "STOP", "index": len(candidates)},
            "score_vector_shapes": request_shapes,
        }
        output_rows.append(record)
        by_domain[menu["domain"]] += 1
        if request is not None and row_alignment_ok and sum(feature_mapping_errors.values()) == feature_errors_before:
            matched_by_domain[menu["domain"]] += 1

    observed_keys = {menu_key(menu) for menu in initial_menus}
    missing_menu_keys = expected_keys - observed_keys
    extra_menu_keys = observed_keys - expected_keys
    initial_request_keys = {key for key in request_index if key in expected_keys}
    missing_request_keys = expected_keys - initial_request_keys
    extra_request_keys = {key for key in request_index if key not in expected_keys and key[4] == public_index.get((key[0], key[1]), {}).get("start")}

    if len(output_rows) != len(initial_menus):
        feature_mapping_errors["unmapped_initial_menu"] += len(initial_menus) - len(output_rows)
    if len(mapped_keys) != len(initial_menus):
        feature_mapping_errors["menu_key_reuse_or_unmapped"] += abs(len(initial_menus) - len(mapped_keys))

    with MAP_PATH.open("x", encoding="utf-8", newline="\n") as stream:
        for record in sorted(output_rows, key=lambda item: (item["domain"], item["case_id"], item["surface"], item["condition"])):
            stream.write(json.dumps(record, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n")

    input_names = ("PUBLIC.jsonl", "REGRESSION-PUBLIC.jsonl", "REQUEST-MENUS.jsonl",
                   "REQUESTS.jsonl", "EVAL-CATALOG.jsonl", "ALIAS-SELECTION.json")
    report = {
        "schema": "FF_UB_RESCUE_RQN_PUBLIC_JOIN_VERIFICATION_V02",
        "campaign": "ff-ub-rescue-50-53-r01",
        "status": "PUBLIC_IDENTITY_MAP_COMPLETE_NO_TRUTH_USED_BY_MAP",
        "pretruth_gate_status": "INVALIDATED_BY_R1_PRETRUTH_ACCESS_INCIDENT",
        "r1_status": "BLOCKED_PENDING_INCIDENT_DISPOSITION_AND_AUTHORIZED_ROW_LEVEL_TRUTH",
        "frozen_estimand_ref": "note_91818cb49109490b@rev1",
        "source_release": str(ROOT),
        "source_release_manifest_sha256": manifest["identity"],
        "public_only_sources_read": list(input_names),
        "truth_or_correctness_sources_read_by_map_builder": [],
        "explicitly_not_opened_by_map_builder": ["EVAL-ORACLE.jsonl", "REGRESSION-ORACLE.jsonl",
            "LOCAL-DECISION-LEDGER.jsonl", "FAMILY-SUCCESS.jsonl", "EXECUTION-ERRORS.jsonl", "METRICS.json"],
        "prior_exposure_incident": {"path": INCIDENT_REF, "case_id": "UB53F:000:STOP",
            "truth_derived_field": "correct", "label_value_reused": False},
        "input_hashes": {name: manifest["files"][name] for name in input_names},
        "counts": {
            "public_cases_by_domain": dict(Counter(row["domain"] for row in public_rows)),
            "expected_initial_keys_by_domain": dict(Counter(key[0] for key in expected_keys)),
            "observed_initial_menus_by_domain": dict(by_domain),
            "mapped_rows_by_domain": dict(Counter(row["domain"] for row in output_rows)),
            "matched_request_rows_by_domain": dict(matched_by_domain),
            "unmatched_initial_menus": len(initial_menus) - len(output_rows),
            "fully_aligned_initial_rows": sum(matched_by_domain.values()),
            "duplicate_public_case_keys": duplicate_public_keys,
            "duplicate_menu_keys_all_states": duplicate_menu_keys,
            "duplicate_request_keys_all_states": duplicate_request_keys,
            "duplicate_catalog_feature_ids": duplicate_catalog_ids,
            "duplicate_catalog_texts": duplicate_catalog_texts,
            "candidate_set_mismatched_menus": candidate_set_mismatches,
            "ambiguous_candidate_mappings": ambiguous_candidate_mappings,
            "missing_menu_keys": len(missing_menu_keys),
            "extra_initial_menu_keys": len(extra_menu_keys),
            "missing_request_keys": len(missing_request_keys),
            "extra_initial_request_keys": len(extra_request_keys),
            "feature_mapping_errors": dict(feature_mapping_errors),
            "score_alignment_errors": dict(score_alignment_errors),
        },
        "alignment_contract": {
            "r_candidate_logits": "ordered premise candidates followed by STOP at index n",
            "q_contrasts": "one contrast per ordered premise candidate; null for incidence-ineligible candidates",
            "n_contrasts": "one contrast per ordered premise candidate; null for incidence-ineligible candidates",
            "r_q_n_outputs_per_initial_menu": 3,
            "request_values_read": "identity, feature-id arrays, vector lengths, and choice-key names only; prediction values and selected_action were not used",
        },
        "map_file": MAP_PATH.name,
        "map_sha256": hashlib.sha256(MAP_PATH.read_bytes()).hexdigest(),
        "map_rows": len(output_rows),
        "model_tokenizer_cuda_contact": False,
        "labels_opened_by_map_builder": False,
    }
    REPORT_PATH.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": report["status"], "map_rows": len(output_rows),
                      "counts": report["counts"], "report": str(REPORT_PATH)}, sort_keys=True))


if __name__ == "__main__":
    main()
