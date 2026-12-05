"""GEN-00 Tier 1 Primary Procedural World Generator (ORDINARY_DEV + TRANSFER_DEV).

Generates 33 disjoint construction families (264 queries: 16 ORDINARY_DEV + 17 TRANSFER_DEV)
covering G1..G6 and G-A..G-D with exact structural witness spans, semantic foils,
invariance/sensitivity minimal pairs, multi-field structure, and zero overlap with G-E.
"""

import hashlib
import json
from pathlib import Path
import random
import sys

sys.dont_write_bytecode = True


DOMAINS = [
    ("dist_rpc", "envoy_ingress", "raft_ledger", "timeout_ms", "tls_handshake"),
    ("custody_policy", "audit_gate", "retention_vault", "quorum_cap", "signoff_seal"),
    ("silicon_bringup", "pll_rail", "pcie_serdes", "voltage_mv", "jtag_tap"),
    ("biomed_sop", "assay_buffer", "centrifuge_step", "temp_c", "sterile_vial"),
    ("ci_release", "canary_stage", "artifact_bundle", "rollback_sla", "branch_lock"),
]

# Strictly zero-overlap conceptual paraphrase lexicon (no shared alphanumeric/_ tokens!)
ZERO_OVERLAP_CONCEPTS = [
    ("halt backpropagation across frozen weights", "detach gradient updates inside locked layers", "stop error flow through static parameters"),
    ("cap peak request burst throughput", "throttle transient traffic spikes quickly", "limit sudden load surges smoothly"),
    ("drain pending queue before shutdown", "flush buffered tasks prior to exit", "empty queued jobs ahead of termination"),
    ("verify digest matches golden manifest", "confirm checksum agrees with reference inventory", "validate hash equals canonical ledger"),
    ("evict stale cache entries automatically", "purge expired memory items periodically", "remove outdated stored records routinely"),
    ("isolate failing shard from quorum", "quarantine broken partition beyond consensus", "separate degraded replica outside cluster"),
    ("promote verified build to canary", "advance tested artifact toward staging", "elevate validated release into preview"),
    ("compress cold archive segments tightly", "shrink historical storage chunks densely", "compact aged disk blocks efficiently"),
]


class WorldBuilder:
    def __init__(self, start_id: int = 1000):
        self.next_id = start_id
        self.passages = []
        self.queries = []

    def add_passage(
        self,
        title: str,
        text: str,
        attachment_bytes: int = 0,
        validity_from_ms=None,
        validity_to_ms=None,
        revision_group=None,
        is_stale_revision: bool = False,
    ) -> int:
        pid = self.next_id
        self.next_id += 1
        self.passages.append(
            {
                "id": pid,
                "title": title,
                "text": text,
                "attachment_bytes": attachment_bytes,
                "validity_from_ms": validity_from_ms,
                "validity_to_ms": validity_to_ms,
                "revision_group": revision_group,
                "is_stale_revision": is_stale_revision,
            }
        )
        return pid

    def add_query(self, **kwargs):
        self.queries.append(kwargs)


def make_ordinary_dev(seed_base: int = 10000):
    wb = WorldBuilder(1000)
    rng = random.Random(seed_base)

    # 1. G1_CASE_MORPH_SYNTAX: 4 families x 8 q = 32 q (ORDINARY_DEV, G-A/G-B)
    for fi in range(4):
        fam_id = f"fam_g1_morph_ord_{fi}"
        dom, s1, s2, metric, tok = DOMAINS[fi % len(DOMAINS)]
        for qi in range(4):
            pair_id = f"pair_g1m_{fi}_{qi}"
            code = f"cfg_{fi}_{qi}_alpha"
            w_txt = f"Module {s1} configures {code} under {tok} with threshold {metric} = {10 + qi}. Calibration passes cleanly."
            f_txt = f"Module {s1} configures cfg_{fi}_{qi}_beta under {tok} with threshold {metric} = {99 + qi}. Legacy note only."
            pid_w = wb.add_passage(f"{dom} {code} spec", w_txt)
            pid_f = wb.add_passage(f"{dom} cfg_{fi}_{qi}_beta note", f_txt)
            # Member 1: exact lowercase/punct invariant
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi}_invA",
                axis="G1",
                cell_id="G1_CASE_MORPH_SYNTAX",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + fi * 100 + 2 * qi,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                text=f"{s1} configures {code} {tok}",
                witness_alternatives=[[{"passage_id": pid_w, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pid_f, "foil_reason": "near_id_version_mismatch", "stale_revision": False}],
            )
            # Member 2: case + punctuation variation (invariant target) + sensitivity trap on beta
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi+1}_invB",
                axis="G1",
                cell_id="G1_CASE_MORPH_SYNTAX",
                novelty_tier="G-B",
                family_id=fam_id,
                seed=seed_base + fi * 100 + 2 * qi + 1,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                text=f"{s1.upper()}!! configures: {code.upper()} ({tok})",
                witness_alternatives=[[{"passage_id": pid_w, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pid_f, "foil_reason": "near_id_version_mismatch", "stale_revision": False}],
            )

    # 2. G1_COMPOUND_IDENTIFIERS: 1 family in ORDINARY_DEV (8 q, G-A)
    fam_id = "fam_g1_compound_ord_0"
    for qi in range(8):
        ident_snake = f"shard_worker_v{qi+1}"
        w_txt = f"Component {ident_snake} handles recovery queue_depth_{qi} cleanly inside coordinator."
        f_txt = f"Component shard_worker_v{qi+9} handles obsolete queue_depth_{qi} fallback."
        pw = wb.add_passage(f"Spec {ident_snake}", w_txt)
        pf = wb.add_passage("Obsolete fallback", f_txt)
        wb.add_query(
            query_id=f"{fam_id}_q{qi}",
            axis="G1",
            cell_id="G1_COMPOUND_IDENTIFIERS",
            novelty_tier="G-A",
            family_id=fam_id,
            seed=seed_base + 500 + qi,
            intended_property="SENSITIVITY",
            text=f"{ident_snake} queue_depth_{qi} coordinator",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "near_identifier_version_collision", "stale_revision": False}],
        )

    # 3. G1_ZERO_OVERLAP_CONTROLS: 1 family in ORDINARY_DEV (8 q, G-A)
    fam_id = "fam_g1_zero_ord_0"
    for qi in range(8):
        q_txt, w_txt, _ = ZERO_OVERLAP_CONCEPTS[qi]
        f_txt = f"Documentation preamble describing ordinary startup logging flags batch_{qi}."
        pw = wb.add_passage("Core note", w_txt)
        pf = wb.add_passage("Startup preamble", f_txt)
        wb.add_query(
            query_id=f"{fam_id}_q{qi}",
            axis="G1",
            cell_id="G1_ZERO_OVERLAP_CONTROLS",
            novelty_tier="G-A",
            family_id=fam_id,
            seed=seed_base + 600 + qi,
            intended_property="OBSERVABILITY_NEGATIVE_CONTROL",
            is_zero_overlap_control=True,
            text=q_txt,
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "unrelated_baseline", "stale_revision": False}],
        )

    # 4. G2_CLAUSE_ORDER_INVARIANCE: 3 families x 8 q = 24 q (ORDINARY_DEV, G-A/G-C)
    for fi in range(3):
        fam_id = f"fam_g2_order_ord_{fi}"
        for qi in range(4):
            pair_id = f"pair_g2o_{fi}_{qi}"
            c1, c2 = f"drain_slot_{fi}_{qi}", f"seal_ticket_{fi}_{qi}"
            w_txt = f"Checkpoint requires {c2} followed by {c1} before node handoff finishes cleanly."
            f_txt = f"Draft outline mentions {c2} without finishing {c1} validation."
            pw = wb.add_passage(f"Runbook {c1}", w_txt)
            pf = wb.add_passage(f"Draft {c2}", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi}_fwd",
                axis="G2",
                cell_id="G2_CLAUSE_ORDER_INVARIANCE",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 700 + fi * 20 + 2 * qi,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                text=f"checkpoint {c1} {c2} handoff",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "incomplete_draft", "stale_revision": False}],
            )
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi+1}_perm",
                axis="G2",
                cell_id="G2_CLAUSE_ORDER_INVARIANCE",
                novelty_tier="G-C",
                family_id=fam_id,
                seed=seed_base + 700 + fi * 20 + 2 * qi + 1,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                text=f"handoff {c2} {c1} checkpoint",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "incomplete_draft", "stale_revision": False}],
            )

    # 5. G2_MULTI_OBLIGATION_AND_JOINTS: 2 families in ORDINARY_DEV (16 q, G-A)
    for fi in range(2):
        fam_id = f"fam_g2_multi_ord_{fi}"
        for qi in range(8):
            a_tok, b_tok, c_tok = f"token_p_{fi}_{qi}", f"token_q_{fi}_{qi}", f"token_r_{fi}_{qi}"
            w1 = f"Part one validates {a_tok} and {b_tok} signature integrity inside boundary store."
            w2 = f"Part two confirms {c_tok} quorum threshold is met for release."
            # Foil repeats a_tok + b_tok loudly without c_tok
            f1 = f"Summary {a_tok} {b_tok} notes repeated checks on {a_tok} and {b_tok} but omits remaining target."
            p1 = wb.add_passage(f"Part1 {a_tok}", w1)
            p2 = wb.add_passage(f"Part2 {c_tok}", w2)
            pf = wb.add_passage(f"Summary {a_tok} {b_tok}", f1)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G2",
                cell_id="G2_MULTI_OBLIGATION_AND_JOINTS",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 900 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"validate {a_tok} {b_tok} and confirm {c_tok} quorum",
                witness_alternatives=[[
                    {"passage_id": p1, "start_byte": 0, "end_byte": len(w1), "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": len(w2), "requires_attachment": False},
                ]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "partial_high_overlap_foil", "stale_revision": False}],
            )

    # 6. G5_BOILERPLATE_LENGTH_SHIFT: 2 families in ORDINARY_DEV (16 q, G-B baseline length)
    for fi in range(2):
        fam_id = f"fam_g5_len_ord_{fi}"
        for qi in range(8):
            key = f"metric_anchor_{fi}_{qi}"
            w_txt = f"Operational trace confirms {key} remained stable across restart window."
            pad = " ".join(["auxiliary telemetry heartbeat nominal"] * (10 + qi * 5))
            pw = wb.add_passage(f"Trace {key}", f"{pad}. {w_txt}")
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G5",
                cell_id="G5_BOILERPLATE_LENGTH_SHIFT",
                novelty_tier="G-B",
                family_id=fam_id,
                seed=seed_base + 1100 + fi * 20 + qi,
                intended_property="INVARIANCE",
                text=f"{key} stable restart window",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(pad) + len(w_txt) + 2, "requires_attachment": False}]],
                semantic_foils=[],
            )

    # 7. G6_REVISION_AND_ASOF_SENSITIVITY: 3 families in ORDINARY_DEV (24 q, G-A explicit_version & baseline)
    for fi in range(3):
        fam_id = f"fam_g6_rev_ord_{fi}"
        for qi in range(8):
            subj = f"policy_ord_{fi}_{qi}"
            rev1_txt = f"{subj} version_1 sets cache_mode=sync effective t=1000..2000."
            rev2_txt = f"{subj} version_2 sets cache_mode=async_verified effective t=2000..open."
            p1 = wb.add_passage(f"{subj} v1", rev1_txt, validity_from_ms=1000, validity_to_ms=2000, revision_group=subj, is_stale_revision=True)
            p2 = wb.add_passage(f"{subj} v2", rev2_txt, validity_from_ms=2000, validity_to_ms=None, revision_group=subj, is_stale_revision=False)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G6",
                cell_id="G6_REVISION_AND_ASOF_SENSITIVITY",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 1300 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"{subj} version_2 cache_mode",
                witness_alternatives=[[{"passage_id": p2, "start_byte": 0, "end_byte": len(rev2_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": p1, "foil_reason": "superseded_v1_stale_revision", "stale_revision": True}],
            )

    # Add harmless shared background corpus noise
    for bi in range(40):
        dom = DOMAINS[bi % len(DOMAINS)][0]
        wb.add_passage(
            f"Background log {bi}",
            f"Routine {dom} housekeeping record {bi} verified daily checksum and heartbeat status.",
        )

    assert len(wb.queries) == 128, f"Expected 128 ORDINARY_DEV queries, got {len(wb.queries)}"
    assert len({q["family_id"] for q in wb.queries}) == 16
    return {
        "schema": "genesis_gen.atlas_packet/v1",
        "packet_id": "gen00-t1-ordinary-dev-v01",
        "exposure_status": "OPEN_DEV",
        "depths": [10, 24, 32],
        "primary_depth": 24,
        "item_budget": 24,
        "byte_budget": 32768,
        "token_budget": 1500,
        "multi_field": True,
        "passages": wb.passages,
        "queries": wb.queries,
    }


def make_transfer_dev(seed_base: int = 20000):
    wb = WorldBuilder(5000)

    # 1. G1_COMPOUND_IDENTIFIERS: 3 fams x 8 q = 24 q (G-C/G-D)
    for fi in range(3):
        fam_id = f"fam_g1_comp_tx_{fi}"
        for qi in range(8):
            snake = f"gate_check_b{fi}_item{qi}"
            kebab = f"gate-check-b{fi}-item{qi}"
            camel = f"GateCheckB{fi}Item{qi}"
            w_txt = f"Validator runs {kebab} before promoting state {camel} safely."
            f_txt = f"Legacy validator skips gate-check-b{fi}-item99 check cleanly."
            pw = wb.add_passage(f"Comp {kebab}", w_txt)
            pf = wb.add_passage("Legacy gate check", f_txt)
            q_variant = snake if qi % 2 == 0 else camel
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G1",
                cell_id="G1_COMPOUND_IDENTIFIERS",
                novelty_tier="G-C" if fi == 0 else "G-D",
                family_id=fam_id,
                seed=seed_base + fi * 100 + qi,
                intended_property="INVARIANCE",
                text=f"validator {q_variant} promoting state",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "hyphen_camel_compound_mismatch", "stale_revision": False}],
            )

    # 2. G1_ZERO_OVERLAP_CONTROLS: 2 fams x 8 q = 16 q (G-D)
    for fi in range(2):
        fam_id = f"fam_g1_zero_tx_{fi}"
        for qi in range(8):
            q_txt, w1, w2 = ZERO_OVERLAP_CONCEPTS[qi]
            txt = w2 if fi == 1 else w1
            f_txt = f"Generic note mentioning unrelated startup window index_{fi}_{qi}."
            pw = wb.add_passage("Conceptual anchor", txt)
            pf = wb.add_passage("Unrelated note", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G1",
                cell_id="G1_ZERO_OVERLAP_CONTROLS",
                novelty_tier="G-D",
                family_id=fam_id,
                seed=seed_base + 400 + fi * 20 + qi,
                intended_property="OBSERVABILITY_NEGATIVE_CONTROL",
                is_zero_overlap_control=True,
                text=q_txt,
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "unrelated", "stale_revision": False}],
            )

    # 3. G2_MATCHED_TOKEN_REVERSAL: 1 fam x 8 q = 8 q (G-D, BagCollision sensitivity pairs)
    fam_id = "fam_g2_rev_tx_0"
    for pi in range(4):
        pair_id = f"pair_g2rev_tx_{pi}"
        a, b = f"node_tx_a{pi}", f"node_tx_b{pi}"
        txt_ab = f"Directed channel rule: {a} authorizes {b} during commit window."
        txt_ba = f"Directed channel rule: {b} authorizes {a} during commit window."
        p_ab = wb.add_passage("Directed channel rule", txt_ab)
        p_ba = wb.add_passage("Directed channel rule", txt_ba)
        wb.add_query(
            query_id=f"{fam_id}_q{2*pi}_ab",
            axis="G2",
            cell_id="G2_MATCHED_TOKEN_REVERSAL",
            novelty_tier="G-D",
            family_id=fam_id,
            seed=seed_base + 600 + 2 * pi,
            intended_property="SENSITIVITY",
            pair_group_id=pair_id,
            is_matched_collision_case=True,
            text=f"{a} authorizes {b} commit window",
            witness_alternatives=[[{"passage_id": p_ab, "start_byte": 0, "end_byte": len(txt_ab), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ba, "foil_reason": "matched_token_role_reversal", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_id}_q{2*pi+1}_ba",
            axis="G2",
            cell_id="G2_MATCHED_TOKEN_REVERSAL",
            novelty_tier="G-D",
            family_id=fam_id,
            seed=seed_base + 600 + 2 * pi + 1,
            intended_property="SENSITIVITY",
            pair_group_id=pair_id,
            is_matched_collision_case=True,
            text=f"{b} authorizes {a} commit window",
            witness_alternatives=[[{"passage_id": p_ba, "start_byte": 0, "end_byte": len(txt_ba), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ab, "foil_reason": "matched_token_role_reversal", "stale_revision": False}],
        )

    # 4. G2_NEGATION_AND_MODALITY: 1 fam x 8 q = 8 q (G-D)
    fam_id = "fam_g2_neg_tx_0"
    for pi in range(4):
        pair_id = f"pair_g2neg_tx_{pi}"
        res = f"endpoint_m{pi}"
        w_allow = f"Policy rule: {res} export IS permitted under audit lock and is NOT prohibited."
        w_deny = f"Policy rule: {res} export is NOT permitted and IS prohibited under audit lock."
        p_a = wb.add_passage("Policy rule", w_allow)
        p_d = wb.add_passage("Policy rule", w_deny)
        wb.add_query(
            query_id=f"{fam_id}_q{2*pi}_allow",
            axis="G2",
            cell_id="G2_NEGATION_AND_MODALITY",
            novelty_tier="G-D",
            family_id=fam_id,
            seed=seed_base + 700 + 2 * pi,
            intended_property="SENSITIVITY",
            pair_group_id=pair_id,
            is_matched_collision_case=True,
            text=f"{res} export permitted audit lock",
            witness_alternatives=[[{"passage_id": p_a, "start_byte": 0, "end_byte": len(w_allow), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_d, "foil_reason": "negation_scope_flip", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_id}_q{2*pi+1}_deny",
            axis="G2",
            cell_id="G2_NEGATION_AND_MODALITY",
            novelty_tier="G-D",
            family_id=fam_id,
            seed=seed_base + 700 + 2 * pi + 1,
            intended_property="SENSITIVITY",
            pair_group_id=pair_id,
            is_matched_collision_case=True,
            text=f"{res} export prohibited not permitted audit lock",
            witness_alternatives=[[{"passage_id": p_d, "start_byte": 0, "end_byte": len(w_deny), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_a, "foil_reason": "negation_scope_flip", "stale_revision": False}],
        )

    # 5. G2_MULTI_OBLIGATION_AND_JOINTS: 2 fams x 8 q = 16 q (G-C/G-D, includes packing contention)
    for fi in range(2):
        fam_id = f"fam_g2_multi_tx_{fi}"
        for qi in range(8):
            t1, t2, t3 = f"oblig_x_{fi}_{qi}", f"oblig_y_{fi}_{qi}", f"oblig_z_{fi}_{qi}"
            w1 = f"Clause A proves {t1} holds."
            w2 = f"Clause B proves {t2} and {t3} hold."
            # Oversized foil matching t1 + t2 loudly (`21,000` bytes!) so greedy packer risks starving w2 (`13,000` bytes)!
            big_pad = " filler" * 3000
            f_txt = f"Verbose log {t1} {t2} repeats {t1} {t2}.{big_pad}"
            p1 = wb.add_passage(f"ClauseA {t1}", w1)
            p2 = wb.add_passage(f"ClauseB {t2}", w2 + (" extra" * 2100))
            pf = wb.add_passage(f"Verbose {t1} {t2}", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G2",
                cell_id="G2_MULTI_OBLIGATION_AND_JOINTS",
                novelty_tier="G-C" if fi == 0 else "G-D",
                family_id=fam_id,
                seed=seed_base + 800 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"{t1} {t2} {t3}",
                witness_alternatives=[[
                    {"passage_id": p1, "start_byte": 0, "end_byte": len(w1), "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": len(w2), "requires_attachment": False},
                ]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "oversized_partial_foil", "stale_revision": False}],
            )

    # 6. G3_CROSS_AXIS_COMPOSITIONS: 2 fams x 8 q = 16 q (G-C/G-D)
    for fi in range(2):
        fam_id = f"fam_g3_comp_tx_{fi}"
        for qi in range(8):
            ent = f"module-comp-{fi}-{qi}"
            w_cur = f"Module {ent} invariant check must execute under active revision r2; legacy r1 revoked."
            w_old = f"Module {ent} invariant check may skip under legacy revision r1."
            pw = wb.add_passage(f"Comp {ent} r2", w_cur, validity_from_ms=2000, revision_group=ent, is_stale_revision=False)
            pf = wb.add_passage(f"Comp {ent} r1", w_old, validity_from_ms=1000, validity_to_ms=2000, revision_group=ent, is_stale_revision=True)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G3",
                cell_id="G3_CROSS_AXIS_COMPOSITIONS",
                novelty_tier="G-C" if fi == 0 else "G-D",
                family_id=fam_id,
                seed=seed_base + 1000 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"module_comp_{fi}_{qi} must execute active current revision",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_cur), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "composed_compound_modality_temporal_trap", "stale_revision": True}],
            )

    # 7. G4_MULTI_DOMAIN_PROCEDURAL: 2 fams x 8 q = 16 q (G-D, field-weight + homograph)
    for fi in range(2):
        fam_id = f"fam_g4_dom_tx_{fi}"
        dom_name, s1, s2, metric, tok = DOMAINS[3 + fi]
        for qi in range(8):
            homograph = "lock" if fi == 0 else "gate"
            anchor = f"dom_{dom_name}_{qi}"
            w_txt = f"Inside {dom_name}, {anchor} configures {s1} {tok} using {homograph} parameter {metric}."
            f_txt = f"Generic mutex {homograph} reference doc for UI rendering without {anchor}."
            pw = wb.add_passage(f"{dom_name} {anchor} {homograph}", w_txt)
            pf = wb.add_passage(f"UI {homograph} mutex", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G4",
                cell_id="G4_MULTI_DOMAIN_PROCEDURAL",
                novelty_tier="G-D",
                family_id=fam_id,
                seed=seed_base + 1200 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"{dom_name} {anchor} {homograph} {metric}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "cross_domain_homograph_distractor", "stale_revision": False}],
            )

    # 8. G5_BOILERPLATE_LENGTH_SHIFT: 2 fams x 8 q = 16 q (G-D, includes extreme length + A4 budget infeasible check on 2 queries)
    for fi in range(2):
        fam_id = f"fam_g5_len_tx_{fi}"
        for qi in range(8):
            key = f"long_shift_tx_{fi}_{qi}"
            if qi == 7:
                # Intentional A4 budget-infeasible query (> 32,768 bytes) to verify A4 accounting!
                w_txt = f"Evidence {key} verified inside huge dump. " + ("payload " * 5000)
            else:
                # 1,800 tokens (~16 KB) witness + dense short distractor sharing query tokens
                w_txt = f"Deep section confirms {key} boundary passes. " + ("boilerplate context sentence. " * 250)
            f_txt = f"Short decoy mentions {key} boundary only superficially without confirmation."
            pw = wb.add_passage(f"Dump {key}", w_txt)
            pf = wb.add_passage(f"Short decoy {key}", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G5",
                cell_id="G5_BOILERPLATE_LENGTH_SHIFT",
                novelty_tier="G-D",
                family_id=fam_id,
                seed=seed_base + 1400 + fi * 20 + qi,
                intended_property="INVARIANCE",
                text=f"{key} boundary passes confirmation",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "short_doc_bm25_length_bias", "stale_revision": False}],
            )

    # 9. G5_DUPLICATION_AND_OVERLAP_FLOOD: 2 fams x 8 q = 16 q (G-B/G-C, duplicate + 300-doc flood -> P3 pool truncation!)
    for fi in range(2):
        fam_id = f"fam_g5_flood_tx_{fi}"
        for qi in range(8):
            rar = f"rare_signal_f{fi}_q{qi}"
            common1, common2 = f"cluster_flood_{fi}", f"telemetry_common_{fi}"
            w_txt = f"Target witness holds {rar} plus {common1}."
            pw = wb.add_passage("Sparse witness", w_txt)
            # Create 280 high-TF flood distractors with high common1+common2 weight (matching 2/3 query groups -> passes coverage_floor=0.2,
            # flooding pool=256 when rare token has lower weight than repeated common tokens, OR testing ranking/truncation!)
            foils = []
            for di in range(280):
                ft = f"{common1} {common2} {common1} {common2} {common1} {common2} decoy_{di}"
                pf = wb.add_passage(f"{common1} {common2} flood", ft)
                if di < 3:
                    foils.append({"passage_id": pf, "foil_reason": "high_tf_pool_flood", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G5",
                cell_id="G5_DUPLICATION_AND_OVERLAP_FLOOD",
                novelty_tier="G-B" if fi == 0 else "G-C",
                family_id=fam_id,
                seed=seed_base + 1600 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"{common1} {common2} {rar}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=foils,
            )

    assert len(wb.queries) == 136, f"Expected 136 TRANSFER_DEV queries, got {len(wb.queries)}"
    assert len({q["family_id"] for q in wb.queries}) == 17
    return {
        "schema": "genesis_gen.atlas_packet/v1",
        "packet_id": "gen00-t1-transfer-dev-v01",
        "exposure_status": "EXPOSED_FOR_SELECTION_OR_GEN00_DIAGNOSTIC",
        "depths": [10, 24, 32],
        "primary_depth": 24,
        "item_budget": 24,
        "byte_budget": 32768,
        "token_budget": 1500,
        "multi_field": True,
        "passages": wb.passages,
        "queries": wb.queries,
    }


def main():
    out_dir = Path(r"C:\code land\clean-rust\experiments\genesis-gen-00\data")
    out_dir.mkdir(parents=True, exist_ok=True)
    ord_pkt = make_ordinary_dev()
    tx_pkt = make_transfer_dev()
    (out_dir / "gen00-t1-ordinary-dev-v01.json").write_text(json.dumps(ord_pkt, indent=2), encoding="utf-8")
    (out_dir / "gen00-t1-transfer-dev-v01.json").write_text(json.dumps(tx_pkt, indent=2), encoding="utf-8")
    print(f"PRIMARY_GEN_OK ord=({len(ord_pkt['queries'])}q, {len(ord_pkt['passages'])}p) tx=({len(tx_pkt['queries'])}q, {len(tx_pkt['passages'])}p)")


if __name__ == "__main__":
    main()
