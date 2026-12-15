from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load(relative: str):
    return json.loads((ROOT / relative).read_text(encoding="utf-8"))


def write_new(relative: str, value) -> str:
    path = ROOT / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(value, str):
        raw = value.encode("utf-8")
    else:
        raw = (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")
    with path.open("xb") as stream:
        stream.write(raw)
    return hashlib.sha256(raw).hexdigest()


def main() -> None:
    predecessor = load("INHERITANCE-MANIFEST-V01.json")
    alt_admission = load("results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json")
    alt_replay = load("results/ALTERNATIVE-BODY-REPLAY-RECEIPT-V01.json")
    stage_b = load("results/stage-b-a001/STAGE-B-CANDIDATE-RECEIPT-V01.json")
    stage_b_oracle = load("results/stage-b-a001/STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json")
    stage_cd = load("results/stage-cd-a003/STAGE-CD-NATIVE-EXECUTION-RECEIPT-V01.json")
    stage_cd_oracle = load("results/stage-cd-a003/STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json")
    stage_e = load("results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json")
    stage_e_oracle = load("results/stage-e-a006/STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json")
    assert stage_b["mismatches"] == stage_b_oracle["mismatches"] == 0
    assert stage_cd["symbolic_mismatches"] == stage_cd["geometric_mismatches"] == 0
    assert stage_cd_oracle["mismatches"] == 0
    assert stage_e_oracle["mismatches"] == 0

    native_sources = [
        "stages/alternative_bodies/Cargo.toml",
        "stages/alternative_bodies/Cargo.lock",
        "stages/alternative_bodies/src/lib.rs",
        "stages/alternative_bodies/src/main.rs",
        "stages/alternative_bodies/src/symbolic.rs",
        "stages/alternative_bodies/src/geometry.rs",
        "stages/alternative_bodies/src/bin/stage_e.rs",
        "scripts/stage_cd_independent_oracle.py",
        "scripts/stage_e_independent_oracle.py",
    ]
    source_manifest = {
        "schema": "CHIASMA-BCI01-SOURCE-MANIFEST-V02",
        "campaign": "abyss-chiasma-bci-01-first-incarnation-v01",
        "authority": "Owner GO plus Continuation Amendment V01",
        "qualification": "HOLD",
        "predecessor_manifest": {
            "path": "INHERITANCE-MANIFEST-V01.json",
            "sha256": digest(ROOT / "INHERITANCE-MANIFEST-V01.json"),
            "preserved_unchanged": True,
            "note": "V01 retains its original unavailable-archive statement; this V02 records the admitted successor evidence without rewriting history.",
        },
        "notebook_pins": predecessor["notebook_sources"],
        "notebook_exact_readback": {
            "path": "results/INHERITED-NOTEBOOK-READBACK-V01.json",
            "sha256": digest(ROOT / "results/INHERITED-NOTEBOOK-READBACK-V01.json"),
            "all_exact_revision_and_payload_hash_checks_passed": True,
        },
        "mathematical_inheritance": {
            "pass_archive": predecessor["binary_references"]["mathematical_pass_archive"],
            "replay_supplement": predecessor["binary_references"]["replay_supplement"],
            "historical_replay_receipt": {
                "path": "results/REFERENCE-REPLAY-RECEIPT-V01.json",
                "sha256": digest(ROOT / "results/REFERENCE-REPLAY-RECEIPT-V01.json"),
                "five_original_arms": 5,
                "semantic_mismatches": 0,
            },
            "alternative_body_archive": {
                "archive_sha256": alt_admission["archive_sha256"],
                "archive_bytes": alt_admission["archive_bytes"],
                "member_count": alt_admission["member_count"],
                "all_manifest_and_pinned_member_hashes_verified": True,
                "admission_receipt": "results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json",
                "replay_receipt": "results/ALTERNATIVE-BODY-REPLAY-RECEIPT-V01.json",
                "replay_mismatches": alt_replay["total_semantic_mismatches"],
            },
            "living_eye_v02": "UNRESOLVED_HISTORICAL_EVIDENCE; not imported and not a dependency",
        },
        "population_pins": [
            {"path": "data/FROZEN-EXPLICIT-MODELS-V01.json", "bytes": 58437, "sha256": "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7", "models": 64, "frozen_before_candidate_evaluation": True},
            {"path": "data/FROZEN-SYMBOLIC-REFERENCE-POPULATION-V01.json", "bytes": 69012, "sha256": "26edbe77969b3747828c603aa9ddda152cdf35b14815434dd852c26b7a188ec4", "models": 64, "generation": "exact seeded reconstruction of recovered source fixture generator"},
            {"path": "data/FROZEN-SYMBOLIC-FRESH-POPULATION-V01.json", "bytes": 34446, "sha256": "4e325fcec9512da72b22324df953da6078b985eb4e58fde5d406ac1930f4469f", "models": 32},
            {"path": "data/FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json", "bytes": 264503, "sha256": "cf0900410901c93b3db20c1a104cdea176bda14db066c8a419aa84ebb9b1f471", "models": 192, "map_ranks": [64, 64, 64]},
            {"path": "data/ROTATING-EYE-CONTROLS-V01.json", "sha256": "494de5b1fb3ce8a24e6d0e97b400c404295e6b88ef6173f8e5510406849ff192", "stage_a_frozen_unchanged": True},
        ],
        "predecessor_lineage": {
            "stage_a_manifest": {"path": "results/ARTIFACT-SHA256-MANIFEST-V01.json", "sha256": digest(ROOT / "results/ARTIFACT-SHA256-MANIFEST-V01.json"), "entries": 69},
            "stage_b_source_manifest": {"path": "results/STAGE-B-SOURCE-MANIFEST-V01.json", "sha256": digest(ROOT / "results/STAGE-B-SOURCE-MANIFEST-V01.json")},
            "stage_b_attempt": "results/stage-b-a001",
            "all_prior_artifacts_preserved": True,
        },
        "native_sources": [{"path": name, "sha256": digest(ROOT / name), "bytes": (ROOT / name).stat().st_size} for name in native_sources],
        "build_contract": {
            "target_directory": "D:\\abyss-chiasma-bci01-target",
            "explicit_target_and_manifest_for_each_cargo_invocation": True,
            "minimum_free_bytes_on_d_before_each_invocation": 4294967296,
            "offline": True,
            "worker_jobs": 2,
            "G_drive_used_or_modified": False,
        },
        "storage_and_authority_boundary": "Local files remain executable/binary custody. ORRÆNIX records will point to hashes and run metadata only; no binary upload or permanent Library binary custody is claimed.",
    }
    write_new("results/SOURCE-MANIFEST-V02.json", source_manifest)

    hypotheses = {
        "schema": "CHIASMA-BCI01-SCOPED-CLAIM-CROSSWALK-V01",
        "identity_note": "The recovered Notebook research records state these claims narratively and do not expose a canonical BCI-01 H-ID list. C-series identifiers below are local descriptive crosswalk labels, not original H-IDs.",
        "qualification": "HOLD",
        "claims": [
            {"claim_id": "C-01", "claim": "The exact finite Explicit quotient preserves complete output sets and continuation transitions for the declared deterministic binary-receipt contract.", "disposition": "SUPPORTED_WITHIN_FROZEN_SCOPE", "evidence": ["16,384 cells", "65,536 candidate transitions", "65,536 compiled runtime transitions", "zero candidate/reference mismatches", "independent Python parity"]},
            {"claim_id": "C-02", "claim": "The Ocular Hull and compatible-cover construction are interchangeable with exact feasible cells for the full contract.", "disposition": "REFUTED_WITHIN_TESTED_MODEL", "evidence": ["4-world control: AC --b/1--> C --b/1--> EMPTY, while a maximal compatible-cover extension containing C admits b/1"], "scope": "The counterexample refutes full equivalence; the bounded cover checks still passed their own laws."},
            {"claim_id": "C-03", "claim": "A fixed family of world-index coordinate factors is sufficient for the full powerset contract on frozen Stage B models.", "disposition": "NOT_SUPPORTED", "evidence": ["0 of 512 menus sufficient across the 64 frozen models", "all 512 menus have obstruction witnesses"], "scope": "Does not refute other lawful factor families."},
            {"claim_id": "C-04", "claim": "Affine GF(3) bodies exactly preserve projected sets, verdict sets, and updates for affine cosets under scalar linear receipts and affine maps.", "disposition": "SUPPORTED_WITHIN_FROZEN_SCOPE", "evidence": ["96 models", "17,760 projected-state checks", "17,760 verdict-set checks", "106,560 transitions", "49,152 trajectories", "independent finite-set oracle", "zero mismatches"], "scope": "Not nonlinear, disconnected, or arbitrary finite sets."},
            {"claim_id": "C-05", "claim": "Rational source-space support and emptiness certificates remain exact under one affine map and one halfspace receipt, including singular maps.", "disposition": "SUPPORTED_WITHIN_FROZEN_SCOPE", "evidence": ["192 models across ranks 0/1/2", "380 components", "153 empty components", "760 corrupted-certificate rejections", "independent Fraction oracle", "zero mismatches"], "scope": "Not indefinite multistep transport or general polyhedral runtime."},
            {"claim_id": "C-06", "claim": "A compiled explicit CHX1 runtime body improves warm resident runtime economics after construction on the frozen 4,096-event query workload.", "disposition": "PARTIALLY_SUPPORTED", "evidence": ["16,384 direct cell and 65,536 direct transition checks over all 64 binaries", "64-round counterbalanced warm sweep", "direct p50 74.8 us; compiled p50 11.8 us", "build plus exhaustive verification 254.4 ms", "estimated break-even 4,039 identical 4,096-event queries"], "scope": "Single host/warm resident; cold I/O, mutation, concurrency, and deployed workload economics remain unmeasured."},
            {"claim_id": "C-07", "claim": "The Symbolic and Geometric bodies can be admitted as persistent general-purpose runtime organs in this campaign.", "disposition": "UNRESOLVED", "evidence": ["exact scoped native parity only; capability negotiation keeps both research-only"], "scope": "No Symbolic/Geometric serialized runtime, multistep lifecycle, or generation recovery claim."},
        ],
    }
    write_new("results/SCOPED-CLAIM-CROSSWALK-V01.json", hypotheses)

    negative = {
        "schema": "CHIASMA-BCI01-NEGATIVE-DATA-LEDGER-V01",
        "qualification": "HOLD",
        "entries": [
            {"id": "N-01", "class": "measured_adverse", "finding": "0/512 evaluated world-coordinate factor menus were sufficient; every menu had a recorded obstruction.", "scope": "64 frozen eight-world models; this factor family only."},
            {"id": "N-02", "class": "measured_adverse", "finding": "35/64 models retained all 256 continuation quotient states; 29/64 had strict quotient reduction.", "scope": "No per-state storage or general compression guarantee."},
            {"id": "N-03", "class": "counterexample", "finding": "Compatible-cover extension can admit an impossible second b/1 receipt after the exact cell becomes empty.", "scope": "Four-world inherited control."},
            {"id": "N-04", "class": "counterexample", "finding": "Three corners of a GF(2) square are not affine; over GF(3), the affine hull of {0,1} includes false receipt 2.", "scope": "Affine body rejects unsupported non-affine sets; no silent approximation."},
            {"id": "N-05", "class": "measured_control", "finding": "153/380 geometric components were empty after the post-receipt pullback; component union support preserves empty/nonempty distinction.", "scope": "Frozen rational 2D single-step cases."},
            {"id": "N-06", "class": "measured_adverse", "finding": "The compiled runtime stores 151,753 bytes while the authoritative Explicit population is 58,437 bytes; retaining both is 210,190 bytes.", "scope": "Frozen 64-model population; excludes filesystem and shared indexes."},
            {"id": "N-07", "class": "coverage_limitation", "finding": "Stage E preliminary a001 had zero impossible evidence events; it remains preserved. Final a006 added 128 invalid modeled-evidence events and passed parity.", "scope": "Coverage correction, not a scientific mismatch."},
            {"id": "N-08", "class": "failed_attempt_preserved", "finding": "Stage C/D compile attempts 001/002 and Stage E compile attempt 003 failed before tests; narrow fixes followed, later guarded tests passed.", "scope": "Receipts and failed-attempt JSON remain in results."},
            {"id": "N-09", "class": "unperformed", "finding": "Cold file-backed acquisition, mutation publication, concurrent mutation, interrupted generation replacement, and multi-machine transfer economics were not tested.", "scope": "No claim of lifecycle safety or portability from absence of evidence."},
            {"id": "N-10", "class": "unavailable_evidence", "finding": "Living Eye V02 historical engineering packet remains unresolved and is not a dependency; original ORRÆNIX binary custody was not available from Notebook references.", "scope": "No reconstructed authority or binary recovery claim."},
        ],
        "all_native_parity_mismatch_counts": 0,
    }
    write_new("results/NEGATIVE-DATA-LEDGER-V01.json", negative)

    organs = {
        "schema": "CHIASMA-BCI01-COMPUTATIONAL-ORGAN-DISPOSITION-V01",
        "qualification": "HOLD",
        "organs": [
            {"name": "Exact finite-set evaluator", "classification": "Reference", "disposition": "Retain as the semantic truth instrument for finite declared models."},
            {"name": "Explicit continuation quotient / Ocular Compiler", "classification": "Evaluated native candidate", "disposition": "Admit only for exact finite deterministic models within the verified contract; state reduction is workload/model-dependent."},
            {"name": "Ocular Hull", "classification": "Exact mathematical primitive", "disposition": "Retain with explicit soundness/completeness scope; not a substitute for a legal feasible cell."},
            {"name": "Compatible-cover body", "classification": "Candidate with adverse semantics", "disposition": "Do not use as exact history language without an additional legality/congruence proof."},
            {"name": "World-coordinate factor menu", "classification": "Rejected mechanism for tested universal contract", "disposition": "0/512 sufficient; preserve obstruction witnesses; other factor families remain open."},
            {"name": "GF(3) affine Symbolic body", "classification": "Limited or incomplete mechanism", "disposition": "Retain for affine cosets, scalar linear receipts, and affine maps only; unsupported sets require exact refusal or Explicit fallback."},
            {"name": "Rational Geometric support body", "classification": "Limited or incomplete mechanism", "disposition": "Retain as a single-step bounded rational 2D certificate instrument; no multistep or general runtime admission."},
            {"name": "CHX1 Explicit runtime binary", "classification": "Evaluated native candidate", "disposition": "Warm resident benefit measured with a finite break-even estimate; storage, cold I/O, and update lifecycle costs limit admission."},
            {"name": "Capability negotiation table", "classification": "Limited or incomplete mechanism", "disposition": "Fail closed; only Explicit is certified for serialized execution in Stage E."},
            {"name": "Generation-bound checkpoint and restore", "classification": "Limited or incomplete mechanism", "disposition": "Fresh-process Explicit restore and stale/corruption controls pass; no concurrent publication/reclamation guarantee."},
        ],
    }
    write_new("results/COMPUTATIONAL-ORGAN-DISPOSITION-V01.json", organs)

    guards = [
        "results/STAGE-CD-CARGO-GUARD-RECEIPT-012-V01.json",
        "results/STAGE-E-CARGO-GUARD-RECEIPT-018-V01.json",
    ]
    guard_rows = []
    for rel in guards:
        g = load(rel)
        guard_rows.append({
            "receipt": rel,
            "target_directory": g["target_directory"],
            "free_space_start_bytes": g["free_space_start_bytes"],
            "available_memory_start_bytes": g["available_memory_start_bytes"],
            "minimum_available_memory_sampled_bytes": g["minimum_available_memory_sampled_bytes"],
            "peak_process_tree_working_set_sampled_bytes": g["peak_process_tree_working_set_sampled_bytes"],
            "cpu_seconds_sampled_upper_bound": g["cpu_seconds_sampled_upper_bound"],
            "wall_seconds_including_cargo_build": g["wall_seconds"],
            "resource_guard": g["resource_guard"],
        })
    resource = {
        "schema": "CHIASMA-BCI01-RESOURCE-FRONTIER-V01",
        "limits": {"jobs": 2, "D_free_floor_bytes": 4294967296, "available_memory_floor_bytes": 6442450944, "process_tree_RSS_ceiling_bytes": 2147483648, "CPU_seconds_ceiling": 1800, "wall_seconds_ceiling": 3600},
        "host": {"os": "Windows 11 Pro, build 10.0.26300", "cpu": "AMD Ryzen 7 5800X3D, 8 physical / 16 logical", "rustc": "1.96.0", "python": "3.13.15"},
        "successful_final_invocations": guard_rows,
        "target_and_drive": "All post-amendment Cargo calls explicitly used D:\\abyss-chiasma-bci01-target; G: was not read for build work or modified.",
        "sampling_limit": "Working-set/RAM/CPU readings are sampled observations; process limits are guarded, but the sample is not a hardware performance counter or exact peak proof.",
        "hardware_counters": "Unavailable/not collected.",
        "cold_storage_or_energy": "Not measured.",
    }
    write_new("results/RESOURCE-FRONTIER-V01.json", resource)

    exits = {
        "schema": "CHIASMA-BCI01-STAGE-EXIT-RECEIPTS-V01",
        "campaign": "abyss-chiasma-bci-01-first-incarnation-v01",
        "qualification": "HOLD",
        "stages": [
            {"stage": "A · The Inheritance Chamber", "status": "completed", "receipt": "reports/STAGE-A-READINESS-AND-STOP-REPORT-V01.md", "frozen_artifacts_rechecked": 69, "hash_mismatches": 0},
            {"stage": "B · The Explicit Eye", "status": "completed", "receipt": "results/stage-b-a001/STAGE-B-CANDIDATE-RECEIPT-V01.json", "oracle": "results/stage-b-a001/STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json", "models": 64, "cells": 16384, "transitions_each": 65536, "mismatches": 0},
            {"stage": "C · The Symbolic Eye", "status": "completed_with_scoped_candidate", "receipt": "results/stage-cd-a003/SYMBOLIC-NATIVE-ATLAS-V01.json", "oracle": "results/stage-cd-a003/STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json", "models": 96, "transitions": 106560, "trajectory_steps": 49152, "mismatches": 0},
            {"stage": "D · The Geometric Eye", "status": "completed_with_scoped_candidate", "receipt": "results/stage-cd-a003/GEOMETRIC-NATIVE-ATLAS-V01.json", "oracle": "results/stage-cd-a003/STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json", "models": 192, "components": 380, "corruption_rejections": 760, "mismatches": 0},
            {"stage": "E · The Living Eye", "status": "completed_with_explicit_only_runtime_admission", "receipt": "results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json", "oracle": "results/stage-e-a006/STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json", "models": 64, "trajectories": 128, "events": 4096, "fresh_process_restore": True, "mismatches": 0},
            {"stage": "F · The First Incarnation Atlas", "status": "completed_for_independent_scientific_review", "receipt": "reports/TERMINAL-ATLAS-V01.md", "stop_after_stage": True},
        ],
        "final_action": "Freeze this research version, register shared working metadata and exact readback, then stop for independent scientific review.",
    }
    write_new("results/STAGE-EXIT-RECEIPTS-V01.json", exits)

    atlas = """# CHIASMA · First Incarnation — Terminal Atlas V01

**Campaign:** `abyss-chiasma-bci-01-first-incarnation-v01`  
**Research run:** `bci01-first-incarnation-terminal-a001`  
**Qualification:** HOLD  
**Scope:** Synthetic, CPU-first native research; stop after Stage F for independent scientific review.

## Executive finding

The exact Explicit body is the only serialized runtime organ admitted by this campaign. It preserves the complete finite output-set and transition contract for the frozen models, survives a generation-bound checkpoint round-trip in a fresh process, rejects stale/corrupt controls, and has a positive warm-resident runtime frontier on the measured 4,096-event workload. The one-time build plus exhaustive verification implies an estimated break-even of 4,039 repeated 4,096-event batches under the measured p50 assumptions. The runtime bodies occupy 151,753 bytes while retaining the 58,437-byte authoritative population, before filesystem and external storage costs.

The Symbolic and Geometric bodies pass native exactness checks inside their narrow contracts. They remain research candidates: neither has a persisted runtime adapter or a general lifecycle proof. No claim of general minimality, production readiness, cross-machine transfer, or scientific qualification follows.

## Mathematical inheritance and custody

Ten Notebook records were reopened at exact pinned revisions and payload hashes. The original five-pass mathematical scripts/results and Firefly/FPI instrument replayed with assertions enabled and zero semantic mismatches. The alternative-body archive was admitted only after the archive SHA and member manifest passed; both Symbolic and Geometric scripts replayed with zero mismatches. Pass I remains exploratory without a recovered standalone instrument. The separate V02 engineering packet remains unresolved and was not used.

See [source manifest V02](../results/SOURCE-MANIFEST-V02.json), [original inheritance manifest V01](../INHERITANCE-MANIFEST-V01.json), [historical replay receipt](../results/REFERENCE-REPLAY-RECEIPT-V01.json), [alternative archive admission](../results/ALTERNATIVE-BODY-ARCHIVE-ADMISSION-V01.json), and [alternative replay receipt](../results/ALTERNATIVE-BODY-REPLAY-RECEIPT-V01.json).

## Stages B–D: exact structures

### Explicit

The finite set reference and independently checked quotient covered 64 eight-world models, 16,384 cells, 65,536 candidate transitions, and 65,536 compiled runtime transitions with zero mismatches and zero invalid witnesses. Every Ocular Hull law checked in the declared scope passed. No quotient reduction occurred in 35/64 models; 29/64 reduced. All 512 menus over the tested world-coordinate factor family had an obstruction, so none is a sufficient universal acquisition menu for those contracts. The four-world cover counterexample shows why a compatible extension is not automatically a legal continuation observer.

### Symbolic

On 96 frozen historical/fresh models, the native affine body passed 17,760 projected-set checks, 17,760 verdict-set checks, 106,560 operation/receipt transitions, and 49,152 trajectory events; the independent Python direct-set oracle reports zero mismatches. The empty state is represented separately from a rank-zero affine point. The result is scoped to GF(3), dimension three, affine cosets, scalar linear receipts and affine maps. The GF(2) three-corner and GF(3) `{0,1}` hull controls preserve the non-affine boundary.

### Geometric

For 192 frozen rational 2D maps (64 each of ranks 0, 1, and 2), 380 source components received exact support or Farkas certificates. The independent `Fraction` oracle reports zero mismatches; 153 components were empty and 760 certificate corruptions were rejected. The contract covers one affine map and one halfspace receipt, including singular maps. It does not certify arbitrary multi-step geometry or eliminate the need to bind component coverage and generation.

Machine-readable evidence: [Explicit atlas](../reports/EXPLICIT-EYE-ATLAS-V01.md), [Symbolic native atlas](../results/stage-cd-a003/SYMBOLIC-NATIVE-ATLAS-V01.json), [Geometric native atlas](../results/stage-cd-a003/GEOMETRIC-NATIVE-ATLAS-V01.json), and [independent C/D receipt](../results/stage-cd-a003/STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json).

## Stage E: lifecycle and economics

All 64 Explicit bodies passed independent cell/transition checking and CHX1 encode/decode verification. The independent Python parser checked 16,384 cells and 65,536 transitions. A 128-trajectory, 4,096-event run produced 3,968 established steps and 128 invalid modeled-evidence steps with zero mismatches. The checkpoint bound model, contract, population generation, cursor and event history; a fresh process restored it and rechecked all 256 initial cells and 1,024 transitions. Stale generation, wrong contract, truncated body and cursor/history mismatch were all refused.

Warm-resident, 64-round counterbalanced results after four untimed warm-up rounds:

| Cost | Direct finite scan | Compiled Explicit body |
|---|---:|---:|
| p50 per 4,096-event batch | 74.8 µs | 11.8 µs |
| p95 per batch | 90.3 µs | 15.0 µs |
| p99/max of 64 samples | 152.6 µs | 19.7 µs |
| p50 per event | 18 ns | 2 ns |
| Runtime payload across 64 models | — | 151,753 B |

Construction plus exhaustive check and body write measured 254.4 ms; decoding all bodies once measured 143.7 µs. At the p50 savings of 63.0 µs per identical batch, the calculated break-even is 4,039 such batches. This is a warm in-memory synthetic estimate: no cold storage I/O, mutation, concurrent publication, energy, or external workload was measured. Retaining source and bodies costs 210,190 bytes before indexes/filesystem overhead. Raw 64-round timings are in [Stage E receipt](../results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json).

## Capability and organ disposition

The capability table certifies serialized execution only for the exact finite Explicit contract. Symbolic and Geometric remain `RESEARCH_CANDIDATE_ONLY`; nonlinear/disconnected Symbolic inputs, arbitrary polyhedral transport, stale generations and out-of-contract models fail closed. A missing lawful observation yields `NEEDS_ACQUISITION`; the runtime does not broaden scope or use a fallback across authority or generation boundaries.

See [organ disposition](../results/COMPUTATIONAL-ORGAN-DISPOSITION-V01.json), [capability table](../results/stage-e-a006/CAPABILITY-NEGOTIATION-V01.json), and [negative-data ledger](../results/NEGATIVE-DATA-LEDGER-V01.json).

## Resource boundary

All post-amendment Cargo invocations explicitly bound `D:\\abyss-chiasma-bci01-target`, used offline, and passed the D free-space and available-memory gates. Guarded Stage C/D and E runs sampled process-tree peaks below 200 MB, under the 2 GiB ceiling. G: was not used or modified. Sampled working sets and CPU are observations, not hardware performance counters; cold storage and energy are unavailable measurements. Full receipts are in [resource frontier](../results/RESOURCE-FRONTIER-V01.json).

## Terminal questions

- **Can compressed observation preserve full continuation behavior?** Yes for the exact Explicit quotient on this finite contract; tested coordinate menus were insufficient, and compatible-cover extension can lose legality.
- **Does Symbolic arithmetic work?** Yes within the affine GF(3) contract. It does not represent non-affine or disconnected feasible sets exactly.
- **Does Geometric support transport work?** Yes for bounded rational 2D components under one affine map and one halfspace receipt, including singular maps. General lifecycle transport remains open.
- **Does compilation earn its place?** A warm-resident benefit appeared, with a measured 4,039-batch break-even and a 2.6× body/source payload ratio. Cold storage and update economics could reverse it.
- **What remains open?** Persisted Symbolic/Geometric runtime, arbitrary mutation and concurrent generation lifecycle, cross-machine transfer, cold I/O, and independent scientific qualification.

## Stop

Stages A–F are closed for this bounded synthetic run. Keep qualification **HOLD**, preserve original and failed-attempt artifacts, complete shared working registration/readback, then stop for independent scientific review. No production integration, protected-data access, or successor expedition is authorized here.
"""
    write_new("reports/TERMINAL-ATLAS-V01.md", atlas)

    handoff = """# CHIASMA · First Incarnation — Scientist Handoff V01

**To:** Myne · @Kammaria · Abyss / Our Space  
**Run:** `bci01-first-incarnation-terminal-a001`  
**Status:** Stage F completed; scientific qualification remains **HOLD**.

## What is ready for review

- [Terminal Atlas](TERMINAL-ATLAS-V01.md) answers the mathematical, runtime, lifecycle and cost questions.
- [Source manifest V02](../results/SOURCE-MANIFEST-V02.json) pins the exact Notebook payloads, original replays, newly admitted alternative-body archive, frozen populations, code and predecessor lineage. V01 remains unchanged.
- [Stage B Explicit evidence](../results/stage-b-a001/STAGE-B-CANDIDATE-RECEIPT-V01.json) and its independent Python oracle preserve the finite-set contract and factor-menu obstructions.
- [Stage C/D native atlases](../results/stage-cd-a003/SYMBOLIC-NATIVE-ATLAS-V01.json) and [Geometric atlas](../results/stage-cd-a003/GEOMETRIC-NATIVE-ATLAS-V01.json) have separate Python references with zero mismatches.
- [Stage E lifecycle receipt](../results/stage-e-a006/STAGE-E-LIFECYCLE-RECEIPT-V01.json) and [independent binary oracle](../results/stage-e-a006/STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json) preserve runtime-body hashes, measured costs, checkpoint restore and refusal controls.
- [Negative-data ledger](../results/NEGATIVE-DATA-LEDGER-V01.json), [organ disposition](../results/COMPUTATIONAL-ORGAN-DISPOSITION-V01.json), [resource frontier](../results/RESOURCE-FRONTIER-V01.json), and [artifact hash manifest](../results/TERMINAL-ARTIFACT-SHA256-MANIFEST-V01.json) retain adverse results and the resource boundary.

## Result in one paragraph

The finite Explicit body is exact for the frozen eight-world models and offers a warm-resident benefit on the matched 4,096-event synthetic workload, although construction and retained bytes require thousands of repeats to amortize. Symbolic GF(3) and rational Geometric candidates pass independent exact checks within narrow mathematical contracts but are not admitted as serialized runtimes. The tested world-coordinate factor menus and some compatible-cover semantics have adverse results. No mismatch or invalid certificate occurred in final verified arms.

## Review limits and next decision

The canonical BCI-01 hypothesis IDs were not present in the recovered Notebook payloads; the local C-series crosswalk is descriptive and does not replace an owner-defined taxonomy. The Living Eye V02 history, cold I/O, mutation publication/reclamation, concurrent disclosure, cross-machine transfer, hardware counters, energy and production workloads remain unavailable or unperformed. These gaps are not negative scientific findings.

All local binary artifacts remain in the research workspace. ORRÆNIX records are shared working metadata with hashes and references, not binary custody, permanent Library admission, qualification or production authorization. Please perform independent scientific review; no successor work was started.
"""
    write_new("reports/SCIENTIST-HANDOFF-V01.md", handoff)

    print(json.dumps({"status": "terminal_packets_written", "source_manifest_v02_sha256": digest(ROOT / "results/SOURCE-MANIFEST-V02.json"), "reports": ["reports/TERMINAL-ATLAS-V01.md", "reports/SCIENTIST-HANDOFF-V01.md"]}, indent=2))


if __name__ == "__main__":
    main()
