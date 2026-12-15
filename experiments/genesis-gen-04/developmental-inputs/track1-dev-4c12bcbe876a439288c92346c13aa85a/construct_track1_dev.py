#!/usr/bin/env python3
"""Build an unsealed, synthetic GEN-04 Track I developmental bundle.

This generator is intentionally separate from the frozen cohort generator.
It uses a fresh UUID-derived seed, generated vocabulary, and the high-level
G/N definitions supplied by the owner for this developmental exercise.
It does not read historical packets, outputs, forecasts, or scoring artifacts.
"""

from __future__ import annotations

import hashlib
import json
import platform
import random
import sys
from collections import Counter
from datetime import date, datetime, timedelta, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
RUN_ID = "4c12bcbe876a439288c92346c13aa85a"
OUT_DIR = Path(__file__).resolve().parent
EXPOSURE = "DEVELOPMENTAL_UNSEALED_SYNTHETIC"
SEED = int(RUN_ID, 16)

G_AXES = {
    "G1": ("SURFACE_MORPHOLOGY", "surface and morphology variation"),
    "G2": ("STRUCTURAL_RELATION", "directional structural relations"),
    "G3": ("COMPOSITION", "composed attribute constraints"),
    "G4": ("DOMAIN_TRANSFER", "cross-domain mappings"),
    "G5": ("LENGTH_NOISE_DUPLICATION", "length, noise, and duplication"),
    "G6": ("TEMPORAL_REVISIONS", "time-bounded revisions"),
}
N_AXES = {
    "N1": "instance variation",
    "N2": "unseen compositions",
    "N3": "mechanism-boundary cases",
}

CONSONANTS = tuple("bcdfghjklmnprstvz")
VOWELS = tuple("aeiou")
CELL_SIZE = 6
QUERIES_PER_WORLD = 8
PASSAGES_PER_QUERY = 2
PACKET_SCHEMA = "genesis_gen.atlas_packet/v1"
BUNDLE_SCHEMA = "genesis_gen.gen04_track1_world_bundle/v1"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def fresh_token(rng: random.Random, used: set[str]) -> str:
    while True:
        syllables = []
        for _ in range(2 + rng.randrange(2)):
            syllables.append(
                rng.choice(CONSONANTS) + rng.choice(VOWELS) + rng.choice(CONSONANTS)
            )
        token = "".join(syllables)
        if token not in used:
            used.add(token)
            return token


def fresh_vocab(rng: random.Random, used: set[str]) -> list[str]:
    return [fresh_token(rng, used) for _ in range(16)]


def utc_ms(value: date) -> int:
    instant = datetime(value.year, value.month, value.day, tzinfo=timezone.utc)
    return int(instant.timestamp() * 1000)


def make_axis_case(
    axis: str,
    novelty: str,
    vocab: list[str],
    world_no: int,
    query_no: int,
    anchor: date,
) -> tuple[str, str, str, str, str, str, dict[str, object]]:
    """Return query text, target evidence, foil text, cell, subtype, and metadata."""
    a, b, c, d, e, f, g, h, i, j, k, m, n, o, p, q = vocab
    cell, _ = G_AXES[axis]
    metadata: dict[str, object] = {
        "target_from": None,
        "target_to": None,
        "foil_from": None,
        "foil_to": None,
        "revision_group": None,
    }

    if axis == "G1":
        derived = a + "ian"
        core = f"{a} displays a {derived} surface response at {b}"
        query = f"Which record describes the {derived} surface response at {b} for {a}?"
        foil_core = f"{a} displays a {derived} surface response at {c}"
        subtype = "MORPHOLOGY_SURFACE"
    elif axis == "G2":
        core = f"{a} routes {b} through {c} toward {d}"
        query = f"Which unit routes {b} through {c} toward {d}?"
        foil_core = f"{d} routes {b} through {c} toward {a}"
        subtype = "DIRECTIONAL_RELATION"
    elif axis == "G3":
        core = f"{a} activates {b} only when {c} is present at {d}"
        query = f"Find the entry where {a} activates {b} with {c} present at {d}."
        foil_core = f"{a} activates {b} only when {e} is present at {d}"
        subtype = "COMPOSED_CONSTRAINT"
    elif axis == "G4":
        core = f"the {a} register maps {b} to {c} through the {d} convention"
        query = f"Across the {a} to {d} domain transfer, what maps {b} to {c}?"
        foil_core = f"the {a} register maps {c} to {b} through the {d} convention"
        subtype = "CROSS_DOMAIN_MAPPING"
    elif axis == "G5":
        core = f"{a} retains marker {b} at station {c}"
        query = f"Which record says {a} retains marker {b} at station {c}?"
        foil_core = f"{a} retains marker {e} at station {c}"
        subtype = "LENGTH_NOISE_DUPLICATION"
    else:
        prior = anchor - timedelta(days=30)
        before = anchor - timedelta(days=1)
        after = anchor + timedelta(days=30)
        metadata.update(
            {
                "target_from": utc_ms(anchor),
                "target_to": utc_ms(after),
                "foil_from": utc_ms(prior),
                "foil_to": utc_ms(before),
                "revision_group": f"RG-{RUN_ID[:8]}-{world_no:03d}-{query_no:02d}",
            }
        )
        core = f"{a} revision {c} is active from {anchor.isoformat()} with value {b}"
        query = f"Which value is active for {a} on {anchor.isoformat()} in revision {c}?"
        foil_core = f"{a} revision {d} ended before {anchor.isoformat()} with value {e}"
        subtype = "TIME_BOUNDED_REVISION"

    if novelty == "N2":
        core += f" together with composition marker {h}"
        query = query[:-1] + f" together with composition marker {h}?"
        foil_core += f" together with composition marker {i}"
    elif novelty == "N3":
        core += f" only while boundary signal {j} remains open"
        query = query[:-1] + f" only while boundary signal {j} remains open?"
        foil_core += f" only while boundary signal {j} remains closed"

    if axis == "G5":
        repeated = " ".join(
            f"Index note {m} repeats {n}; duplicate token {m}; noise tag {o}."
            for _ in range(18)
        )
        core += f". {repeated}"
        foil_core += f". {repeated}"

    if axis == "G6":
        target = f"Record {p}: {core}."
        foil = f"Archived record {q}: {foil_core}."
    else:
        target = f"Record {p}: {core}. Registry note {q} confirms the entry."
        foil = f"Decoy record {q}: {foil_core}. Registry note {p} is unrelated."

    if novelty == "N2":
        query = query.replace("? together with", " together with")
    elif novelty == "N3":
        query = query.replace("? only while", " only while")

    return query, core, target, foil, cell, subtype, metadata


def build_world(
    world_no: int,
    axis: str,
    novelty: str,
    rng: random.Random,
    used_vocab: set[str],
    used_query_seeds: set[int],
) -> dict[str, object]:
    world_id = f"WORLD-{RUN_ID}-{world_no:03d}"
    packet_id = f"PACKET-{RUN_ID}-{world_no:03d}"
    template_id = f"TPL-{RUN_ID}-{world_no:03d}-{axis}-{novelty}"
    passages: list[dict[str, object]] = []
    queries: list[dict[str, object]] = []
    vocab = fresh_vocab(rng, used_vocab)

    for qi in range(1, QUERIES_PER_WORLD + 1):
        anchor = date(2024, 1, 1) + timedelta(days=world_no * 11 + qi * 17)
        query, evidence, target_text, foil_text, cell, subtype, meta = make_axis_case(
            axis, novelty, vocab, world_no, qi, anchor
        )
        target_id = world_no * 100 + qi * 2
        foil_id = target_id + 1
        passages.append(
            {
                "id": target_id,
                "title": f"Synthetic {subtype.lower()} record {target_id}",
                "text": target_text,
                "attachment_bytes": 0,
                "validity_from_ms": meta["target_from"],
                "validity_to_ms": meta["target_to"],
                "revision_group": meta["revision_group"],
                "is_stale_revision": False,
            }
        )
        passages.append(
            {
                "id": foil_id,
                "title": f"Synthetic decoy record {foil_id}",
                "text": foil_text,
                "attachment_bytes": 0,
                "validity_from_ms": meta["foil_from"],
                "validity_to_ms": meta["foil_to"],
                "revision_group": meta["revision_group"],
                "is_stale_revision": axis == "G6",
            }
        )
        start_char = target_text.index(evidence)
        start_byte = len(target_text[:start_char].encode("utf-8"))
        end_byte = start_byte + len(evidence.encode("utf-8"))
        seed = rng.getrandbits(64)
        while seed in used_query_seeds:
            seed = rng.getrandbits(64)
        used_query_seeds.add(seed)
        query_id = f"QUERY-{RUN_ID}-{world_no:03d}-{qi:02d}"
        queries.append(
            {
                "query_id": query_id,
                "axis": axis,
                "cell_id": f"{axis}_{cell}",
                "novelty_tier": novelty,
                "family_id": f"FAMILY-{RUN_ID}-{world_no:03d}-{qi:02d}",
                "seed": seed,
                "intended_property": f"Developmental synthetic {subtype.lower()} probe",
                "pair_group_id": None,
                "pair_contrast_type": None,
                "sub_type": subtype,
                "text": query,
                "outcome_insufficient": False,
                "incomplete_gold": False,
                "is_matched_collision_case": False,
                "is_zero_overlap_control": False,
                "expected_status": None,
                "sentinel_role": None,
                "witness_alternatives": [
                    [
                        {
                            "passage_id": target_id,
                            "start_byte": start_byte,
                            "end_byte": end_byte,
                            "requires_attachment": False,
                        }
                    ]
                ],
                "semantic_foils": [
                    {
                        "passage_id": foil_id,
                        "foil_reason": "freshly generated synthetic near-miss",
                        "stale_revision": axis == "G6",
                    }
                ],
            }
        )

    return {
        "world_id": world_id,
        "generator_template_id": template_id,
        "group_axis": axis,
        "novelty_stratum": novelty,
        "packet": {
            "schema": PACKET_SCHEMA,
            "packet_id": packet_id,
            "exposure_status": EXPOSURE,
            "depths": [24, 32],
            "primary_depth": 24,
            "item_budget": 24,
            "byte_budget": 32_768,
            "token_budget": 1_500,
            "multi_field": True,
            "passages": passages,
            "queries": queries,
        },
    }


def structural_validate(bundle: dict[str, object]) -> dict[str, object]:
    worlds = bundle["worlds"]
    assert bundle["schema"] == BUNDLE_SCHEMA
    assert bundle["independent_of_gen00_to_gen03"] is True
    assert bundle["no_passive_enrichment_applied"] is True
    assert len(worlds) == 120
    assert len({w["world_id"] for w in worlds}) == 120
    assert len({w["generator_template_id"] for w in worlds}) == 120
    group_counts = Counter(w["group_axis"] for w in worlds)
    novelty_counts = Counter(w["novelty_stratum"] for w in worlds)
    cell_counts = Counter((w["group_axis"], w["novelty_stratum"]) for w in worlds)
    assert group_counts == Counter({g: 20 for g in G_AXES})
    assert novelty_counts == Counter({n: 40 for n in N_AXES})
    assert len(cell_counts) == 18 and set(cell_counts.values()) <= {6, 7}

    packet_ids: set[str] = set()
    query_ids: set[str] = set()
    family_ids: set[str] = set()
    passage_count = query_count = 0
    for world in worlds:
        packet = world["packet"]
        assert packet["schema"] == PACKET_SCHEMA
        assert packet["exposure_status"] == EXPOSURE
        assert packet["packet_id"] not in packet_ids
        packet_ids.add(packet["packet_id"])
        assert packet["primary_depth"] == 24 and packet["depths"] == [24, 32]
        assert (packet["item_budget"], packet["byte_budget"], packet["token_budget"]) == (
            24,
            32_768,
            1_500,
        )
        passage_map = {p["id"]: p for p in packet["passages"]}
        assert len(passage_map) == len(packet["passages"])
        assert len(packet["queries"]) == QUERIES_PER_WORLD
        for query in packet["queries"]:
            assert query["query_id"] not in query_ids
            assert query["family_id"] not in family_ids
            query_ids.add(query["query_id"])
            family_ids.add(query["family_id"])
            assert query["axis"] == world["group_axis"]
            assert query["novelty_tier"] == world["novelty_stratum"]
            assert query["text"].strip() and query["family_id"].strip()
            for alternative in query["witness_alternatives"]:
                assert alternative
                for witness in alternative:
                    passage = passage_map[witness["passage_id"]]
                    raw = passage["text"].encode("utf-8")
                    start, end = witness["start_byte"], witness["end_byte"]
                    assert 0 <= start < end <= len(raw)
                    raw[:start].decode("utf-8")
                    raw[start:end].decode("utf-8")
                    raw[end:].decode("utf-8")
            for foil in query["semantic_foils"]:
                assert foil["passage_id"] in passage_map
                assert foil["foil_reason"].strip()
            query_count += 1
        passage_count += len(packet["passages"])

    return {
        "status": "PASS_STRUCTURAL_ONLY",
        "worlds": len(worlds),
        "queries": query_count,
        "passages": passage_count,
        "families": len(family_ids),
        "group_counts": dict(sorted(group_counts.items())),
        "novelty_counts": dict(sorted(novelty_counts.items())),
        "cell_counts": {
            f"{g}x{n}": cell_counts[(g, n)]
            for g in G_AXES
            for n in N_AXES
        },
        "checks": [
            "bundle/packet schema constants",
            "unique world/template/packet/query/family IDs",
            "120 worlds; 20 per G; 40 per N; all 18 cells sized 6 or 7",
            "eight queries per world; each query bound to its world G/N",
            "primary depth 24; declared depth 24 and 32; nominal budgets",
            "witness passage IDs and UTF-8 byte spans resolve",
            "foil passage IDs resolve",
            "no contender execution, scoring, or training",
        ],
    }


def write_new(path: Path, value: dict[str, object]) -> bytes:
    data = (json.dumps(value, ensure_ascii=True, indent=2) + "\n").encode("utf-8")
    with path.open("xb") as handle:
        handle.write(data)
    return data


def main() -> None:
    dry_run = "--dry-run" in sys.argv[1:]
    bundle_path = OUT_DIR / "track1_bundle.json"
    receipt_path = OUT_DIR / "construction_receipt.json"
    if not dry_run and (bundle_path.exists() or receipt_path.exists()):
        raise FileExistsError("create-new guard: bundle or receipt already exists")

    rng = random.Random(SEED)
    used_vocab: set[str] = set()
    used_query_seeds: set[int] = set()
    worlds = []
    world_no = 0
    for gi, axis in enumerate(G_AXES):
        missing_n = gi % 3
        for ni, novelty in enumerate(N_AXES):
            count = CELL_SIZE if ni == missing_n else CELL_SIZE + 1
            for _ in range(count):
                world_no += 1
                worlds.append(
                    build_world(
                        world_no,
                        axis,
                        novelty,
                        rng,
                        used_vocab,
                        used_query_seeds,
                    )
                )

    bundle = {
        "schema": BUNDLE_SCHEMA,
        "independent_of_gen00_to_gen03": True,
        "no_passive_enrichment_applied": True,
        "worlds": worlds,
    }
    validation = structural_validate(bundle)
    if dry_run:
        print(json.dumps({"dry_run": True, "validation": validation}, indent=2))
        return
    bundle_bytes = write_new(bundle_path, bundle)
    serialized_validation = structural_validate(json.loads(bundle_path.read_text(encoding="utf-8")))
    if serialized_validation != validation:
        raise AssertionError("serialized bundle validation differs from in-memory validation")
    script_hash = sha256_file(Path(__file__))
    source_inputs = [
        "experiments/genesis-gen-04/GEN_04_DESCRIPTIVE_V02_PROTOCOL.md",
        "experiments/genesis-gen-04/descriptive-v02/src/runner.rs",
        "experiments/genesis-gen-04/descriptive-v02/src/packet_validation.rs",
        "experiments/genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs",
        "experiments/genesis-gen-04/descriptive-v01/src/lib.rs",
    ]
    source_bindings = []
    for rel in source_inputs:
        path = ROOT / rel
        source_bindings.append(
            {"path": rel, "bytes": path.stat().st_size, "sha256": sha256_file(path)}
        )

    receipt = {
        "schema": "genesis_gen.track1_developmental_construction_receipt/v1",
        "status": "DEVELOPMENTAL_UNSEALED_NOT_RELEASE_ADMITTED",
        "run_id": RUN_ID,
        "created_at_utc": datetime.now(timezone.utc).isoformat(),
        "classification": "developmental synthetic cohort only",
        "bundle": {
            "path": str(bundle_path.relative_to(ROOT)),
            "bytes": len(bundle_bytes),
            "sha256": sha256_bytes(bundle_bytes),
        },
        "generator": {
            "path": str(Path(__file__).relative_to(ROOT)),
            "bytes": Path(__file__).stat().st_size,
            "sha256": script_hash,
            "python_version": platform.python_version(),
            "seed": SEED,
            "seed_policy": "UUID-derived deterministic PRNG seed; each query receives a distinct 64-bit sub-seed",
            "template_policy": "one unique template ID per world; new algorithmic templates and pseudo-vocabulary",
            "family_policy": "eight one-query synthetic families per world (~8 queries/world); developmental family composition because the prior protocol does not freeze family taxonomy or count",
            "axis_definitions": {
                **{g: desc for g, (_, desc) in G_AXES.items()},
                **N_AXES,
            },
        },
        "source_bindings": source_bindings,
        "source_reuse": {
            "corpus_or_passage_reuse": "none",
            "query_or_label_reuse": "none",
            "generator_or_template_reuse": "none; fresh generator implementation and unique IDs",
            "vocabulary": "fresh generated pseudo-lexemes per world; shared English grammatical scaffolding only",
            "protocol_and_schema_reuse": "V02 protocol and existing Rust schema/validator definitions only",
        },
        "exposure_record": {
            "used_for_construction": [
                "GEN_04_DESCRIPTIVE_V02_PROTOCOL.md: structure, counts, depth, and budget",
                "Track I runner/packet-validation/AtlasPacket source definitions: fields and structural checks",
                "owner-provided high-level G1-G6 and N1-N3 definitions in the delegation",
            ],
            "reviewed_but_excluded": [
                {
                    "path": "experiments/genesis-gen-03/GEN_04_PROSPECTIVE_QUALIFICATION_DESIGN_V02.md",
                    "reason": "opened during definition lookup; contains prior development outcome/power summaries and GEN-05 forecast instructions; no outcome, power, or forecast content used in the generator",
                },
                {
                    "path": "experiments/genesis-gen-04/GEN_04_V02_1_PROTOCOL_LOCK.json",
                    "reason": "top-level key names only were queried; nested values, including gen05_locks, were not inspected or used",
                },
                {
                    "scope": "read-only source-code search across GEN-00 through GEN-03 Rust sources for G/N and generator identifiers",
                    "reason": "search results excluded from cohort content and template decisions",
                },
                {
                    "path": "experiments/genesis-gen-04/GEN_04_V02_1_RELEASE_READINESS_REPORT_V01.md",
                    "reason": "opened in the prior source-audit turn; custody metadata and synthetic statistical summaries excluded from cohort content and decisions; no forecast body read",
                },
            ],
            "not_opened_in_this_construction": [
                "any file under experiments/genesis-gen-04/results/",
                "GEN-05 forecast bodies or custody records",
                "prospective/protected Track I inputs or labels",
                "Track II packets, labels, or outputs",
                "candidate scoring outputs",
            ],
        },
        "validation": validation,
        "limitations": [
            "No human or independent constructor attestation is included.",
            "The schema has no explicit field for the full exposure record; this receipt carries it without changing the bundle schema.",
            "G/N meanings are owner-provided high-level definitions; this is not a protected or independently qualified cohort.",
            "The eight one-query-family layout fits the approximate eight-queries-per-world scale; family composition is a developmental choice because the prior protocol does not freeze the taxonomy or count.",
            "Global noncollision against inaccessible historical or sealed IDs cannot be independently verified; run IDs and all IDs are fresh and unique within this bundle.",
            "Witness annotations are generator-authored synthetic spans; no human adjudication or semantic qualification was performed.",
            "No contender was executed; no score, model training, or scientific inference was produced.",
            "Historical design-file exposure is disclosed; independent protected status is not claimed.",
        ],
        "registration": {
            "status": "PENDING_NO_AUTHORIZED_WORKER_WRITE_ROUTE_AVAILABLE",
            "metadata_only": True,
            "not_substituted_with_notebook": True,
        },
    }
    write_new(receipt_path, receipt)
    print(json.dumps({
        "bundle": str(bundle_path.resolve()),
        "receipt": str(receipt_path.resolve()),
        "bundle_bytes": len(bundle_bytes),
        "bundle_sha256": sha256_bytes(bundle_bytes),
        "receipt_sha256": sha256_file(receipt_path),
        "validation": validation,
    }, indent=2))


if __name__ == "__main__":
    main()
