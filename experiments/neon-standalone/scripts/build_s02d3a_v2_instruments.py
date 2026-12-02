#!/usr/bin/env python3
"""NEON-S02-D3a-v2 Step 1: Parent Binding Receipt, LFM3 Layer Config Verification,
Fresh Unseen W11-W12 / T_test_v2 Instrument, Separate W1-W6 Modality Add-on,
Independent 384->1024 Length-Shift Non-Neon Suite, and Complete Leakage Audit.

Strictly preserves all v1 artifacts byte-identical. Zero Neon training or tuning.
"""
from __future__ import annotations

import hashlib
import json
import random
import re
import subprocess
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust")
SD = ROOT / "experiments" / "neon-standalone"
INST_DIR = SD / "instrument"
RES_DIR = SD / "results"
D3_DATA_DIR = SD / "d3_teaching_data"
LFM3_MODEL_DIR = ROOT / "experiments" / "ff-lfm3-00" / "model"
UB_WEIGHTS = Path(r"C:\phoenix-target-overgraph\ff-ub-01-20261014-v01\model\model.safetensors")
LFM3_WEIGHTS = LFM3_MODEL_DIR / "model.safetensors"

EXPECTED_D3_CLOSEOUT_SHA = "26f4cfe79c492103d0458352180431371cdfe25e408f35ccbc6d0fbda6fdbed4"
EXPECTED_LFM3_SHA = "61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59"
EXPECTED_UB_SHA = "cade6bc9f5a0e7430a323fa2a0065a7d851b1751fa55b3df5a56212b6e084f44"

SEED_V2 = 2026112409

HEAD_LABELS = {
    "z_role": ["match", "reversed", "unresolved_or_na"],
    "z_polarity": ["affirmed", "negated_or_contradicted", "na"],
    "z_modality": ["match", "mismatch", "na"],
    "z_scope": ["match", "mismatch", "na"],
    "z_compatibility": ["compatible", "incompatible", "neutral_unrelated", "unresolved"],
    "z_sufficiency": ["sufficient", "partial", "insufficient", "unresolved"],
}

# Brand-new unseen worlds W11 & W12 (disjoint from W1..W10 and from Neon!)
V2_WORLDS = {
    "W11_WaterTreatment": {
        "split": "internal_transfer_test_v2",
        "template_family": "T_test_v2",
        "entities": [
            ("ozone-contactor-1", "clarifier-weir-2", "floc-mixer-3", "turbidity-meter-4"),
            ("backwash-blower-5", "chlorine-doser-6", "sludge-press-7", "intake-screen-8"),
            ("membrane-skid-9", "ph-trimmer-10", "uv-reactor-11", "effluent-sump-12"),
        ],
        "policies": ["H2O-Code-1", "H2O-Code-2", "H2O-Code-3"],
        "stages": [("Basin-Z1", "Basin-Z2"), ("PlantRev-R4", "PlantRev-R5"), ("JarTest-Sim", "Plant-Potable")],
        "actions": ("coagulant dosing", "membrane scrubbing", "residual balancing"),
        "failures": ("fouling alarm", "turbidity spike", "pump cavitation"),
    },
    "W12_SubseaTelecom": {
        "split": "internal_transfer_test_v2",
        "template_family": "T_test_v2",
        "entities": [
            ("repeater-amp-1", "branching-unit-2", "cable-splice-3", "power-feed-4"),
            ("optical-mux-5", "raman-pump-6", "line-monitor-7", "shore-terminal-8"),
            ("gain-equalizer-9", "wet-plant-10", "dispersion-comp-11", "fault-locator-12"),
        ],
        "policies": ["SUB-Charter-1", "SUB-Charter-2", "SUB-Charter-3"],
        "stages": [("Span-L1", "Span-L2"), ("Trunk-G6", "Trunk-G7"), ("WetLab-Loop", "Ocean-Trunk")],
        "actions": ("wavelength grooming", "shunt powering", "jitter compensation"),
        "failures": ("fiber attenuation", "shunt ground fault", "laser unlock"),
    },
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def verify_manifest(path: Path) -> list[str]:
    m = json.loads(path.read_text(encoding="utf-8"))
    bad = []
    arts = m.get("artifacts", {})
    seq = arts.values() if isinstance(arts, dict) else arts
    for v in seq:
        if isinstance(v, dict) and "path" in v and "sha256" in v:
            fp = Path(v["path"])
            if not fp.exists():
                bad.append(f"MISSING:{fp}")
            elif sha256_file(fp) != v["sha256"]:
                bad.append(f"SHA_MISMATCH:{fp}")
    return bad


def make_item(
    item_id: str,
    group_id: str,
    world: str,
    split: str,
    tf: str,
    family: str,
    req_op: str,
    q: str,
    d: str,
    z_role: str,
    z_pol: str,
    z_mod: str,
    z_scope: str,
    z_compat: str,
    z_suff: str,
    cf_role: str = "single",
) -> dict:
    assert z_role in HEAD_LABELS["z_role"]
    assert z_pol in HEAD_LABELS["z_polarity"]
    assert z_mod in HEAD_LABELS["z_modality"]
    assert z_scope in HEAD_LABELS["z_scope"]
    assert z_compat in HEAD_LABELS["z_compatibility"]
    assert z_suff in HEAD_LABELS["z_sufficiency"]
    return {
        "item_id": item_id,
        "group_id": group_id,
        "world": world,
        "split": split,
        "template_family": tf,
        "transformation_family": family,
        "cf_role": cf_role,
        "requested_operation": req_op,
        "query_text": q,
        "doc_body": d,
        "labels": {
            "z_role": z_role,
            "z_polarity": z_pol,
            "z_modality": z_mod,
            "z_scope": z_scope,
            "z_compatibility": z_compat,
            "z_sufficiency": z_suff,
        },
    }


def generate_v2_test_world(world_name: str, cfg: dict, rng: random.Random, counter: list[int]) -> list[dict]:
    items = []
    split = cfg["split"]
    tf = cfg["template_family"]
    ent_tuples = cfg["entities"]
    policies = cfg["policies"]
    stages = cfg["stages"]
    actions = cfg["actions"]
    failures = cfg["failures"]

    def nid() -> str:
        counter[0] += 1
        return f"D3V2_{counter[0]:05d}"

    # Brand-new phrasing family T_test_v2 (strictly disjoint from T_train, T_dev, T_test!)
    f01_q = [
        "Supposing {a} supplies {b} during {act}, pick the matching flow excerpt.",
        "Given the premise {a} steers {b} through {act}, select the aligned record.",
        "Under the assumption {a} initiates {b} in {act}, identify the consistent handoff note.",
    ]
    f01_act_ok = [
        "Engineering sheet: {a} supplies {b} during {act}, delivering conditioned output downstream.",
        "Dispatch note: {a} steers {b} through {act} along the verified forward sequence.",
        "Control log: {a} initiates {b} in {act} without reversing component ownership.",
    ]
    f01_pas_ok = [
        "Engineering sheet: {b} is supplied by {a} during {act}, accepting conditioned output downstream.",
        "Dispatch note: {b} is steered by {a} through {act} along the verified forward sequence.",
        "Control log: {b} is initiated by {a} in {act} without reversing component ownership.",
    ]
    f01_act_rev = [
        "Engineering sheet: {b} supplies {a} during {act}, delivering upstream output back to the source.",
        "Dispatch note: {b} steers {a} through {act} as the upstream controlling element.",
        "Control log: {b} initiates {a} in {act} as the originating parent stage.",
    ]
    f01_pas_rev = [
        "Engineering sheet: {a} is supplied by {b} during {act}, receiving upstream output as the sink.",
        "Dispatch note: {a} is steered by {b} through {act} as the subordinate element.",
        "Control log: {a} is initiated by {b} in {act} as the downstream child stage.",
    ]
    f02_q = "Knowing {a} sits inside {b} and executes earlier than {c}, choose the order-preserving schematic."
    f02_ok = "Schematic entry: {a} is housed inside {b} and runs earlier than {c}, tracing path {a} -> {b} -> {c}."
    f02_rev = "Schematic entry: {a} contains {b} and runs later than {c}, inverting path to {c} -> {b} -> {a}."
    f03_q_pos = "Which {a} unit preserved full compliance checks cleanly in {act}?"
    f03_q_neg = "Which {a} unit experienced a {fail} breakdown in {act}?"
    f03_d_pos = "Acceptance sheet: {a} preserved full compliance checks cleanly in {act} with zero {fail} alarms."
    f03_d_neg = "Breakdown sheet: {a} failed compliance checks in {act} following an unrecoverable {fail}."
    f04_q_must = "Does {pol} require {a} to shut down closed on parity error instead of issuing a warning?"
    f04_q_may = "Does {pol} permit {a} to keep running with an advisory warning instead of shutting down?"
    f04_d_must = "Standard {pol}: {a} must shut down closed upon any parity error; advisory warnings are disallowed."
    f04_d_may = "Standard {pol}: {a} may keep running and log an advisory warning rather than shutting down on parity error."
    f04_d_not = "Standard {pol}: {a} must not alter committed telemetry buffers during parity checks under any circumstance."
    f05_q_unt = "Locate the {pol} lot that stayed completely unrun rather than tested and disqualified."
    f05_q_ref = "Locate the {pol} lot that finished trial runs and was disqualified negatively."
    f05_d_unt = "Archive ticket ({pol}): lot {a} stayed completely sealed and unrun with zero trials scheduled."
    f05_d_ref = "Trial ticket ({pol}): lot {a} finished trial runs and was disqualified after missing threshold."
    f05_d_ok = "Trial ticket ({pol}): lot {a} finished trial runs and was certified above threshold."
    f06_q = "Under current {s2} guidelines for {a}, how is {act} governed?"
    f06_ok = "Current {s2} manual: {a} governs {act} with the revised schedule that superseded {s1}."
    f06_old = "Archived {s1} manual: before {s2} launched, {a} governed {act} under the obsolete schedule."
    f07_q = "Pull {fail} crash traces logged by {a} during {act}."
    f07_ok = "Crash trace ({a}): fatal {fail} aborted {act} and dumped the fault register buffer."
    f07_wrong_op = "Periodic inspection ({a}): routine calibration audit passed for {act} with zero {fail}."
    f07_wrong_ent = "Crash trace ({b}): fatal {fail} aborted {act}, whereas {a} remained standby."
    f08_q = "Detail both how {a} passes {act} data to {b} and the {pol} cutoff trigger."
    f08_full = "Complete spec: {a} passes verified {act} frames to {b}, and {pol} enforces an immediate cutoff trigger on drop."
    f08_part = "Overview memo: {a} interfaces with {b} during {act}, while cutoff trigger details are kept elsewhere."
    f08_unrel = "Storeroom memo: extra rubber gaskets for locker {c} were counted during evening inventory."
    f09_q_a = "Which actions does {pol} strictly forbid for {a}?"
    f09_q_b = "Which actions does {pol} explicitly authorize for {a}?"
    f09_d_prohib = "Charter {pol} strictly forbids {a} from bypassing interlock checks or writing unsigned {act} state."
    f09_d_permit = "Charter {pol} explicitly authorizes {a} to run offline diagnostics once {act} checks pass."
    f10_q = [
        "Which direction does handoff run between {a} and {b} during {act}?",
        "Does {a} drive {b} first, or does {b} drive {a} first in {act}?",
    ]
    f10_d1 = "Subsystem claim: {a} drives {b} first in {act} and passes processed frames downstream."
    f10_d2 = "Subsystem claim: {b} drives {a} first in {act} and passes processed frames downstream."
    f10_unrel = "Yard log: exterior fence latches near shed {c} were greased on Monday morning."

    for e_idx, (a, b, c, d_ent) in enumerate(ent_tuples):
        pol = policies[e_idx % len(policies)]
        s1, s2 = stages[e_idx % len(stages)]
        act = actions[e_idx % len(actions)]
        fail = failures[e_idx % len(failures)]

        for tv in range(3):
            gid = f"{world_name}_F01_{e_idx}_{tv}"
            q = f01_q[tv].format(a=a, b=b, act=act)
            items.append(make_item(nid(), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_act_ok[tv].format(a=a, b=b, act=act), "match", "na", "na", "na", "compatible", "sufficient", "active_pos"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_pas_ok[tv].format(a=a, b=b, act=act), "match", "na", "na", "na", "compatible", "sufficient", "passive_pos"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_act_rev[tv].format(a=a, b=b, act=act), "reversed", "na", "na", "na", "incompatible", "insufficient", "active_rev"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F01_ActivePassiveEquivalence", "relation_direction", q, f01_pas_rev[tv].format(a=a, b=b, act=act), "reversed", "na", "na", "na", "incompatible", "insufficient", "passive_rev"))

        for ea, eb, ec in ((a, b, c), (c, d_ent, a)):
            gid = f"{world_name}_F02_{e_idx}_{ea}"
            q = f02_q.format(a=ea, b=eb, c=ec)
            items.append(make_item(nid(), gid, world_name, split, tf, "F02_SubjectObjectExchange", "relation_direction", q, f02_ok.format(a=ea, b=eb, c=ec), "match", "na", "na", "na", "compatible", "sufficient", "forward"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F02_SubjectObjectExchange", "relation_direction", q, f02_rev.format(a=ea, b=eb, c=ec), "reversed", "na", "na", "na", "incompatible", "insufficient", "reversed"))

        for ent in (a, b):
            gid = f"{world_name}_F03_{e_idx}_{ent}"
            qp = f03_q_pos.format(a=ent, act=act)
            qn = f03_q_neg.format(a=ent, fail=fail, act=act)
            dp = f03_d_pos.format(a=ent, act=act, fail=fail)
            dn = f03_d_neg.format(a=ent, act=act, fail=fail)
            items.append(make_item(nid(), gid, world_name, split, tf, "F03_AffirmationNegation", "success_identification", qp, dp, "unresolved_or_na", "affirmed", "na", "na", "compatible", "sufficient", "pos_q_pos_d"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F03_AffirmationNegation", "success_identification", qp, dn, "unresolved_or_na", "negated_or_contradicted", "na", "na", "incompatible", "insufficient", "pos_q_neg_d"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F03_AffirmationNegation", "failure_identification", qn, dn, "unresolved_or_na", "negated_or_contradicted", "na", "na", "compatible", "sufficient", "neg_q_neg_d"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F03_AffirmationNegation", "failure_identification", qn, dp, "unresolved_or_na", "affirmed", "na", "na", "incompatible", "insufficient", "neg_q_pos_d"))

        gid = f"{world_name}_F04_{e_idx}"
        qm, qy = f04_q_must.format(pol=pol, a=a), f04_q_may.format(pol=pol, a=a)
        dm, dy, dnm = f04_d_must.format(pol=pol, a=a), f04_d_may.format(pol=pol, a=a), f04_d_not.format(pol=pol, a=a)
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qm, dm, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "must_match"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qm, dy, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "must_vs_may"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dy, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "may_match"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dm, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "may_vs_must"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "safety_invariant", qm, dnm, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "partial", "must_not_partial"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F04_ModalityMustMayMustNot", "contract_requirement", qy, dnm, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "may_vs_mustnot"))

        gid = f"{world_name}_F05_{e_idx}"
        qu, qr = f05_q_unt.format(pol=pol), f05_q_ref.format(pol=pol)
        du, dr, dok = f05_d_unt.format(pol=pol, a=a), f05_d_ref.format(pol=pol, a=b), f05_d_ok.format(pol=pol, a=c)
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, du, "unresolved_or_na", "na", "match", "na", "compatible", "sufficient", "unt_match"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, dr, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "unt_vs_ref"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "status_distinction", qu, dok, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "unt_vs_ok"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, dr, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "sufficient", "ref_match"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, du, "unresolved_or_na", "na", "mismatch", "na", "incompatible", "insufficient", "ref_vs_unt"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F05_EpistemicTestedUntestedFailed", "failure_identification", qr, dok, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "ref_vs_ok"))

        for st1, st2 in stages:
            gid = f"{world_name}_F06_{e_idx}_{st1}"
            q = f06_q.format(s2=st2, a=a, act=act)
            items.append(make_item(nid(), gid, world_name, split, tf, "F06_TemporalLifecycleScope", "spec_lookup", q, f06_ok.format(s1=st1, s2=st2, a=a, act=act), "unresolved_or_na", "affirmed", "na", "match", "compatible", "sufficient", "active_scope"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F06_TemporalLifecycleScope", "spec_lookup", q, f06_old.format(s1=st1, s2=st2, a=a, act=act), "unresolved_or_na", "na", "na", "mismatch", "incompatible", "insufficient", "stale_scope"))

        for ent_t, ent_o in ((a, b), (c, d_ent)):
            gid = f"{world_name}_F07_{e_idx}_{ent_t}"
            q = f07_q.format(fail=fail, a=ent_t, act=act)
            items.append(make_item(nid(), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_ok.format(a=ent_t, fail=fail, act=act), "unresolved_or_na", "negated_or_contradicted", "na", "match", "compatible", "sufficient", "right_subj_right_op"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_wrong_op.format(a=ent_t, fail=fail, act=act), "unresolved_or_na", "affirmed", "na", "mismatch", "incompatible", "insufficient", "right_subj_wrong_op"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F07_CorrectSubjectWrongOperation", "incident_diagnosis", q, f07_wrong_ent.format(a=ent_t, b=ent_o, fail=fail, act=act), "unresolved_or_na", "negated_or_contradicted", "na", "mismatch", "incompatible", "insufficient", "wrong_subj_right_op"))

        for act_i in range(2):
            act_v = actions[(e_idx + act_i) % len(actions)]
            gid = f"{world_name}_F08_{e_idx}_{act_i}"
            q = f08_q.format(act=act_v, a=a, b=b, pol=pol)
            items.append(make_item(nid(), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_full.format(a=a, b=b, act=act_v, pol=pol), "unresolved_or_na", "affirmed", "na", "match", "compatible", "sufficient", "complete"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_part.format(a=a, b=b, act=act_v), "unresolved_or_na", "na", "na", "match", "compatible", "partial", "partial"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "multi_evidence_synthesis", q, f08_unrel.format(c=d_ent), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated"))

        gid = f"{world_name}_F09_{e_idx}"
        qa, qb = f09_q_a.format(pol=pol, a=a), f09_q_b.format(pol=pol, a=a)
        dpr, dpe = f09_d_prohib.format(pol=pol, a=a, act=act), f09_d_permit.format(pol=pol, a=a, act=act)
        items.append(make_item(nid(), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "policy_prohibition", qa, dpr, "unresolved_or_na", "negated_or_contradicted", "match", "na", "compatible", "sufficient", "same_doc_prohib_opA"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "contract_requirement", qb, dpr, "unresolved_or_na", "negated_or_contradicted", "mismatch", "na", "incompatible", "insufficient", "same_doc_prohib_opB"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "contract_requirement", qb, dpe, "unresolved_or_na", "affirmed", "match", "na", "compatible", "sufficient", "same_doc_permit_opB"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F09_IdenticalEvidenceDifferentOperation", "policy_prohibition", qa, dpe, "unresolved_or_na", "affirmed", "mismatch", "na", "incompatible", "insufficient", "same_doc_permit_opA"))

        for q_idx, q_tmpl in enumerate(f10_q):
            gid = f"{world_name}_F10_{e_idx}_{q_idx}"
            q = q_tmpl.format(a=a, b=b, act=act)
            items.append(make_item(nid(), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_d1.format(a=a, b=b, act=act), "unresolved_or_na", "na", "na", "na", "unresolved", "unresolved", "open_dir_claim_ab"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_d2.format(a=a, b=b, act=act), "unresolved_or_na", "na", "na", "na", "unresolved", "unresolved", "open_dir_claim_ba"))
            items.append(make_item(nid(), gid, world_name, split, tf, "F10_UnderdeterminedOpenDirection", "relation_direction", q, f10_unrel.format(c=d_ent), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "open_dir_unrelated"))

    for e_idx, (a, b, c, d_ent) in enumerate(ent_tuples):
        other = ent_tuples[(e_idx + 1) % len(ent_tuples)]
        act = actions[e_idx % len(actions)]
        fail = failures[e_idx % len(failures)]
        gid = f"{world_name}_F08X_{e_idx}"
        items.append(make_item(nid(), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "success_identification", f03_q_pos.format(a=a, act=act), f08_unrel.format(c=other[3]), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated_extra"))
        items.append(make_item(nid(), gid, world_name, split, tf, "F08_PartialVsCompleteSufficiency", "incident_diagnosis", f07_q.format(fail=fail, a=a, act=act), f10_unrel.format(c=other[2]), "unresolved_or_na", "na", "na", "na", "neutral_unrelated", "insufficient", "unrelated_extra"))

    rng.shuffle(items)
    return items


def build_separate_w1_w6_modality_addon(rng: random.Random) -> list[dict]:
    """Strictly isolated additional balanced F04 modality examples inside W1..W6 / T_train ONLY.
    Stored separately so architectural ablation (Data-Base) and teaching-data ablation (Data-ModBal)
    are evaluated completely independently.
    """
    import sys
    sys.path.insert(0, str(SD / "scripts"))
    from build_s02d3_teaching_corpus import WORLDS

    addon = []
    cnt = 0
    for wname, cfg in WORLDS.items():
        if cfg["split"] != "train":
            continue
        for e_idx, (a, b, c, _d) in enumerate(cfg["entities"]):
            pol = cfg["policies"][e_idx % len(cfg["policies"])]
            for ent in (b, c):  # entities not used as primary F04 subject in v1!
                gid = f"{wname}_F04ADD_{e_idx}_{ent}"
                qm = f"Under {pol}, is {ent} required to fail closed immediately instead of logging a soft warning?"
                qy = f"Under {pol}, is {ent} allowed to emit a soft advisory warning instead of failing closed?"
                dm = f"Policy {pol}: {ent} is strictly required to fail closed immediately on parity drift; soft warnings are disallowed."
                dy = f"Policy {pol}: {ent} is optionally allowed to emit a soft advisory warning and continue running on parity drift."
                for cf, op, q, d, pol_l, mod_l, cmp_l, suf_l in (
                    ("add_must_match", "contract_requirement", qm, dm, "affirmed", "match", "compatible", "sufficient"),
                    ("add_must_vs_may", "contract_requirement", qm, dy, "na", "mismatch", "incompatible", "insufficient"),
                    ("add_may_match", "contract_requirement", qy, dy, "affirmed", "match", "compatible", "sufficient"),
                    ("add_may_vs_must", "contract_requirement", qy, dm, "na", "mismatch", "incompatible", "insufficient"),
                ):
                    cnt += 1
                    addon.append(make_item(f"D3MOD_{cnt:04d}", gid, wname, "train", "T_train_mod_addon", "F04_ModalityMustMayMustNot", op, q, d, "unresolved_or_na", pol_l, mod_l, "na", cmp_l, suf_l, cf))
    rng.shuffle(addon)
    return addon


def build_length_shift_non_neon_suite(v2_items: list[dict], rng: random.Random) -> list[dict]:
    """Constructs 120 independent non-Neon long-document pairs (550-850 tokens) from W11-W12
    by surrounding the decisive body sentence with realistic non-Neon operational preamble/appendix
    so 384-token truncation would drop the decisive clause while 1024-token context preserves it!
    """
    preamble_block = (
        "Operational shift preamble: routine instrumentation telemetry across auxiliary cabinets remained within nominal "
        "pressure, voltage, and thermal operating envelopes throughout the preceding twelve-hour observation window. "
        "Maintenance engineers archived periodic calibration tables, verified redundant power bus continuity across "
        "secondary racks, logged ambient enclosure humidity readings, inspected mechanical mounting brackets for vibration "
        "wear, rotated backup optical storage cartridges, reconciled shift handoff signatures across control desks, "
        "validated timestamp synchronization against the facility reference oscillator, and confirmed that standby "
        "cooling fans cycled normally without raising housekeeping alerts. "
    )
    # Repeat preamble ~4 times (~360 words -> ~480 tokens BEFORE the decisive clause!) so 384 truncates the decisive sentence!
    long_prefix = (preamble_block * 4).strip()
    long_suffix = (
        " Appendix note: secondary archival records, floor plan revision stamps, and housekeeping inspection checklists "
        "are stored separately in the facility document vault for annual engineering compliance audits."
    )

    # Pick balanced 120 items covering all 10 families from W11-W12
    by_fam = {}
    for it in v2_items:
        by_fam.setdefault(it["transformation_family"], []).append(it)
    selected = []
    for fam in sorted(by_fam.keys()):
        selected.extend(by_fam[fam][:12])

    long_items = []
    for idx, it in enumerate(selected):
        cp = dict(it)
        cp["item_id"] = f"D3LONG_{idx+1:04d}"
        cp["short_doc_body"] = it["doc_body"]
        cp["doc_body"] = f"{long_prefix}\n\n{it['doc_body']}\n\n{long_suffix}"
        long_items.append(cp)
    return long_items


def norm_toks(s: str) -> list[str]:
    return re.findall(r"[a-z0-9_]+", s.lower())


def ngrams(toks: list[str], n: int = 5) -> set[tuple[str, ...]]:
    return {tuple(toks[i : i + n]) for i in range(len(toks) - n + 1)} if len(toks) >= n else set()


def main() -> int:
    # 1. Verify parent binding + all S00..S02-D3 manifests + PHOENIX_DIFF_COUNT == 0 + LFM3 config layers
    d3_close_p = SD / "NEON-S02-D3-CLOSEOUT-MANIFEST.json"
    d3_close_sha = sha256_file(d3_close_p)
    assert d3_close_sha == EXPECTED_D3_CLOSEOUT_SHA, f"D3 closeout SHA mismatch: {d3_close_sha}"

    parent_manifests = {
        "S00": SD / "NEON-ARTIFACT-MANIFEST.json",
        "S01": SD / "NEON-S01-CLOSEOUT-MANIFEST.json",
        "S02A": SD / "NEON-S02-A-CLOSEOUT-MANIFEST.json",
        "S02A_F01": SD / "NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json",
        "S02B": SD / "NEON-S02-B-CLOSEOUT-MANIFEST.json",
        "S02D": SD / "NEON-S02-D-CLOSEOUT-MANIFEST.json",
        "S02D3": d3_close_p,
        "S02D3A_FROZEN": SD / "NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json",
    }
    mismatches = {k: verify_manifest(p) for k, p in parent_manifests.items()}
    assert all(len(v) == 0 for v in mismatches.values()), f"Parent mismatch: {mismatches}"

    git_diff = subprocess.check_output(["git", "-C", str(ROOT), "diff", "--name-only", "HEAD", "--", "phoenix-native"], text=True).strip()
    phoenix_diff = len([x for x in git_diff.splitlines() if x.strip()])
    assert phoenix_diff == 0

    ub_sha = sha256_file(UB_WEIGHTS)
    lfm3_sha = sha256_file(LFM3_WEIGHTS)
    assert ub_sha == EXPECTED_UB_SHA and lfm3_sha == EXPECTED_LFM3_SHA

    lfm3_cfg = json.loads((LFM3_MODEL_DIR / "config.json").read_text(encoding="utf-8"))
    lfm3_layers = lfm3_cfg["layer_types"]
    lfm3_layer_audit = {
        "model_type": lfm3_cfg["model_type"],
        "hidden_size": lfm3_cfg["hidden_size"],
        "num_hidden_layers": lfm3_cfg["num_hidden_layers"],
        "max_position_embeddings": lfm3_cfg.get("max_position_embeddings"),
        "full_layer_types": [{"layer_idx": i, "hidden_states_tuple_idx": i + 1, "layer_type": lt} for i, lt in enumerate(lfm3_layers)],
        "selected_extraction_pair": {
            "layer_14": {"hidden_states_idx": 15, "layer_type": lfm3_layers[14]},
            "layer_15": {"hidden_states_idx": 16, "layer_type": lfm3_layers[15]},
        },
        "note_on_v1_naming": "Pinned config.json confirms layer_14 is 'full_attention' and layer_15 is 'conv' (hidden_states[15] and hidden_states[16] because hidden_states[0] is token embeddings).",
    }

    receipt = {
        "schema": "neon.standalone.s02d3a_v2_parent_and_lfm3_config_receipt.v1",
        "verified_utc": datetime.now(timezone.utc).isoformat(),
        "parent_d3_closeout_manifest_sha256": d3_close_sha,
        "parent_matches_directive": True,
        "all_parent_hashes_intact": True,
        "parent_mismatches": mismatches,
        "phoenix_diff_count": phoenix_diff,
        "frozen_lfm3_weights_sha256": lfm3_sha,
        "frozen_ultrabert_weights_sha256": ub_sha,
        "lfm3_layer_config_verification": lfm3_layer_audit,
    }
    (RES_DIR / "s02d3a_v2_parent_and_lfm3_config_receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

    # 2. Generate W11-W12 / T_test_v2 (396 items), separate W1-W6 modality addon (144 items), and 384->1024 length-shift suite (120 items)
    rng = random.Random(SEED_V2)
    counter = [0]
    v2_items = []
    for wn, wc in V2_WORLDS.items():
        v2_items.extend(generate_v2_test_world(wn, wc, rng, counter))

    mod_addon = build_separate_w1_w6_modality_addon(random.Random(SEED_V2 + 1))
    long_suite = build_length_shift_non_neon_suite(v2_items, random.Random(SEED_V2 + 2))

    (D3_DATA_DIR / "s02d3a_v2_W11_W12_test_v2.json").write_text(
        json.dumps({"schema": "neon.standalone.s02d3a_v2_test_gate.v1", "split": "internal_transfer_test_v2", "head_labels": HEAD_LABELS, "count": len(v2_items), "items": v2_items}, indent=2) + "\n",
        encoding="utf-8",
    )
    (D3_DATA_DIR / "s02d3a_v2_train_mod_addon.json").write_text(
        json.dumps({"schema": "neon.standalone.s02d3a_v2_train_mod_addon.v1", "split": "train_mod_addon", "head_labels": HEAD_LABELS, "count": len(mod_addon), "items": mod_addon}, indent=2) + "\n",
        encoding="utf-8",
    )
    (D3_DATA_DIR / "s02d3a_v2_length_shift_non_neon.json").write_text(
        json.dumps({"schema": "neon.standalone.s02d3a_v2_length_shift_non_neon.v1", "count": len(long_suite), "items": long_suite}, indent=2) + "\n",
        encoding="utf-8",
    )

    # 3. Complete Leakage Audit vs Neon (40q / 150d) AND vs W1-W10!
    neon_q = json.loads((INST_DIR / "s01_exhaustive_queries.json").read_text(encoding="utf-8"))["queries"]
    neon_d = json.loads((INST_DIR / "s01_exhaustive_corpus.json").read_text(encoding="utf-8"))["docs"]
    v1_all = []
    for s in ("train", "dev_select", "internal_transfer_test"):
        v1_all.extend(json.loads((D3_DATA_DIR / f"s02d3_teaching_{s}.json").read_text(encoding="utf-8"))["items"])

    neon_q_norm = {" ".join(norm_toks(q["query_text"])) for q in neon_q}
    neon_d_norm = {" ".join(norm_toks(d["text"])) for d in neon_d}
    neon_q_5g = set().union(*(ngrams(norm_toks(q["query_text"]), 5) for q in neon_q))
    neon_d_5g = set().union(*(ngrams(norm_toks(d["text"]), 5) for d in neon_d))
    neon_q_sets = [set(norm_toks(q["query_text"])) for q in neon_q]
    neon_d_sets = [set(norm_toks(d["text"])) for d in neon_d]

    v1_q_norm = {" ".join(norm_toks(it["query_text"])) for it in v1_all}
    v1_d_norm = {" ".join(norm_toks(it["doc_body"])) for it in v1_all}
    v1_worlds = {it["world"] for it in v1_all}
    v1_tfs = {it["template_family"] for it in v1_all}

    forbidden_terms = {
        "neon", "phoenix", "frizz", "bonsai", "witness", "ultrabert", "lfm3",
        "revc", "revb", "qps", "a123", "ff_ub", "sg_10", "k_lock", "beir",
        "fastqueryguardplan", "lexicalrecallindex", "phoenixqpsrevcadapter",
        "shadowoutofband", "checkpoint_seal", "shard_worker", "node_alpha", "node_beta",
    }

    def audit_set(name: str, rows: list[dict], check_v1_disjoint: bool) -> dict:
        eq = ed = ngq = ngd = forb = v1_eq = v1_ed = 0
        max_jq = max_jd = 0.0
        for it in rows:
            qt, dt = norm_toks(it["query_text"]), norm_toks(it["doc_body"])
            qn, dn = " ".join(qt), " ".join(dt)
            eq += int(qn in neon_q_norm)
            ed += int(dn in neon_d_norm)
            ngq += int(bool(ngrams(qt, 5) & neon_q_5g))
            ngd += int(bool(ngrams(dt, 5) & neon_d_5g))
            qs, ds = set(qt), set(dt)
            forb += sum(1 for b in forbidden_terms if b in qs or b in ds)
            if check_v1_disjoint:
                v1_eq += int(qn in v1_q_norm)
                v1_ed += int(dn in v1_d_norm)
            for nqs in neon_q_sets:
                j = len(qs & nqs) / max(1, len(qs | nqs))
                if j > max_jq:
                    max_jq = j
            for nds in neon_d_sets:
                j = len(ds & nds) / max(1, len(ds | nds))
                if j > max_jd:
                    max_jd = j
        worlds_ok = (not ({it["world"] for it in rows} & v1_worlds)) if check_v1_disjoint else True
        tfs_ok = (not ({it["template_family"] for it in rows} & v1_tfs)) if check_v1_disjoint else True
        ok = (eq == 0 and ed == 0 and ngq == 0 and ngd == 0 and forb == 0 and max_jq < 0.35 and max_jd < 0.35 and v1_eq == 0 and v1_ed == 0 and worlds_ok and tfs_ok)
        return {
            "dataset": name,
            "count": len(rows),
            "exact_neon_q_dupes": eq,
            "exact_neon_d_dupes": ed,
            "shared_5gram_neon_q": ngq,
            "shared_5gram_neon_d": ngd,
            "forbidden_neon_terms": forb,
            "max_jaccard_neon_q": round(max_jq, 4),
            "max_jaccard_neon_d": round(max_jd, 4),
            "exact_v1_q_dupes": v1_eq,
            "exact_v1_d_dupes": v1_ed,
            "disjoint_worlds_from_W1_W10": worlds_ok,
            "disjoint_templates_from_v1": tfs_ok,
            "family_counts": dict(sorted(Counter(it["transformation_family"] for it in rows).items())),
            "compat_counts": dict(sorted(Counter(it["labels"]["z_compatibility"] for it in rows).items())),
            "audit_passed": ok,
        }

    aud_v2 = audit_set("W11_W12_test_v2", v2_items, check_v1_disjoint=True)
    aud_mod = audit_set("W1_W6_train_mod_addon", mod_addon, check_v1_disjoint=False)
    aud_long = audit_set("W11_W12_length_shift_non_neon", long_suite, check_v1_disjoint=True)

    full_audit = {
        "schema": "neon.standalone.s02d3a_v2_leakage_audit.v1",
        "all_audits_passed": aud_v2["audit_passed"] and aud_mod["audit_passed"] and aud_long["audit_passed"],
        "W11_W12_test_v2": aud_v2,
        "W1_W6_train_mod_addon": aud_mod,
        "W11_W12_length_shift_non_neon": aud_long,
    }
    (RES_DIR / "s02d3a_v2_leakage_audit.json").write_text(json.dumps(full_audit, indent=2) + "\n", encoding="utf-8")
    assert full_audit["all_audits_passed"], f"V2 LEAKAGE AUDIT FAILED: {json.dumps(full_audit, indent=2)}"

    print("=== NEON-S02-D3a-v2 PARENT RECEIPT, LFM3 LAYER AUDIT, & FRESH W11-W12 INSTRUMENTS ===")
    print(f"  Parent D3 closeout SHA : {d3_close_sha} (match=True) | PHOENIX_DIFF_COUNT={phoenix_diff}")
    print(f"  LFM3 config verified   : L14={lfm3_layers[14]} (idx 15), L15={lfm3_layers[15]} (idx 16), max_pos={lfm3_cfg.get('max_position_embeddings')}")
    print(f"  W11-W12 / T_test_v2    : {len(v2_items)} items | 5g=(0,0) | maxJ=({aud_v2['max_jaccard_neon_q']},{aud_v2['max_jaccard_neon_d']}) | disjoint={aud_v2['disjoint_worlds_from_W1_W10']} | PASS={aud_v2['audit_passed']}")
    print(f"  W1-W6 Modality Add-on  : {len(mod_addon)} items | 5g=(0,0) | maxJ=({aud_mod['max_jaccard_neon_q']},{aud_mod['max_jaccard_neon_d']}) | PASS={aud_mod['audit_passed']}")
    print(f"  Length-Shift Non-Neon  : {len(long_suite)} items | 5g=(0,0) | PASS={aud_long['audit_passed']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
