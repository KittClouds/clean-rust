#!/usr/bin/env python3
"""NEON-S02-D3 Independent Teaching Corpus Generator & Leakage Audit.

Strictly isolated from Neon DEV (zero contact with the 40 Neon queries or 150 Neon documents).
Generates 10 synthetic technical/operational domains ("worlds") with completely disjoint
entity vocabularies and surface phrasing templates across train (W1..W6), dev_select (W7..W8),
and internal_transfer_test (W9..W10), covering all 10 required relational transformation families.
"""
from __future__ import annotations

import hashlib
import json
import random
import re
from collections import Counter
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
D3_DATA_DIR = SD / "d3_teaching_data"

SEED = 2026112403

# Factorized 6-head label vocabularies
HEAD_LABELS = {
    "z_role": ["match", "reversed", "unresolved_or_na"],
    "z_polarity": ["affirmed", "negated_or_contradicted", "na"],
    "z_modality": ["match", "mismatch", "na"],
    "z_scope": ["match", "mismatch", "na"],
    "z_compatibility": ["compatible", "incompatible", "neutral_unrelated", "unresolved"],
    "z_sufficiency": ["sufficient", "partial", "insufficient", "unresolved"],
}

# 10 completely disjoint synthetic worlds (ZERO Neon/Phoenix/Frizz/Bonsai/Witness/UltraBERT/LFM3 entities)
WORLDS = {
    # TRAIN WORLDS (W1..W6)
    "W1_Avionics": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("airdata-mux-1", "rudder-servo-2", "pitch-damper-3", "yaw-gyro-4"),
            ("flap-bus-5", "aileron-gov-6", "spoiler-valve-7", "trim-relay-8"),
            ("pitot-probe-9", "stall-vane-10", "radar-alt-11", "glide-coupler-12"),
        ],
        "policies": ["AV-Gate-1", "AV-Gate-2", "AV-Gate-3"],
        "stages": [("Phase-1", "Phase-2"), ("Build-10", "Build-20"), ("FlightMode-Sim", "FlightMode-Live")],
        "actions": ("telemetry framing", "bus arbitration", "actuator latching"),
        "failures": ("checksum fault", "bus timeout", "watchdog trip"),
    },
    "W2_Maritime": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("ballast-pump-1", "hull-transponder-2", "tide-gauge-3", "berth-crane-4"),
            ("rudder-tiller-5", "bilge-sensor-6", "anchor-winch-7", "cargo-scale-8"),
            ("sonar-pinger-9", "keel-valve-10", "harbor-beacon-11", "deck-manifold-12"),
        ],
        "policies": ["MAR-Rule-1", "MAR-Rule-2", "MAR-Rule-3"],
        "stages": [("DockStage-A", "DockStage-B"), ("Voyage-31", "Voyage-42"), ("Drydock-Test", "OpenSea-Active")],
        "actions": ("trim balancing", "manifest sealing", "draft logging"),
        "failures": ("valve seizure", "pressure drop", "sensor flood"),
    },
    "W3_PowerGrid": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("feeder-breaker-1", "turbine-exciter-2", "capacitor-bank-3", "tap-changer-4"),
            ("substation-bus-5", "phase-meter-6", "grid-governor-7", "tie-inverter-8"),
            ("shunt-reactor-9", "surge-arrester-10", "freq-relay-11", "load-shedder-12"),
        ],
        "policies": ["GRID-Spec-1", "GRID-Spec-2", "GRID-Spec-3"],
        "stages": [("Dispatch-R1", "Dispatch-R2"), ("Tariff-V4", "Tariff-V5"), ("Island-Shadow", "Grid-Synchronized")],
        "actions": ("reactive compensation", "frequency damping", "breaker coordination"),
        "failures": ("arc flash trip", "underfrequency fault", "coil overheat"),
    },
    "W4_ClinicalLab": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("centrifuge-rotor-1", "reagent-pipette-2", "assay-reader-3", "aliquot-tray-4"),
            ("barcode-scanner-5", "cryo-logger-6", "incubator-deck-7", "buffer-mixer-8"),
            ("elisa-washer-9", "slide-stainer-10", "sample-carousel-11", "vial-capper-12"),
        ],
        "policies": ["LAB-SOP-1", "LAB-SOP-2", "LAB-SOP-3"],
        "stages": [("Batch-C1", "Batch-C2"), ("Assay-Rev7", "Assay-Rev8"), ("DryRun-Audit", "Clinical-Live")],
        "actions": ("aliquot indexing", "reagent metering", "thermal calibration"),
        "failures": ("pipette clog", "thermal drift", "barcode mismatch"),
    },
    "W5_DatabaseRep": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("wal-writer-1", "replica-broker-2", "quorum-voter-3", "table-router-4"),
            ("binlog-shipper-5", "mvcc-cleaner-6", "raft-leader-7", "page-flusher-8"),
            ("btree-splitter-9", "redo-applier-10", "lock-arbiter-11", "extent-packer-12"),
        ],
        "policies": ["DB-Guard-1", "DB-Guard-2", "DB-Guard-3"],
        "stages": [("Epoch-E1", "Epoch-E2"), ("Schema-M3", "Schema-M4"), ("Passive-Standby", "Primary-Writable")],
        "actions": ("log shipping", "snapshot fencing", "lease renewal"),
        "failures": ("split-brain halt", "disk stall", "crc corruption"),
    },
    "W6_CompilerPass": {
        "split": "train",
        "template_family": "T_train",
        "entities": [
            ("token-lexer-1", "type-checker-2", "reg-allocator-3", "code-emitter-4"),
            ("ssa-builder-5", "loop-unroller-6", "inline-pass-7", "stack-packer-8"),
            ("cfg-pruner-9", "alias-solver-10", "peephole-opt-11", "linker-stub-12"),
        ],
        "policies": ["CMP-Invariant-1", "CMP-Invariant-2", "CMP-Invariant-3"],
        "stages": [("Pass-P1", "Pass-P2"), ("IR-Fmt-5", "IR-Fmt-6"), ("CheckOnly-Mode", "Codegen-Emit")],
        "actions": ("register coloring", "escape analysis", "constant folding"),
        "failures": ("stack overflow", "ssa verifier panic", "spill exhaustion"),
    },
    # DEV SELECT WORLDS (W7..W8) — disjoint worlds + disjoint template family T_dev
    "W7_ClearingHouse": {
        "split": "dev_select",
        "template_family": "T_dev",
        "entities": [
            ("escrow-vault-1", "margin-engine-2", "wire-gateway-3", "netting-desk-4"),
            ("ledger-clerk-5", "custody-bridge-6", "fx-quoter-7", "limit-checker-8"),
            ("batch-settler-9", "collateral-hub-10", "fee-calculator-11", "audit-journal-12"),
        ],
        "policies": ["CLR-Control-1", "CLR-Control-2", "CLR-Control-3"],
        "stages": [("Window-W1", "Window-W2"), ("Cycle-N4", "Cycle-N5"), ("Paper-DryRun", "Wire-Finality")],
        "actions": ("position netting", "collateral haircutting", "wire settlement"),
        "failures": ("liquidity shortfall", "margin breach", "settlement reject"),
    },
    "W8_Greenhouse": {
        "split": "dev_select",
        "template_family": "T_dev",
        "entities": [
            ("misting-nozzle-1", "canopy-hygrometer-2", "nutrient-injector-3", "airflow-louver-4"),
            ("root-thermostat-5", "lamp-dimmer-6", "co2-diffuser-7", "drip-manifold-8"),
            ("shade-curtain-9", "drain-ecmeter-10", "soil-tensiometer-11", "vent-actuator-12"),
        ],
        "policies": ["GH-Policy-1", "GH-Policy-2", "GH-Policy-3"],
        "stages": [("Season-S1", "Season-S2"), ("CropPlan-K2", "CropPlan-K3"), ("Bench-Trial", "Canopy-Production")],
        "actions": ("vapor balancing", "fertigation dosing", "photoperiod ramping"),
        "failures": ("nozzle blockage", "salinity spike", "heater cutout"),
    },
    # INTERNAL TRANSFER TEST WORLDS (W9..W10) — completely unseen worlds + unseen template family T_test
    "W9_RailSignaling": {
        "split": "internal_transfer_test",
        "template_family": "T_test",
        "entities": [
            ("axle-counter-1", "interlock-relay-2", "wayside-balise-3", "cab-monitor-4"),
            ("point-machine-5", "track-circuit-6", "aspect-lamp-7", "depot-router-8"),
            ("grade-barrier-9", "speed-governor-10", "train-transponder-11", "block-coder-12"),
        ],
        "policies": ["RAIL-Mandate-1", "RAIL-Mandate-2", "RAIL-Mandate-3"],
        "stages": [("Block-B1", "Block-B2"), ("Timetable-T8", "Timetable-T9"), ("Yard-Testbed", "Mainline-Active")],
        "actions": ("route locking", "headway spacing", "aspect encoding"),
        "failures": ("track shunt fault", "point unlock alarm", "balise drop"),
    },
    "W10_SatGround": {
        "split": "internal_transfer_test",
        "template_family": "T_test",
        "entities": [
            ("dish-tracker-1", "ephemeris-planner-2", "downlink-demod-3", "beacon-decoder-4"),
            ("orbit-propagator-5", "star-camera-6", "thruster-valve-7", "solar-gimbal-8"),
            ("sband-exciter-9", "payload-mux-10", "ranging-correlator-11", "wheel-tach-12"),
        ],
        "policies": ["SAT-Directive-1", "SAT-Directive-2", "SAT-Directive-3"],
        "stages": [("PassWin-Q1", "PassWin-Q2"), ("FlightSW-F3", "FlightSW-F4"), ("FlatSat-Bench", "OnOrbit-Flight")],
        "actions": ("doppler tracking", "frame synchronization", "momentum dumping"),
        "failures": ("carrier lock loss", "pointing slew fault", "crc frame abort"),
    },
}


def make_item(
    item_id: str,
    group_id: str,
    world: str,
    split: str,
    template_family: str,
    family: str,
    requested_operation: str,
    query_text: str,
    doc_body: str,
    z_role: str,
    z_polarity: str,
    z_modality: str,
    z_scope: str,
    z_compatibility: str,
    z_sufficiency: str,
    cf_role: str = "single",
) -> dict:
    assert z_role in HEAD_LABELS["z_role"]
    assert z_polarity in HEAD_LABELS["z_polarity"]
    assert z_modality in HEAD_LABELS["z_modality"]
    assert z_scope in HEAD_LABELS["z_scope"]
    assert z_compatibility in HEAD_LABELS["z_compatibility"]
    assert z_sufficiency in HEAD_LABELS["z_sufficiency"]
    return {
        "item_id": item_id,
        "group_id": group_id,
        "world": world,
        "split": split,
        "template_family": template_family,
        "transformation_family": family,
        "cf_role": cf_role,
        "requested_operation": requested_operation,
        "query_text": query_text,
        "doc_body": doc_body,
        "labels": {
            "z_role": z_role,
            "z_polarity": z_polarity,
            "z_modality": z_modality,
            "z_scope": z_scope,
            "z_compatibility": z_compatibility,
            "z_sufficiency": z_sufficiency,
        },
    }


def generate_world_items(world_name: str, cfg: dict, rng: random.Random, counter: list[int]) -> list[dict]:
    items = []
    split = cfg["split"]
    tf = cfg["template_family"]
    ent_tuples = cfg["entities"]
    policies = cfg["policies"]
    stages = cfg["stages"]
    actions = cfg["actions"]
    failures = cfg["failures"]

    def next_id(prefix: str) -> str:
        counter[0] += 1
        return f"{prefix}_{counter[0]:05d}"

    # Phrasing banks strictly disjoint across T_train, T_dev, T_test!
    if tf == "T_train":
        f01_q = [
            "Given {a} triggers {b} during {act}, which record matches the forward execution chain?",
            "Assuming {a} feeds signals into {b} for {act}, identify the consistent handoff description.",
            "Premise: {a} supervises {b} throughout {act}. Locate the aligned control specification.",
        ]
        f01_act_ok = [
            "Operational note: {a} directly triggers {b} while performing {act}, sending sequenced packets downstream.",
            "Control manual: {a} feeds signals directly into {b} during {act} without inverting ownership.",
            "Wiring specification: {a} supervises {b} across the entire {act} interval.",
        ]
        f01_pas_ok = [
            "Operational note: {b} is directly triggered by {a} while performing {act}, receiving sequenced packets.",
            "Control manual: {b} is fed signals directly by {a} during {act} under normal flow.",
            "Wiring specification: {b} is supervised by {a} across the entire {act} interval.",
        ]
        f01_act_rev = [
            "Operational note: {b} directly triggers {a} while performing {act}, initiating upstream commands.",
            "Control manual: {b} feeds signals directly into {a} during {act} as the upstream driver.",
            "Wiring specification: {b} supervises {a} across the entire {act} interval.",
        ]
        f01_pas_rev = [
            "Operational note: {a} is directly triggered by {b} while performing {act}, receiving upstream commands.",
            "Control manual: {a} is fed signals directly by {b} during {act} as the downstream target.",
            "Wiring specification: {a} is supervised by {b} across the entire {act} interval.",
        ]
        f02_q = "Given {a} sits strictly inside {b} and executes before {c}, which topology entry preserves the edge order?"
        f02_ok = "Topology table: {a} is nested inside {b} and always runs before {c}, yielding traversal {a} -> {b} -> {c}."
        f02_rev = "Topology table: {a} encloses {b} and runs after {c}, reversing traversal to {c} -> {b} -> {a}."
        f03_q_pos = "Which revision of {a} passed all retention checks cleanly during {act}?"
        f03_q_neg = "Which revision of {a} failed retention checks with {fail} during {act}?"
        f03_d_pos = "Verification log: {a} passed every retention check cleanly during {act} with zero {fail} events."
        f03_d_neg = "Incident log: {a} failed retention checks during {act} after triggering an unrecoverable {fail}."
        f04_q_must = "Under {pol}, must {a} halt immediately on mismatch rather than emit an advisory warning?"
        f04_q_may = "Under {pol}, may {a} continue with an advisory warning rather than halting?"
        f04_d_must = "Compliance rule {pol}: {a} must halt immediately and refuse output whenever a mismatch occurs; warnings are forbidden."
        f04_d_may = "Compliance rule {pol}: {a} may continue running and emit a soft advisory warning instead of halting on mismatch."
        f04_d_not = "Compliance rule {pol}: {a} must not alter authoritative output during mismatch checks under any condition."
        f05_q_unt = "Which {pol} test cohort stayed completely unrun instead of being executed and disproven?"
        f05_q_ref = "Which {pol} test cohort completed testing and ended up negatively disproven?"
        f05_d_unt = "Custody entry for {pol}: cohort {a} stayed completely sealed and unrun with zero trial jobs launched."
        f05_d_ref = "Experiment entry for {pol}: cohort {a} was executed to completion and scored below baseline, refuting the design."
        f05_d_ok = "Experiment entry for {pol}: cohort {a} was executed and verified above baseline with all gates confirmed."
        f06_q = "Under active {s2} rules for {a}, what governs {act}?"
        f06_ok = "Active {s2} specification: {a} governs {act} using the updated threshold after superseding {s1}."
        f06_old = "Deprecated {s1} archive: prior to {s2}, {a} handled {act} using the retired legacy rule."
        f07_q = "Find {fail} crash traces recorded by {a} during {act}."
        f07_ok = "Crash dump from {a}: unrecoverable {fail} trace captured mid-{act}, aborting the worker frame."
        f07_wrong_op = "Routine startup audit for {a}: configuration summary confirmed healthy parameters with no {fail} during {act}."
        f07_wrong_ent = "Crash dump from {b}: unrecoverable {fail} trace captured mid-{act}, while {a} remained idle."
        f08_q = "Explain both the {act} handoff from {a} to {b} and its {pol} fallback rule."
        f08_full = "Complete guide: {a} transfers {act} frames to {b} under checksum guard, and {pol} enforces immediate fail-closed fallback on drop."
        f08_part = "Background summary: {a} participates in {act} scheduling alongside {b}, though fallback behavior is documented elsewhere."
        f08_unrel = "Inventory memo: spare bracket bolts for cabinet {c} were restocked by maintenance on Tuesday afternoon."
        f09_q_a = "What actions does {pol} strictly prohibit for {a}?"
        f09_q_b = "What actions does {pol} explicitly permit for {a}?"
        f09_d_prohib = "Policy {pol} strictly prohibits {a} from bypassing offline checks or writing unverified {act} state."
        f09_d_permit = "Policy {pol} explicitly permits {a} to execute offline diagnostics once {act} guards are active."
        f10_q = [
            "Which direction does control flow between {a} and {b} during {act}?",
            "Does {a} invoke {b} first, or does {b} invoke {a} first during {act}?",
        ]
        f10_d1 = "Architecture claim: {a} initiates {act} first and dispatches downstream requests to {b}."
        f10_d2 = "Architecture claim: {b} initiates {act} first and dispatches downstream requests to {a}."
        f10_unrel = "Facility log: ambient humidity near rack {c} stayed within nominal 45 percent bounds all shift."

    elif tf == "T_dev":
        f01_q = [
            "Under the stated rule that {a} drives {b} in {act}, pick the conforming sequence note.",
            "When {a} routes outputs to {b} for {act}, which passage states the same direction?",
            "Starting from {a} governing {b} during {act}, select the matching order statement.",
        ]
        f01_act_ok = [
            "Sequence memo: {a} drives {b} throughout {act}, passing validated entries onward.",
            "Routing brief: {a} routes outputs directly to {b} for {act} in forward order.",
            "Governance record: {a} governs {b} continuously while {act} runs.",
        ]
        f01_pas_ok = [
            "Sequence memo: {b} is driven by {a} throughout {act}, consuming validated entries.",
            "Routing brief: {b} is routed outputs directly by {a} for {act} in forward order.",
            "Governance record: {b} is governed by {a} continuously while {act} runs.",
        ]
        f01_act_rev = [
            "Sequence memo: {b} drives {a} throughout {act}, issuing upstream entries.",
            "Routing brief: {b} routes outputs directly to {a} for {act} as the source.",
            "Governance record: {b} governs {a} continuously while {act} runs.",
        ]
        f01_pas_rev = [
            "Sequence memo: {a} is driven by {b} throughout {act}, consuming upstream entries.",
            "Routing brief: {a} is routed outputs directly by {b} for {act} as the sink.",
            "Governance record: {a} is governed by {b} continuously while {act} runs.",
        ]
        f02_q = "Because {a} resides within {b} and precedes {c}, identify the consistent hierarchy note."
        f02_ok = "Hierarchy brief: {a} is contained within {b} and precedes {c} in the pipeline ({a} -> {b} -> {c})."
        f02_rev = "Hierarchy brief: {a} wraps around {b} and follows {c} in the pipeline ({c} -> {b} -> {a})."
        f03_q_pos = "Which {a} candidate kept 100 percent of baseline checks intact during {act}?"
        f03_q_neg = "Which {a} candidate broke baseline checks with {fail} during {act}?"
        f03_d_pos = "Release report: {a} kept 100 percent of baseline checks intact during {act} without any {fail}."
        f03_d_neg = "Regression report: {a} broke baseline checks during {act} due to a repeated {fail}."
        f04_q_must = "Does {pol} mandate that {a} abort closed on error instead of logging a warning?"
        f04_q_may = "Does {pol} allow {a} to proceed with a logged warning instead of aborting?"
        f04_d_must = "Mandate {pol}: {a} is required to abort closed upon any error; warning-only continuation is disallowed."
        f04_d_may = "Guideline {pol}: {a} is permitted to proceed with a logged warning rather than aborting on error."
        f04_d_not = "Restriction {pol}: {a} is forbidden from mutating live records whenever an error occurs."
        f05_q_unt = "Identify the {pol} split that stayed unopened rather than tested and disproven."
        f05_q_ref = "Identify the {pol} split that ran through evaluation and was disproven."
        f05_d_unt = "Governance ledger ({pol}): split {a} stayed completely unopened and unmeasured with no evaluation run."
        f05_d_ref = "Evaluation ledger ({pol}): split {a} ran through full testing and was disproven below threshold."
        f05_d_ok = "Evaluation ledger ({pol}): split {a} ran through full testing and was confirmed above threshold."
        f06_q = "What active {s2} procedure controls {a} during {act}?"
        f06_ok = "Current {s2} handbook: {a} executes {act} with the revised cutoff that replaced {s1}."
        f06_old = "Obsolete {s1} handbook: before {s2} took effect, {a} ran {act} under the superseded cutoff."
        f07_q = "Locate {fail} fault diagnostics emitted by {a} during {act}."
        f07_ok = "Fault diagnostic ({a}): severe {fail} interrupted {act} and dumped the active error stack."
        f07_wrong_op = "Inspection certificate ({a}): periodic review verified clean {act} configuration with zero {fail}."
        f07_wrong_ent = "Fault diagnostic ({b}): severe {fail} interrupted {act}, whereas {a} was offline."
        f08_q = "Describe both how {a} hands {act} work to {b} and the {pol} safety stop."
        f08_full = "Full protocol: {a} hands verified {act} jobs to {b}, and {pol} triggers an immediate safety stop on timeout."
        f08_part = "Overview note: {a} and {b} both appear in the {act} schedule, without specifying stop rules."
        f08_unrel = "Supply ticket: replacement printer ribbons for office desk {c} arrived via courier."
        f09_q_a = "Which operations are banned by {pol} for {a}?"
        f09_q_b = "Which operations are authorized by {pol} for {a}?"
        f09_d_prohib = "Under {pol}, {a} is banned from skipping audit signatures or mutating unverified {act} tables."
        f09_d_permit = "Under {pol}, {a} is authorized to run read-only checks once {act} signatures validate."
        f10_q = [
            "Between {a} and {b}, which subsystem acts upstream during {act}?",
            "Does {a} precede {b} or does {b} precede {a} in {act}?",
        ]
        f10_d1 = "System note: {a} acts upstream in {act} and forwards processed items to {b}."
        f10_d2 = "System note: {b} acts upstream in {act} and forwards processed items to {a}."
        f10_unrel = "Building notice: hallway lighting near storage bay {c} was replaced during weekend maintenance."

    else:  # T_test (COMPLETELY UNSEEN TEMPLATES!)
        f01_q = [
            "Taking as fixed that {a} dispatches {b} in {act}, find the faithful dependency record.",
            "Given the constraint that {a} activates {b} for {act}, which document aligns with it?",
            "Presuming {a} commands {b} across {act}, retrieve the congruent control statement.",
        ]
        f01_act_ok = [
            "Field manual: {a} dispatches {b} during {act}, forwarding checked frames downstream.",
            "Subsystem spec: {a} activates {b} for {act} along the primary forward path.",
            "Operations card: {a} commands {b} throughout {act} without reversing hierarchy.",
        ]
        f01_pas_ok = [
            "Field manual: {b} is dispatched by {a} during {act}, accepting checked frames.",
            "Subsystem spec: {b} is activated by {a} for {act} along the primary forward path.",
            "Operations card: {b} is commanded by {a} throughout {act} under normal hierarchy.",
        ]
        f01_act_rev = [
            "Field manual: {b} dispatches {a} during {act}, originating upstream commands.",
            "Subsystem spec: {b} activates {a} for {act} as the initiating controller.",
            "Operations card: {b} commands {a} throughout {act} as the parent unit.",
        ]
        f01_pas_rev = [
            "Field manual: {a} is dispatched by {b} during {act}, accepting upstream commands.",
            "Subsystem spec: {a} is activated by {b} for {act} as the subordinate unit.",
            "Operations card: {a} is commanded by {b} throughout {act} as the child unit.",
        ]
        f02_q = "Knowing {a} is enclosed by {b} and operates prior to {c}, which record preserves that order?"
        f02_ok = "Ordering record: {a} lies enclosed inside {b} and runs prior to {c} (sequence {a} -> {b} -> {c})."
        f02_rev = "Ordering record: {a} surrounds {b} and runs subsequent to {c} (sequence {c} -> {b} -> {a})."
        f03_q_pos = "Which {a} build sustained full historical accuracy in {act}?"
        f03_q_neg = "Which {a} build suffered a regression from {fail} in {act}?"
        f03_d_pos = "Qualification note: {a} sustained full historical accuracy in {act} with zero {fail} incidents."
        f03_d_neg = "Failure note: {a} suffered a regression in {act} caused by a critical {fail}."
        f04_q_must = "Under {pol}, is {a} obligated to fail closed on checksum divergence rather than warn?"
        f04_q_may = "Under {pol}, is {a} optionally allowed to warn instead of failing closed?"
        f04_d_must = "Rule {pol}: {a} is strictly obligated to fail closed whenever checksums diverge; soft warnings are prohibited."
        f04_d_may = "Rule {pol}: {a} is optionally allowed to emit a soft warning and keep operating on checksum divergence."
        f04_d_not = "Rule {pol}: {a} is strictly forbidden from overriding verified records during checksum divergence."
        f05_q_unt = "Identify the {pol} suite that stayed completely unexecuted instead of failing trials."
        f05_q_ref = "Identify the {pol} suite that completed trial execution and was rejected negatively."
        f05_d_unt = "Partition audit ({pol}): benchmark {a} remained sealed and unexercised with zero trial executions."
        f05_d_ref = "Trial audit ({pol}): benchmark {a} completed execution and was rejected after falling short of target."
        f05_d_ok = "Trial audit ({pol}): benchmark {a} completed execution and was accepted after exceeding target."
        f06_q = "In the active {s2} schedule for {a}, how is {act} regulated?"
        f06_ok = "Active {s2} directive: {a} regulates {act} using the current window that superseded {s1}."
        f06_old = "Retired {s1} directive: prior to {s2}, {a} regulated {act} using the legacy window."
        f07_q = "Retrieve {fail} incident logs produced by {a} during {act}."
        f07_ok = "Incident trace ({a}): fatal {fail} halted {act} and recorded the crash register dump."
        f07_wrong_op = "Maintenance checklist ({a}): routine pre-shift verification passed for {act} with no {fail}."
        f07_wrong_ent = "Incident trace ({b}): fatal {fail} halted {act}, while {a} stayed uninvolved."
        f08_q = "Outline both the {act} transfer from {a} to {b} and the {pol} abort condition."
        f08_full = "Technical brief: {a} transfers signed {act} payloads to {b}, and {pol} enforces hard abort upon parity loss."
        f08_part = "Summary sheet: {a} coordinates with {b} on {act}, though abort thresholds are omitted here."
        f08_unrel = "Logistics log: coffee filters for breakroom {c} were inventoried by night staff."
        f09_q_a = "What behaviors does {pol} disallow for {a}?"
        f09_q_b = "What behaviors does {pol} approve for {a}?"
        f09_d_prohib = "Directive {pol} disallows {a} from bypassing verification locks or altering unsigned {act} buffers."
        f09_d_permit = "Directive {pol} approves {a} to inspect diagnostic counters once {act} locks are verified."
        f10_q = [
            "Which way does the dependency link point between {a} and {b} in {act}?",
            "Does {a} gate {b} first, or does {b} gate {a} first during {act}?",
        ]
        f10_d1 = "Design claim: {a} gates {b} first during {act} before releasing downstream tokens."
        f10_d2 = "Design claim: {b} gates {a} first during {act} before releasing downstream tokens."
        f10_unrel = "Site memo: exterior paint touch-ups near gatehouse {c} finished ahead of schedule."

    for e_idx, (a, b, c, d_ent) in enumerate(ent_tuples):
        pol = policies[e_idx % len(policies)]
        s1, s2 = stages[e_idx % len(stages)]
        act = actions[e_idx % len(actions)]
        fail = failures[e_idx % len(failures)]

        # -----------------------------------------------------------------
        # F01: Active/Passive Equivalence + Role Reversal (3 template variants x 4 docs = 12 items per entity tuple)
        # -----------------------------------------------------------------
        for tv in range(3):
            gid = f"{world_name}_F01_{e_idx}_{tv}"
            q = f01_q[tv].format(a=a, b=b, act=act)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_act_ok[tv].format(a=a, b=b, act=act), "match", "na", "na", "na", "compatible", "sufficient", "active_pos"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_pas_ok[tv].format(a=a, b=b, act=act), "match", "na", "na", "na", "compatible", "sufficient", "passive_pos"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_act_rev[tv].format(a=a, b=b, act=act), "reversed", "na", "na", "na", "incompatible", "insufficient", "active_rev"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_pas_rev[tv].format(a=a, b=b, act=act), "reversed", "na", "na", "na", "incompatible", "insufficient", "passive_rev"))

        # -----------------------------------------------------------------
        # F02: Subject/Object Exchange (both forward & swapped entity pairs -> 4 items per tuple)
        # -----------------------------------------------------------------
        for ea, eb, ec in ((a, b, c), (c, d_ent, a)):
            gid = f"{world_name}_F02_{e_idx}_{ea}"
            q = f02_q.format(a=ea, b=eb, c=ec)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F02_SubjectObjectExchange", "relation_direction", q, f02_ok.format(a=ea, b=eb, c=ec), "match", "na", "na", "na", "compatible", "sufficient", "forward"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F02_SubjectObjectExchange", "relation_direction", q, f02_rev.format(a=ea, b=eb, c=ec), "reversed", "na", "na", "na", "incompatible", "insufficient", "reversed"))

        # -----------------------------------------------------------------
        # F03: Affirmation vs Negation (both positive & failure operations -> 8 items per tuple)
        # -----------------------------------------------------------------
        for ent in (a, b):
            gid = f"{world_name}_F03_{e_idx}_{ent}"
            qp = f03_q_pos.format(a=ent, act=act)
            qn = f03_q_neg.format(a=ent, fail=fail, act=act)
            dp = f03_d_pos.format(a=ent, act=act, fail=fail)
            dn = f03_d_neg.format(a=ent, act=act, fail=fail)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F03_AffirmationNegation", "success_identification", qp, dp, "unresolved_or_na", "affirmed", "na", "na", "compatible", "sufficient", "pos_q_pos_d"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F03_AffirmationNegation", "success_identification", qp, dn, "unresolved_or_na", "negated_or_contradicted", "na", "na", "incompatible", "insufficient", "pos_q_neg_d"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F03_AffirmationNegation", "failure_identification", qn, dn, "unresolved_or_na", "negated_or_contradicted", "na", "na", "compatible", "sufficient", "neg_q_neg_d"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F03_AffirmationNegation", "failure_identification", qn, dp, "unresolved_or_na", "affirmed", "na", "na", "incompatible", "insufficient", "neg_q_pos_d"))

        # -----------------------------------------------------------------
        # F04: Modality Must / May / Must-Not (6 items per tuple)
        # -----------------------------------------------------------------
        gid = f"{world_name}_F04_{e_idx}"
        qm = f04_q_must.format(pol=pol, a=a)
        qy = f04_q_may.format(pol=pol, a=a)
        dm = f04_d_must.format(pol=pol, a=a)
        dy = f04_d_may.format(pol=pol, a=a)
        dn_m = f04_d_not.format(pol=pol, a=a)
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qm, dm, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "must_match"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qm, dy, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "must_vs_may"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dy, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "may_match"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dm, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "may_vs_must"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "safety_invariant", qm, dn_m, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "partial", "must_not_partial"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dn_m, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "may_vs_mustnot"))

        # -----------------------------------------------------------------
        # F05: Epistemic Status Tested / Untested / Failed (6 items per tuple)
        # -----------------------------------------------------------------
        gid = f"{world_name}_F05_{e_idx}"
        qu = f05_q_unt.format(pol=pol)
        qr = f05_q_ref.format(pol=pol)
        du = f05_d_unt.format(pol=pol, a=a)
        dr = f05_d_ref.format(pol=pol, a=b)
        dok = f05_d_ok.format(pol=pol, a=c)
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, du, "unresolved_or_na", "na", "match", "na", "compatible", "sufficient", "unt_match"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, dr, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "unt_vs_ref"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, dok, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "unt_vs_ok"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, dr, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "sufficient", "ref_match"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, du, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "ref_vs_unt"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, dok, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "ref_vs_ok"))

        # -----------------------------------------------------------------
        # F06: Temporal / Lifecycle Scope (6 items per tuple)
        # -----------------------------------------------------------------
        for st_pair in stages:
            st1, st2 = st_pair
            gid = f"{world_name}_F06_{e_idx}_{st1}"
            q = f06_q.format(s2=st2, a=a, act=act)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F06_TemporalLifecycleScope", "spec_lookup", q, f06_ok.format(s1=st1, s2=st2, a=a, act=act), "unresolved_or_na", "affirmed", "na", "match", "compatible", "sufficient", "active_scope"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F06_TemporalLifecycleScope", "spec_lookup", q, f06_old.format(s1=st1, s2=st2, a=a, act=act), "unresolved_or_na", "na", "na", "mismatch", "incompatible", "insufficient", "stale_scope"))

        # -----------------------------------------------------------------
        # F07: Correct Subject / Wrong Operation + Adjacent Entity (6 items per tuple)
        # -----------------------------------------------------------------
        for ent_t, ent_o in ((a, b), (c, d_ent)):
            gid = f"{world_name}_F07_{e_idx}_{ent_t}"
            q = f07_q.format(fail=fail, a=ent_t, act=act)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_ok.format(a=ent_t, fail=fail, act=act), "unresolved_or_na", "negated_or_contradicted", "na", "match", "compatible", "sufficient", "right_subj_right_op"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_wrong_op.format(a=ent_t, fail=fail, act=act), "unresolved_or_na", "affirmed", "na", "mismatch", "incompatible", "insufficient", "right_subj_wrong_op"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_wrong_ent.format(a=ent_t, b=ent_o, fail=fail, act=act), "unresolved_or_na", "negated_or_contradicted", "na", "mismatch", "incompatible", "insufficient", "wrong_subj_right_op"))

        # -----------------------------------------------------------------
        # F08: Partial vs Complete Sufficiency + Neutral Unrelated (6 items per tuple)
        # -----------------------------------------------------------------
        for act_i in range(2):
            act_v = actions[(e_idx + act_i) % len(actions)]
            gid = f"{world_name}_F08_{e_idx}_{act_i}"
            q = f08_q.format(act=act_v, a=a, b=b, pol=pol)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_full.format(a=a, b=b, act=act_v, pol=pol), "unresolved_or_na", "affirmed", "na", "match", "compatible", "sufficient", "complete"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_part.format(a=a, b=b, act=act_v), "unresolved_or_na", "na", "na", "match", "compatible", "partial", "partial"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_unrel.format(c=d_ent), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated"))

        # -----------------------------------------------------------------
        # F09: Identical Evidence / Different Requested Operation (4 items per tuple)
        # -----------------------------------------------------------------
        gid = f"{world_name}_F09_{e_idx}"
        qa = f09_q_a.format(pol=pol, a=a)
        qb = f09_q_b.format(pol=pol, a=a)
        d_pr = f09_d_prohib.format(pol=pol, a=a, act=act)
        d_pe = f09_d_permit.format(pol=pol, a=a, act=act)
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "policy_prohibition", qa, d_pr, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "sufficient", "same_doc_prohib_opA"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "contract_requirement", qb, d_pr, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "same_doc_prohib_opB"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "contract_requirement", qb, d_pe, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "same_doc_permit_opB"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "policy_prohibition", qa, d_pe, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "same_doc_permit_opA"))

        # -----------------------------------------------------------------
        # F10: Underdetermined Open-Direction Factual Assertions -> Mandatory Unresolved (6 items per tuple)
        # -----------------------------------------------------------------
        for q_idx, q_tmpl in enumerate(f10_q):
            gid = f"{world_name}_F10_{e_idx}_{q_idx}"
            q = q_tmpl.format(a=a, b=b, act=act)
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_d1.format(a=a, b=b, act=act), "unresolved_or_na", "na", "na", "na", "unresolved", "unresolved", "open_dir_claim_ab"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_d2.format(a=a, b=b, act=act), "unresolved_or_na", "na", "na", "na", "unresolved", "unresolved", "open_dir_claim_ba"))
            items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_unrel.format(c=d_ent), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "open_dir_unrelated"))

    # Add extra neutral unrelated pairs drawn from cross-entity non-matching queries within the same world
    # so neutral_unrelated is well-calibrated across all requested_operations (~15-20% of split)
    for e_idx, (a, b, c, d_ent) in enumerate(ent_tuples):
        other = ent_tuples[(e_idx + 1) % len(ent_tuples)]
        pol = policies[e_idx % len(policies)]
        act = actions[e_idx % len(actions)]
        fail = failures[e_idx % len(failures)]
        gid = f"{world_name}_F08X_{e_idx}"
        q1 = f03_q_pos.format(a=a, act=act)
        q2 = f07_q.format(fail=fail, a=a, act=act)
        d_un1 = f08_unrel.format(c=other[3])
        d_un2 = f10_unrel.format(c=other[2])
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "success_identification", q1, d_un1, "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated_extra"))
        items.append(make_item(next_id("D3"), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "incident_diagnosis", q2, d_un2, "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated_extra"))

    rng.shuffle(items)
    return items


def norm_toks(s: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", s.lower())


def ngrams(toks: list[str], n: int = 5) -> set[tuple[str, ...]]:
    return {tuple(toks[i : i + n]) for i in range(len(toks) - n + 1)} if len(toks) >= n else set()


def run_leakage_audit(all_items: list[dict]) -> dict:
    neon_queries = json.loads((INST_DIR / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]
    neon_docs = json.loads((INST_DIR / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]

    neon_q_norm = {" ".join(norm_toks(q["query_text"])) for q in neon_queries}
    neon_d_norm = {" ".join(norm_toks(d["text"])) for d in neon_docs}
    neon_q_sets = [set(norm_toks(q["query_text"])) for q in neon_queries]
    neon_d_sets = [set(norm_toks(d["text"])) for d in neon_docs]
    neon_q_5g = set().union(*(ngrams(norm_toks(q["query_text"]), 5) for q in neon_queries))
    neon_d_5g = set().union(*(ngrams(norm_toks(d["text"]), 5) for d in neon_docs))

    forbidden_terms = {
        "neon", "phoenix", "frizz", "bonsai", "witness", "ultrabert", "lfm3",
        "revc", "revb", "qps", "a123", "ff_ub", "sg_10", "k_lock", "beir",
        "fastqueryguardplan", "lexicalrecallindex", "phoenixqpsrevcadapter",
        "shadowoutofband", "checkpoint_seal", "shard_worker", "node_alpha", "node_beta",
    }

    exact_q_hits = 0
    exact_d_hits = 0
    ngram5_q_hits = 0
    ngram5_d_hits = 0
    forbidden_term_hits = []
    max_q_jaccard = 0.0
    max_d_jaccard = 0.0

    for it in all_items:
        qt = norm_toks(it["query_text"])
        dt = norm_toks(it["doc_body"])
        qn = " ".join(qt)
        dn = " ".join(dt)
        if qn in neon_q_norm:
            exact_q_hits += 1
        if dn in neon_d_norm:
            exact_d_hits += 1
        if ngrams(qt, 5) & neon_q_5g:
            ngram5_q_hits += 1
        if ngrams(dt, 5) & neon_d_5g:
            ngram5_d_hits += 1

        qset, dset = set(qt), set(dt)
        for bad in forbidden_terms:
            if bad in qset or bad in dset:
                forbidden_term_hits.append((it["item_id"], bad))

        for nqs in neon_q_sets:
            u = len(qset | nqs)
            if u:
                j = len(qset & nqs) / u
                if j > max_q_jaccard:
                    max_q_jaccard = j
        for nds in neon_d_sets:
            u = len(dset | nds)
            if u:
                j = len(dset & nds) / u
                if j > max_d_jaccard:
                    max_d_jaccard = j

    # Also verify strict world / template / entity disjointness across train, dev_select, internal_transfer_test
    worlds_by_split = {s: set() for s in ("train", "dev_select", "internal_transfer_test")}
    templates_by_split = {s: set() for s in ("train", "dev_select", "internal_transfer_test")}
    for it in all_items:
        worlds_by_split[it["split"]].add(it["world"])
        templates_by_split[it["split"]].add(it["template_family"])

    split_disjoint_ok = (
        not (worlds_by_split["train"] & worlds_by_split["dev_select"])
        and not (worlds_by_split["train"] & worlds_by_split["internal_transfer_test"])
        and not (worlds_by_split["dev_select"] & worlds_by_split["internal_transfer_test"])
        and not (templates_by_split["train"] & templates_by_split["dev_select"])
        and not (templates_by_split["train"] & templates_by_split["internal_transfer_test"])
        and not (templates_by_split["dev_select"] & templates_by_split["internal_transfer_test"])
    )

    passed = (
        exact_q_hits == 0
        and exact_d_hits == 0
        and ngram5_q_hits == 0
        and ngram5_d_hits == 0
        and len(forbidden_term_hits) == 0
        and max_q_jaccard < 0.35
        and max_d_jaccard < 0.35
        and split_disjoint_ok
    )
    return {
        "schema": "neon.standalone.s02d3_teaching_leakage_audit.v1",
        "neon_queries_checked": len(neon_queries),
        "neon_docs_checked": len(neon_docs),
        "teaching_items_checked": len(all_items),
        "exact_query_duplicates": exact_q_hits,
        "exact_doc_duplicates": exact_d_hits,
        "shared_5gram_query_hits": ngram5_q_hits,
        "shared_5gram_doc_hits": ngram5_d_hits,
        "forbidden_neon_entity_hits": len(forbidden_term_hits),
        "max_token_jaccard_vs_neon_queries": round(max_q_jaccard, 4),
        "max_token_jaccard_vs_neon_docs": round(max_d_jaccard, 4),
        "worlds_by_split": {k: sorted(v) for k, v in worlds_by_split.items()},
        "templates_by_split": {k: sorted(v) for k, v in templates_by_split.items()},
        "strict_world_and_template_disjointness": split_disjoint_ok,
        "leakage_audit_passed": passed,
    }


def main() -> int:
    D3_DATA_DIR.mkdir(parents=True, exist_ok=True)
    rng = random.Random(SEED)
    counter = [0]
    all_items: list[dict] = []
    for wname, wcfg in WORLDS.items():
        all_items.extend(generate_world_items(wname, wcfg, rng, counter))

    by_split = {s: [it for it in all_items if it["split"] == s] for s in ("train", "dev_select", "internal_transfer_test")}
    for s, rows in by_split.items():
        p = D3_DATA_DIR / f"s02d3_teaching_{s}.json"
        p.write_text(json.dumps({"schema": "neon.standalone.s02d3_teaching_split.v1", "split": s, "head_labels": HEAD_LABELS, "count": len(rows), "items": rows}, indent=2) + "\n", encoding="utf-8")

    audit = run_leakage_audit(all_items)
    audit["split_counts"] = {s: len(rows) for s, rows in by_split.items()}
    audit["family_counts_by_split"] = {s: dict(sorted(Counter(it["transformation_family"] for it in rows).items())) for s, rows in by_split.items()}
    audit["compatibility_label_counts_by_split"] = {s: dict(sorted(Counter(it["labels"]["z_compatibility"] for it in rows).items())) for s, rows in by_split.items()}
    audit["sufficiency_label_counts_by_split"] = {s: dict(sorted(Counter(it["labels"]["z_sufficiency"] for it in rows).items())) for s, rows in by_split.items()}

    (RES_DIR / "s02d3_teaching_leakage_audit.json").write_text(json.dumps(audit, indent=2) + "\n", encoding="utf-8")
    assert audit["leakage_audit_passed"], f"LEAKAGE AUDIT FAILED: {audit}"

    print("=== NEON-S02-D3 ISOLATED TEACHING CORPUS & LEAKAGE AUDIT ===")
    print(f"  Total items : {len(all_items)} | splits={audit['split_counts']}")
    print(f"  Exact dupes : q={audit['exact_query_duplicates']} d={audit['exact_doc_duplicates']} | 5-gram hits: q={audit['shared_5gram_query_hits']} d={audit['shared_5gram_doc_hits']}")
    print(f"  Forbidden   : {audit['forbidden_neon_entity_hits']} | maxJaccard: q={audit['max_token_jaccard_vs_neon_queries']} d={audit['max_token_jaccard_vs_neon_docs']}")
    print(f"  Disjoint OK : {audit['strict_world_and_template_disjointness']} | AUDIT PASSED: {audit['leakage_audit_passed']}")
    for s in ("train", "dev_select", "internal_transfer_test"):
        print(f"  [{s:22}] compat={audit['compatibility_label_counts_by_split'][s]} | suff={audit['sufficiency_label_counts_by_split'][s]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
