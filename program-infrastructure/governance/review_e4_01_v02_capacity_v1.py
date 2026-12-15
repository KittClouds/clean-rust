"""Review v02 bytes, accept disclosed R08, and bind a static capacity check.

Does not execute generator code or produce instances/fingerprints. The capacity
argument is an analytic upper bound under the pinned E1 quartet constructor.
"""
import hashlib
import json
import unicodedata
from datetime import datetime, timezone
from pathlib import Path

import reconcile_e4_scoring_authority_v2 as m

LAB = Path(r"C:\Users\shuga\.codex\worktrees\e4-0-contract-work\clean-rust\experiments\fas-frozen-observer-bundle-engineering-v01")
PKG = LAB / "e4-01-v02-candidate-r05"
OUT = m.HERE / "inbox/20261019/e4-01-v02-capacity-review-v1"
PREFIX = "chief-e4-01-v02-capacity-review-20261019-v1"


def ident(path):
    data = path.read_bytes()
    return {"path": str(path.resolve()), "sha256": m.raw_id(data), "bytes": len(data)}


def save(name, data):
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(m.canonical(data))
    return path


def main():
    m.require(not OUT.exists(), "create-only audit already exists")
    manifest_path = PKG / "audits/e4-01-contract-package-manifest-v02.json"
    manifest = m.strict_json(manifest_path.read_bytes())
    entries = manifest["artifacts"]
    m.require(len({e["path"] for e in entries}) == len(entries), "duplicate package path")
    records = []
    for entry in sorted(entries, key=lambda e: unicodedata.normalize("NFC", e["path"]).encode("utf-8")):
        rel = Path(entry["path"])
        m.require(not rel.is_absolute() and ".." not in rel.parts and "\\" not in entry["path"], "unsafe package path")
        found = ident(PKG / rel)
        m.require(found["sha256"] == "sha256:" + entry["sha256"] and found["bytes"] == entry["bytes"], "package bytes differ")
        records.append(entry["path"].encode("utf-8") + b"\0" + str(entry["bytes"]).encode("ascii") + b"\0" + entry["sha256"].encode("ascii") + b"\n")
    tag = manifest["package_root_algorithm"]["domain_tag_ascii"].encode("ascii")
    m.require(tag.hex() == manifest["package_root_algorithm"]["domain_tag_hex"], "tag mismatch")
    preimage = tag + b"\0" + b"".join(records)
    m.require(len(preimage) == manifest["preimage_bytes"] and hashlib.sha256(preimage).hexdigest() == manifest["package_root"], "root mismatch")
    contract = m.strict_json((PKG / "contracts/e4-01-engineering-contract-v02.json").read_bytes())
    semantic_path = PKG / "contracts/e4-01-semantic-freshness-v02.json"
    semantic = m.strict_json(semantic_path.read_bytes())
    resolution = m.strict_json((PKG / "audits/e4-01-review-resolution-v02.json").read_bytes())
    for member in resolution["v01"]["members"]:
        found = ident(LAB / member["path"])
        m.require(found["sha256"] == "sha256:" + member["sha256"] and found["bytes"] == member["bytes"], "v01 changed")
    source_root = LAB / "source/panel-generator-v04/src"
    sources = [source_root / "generate.rs", source_root / "model.rs", source_root / "lib.rs",
               Path(r"D:\codex-runs\fas-frozen-observer-bundle-engineering-v01\e1-panel-v04\corpus\term-inventory-v01.json")]
    m.require(ident(sources[0])["sha256"] == "sha256:fa2bd0617135a0dce4e12f0e0967f82e461133b394a7d969daba5afb11e2cce1", "E1 generator differs")
    m.require(ident(sources[3])["sha256"] == "sha256:43b793068ad759a7ec77bd0027e7113a0145a35b1daacb8ea1cefa551803c672", "term inventory differs")
    inventory = m.strict_json(sources[3].read_bytes())
    m.require(len(inventory["context_terms"]) == 32 and len(inventory["entity_terms"]) == 32, "inventory cardinality differs")
    code = sources[0].read_text(encoding="utf-8")
    for anchor in ["let context_partner_id = context_start + (context_pair_id + 7) % 16;",
                   "let entity_partner_id = entity_start + (entity_pair_id + 7) % 16;", '"OBSERVATION_TEMPLATE"']:
        m.require(anchor in code, "constructor proof anchor changed")
    m.require(semantic["family"]["includes_semantic_ids"] == ["context_term_id", "entity_term_id", "relation_id", "observed_state_id", "exact_target_id"], "fingerprint dimensions changed")
    upper_bound = 32 * 32 * 2 * 3 * 3
    required = semantic["capacity"]["TOTAL"]
    m.require(required == 45301 and upper_bound < required, "capacity comparison changed")
    client = m.KammiClient("http://127.0.0.1:8765", (m.old.OP / "admin.secret").read_text().strip())
    status = m.settled_status(client)
    m.require(status["flight_gate"] == "OPEN" and status["acceptance_identity"] == m.ACCEPTANCE, "acceptance changed")
    OUT.mkdir(parents=True, exist_ok=False)
    review = {"schema": "CHIEF_E4_01_V02_READINESS_REVIEW_V1", "recorded_utc": datetime.now(timezone.utc).isoformat(),
        "candidate_manifest": ident(manifest_path), "candidate_root_recomputed": manifest["package_root"],
        "v01_bytes_preserved": True, "r08_disposition": {
            "decision": "ACCEPT_DISCLOSED_HISTORICAL_METADATA_INFLUENCE_FOR_ENGINEERING_DESIGN",
            "facts": resolution["R08"], "rationale": "Knowledge of historical training choices is permissible as an explicitly disclosed engineering design prior. No E4-01 outcome feedback is reported; recipe independence is not claimed. Matching weight-decay provenance remains uncertain. This acceptance does not erase or retroactively authorize the earlier allowlist deviation.",
            "original_allowlist_unchanged": True, "new_e3_fit_input_role": False,
            "future_claim_limit": "No independent-recipe, optimizer-superiority or causal pretraining attribution follows from this disposition."},
        "amendment_review": {"R01": "Explicit 90-metric max-shortfall bounds, approximate rather than finite-sample guarantee; bounded selection wording accepted in principle",
            "R02": "RESIDUAL_CLARIFICATION_BEFORE_EVALUATOR_FREEZE: draws are shared across sources/surfaces but separately sampled endpoint/class pools and frame pool do not constitute a single empirical family replicate across all 90 statistics. Define a valid joint resampling law or a correction not relying on that joint law; do not certify protection from synthetic invariance alone.",
            "R03": "Necessary capacity condition fails under pinned E1 quartet constructor; see bound receipt",
            "R04_R07": "Input/label ordering, DEV closure, deterministic cost ordering and explicit package serialization verified at design level"},
        "readiness": "HOLD_R03_PINNED_CONSTRUCTOR_CAPACITY; NOT_ACCEPTED_FOR_CONSTRUCTION_OR_EXECUTION",
        "no_generator_invocation": True, "no_population_or_fingerprint_generation": True,
        "no_historical_rows_or_labels_opened": True, "no_model_or_tokenizer_execution": True,
        "new_operational_grants": False}
    review_path = save("REVIEW-v02-v1.json", review)
    bound = {"schema": "CHIEF_E4_01_STATIC_SEMANTIC_CAPACITY_BOUND_V1", "status": "FAIL_NECESSARY_CAPACITY_UNDER_PINNED_E1_RECIPE",
        "candidate_root": manifest["package_root"], "semantic_fingerprint_spec": ident(semantic_path),
        "source_identities": [ident(p) for p in sources],
        "derivation": [
            "Pinned constructor chooses baseline context ID from 32 and baseline entity ID from 32.",
            "C partner and E partner are deterministic +7 modulo 16 within their respective split; P changes rendering only.",
            "Relation has 2 possibilities, observed state has 3, exact-target position has 3.",
            "All four fingerprint row tuples are fixed by those five baseline coordinates. Lexical stratum is determined by term splits.",
            "WORLD_FAMILY, observation/query templates, seed/counter/namespace and the two candidate permutations with equal target position add no coordinate retained by this fingerprint.",
            "Therefore the number of distinct sorted four-row fingerprint multisets is at most the number of these baseline tuples: 32*32*2*3*3=18432.",
            "Historical exclusions and schedule restrictions can only decrease this upper bound, not increase it."],
        "upper_bound_before_historical_exclusion": upper_bound, "required_fresh_families": required,
        "minimum_shortfall": required - upper_bound, "exact_feasible_family_count_computed": False,
        "terminal_support_proven": False, "hash_values_or_generated_ids_not_capacity": True,
        "assumption_boundary": "Applies to the pinned E1 A/C/E/P constructor. A different partner rule, quartet constructor, semantic inventory or fingerprint would be a separately versioned scientific contract, not an implementation detail silently allowed here.",
        "next_step": "Fabrique independently checks the static derivation from exact granted source; if confirmed, preserve FAIL_SEMANTIC_CAPACITY and return the exact changed count/claim/semantic-design decision to the program owner. Do not construct or resize."}
    bound_path = save("STATIC-CAPACITY-BOUND-v1.json", bound)
    access = {"schema": "CHIEF_E4_01_STATIC_SOURCE_REVIEW_AUTHORIZATION_V1", "status": "READ_ONLY_STATIC_PROOF_ONLY",
        "actor_id": m.old.ACTOR, "owner": "chief-kammi", "candidate_root": manifest["package_root"],
        "source_files": [ident(p) for p in sources] + [ident(semantic_path)],
        "allowed": ["Read exact frozen source text/type definitions and nontruth term inventory", "Derive symbolic cardinality/eligibility upper bounds on paper or in a static proof document", "Return independent source-located proof and its limitations"],
        "forbidden": ["Run/import/invoke generator", "Enumerate or emit semantic tuples, fingerprints or population rows", "Read historical dataset rows, reference labels, model parameters or template/joint escrow", "Use template registries beyond the literal constants already present in the exact granted public generator source", "Build/train/infer/score or acquire operational resources", "Change candidate, counts, floors, constructor or fingerprint"],
        "historical_collision_service_access": False, "template_registry_audit_access": False,
        "execution_grant": False, "enforcement_boundary": "Recorded Chief source-reading scope; not an execute_local, panel-access or construction permission. No generator import or local execution is authorized by this document."}
    access_path = save("STATIC-SOURCE-REVIEW-AUTHORIZATION-v1.json", access)
    paths = [review_path, bound_path, access_path, Path(__file__), manifest_path,
             *[PKG / e["path"] for e in entries], *sources]
    ids = []
    for i, path in enumerate(paths):
        receipt = client.register_file(path, "e4-01-v02-static-readiness-evidence", "chief-kammi", PREFIX + ":artifact:" + str(i))
        m.require(receipt["artifact_id"] == ident(path)["sha256"], "evidence bytes differ")
        ids.append(receipt["artifact_id"])
    seal = client.create_seal(list(dict.fromkeys(ids)), ["sha256:e632eb1a324f981b2affc0880da05aa5938c3903e092b3d939f621c47316e478"], "chief-kammi", PREFIX + ":evidence-seal")
    final = {"status": review["readiness"], "r08": "ACCEPTED_WITH_DISCLOSURE", "review_artifact": ids[0],
        "static_bound_artifact": ids[1], "source_read_authorization": ids[2], "evidence_seal": seal["root"],
        "approved_execution_contract_seal": None, "construction_or_model_authority": False,
        "candidate_root": manifest["package_root"], "upper_bound": upper_bound, "required": required}
    save("LEDGER-RECEIPT-v1.json", final)
    print(json.dumps(final, indent=2))


if __name__ == "__main__":
    main()
