"""JEV-L1 Stage B Package 2: Blinded candidate adjudication packet generator and fail-closed verifier.

- `generate`: Creates a shuffled, label-stripped blinded adjudication form (`blinded-adjudication-form-v01.json`)
  and separate answer key (`blinded-adjudication-key-v01.json`) from `candidate-catalog-proposal-v01.json`,
  verifying structural disjointness (24 unique IDs, 24 unique surface texts, 4 distinct candidates per pairing).
- `verify <completed_form.json>`: Evaluates an independently completed blinded adjudication record.
  Fails closed with `CANDIDATE_IDENTITIES_UNAVAILABLE` if ANY alternate fails pole equivalence,
  fact-flip role reversal, or 4-way uniqueness. Never silently substitutes R3 labels.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path
from typing import Any


DIR = Path(__file__).resolve().parent
CATALOG_PATH = DIR / "candidate-catalog-proposal-v01.json"
FORM_PATH = DIR / "blinded-adjudication-form-v01.json"
KEY_PATH = DIR / "blinded-adjudication-key-v01.json"


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    return sha_bytes(path.read_bytes())


def generate_blinded_packet() -> dict[str, Any]:
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    catalog_sha = sha_file(CATALOG_PATH)

    items: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    seen_texts: set[str] = set()

    for fam in catalog["families"]:
        slug = fam["family_slug"]
        for group_name, expected_pole in (
            ("high_pole", "high"),
            ("low_pole", "low"),
            ("fixed_other_roles", "other"),
        ):
            entries = fam[group_name]
            if len(entries) != 2:
                raise RuntimeError(f"Expected 2 entries in {slug}.{group_name}, got {len(entries)}")
            for entry in entries:
                cid = entry["candidate_semantic_id"]
                text = entry["text"]
                expected_text = f"{entry['name']} — {entry['description']}"
                if text != expected_text:
                    raise RuntimeError(f"Text format mismatch for {cid}")
                if cid in seen_ids:
                    raise RuntimeError(f"Duplicate candidate_semantic_id: {cid}")
                if text in seen_texts:
                    raise RuntimeError(f"Duplicate candidate surface text: {text}")
                seen_ids.add(cid)
                seen_texts.add(text)
                blind_id = "BLIND-" + sha_bytes(f"jev-l1-blind-v01|{cid}".encode("utf-8"))[:12].upper()
                items.append(
                    {
                        "blind_id": blind_id,
                        "candidate_semantic_id": cid,
                        "family_slug": slug,
                        "domain": fam["domain"],
                        "asset": fam["asset"],
                        "metric": fam["metric"],
                        "expected_pole": expected_pole,
                        "slot_role": entry["slot_role"],
                        "provenance": entry["provenance"],
                        "surface_text": text,
                        "surface_text_sha256": sha_bytes(text.encode("utf-8")),
                    }
                )

    if len(items) != 24:
        raise RuntimeError(f"Expected 24 candidate identities, got {len(items)}")

    # Sort deterministically by blind_id so family/pole order is completely scrambled
    items.sort(key=lambda row: row["blind_id"])

    blinded_form = {
        "schema": "jev-l1-stage-b-blinded-adjudication-form-v01",
        "catalog_sha256": catalog_sha,
        "instructions": (
            "Independent blinded semantic adjudicator: for each item, read ONLY `surface_text` and fill in "
            "`adjudicated_family` (one of: exposure_control, respiratory_monitoring, salinity_control, "
            "vibration_monitoring), `adjudicated_pole` (one of: high, low, other), "
            "`role_reverses_under_fact_flip` (true iff item denotes a high/low metric pole whose correctness "
            "reverses when metric reading flips + <-> -, false for other-role items), and `unambiguous` (true/false)."
        ),
        "adjudicator_id": None,
        "adjudication_timestamp_utc": None,
        "items": [
            {
                "blind_id": row["blind_id"],
                "surface_text": row["surface_text"],
                "surface_text_sha256": row["surface_text_sha256"],
                "adjudicated_family": None,
                "adjudicated_pole": None,
                "role_reverses_under_fact_flip": None,
                "unambiguous": None,
                "notes": "",
            }
            for row in items
        ],
    }

    answer_key = {
        "schema": "jev-l1-stage-b-blinded-adjudication-key-v01",
        "catalog_sha256": catalog_sha,
        "items": {
            row["blind_id"]: {
                "candidate_semantic_id": row["candidate_semantic_id"],
                "family_slug": row["family_slug"],
                "expected_pole": row["expected_pole"],
                "expected_role_reverses": row["expected_pole"] in ("high", "low"),
                "slot_role": row["slot_role"],
                "provenance": row["provenance"],
                "surface_text_sha256": row["surface_text_sha256"],
            }
            for row in items
        },
    }

    FORM_PATH.write_text(json.dumps(blinded_form, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    KEY_PATH.write_text(json.dumps(answer_key, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return {
        "catalog_sha256": catalog_sha,
        "form_path": str(FORM_PATH),
        "form_sha256": sha_file(FORM_PATH),
        "key_path": str(KEY_PATH),
        "key_sha256": sha_file(KEY_PATH),
        "candidate_count": len(items),
    }


def _reject_duplicate_json_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in pairs:
        if k in out:
            raise RuntimeError(f"CANDIDATE_IDENTITIES_UNAVAILABLE: duplicate JSON key '{k}'")
        out[k] = v
    return out


def verify_completed_form(completed_path: Path) -> dict[str, Any]:
    key = json.loads(KEY_PATH.read_text(encoding="utf-8"), object_pairs_hook=_reject_duplicate_json_keys)
    completed = json.loads(completed_path.read_text(encoding="utf-8"), object_pairs_hook=_reject_duplicate_json_keys)
    if completed.get("catalog_sha256") != key["catalog_sha256"]:
        raise RuntimeError("CANDIDATE_IDENTITIES_UNAVAILABLE: catalog_sha256 mismatch")
    if not completed.get("adjudicator_id") or not isinstance(completed.get("adjudicator_id"), str):
        raise RuntimeError("CANDIDATE_IDENTITIES_UNAVAILABLE: missing adjudicator_id")

    raw_items = completed.get("items")
    if not isinstance(raw_items, list):
        raise RuntimeError("CANDIDATE_IDENTITIES_UNAVAILABLE: items must be a list")

    responses: dict[str, dict[str, Any]] = {}
    duplicate_blind_ids: list[str] = []
    for row in raw_items:
        if not isinstance(row, dict) or not isinstance(row.get("blind_id"), str):
            raise RuntimeError("CANDIDATE_IDENTITIES_UNAVAILABLE: malformed item entry")
        bid = row["blind_id"]
        if bid in responses:
            duplicate_blind_ids.append(bid)
        else:
            responses[bid] = row

    if duplicate_blind_ids:
        return {
            "status": "CANDIDATE_IDENTITIES_UNAVAILABLE",
            "passed": False,
            "reason": "duplicate_blind_ids",
            "duplicate_blind_ids": sorted(set(duplicate_blind_ids)),
        }

    if len(raw_items) != len(key["items"]) or set(responses.keys()) != set(key["items"].keys()):
        raise RuntimeError("CANDIDATE_IDENTITIES_UNAVAILABLE: blind_id set or count mismatch")

    failures: list[dict[str, Any]] = []
    for blind_id, exp in key["items"].items():
        obs = responses[blind_id]
        submitted_text = obs.get("surface_text")
        if not isinstance(submitted_text, str):
            recomputed_text_sha = None
        else:
            recomputed_text_sha = sha_bytes(submitted_text.encode("utf-8"))

        text_hash_ok = (
            recomputed_text_sha is not None
            and recomputed_text_sha == exp["surface_text_sha256"]
            and obs.get("surface_text_sha256") == exp["surface_text_sha256"]
        )
        ok = (
            text_hash_ok
            and obs.get("adjudicated_family") == exp["family_slug"]
            and obs.get("adjudicated_pole") == exp["expected_pole"]
            and obs.get("role_reverses_under_fact_flip") is exp["expected_role_reverses"]
            and obs.get("unambiguous") is True
        )
        if not ok:
            failures.append(
                {
                    "blind_id": blind_id,
                    "candidate_semantic_id": exp["candidate_semantic_id"],
                    "text_hash_ok": text_hash_ok,
                    "recomputed_surface_text_sha256": recomputed_text_sha,
                    "expected": {
                        "family": exp["family_slug"],
                        "pole": exp["expected_pole"],
                        "reverses": exp["expected_role_reverses"],
                        "surface_text_sha256": exp["surface_text_sha256"],
                    },
                    "observed": {
                        "family": obs.get("adjudicated_family"),
                        "pole": obs.get("adjudicated_pole"),
                        "reverses": obs.get("role_reverses_under_fact_flip"),
                        "unambiguous": obs.get("unambiguous"),
                        "surface_text_sha256": obs.get("surface_text_sha256"),
                    },
                }
            )

    if failures:
        return {
            "status": "CANDIDATE_IDENTITIES_UNAVAILABLE",
            "passed": False,
            "failure_count": len(failures),
            "failures": failures,
        }
    return {
        "status": "CANDIDATE_ADJUDICATION_PASS",
        "passed": True,
        "adjudicator_id": completed["adjudicator_id"],
        "completed_form_sha256": sha_file(completed_path),
        "catalog_sha256": key["catalog_sha256"],
        "verified_identities": len(responses),
    }


def main() -> None:
    if len(sys.argv) < 2 or sys.argv[1] == "generate":
        res = generate_blinded_packet()
        print(json.dumps(res, indent=2))
        return
    if sys.argv[1] == "verify" and len(sys.argv) == 3:
        res = verify_completed_form(Path(sys.argv[2]))
        print(json.dumps(res, indent=2))
        if not res["passed"]:
            sys.exit(2)
        return
    raise SystemExit("Usage: verify_adjudication_v01.py [generate | verify <completed_form.json>]")


if __name__ == "__main__":
    main()
