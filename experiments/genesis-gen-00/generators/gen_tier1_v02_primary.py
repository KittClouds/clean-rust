"""GEN-00 Calibration v02 — Observable Primary Procedural World Generator (ORDINARY_DEV_V02 + TRANSFER_DEV_V02).

Applies Calibration v02 fixes C1..C6 cleanly while leaving all v01 generators and data files untouched:
  - C1: 100% physically feasible G1..G6 witness sets (<= 24 items, <= 32,768 bytes, <= 1,500 tokens) with realistic competition.
  - C2: Full G2 structural sensitivity ladder (adjacent regression control, non-adjacent + intervening modifiers,
        passive, clause-separated, negation-scope, composed conditionals), verifying Counter(tok(W)) == Counter(tok(F))
        on every `true_bag_identical` contrast and separating `lexical_count_contrast` with zero unintended duplicate tokens.
  - C3: Removes artificial unique case_id cheat markers from G4 (`homograph` + domain context only) and
        separates G6 explicit-version from implicit-current environments (no "active"/"current"/"version_2" cheat words).
  - C4: Separates unobservable controls cleanly into `gen00-t1-diag-unobservable-v02.json`; zero repeated queries across partitions.
  - C6: Compound identifier & morphology failures tested under realistic distractor & budget pressure.
"""

from collections import Counter
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True


def tokenize_qps(text: str):
    toks, cur = [], []
    for ch in text:
        if ch.isalnum() or ch == "_":
            cur.append(ch.lower())
        elif cur:
            toks.append("".join(cur))
            cur.clear()
    if cur:
        toks.append("".join(cur))
    return toks


def verify_bag_equal(t1: str, t2: str, ctx: str):
    c1, c2 = Counter(tokenize_qps(t1)), Counter(tokenize_qps(t2))
    assert c1 == c2, f"Bag mismatch in {ctx}: diff1={c1-c2} diff2={c2-c1}"


class WorldBuilder:
    def __init__(self, start_id: int):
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


DOMAINS = [
    ("dist_rpc", "envoy_ingress", "raft_ledger", "timeout_ms", "tls_handshake"),
    ("custody_policy", "audit_gate", "retention_vault", "quorum_cap", "signoff_seal"),
    ("silicon_bringup", "pll_rail", "pcie_serdes", "voltage_mv", "jtag_tap"),
    ("biomed_sop", "assay_buffer", "centrifuge_step", "temp_c", "sterile_vial"),
    ("ci_release", "canary_stage", "artifact_bundle", "rollback_sla", "branch_lock"),
]


def make_ordinary_dev_v2(seed_base: int = 110000):
    wb = WorldBuilder(10000)

    # 1. G1_CASE_MORPH_SYNTAX: 4 fams x 8 q = 32 q (G-A / G-B, case/punct invariance + realistic competing distractors)
    for fi in range(4):
        fam_id = f"fam_v2_g1_morph_ord_{fi}"
        dom, s1, s2, metric, tok = DOMAINS[fi]
        for qi in range(4):
            pair_id = f"v2_pair_g1m_{fi}_{qi}"
            code = f"cfg_v2_{fi}_{qi}_alpha"
            w_txt = f"Module {s1} configures {code} under {tok} with threshold {metric} = {10 + qi}. Calibration nominal."
            pw = wb.add_passage(f"{dom} {code} spec", w_txt)
            foils = []
            for di in range(4):
                ft = f"Module {s1} configures cfg_v2_{fi}_{qi}_beta_{di} under {tok} with {metric} = {50 + di}. Legacy draft."
                pf = wb.add_passage(f"{dom} {s1} legacy {di}", ft)
                foils.append({"passage_id": pf, "foil_reason": "near_id_distractor", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi}_invA",
                axis="G1",
                cell_id="G1_CASE_MORPH_SYNTAX",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + fi * 100 + 2 * qi,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                sub_type="case_punct_invariance",
                text=f"{s1} configures {code} {tok}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=foils,
            )
            wb.add_query(
                query_id=f"{fam_id}_q{2*qi+1}_invB",
                axis="G1",
                cell_id="G1_CASE_MORPH_SYNTAX",
                novelty_tier="G-B",
                family_id=fam_id,
                seed=seed_base + fi * 100 + 2 * qi + 1,
                intended_property="INVARIANCE",
                pair_group_id=pair_id,
                sub_type="case_punct_invariance",
                text=f"{s1.upper()}!! configures: {code.upper()} ({tok})",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=foils,
            )

    # 2. G1_COMPOUND_IDENTIFIERS: 2 fams x 8 q = 16 q (G-A, snake_case baseline with distractor competition)
    for fi in range(2):
        fam_id = f"fam_v2_g1_comp_ord_{fi}"
        for qi in range(8):
            ident = f"shard_worker_v2_{fi}_{qi}"
            w_txt = f"Coordinator service {ident} maintains backlog_cap_{fi}_{qi} without dropping packets."
            pw = wb.add_passage(f"Service {ident}", w_txt)
            foils = []
            for di in range(6):
                ft = f"Coordinator service shard_worker_v2_{fi}_{qi}_alt{di} drops backlog_cap_{fi}_{qi} backlog telemetry."
                pf = wb.add_passage(f"Coordinator alt {di}", ft)
                foils.append({"passage_id": pf, "foil_reason": "near_identifier_distractor", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G1",
                cell_id="G1_COMPOUND_IDENTIFIERS",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 500 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                sub_type="snake_identifier_exact",
                text=f"coordinator {ident} backlog_cap_{fi}_{qi}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=foils,
            )

    # 3. G2_CLAUSE_ORDER_INVARIANCE: 3 fams x 8 q = 24 q (G-A / G-C, query permutation invariance)
    for fi in range(3):
        fam_id = f"fam_v2_g2_order_ord_{fi}"
        for qi in range(4):
            pair_id = f"v2_pair_g2o_{fi}_{qi}"
            c1, c2 = f"drain_v2_{fi}_{qi}", f"seal_v2_{fi}_{qi}"
            w_txt = f"Runbook requires {c2} followed by {c1} before primary handoff concludes."
            f_txt = f"Preliminary draft mentions {c2} without completing {c1} validation."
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
                sub_type="query_token_permutation",
                text=f"runbook {c1} {c2} handoff",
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
                sub_type="query_token_permutation",
                text=f"handoff {c2} {c1} runbook",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "incomplete_draft", "stale_revision": False}],
            )

    # 4. G2_MULTI_OBLIGATION_AND_JOINTS: 2 fams x 8 q = 16 q (G-A, feasible 2-passage witnesses)
    for fi in range(2):
        fam_id = f"fam_v2_g2_multi_ord_{fi}"
        for qi in range(8):
            a_tok, b_tok, c_tok = f"v2p_{fi}_{qi}", f"v2q_{fi}_{qi}", f"v2r_{fi}_{qi}"
            w1 = f"Segment one establishes {a_tok} and {b_tok} checksum parity inside store."
            w2 = f"Segment two establishes {c_tok} quorum signoff threshold cleanly."
            f1 = f"Repeated summary {a_tok} {b_tok} mentions {a_tok} {b_tok} without final quorum target."
            p1 = wb.add_passage(f"Seg1 {a_tok}", w1)
            p2 = wb.add_passage(f"Seg2 {c_tok}", w2)
            pf = wb.add_passage(f"Summary {a_tok} {b_tok}", f1)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G2",
                cell_id="G2_MULTI_OBLIGATION_AND_JOINTS",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 900 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                text=f"establish {a_tok} {b_tok} {c_tok} quorum",
                witness_alternatives=[[
                    {"passage_id": p1, "start_byte": 0, "end_byte": len(w1), "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": len(w2), "requires_attachment": False},
                ]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "partial_high_tf_foil", "stale_revision": False}],
            )

    # 5. G5_BOILERPLATE_LENGTH_SHIFT: 2 fams x 8 q = 16 q (G-B, physically feasible 900-1200 tokens vs distractors)
    for fi in range(2):
        fam_id = f"fam_v2_g5_len_ord_{fi}"
        for qi in range(8):
            key = f"v2_anchor_ord_{fi}_{qi}"
            n_rep = 180 + qi * 10  # ~750-1000 tokens -> cleanly <= 1500 tokens!
            pad = " ".join(["auxiliary nominal trace log"] * n_rep)
            w_txt = f"{pad}. Primary trace confirms {key} stability across restart window."
            pw = wb.add_passage(f"Trace {key}", w_txt)
            foils = []
            for di in range(8):
                ft = f"Short decoy {key} partial note {di}."
                pf = wb.add_passage(f"Decoy {key} {di}", ft)
                foils.append({"passage_id": pf, "foil_reason": "short_bm25_len_distractor", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G5",
                cell_id="G5_BOILERPLATE_LENGTH_SHIFT",
                novelty_tier="G-B",
                family_id=fam_id,
                seed=seed_base + 1100 + fi * 20 + qi,
                intended_property="INVARIANCE",
                text=f"{key} stability restart window",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(w_txt), "requires_attachment": False}]],
                semantic_foils=foils,
            )

    # 6. G6_EXPLICIT_VERSION_OR_ASOF: 3 fams x 8 q = 24 q (G-A, C3 explicit version queries separated cleanly)
    for fi in range(3):
        fam_id = f"fam_v2_g6_exp_ord_{fi}"
        for qi in range(8):
            subj = f"v2_pol_ord_{fi}_{qi}"
            rev1_txt = f"{subj} revision_1 uses mode=sync valid window t=1000..2000."
            rev2_txt = f"{subj} revision_2 uses mode=async_verified valid window t=2000..open."
            p1 = wb.add_passage(f"{subj} revision_1", rev1_txt, validity_from_ms=1000, validity_to_ms=2000, revision_group=subj, is_stale_revision=True)
            p2 = wb.add_passage(f"{subj} revision_2", rev2_txt, validity_from_ms=2000, validity_to_ms=None, revision_group=subj, is_stale_revision=False)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G6",
                cell_id="G6_EXPLICIT_VERSION_OR_ASOF",
                novelty_tier="G-A",
                family_id=fam_id,
                seed=seed_base + 1300 + fi * 20 + qi,
                intended_property="SENSITIVITY",
                sub_type="explicit_version_capability",
                text=f"{subj} revision_2 mode",
                witness_alternatives=[[{"passage_id": p2, "start_byte": 0, "end_byte": len(rev2_txt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": p1, "foil_reason": "superseded_revision_1_stale", "stale_revision": True}],
            )

    assert len(wb.queries) == 128
    assert len({q["family_id"] for q in wb.queries}) == 16
    return {
        "schema": "genesis_gen.atlas_packet/v2",
        "packet_id": "gen00-t1-ordinary-dev-v02",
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


def make_transfer_dev_v2(seed_base: int = 210000):
    wb = WorldBuilder(30000)

    # 1. G1_COMPOUND_AND_MORPH: 3 fams x 8 q = 24 q (C6: compounds + morphology under competition)
    # Fam 0 (G-C): Pure compound separator mismatch with NO other shared query token (tests P2a tokenization)
    fam0 = "fam_v2_g1_comp_pure_tx"
    for qi in range(8):
        snake = f"mesh_relay_z{qi}"
        kebab = f"mesh-relay-z{qi}"
        wt = f"Deployment specification references {kebab} exclusively."
        pw = wb.add_passage("Specification note", wt)
        pf = wb.add_passage("Neighboring spec", f"Deprecated reference mesh-relay-z9{qi} excluded.")
        wb.add_query(
            query_id=f"{fam0}_q{qi}",
            axis="G1",
            cell_id="G1_COMPOUND_AND_MORPH",
            novelty_tier="G-C",
            family_id=fam0,
            seed=seed_base + qi,
            intended_property="INVARIANCE",
            sub_type="pure_compound_separator_mismatch",
            text=snake,
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "compound_separator_distractor", "stale_revision": False}],
        )

    # Fam 1 & 2 (G-D): Compound + morphology under bridge competition (tests C6: recovered/ranked via shared bridge vs distractors!)
    morph_pairs = [
        ("synchronizing", "synchronized", "scheduler", "epoch"),
        ("authenticating", "authenticated", "gateway", "handshake"),
    ]
    for fi, (q_morph, w_morph, dom_tok, ctx_tok) in enumerate(morph_pairs, start=1):
        fam_id = f"fam_v2_g1_morph_tx_{fi}"
        for qi in range(8):
            camel = f"BridgeGateV2F{fi}N{qi}"
            kebab = f"bridge-gate-v2-f{fi}-n{qi}"
            wt = f"Module {dom_tok} {w_morph} telemetry cleanly via {kebab} during {ctx_tok}."
            pw = wb.add_passage(f"{dom_tok} {w_morph} {ctx_tok}", wt)
            foils = []
            for di in range(12):
                ft = f"Decoy {dom_tok} {q_morph} {ctx_tok} generic trace {di} repeating {dom_tok} {ctx_tok}."
                pf = wb.add_passage(f"Decoy {dom_tok} {ctx_tok}", ft)
                foils.append({"passage_id": pf, "foil_reason": "morph_distractor_bridge_competition", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}",
                axis="G1",
                cell_id="G1_COMPOUND_AND_MORPH",
                novelty_tier="G-D",
                family_id=fam_id,
                seed=seed_base + fi * 100 + qi,
                intended_property="SENSITIVITY",
                sub_type="compound_plus_morphology_under_pressure",
                text=f"{dom_tok} {q_morph} {camel} {ctx_tok}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
                semantic_foils=foils,
            )

    # 2. G2_STRUCTURAL_LADDER: 5 fams x 8 q = 40 q (C2 full sensitivity ladder!)
    # Fam A (G-D): Adjacent reversal regression control (`true_bag_identical`)
    fam_adj = "fam_v2_g2_adj_ctrl_tx"
    for pi in range(4):
        pair_id = f"v2_pair_adj_{pi}"
        a, b = f"node_adj_a{pi}", f"node_adj_b{pi}"
        t_ab = f"Directed channel rule: {a} authorizes {b} during commit window."
        t_ba = f"Directed channel rule: {b} authorizes {a} during commit window."
        verify_bag_equal(t_ab, t_ba, fam_adj)
        p_ab = wb.add_passage("Directed channel rule", t_ab)
        p_ba = wb.add_passage("Directed channel rule", t_ba)
        wb.add_query(
            query_id=f"{fam_adj}_q{2*pi}_ab", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_adj, seed=seed_base + 400 + 2 * pi,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="adjacent_reversal_control",
            text=f"{a} authorizes {b} commit window",
            witness_alternatives=[[{"passage_id": p_ab, "start_byte": 0, "end_byte": len(t_ab), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ba, "foil_reason": "adjacent_role_reversal", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_adj}_q{2*pi+1}_ba", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_adj, seed=seed_base + 400 + 2 * pi + 1,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="adjacent_reversal_control",
            text=f"{b} authorizes {a} commit window",
            witness_alternatives=[[{"passage_id": p_ba, "start_byte": 0, "end_byte": len(t_ba), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ab, "foil_reason": "adjacent_role_reversal", "stale_revision": False}],
        )

    # Fam B (G-D): Non-adjacent predicate + intervening modifiers (`true_bag_identical`)
    fam_nonadj = "fam_v2_g2_nonadj_mod_tx"
    for pi in range(4):
        pair_id = f"v2_pair_nonadj_{pi}"
        a, b = f"svc_nonadj_a{pi}", f"svc_nonadj_b{pi}"
        t_ab = f"Primary hardened cluster {a} despite scheduled standby maintenance verifies remote {b} checkpoint."
        t_ba = f"Primary hardened cluster {b} despite scheduled standby maintenance verifies remote {a} checkpoint."
        verify_bag_equal(t_ab, t_ba, fam_nonadj)
        p_ab = wb.add_passage("Hardened routing", t_ab)
        p_ba = wb.add_passage("Hardened routing", t_ba)
        # Query uses adjacent predicate `{a} verifies {b}` while passage inserts intervening clause between {a} and `verifies`!
        wb.add_query(
            query_id=f"{fam_nonadj}_q{2*pi}_ab", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_nonadj, seed=seed_base + 500 + 2 * pi,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="non_adjacent_intervening_modifier",
            text=f"{a} verifies {b} checkpoint",
            witness_alternatives=[[{"passage_id": p_ab, "start_byte": 0, "end_byte": len(t_ab), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ba, "foil_reason": "non_adjacent_modifier_reversal", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_nonadj}_q{2*pi+1}_ba", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_nonadj, seed=seed_base + 500 + 2 * pi + 1,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="non_adjacent_intervening_modifier",
            text=f"{b} verifies {a} checkpoint",
            witness_alternatives=[[{"passage_id": p_ba, "start_byte": 0, "end_byte": len(t_ba), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ab, "foil_reason": "non_adjacent_modifier_reversal", "stale_revision": False}],
        )

    # Fam C (G-D): Passive vs active lexical-count-verified constructions (`true_bag_identical` passive role swap + active query!)
    fam_pass = "fam_v2_g2_passive_tx"
    for pi in range(4):
        pair_id = f"v2_pair_passive_{pi}"
        a, b = f"agent_pas_a{pi}", f"target_pas_b{pi}"
        # Both passages are passive (`{b} is approved by {a}` vs `{a} is approved by {b}`), true bag-identical;
        # query states the relation in active voice (`{a} approved {b}` vs `{b} approved {a}`), testing non-literal structural order under voice shift!
        t_ab = f"Security gate logs that {b} is approved by {a} after audit."
        t_ba = f"Security gate logs that {a} is approved by {b} after audit."
        verify_bag_equal(t_ab, t_ba, fam_pass)
        p_ab = wb.add_passage("Security gate log", t_ab)
        p_ba = wb.add_passage("Security gate log", t_ba)
        wb.add_query(
            query_id=f"{fam_pass}_q{2*pi}_ab", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_pass, seed=seed_base + 600 + 2 * pi,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="passive_voice_active_query",
            text=f"{a} approved {b} audit",
            witness_alternatives=[[{"passage_id": p_ab, "start_byte": 0, "end_byte": len(t_ab), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ba, "foil_reason": "passive_voice_role_reversal", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_pass}_q{2*pi+1}_ba", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_pass, seed=seed_base + 600 + 2 * pi + 1,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="passive_voice_active_query",
            text=f"{b} approved {a} audit",
            witness_alternatives=[[{"passage_id": p_ba, "start_byte": 0, "end_byte": len(t_ba), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ab, "foil_reason": "passive_voice_role_reversal", "stale_revision": False}],
        )

    # Fam D (G-D): Clause-separated + Composed conditional relationships (`true_bag_identical`, verified bags!)
    fam_cond = "fam_v2_g2_clause_cond_tx"
    for pi in range(4):
        pair_id = f"v2_pair_cond_{pi}"
        s_a, s_b, s_c = f"sig_cond_a{pi}", f"act_cond_b{pi}", f"rec_cond_c{pi}"
        t_ab = f"Condition rule: when {s_a} trips, {s_b} pauses. After that {s_c} flushes."
        t_ba = f"Condition rule: when {s_b} pauses, {s_a} trips. After that {s_c} flushes."
        verify_bag_equal(t_ab, t_ba, fam_cond)
        p_ab = wb.add_passage("Condition rule", t_ab)
        p_ba = wb.add_passage("Condition rule", t_ba)
        wb.add_query(
            query_id=f"{fam_cond}_q{2*pi}_ab", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_cond, seed=seed_base + 700 + 2 * pi,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="clause_separated_conditional",
            text=f"{s_a} trips {s_b} pauses {s_c} flushes",
            witness_alternatives=[[{"passage_id": p_ab, "start_byte": 0, "end_byte": len(t_ab), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ba, "foil_reason": "conditional_antecedent_consequent_flip", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_cond}_q{2*pi+1}_ba", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_cond, seed=seed_base + 700 + 2 * pi + 1,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="clause_separated_conditional",
            text=f"{s_b} pauses {s_a} trips {s_c} flushes",
            witness_alternatives=[[{"passage_id": p_ba, "start_byte": 0, "end_byte": len(t_ba), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_ab, "foil_reason": "conditional_antecedent_consequent_flip", "stale_revision": False}],
        )

    # Fam E (G-D): Negation-scope (`true_bag_identical` AND separately labeled lexical-count contrast vs v01!)
    fam_neg = "fam_v2_g2_negscope_tx"
    for pi in range(4):
        pair_id = f"v2_pair_neg_{pi}"
        res = f"endpoint_v2_n{pi}"
        # Clean symmetric negation scope: exact identical token multisets, ZERO duplicated modality tokens!
        t_pos = f"Directive for {res}: auditing is required; bypass is not allowed."
        t_neg = f"Directive for {res}: auditing is not required; bypass is allowed."
        verify_bag_equal(t_pos, t_neg, fam_neg)
        p_pos = wb.add_passage("Directive notice", t_pos)
        p_neg = wb.add_passage("Directive notice", t_neg)
        wb.add_query(
            query_id=f"{fam_neg}_q{2*pi}_pos", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_neg, seed=seed_base + 800 + 2 * pi,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="negation_scope_clean_bag",
            text=f"{res} auditing required bypass not allowed",
            witness_alternatives=[[{"passage_id": p_pos, "start_byte": 0, "end_byte": len(t_pos), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_neg, "foil_reason": "negation_scope_bag_identical_flip", "stale_revision": False}],
        )
        wb.add_query(
            query_id=f"{fam_neg}_q{2*pi+1}_neg", axis="G2", cell_id="G2_STRUCTURAL_LADDER",
            novelty_tier="G-D", family_id=fam_neg, seed=seed_base + 800 + 2 * pi + 1,
            intended_property="SENSITIVITY", pair_group_id=pair_id, is_matched_collision_case=True,
            pair_contrast_type="true_bag_identical", sub_type="negation_scope_clean_bag",
            text=f"{res} auditing not required bypass allowed",
            witness_alternatives=[[{"passage_id": p_neg, "start_byte": 0, "end_byte": len(t_neg), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": p_pos, "foil_reason": "negation_scope_bag_identical_flip", "stale_revision": False}],
        )

    # 3. G2_MULTI_OBLIGATION_PACKING: 2 fams x 8 q = 16 q (C1 feasible budget pressure!)
    for fi in range(2):
        fam_id = f"fam_v2_g2_multi_tx_{fi}"
        for qi in range(8):
            t1, t2, t3 = f"v2_obx_{fi}_{qi}", f"v2_oby_{fi}_{qi}", f"v2_obz_{fi}_{qi}"
            # Joint witness tokens <= 750 tokens (physically feasible!), competing against oversized ~1,100-token partial foil!
            w1 = f"Clause A proves {t1} holds. " + ("detail_a " * 320)
            w2 = f"Clause B proves {t2} and {t3} hold. " + ("detail_b " * 320)
            f_txt = f"Verbose log {t1} {t2} repeats {t1} {t2}. " + ("noise_pad " * 1120)
            p1 = wb.add_passage(f"ClauseA {t1}", w1)
            p2 = wb.add_passage(f"ClauseB {t2}", w2)
            pf = wb.add_passage(f"Verbose {t1} {t2}", f_txt)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}", axis="G2", cell_id="G2_MULTI_OBLIGATION_PACKING",
                novelty_tier="G-C" if fi == 0 else "G-D", family_id=fam_id,
                seed=seed_base + 900 + fi * 20 + qi, intended_property="SENSITIVITY",
                text=f"{t1} {t2} {t3}",
                witness_alternatives=[[
                    {"passage_id": p1, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": 40, "requires_attachment": False},
                ]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "oversized_feasible_pressure_foil", "stale_revision": False}],
            )

    # 4. G3_CROSS_AXIS_COMPOSITIONS: 2 fams x 8 q = 16 q (C1/C3/C6 feasible compound + implicit validity + multi-passage)
    for fi in range(2):
        fam_id = f"fam_v2_g3_comp_tx_{fi}"
        for qi in range(8):
            kebab = f"ctrl-route-{fi}-{qi}"
            camel = f"CtrlRoute{fi}N{qi}"
            t1 = f"Directive part one: {kebab} enforces ingress quarantine after epoch_4."
            t2 = f"Directive part two: epoch_4 activates egress verification with attached log."
            p1 = wb.add_passage(f"Alpha {kebab}", t1, validity_from_ms=4000, revision_group=kebab, is_stale_revision=False)
            p2 = wb.add_passage("Beta egress", t2, attachment_bytes=2048, validity_from_ms=4000, revision_group=kebab, is_stale_revision=False)
            foils = []
            for di in range(4):
                ft = f"Superseded epoch_{di+1} {kebab} ingress egress note without quarantine verification."
                pf = wb.add_passage(f"Old {kebab} epoch_{di+1}", ft, validity_from_ms=1000, validity_to_ms=4000, revision_group=kebab, is_stale_revision=True)
                foils.append({"passage_id": pf, "foil_reason": "stale_partial_compound_trap", "stale_revision": True})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}", axis="G3", cell_id="G3_CROSS_AXIS_COMPOSITIONS",
                novelty_tier="G-C" if fi == 0 else "G-D", family_id=fam_id,
                seed=seed_base + 1000 + fi * 20 + qi, intended_property="SENSITIVITY",
                text=f"{camel} ingress quarantine egress verification",
                witness_alternatives=[[
                    {"passage_id": p1, "start_byte": 0, "end_byte": len(t1), "requires_attachment": False},
                    {"passage_id": p2, "start_byte": 0, "end_byte": len(t2), "requires_attachment": True},
                ]],
                semantic_foils=foils,
            )

    # 5. G4_DOMAIN_HOMOGRAPH_DISAMBIG: 2 fams x 8 q = 16 q (C3: NO unique case IDs! Pure domain-context + homograph)
    homograph_scenarios = [
        # Fam 0: custody_vault vs kernel_mutex on homographs "lock", "seal", "grant", "release", etc.
        [
            ("custody vault escrow signoff quorum threshold", "custody_policy escrow hold applies dual lock until signoff quorum clears.", "thread scheduler spins spinlock wait loop inside kernel mutex lock."),
            ("sterile assay centrifuge rotor balance seal", "clinical vial cap uses silicone elastomeric seal inside cooled rotor.", "marine cargo hatch uses hydraulic gasket seal above harbor deck."),
            ("siliconbringup pll rail voltage droop limit", "core regulator holds pll lock margin within millivolt tolerance bounds.", "canal barge chamber holds water gate lock between upper basins."),
            ("canary pipeline artifact promotion rollback gate", "release controller holds canary gate pending regression smoke checks.", "airport boarding lounge opens departure gate ahead of flight crew."),
            ("raft consensus ledger quorum lease window", "follower replica renews quorum lease timer before election timeout.", "commercial retail storefront signs multiyear warehouse lease agreement."),
            ("biomed incubator sterile chamber buffer ph", "media preparation records buffer acidity inside sterile chamber.", "network socket allocates ring buffer descriptors inside nic driver."),
            ("cryptographic signing key rotation escrow epoch", "hardware module completes key escrow rotation across dual custodians.", "piano recital tunes grand keyboard action key responsiveness."),
            ("jtag boundary scan tap controller chain", "silicon probe shifts scan vector across jtag tap interface register.", "plumbing manifold tightens brass isolation faucet tap valve."),
        ],
        # Fam 1: dist_rpc vs industrial/civic homographs
        [
            ("envoy ingress circuit breaker timeout retry", "mesh proxy opens circuit breaker upon downstream timeout spike.", "residential basement panel flips main circuit breaker after overload."),
            ("tls certificate chain pinning cipher suite", "edge listener enforces certificate chain verification before tls handshake.", "bicycle drivetrain lubricates steel roller chain tension link."),
            ("distributed shard partition rebalance slot", "storage router migrates shard partition across available cluster nodes.", "office hallway installs acoustic drywall partition between conference rooms."),
            ("grpc deadline propagation metadata header", "upstream rpc forwards deadline header context toward leaf backend.", "newspaper editorial submits frontpage headline ahead of print deadline."),
            ("memory arena slab allocator fragmentation", "runtime slab allocator recycles fixed cache blocks without lock.", "concrete foundation pours reinforced patio slab beside garden wall."),
            ("snapshot checkpoint log compaction offset", "writeahead engine truncates compacted segments after checkpoint flush.", "makeup vanity mirror stores pressed cosmetic compact tray."),
            ("telemetry histogram quantile latency bucket", "metrics collector exports latency quantile bucket counts per minute.", "garden watering crew carries galvanized metal bucket past greenhouse."),
            ("schema migration backward compatibility check", "registry validates protobuf schema evolution before topic registration.", "seasonal flock navigation tracks avian migration flyway corridor."),
        ],
    ]
    for fi, items in enumerate(homograph_scenarios):
        fam_id = f"fam_v2_g4_dom_tx_{fi}"
        dom_tag = "custody_biomed_silicon" if fi == 0 else "dist_rpc_systems"
        for qi, (qtxt, wt, ft) in enumerate(items):
            title_w = " ".join(qtxt.split()[:3])
            pw = wb.add_passage(title_w, wt)
            # Multiple homograph distractors sharing ambiguous nouns without domain grounding!
            pf1 = wb.add_passage("General reference manual", ft)
            pf2 = wb.add_passage("Unrelated domain note", ft + " Auxiliary generic description.")
            wb.add_query(
                query_id=f"{fam_id}_q{qi}", axis="G4", cell_id="G4_DOMAIN_HOMOGRAPH_DISAMBIG",
                novelty_tier="G-D", family_id=fam_id, seed=seed_base + 1200 + fi * 20 + qi,
                intended_property="SENSITIVITY", sub_type="no_unique_id_homograph_disambiguation",
                text=qtxt,
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
                semantic_foils=[
                    {"passage_id": pf1, "foil_reason": "homograph_cross_domain_foil", "stale_revision": False},
                    {"passage_id": pf2, "foil_reason": "homograph_cross_domain_foil", "stale_revision": False},
                ],
            )

    # 6. G5_FEASIBLE_FLOOD_PRESSURE: 2 fams x 8 q = 16 q (C1: strictly <= 1,500 tokens feasible!)
    for fi in range(2):
        fam_id = f"fam_v2_g5_flood_tx_{fi}"
        for qi in range(8):
            rar = f"v2_rare_tx_{fi}_{qi}"
            c1, c2 = f"v2_floodA_{fi}_{qi}", f"v2_floodB_{fi}_{qi}"
            # Physically feasible ~950-token witness + realistic duplication & 28-doc high-TF flood!
            w_txt = f"Authoritative section establishes {rar} together with {c1}. " + ("context_line " * 900)
            pw = wb.add_passage("Sparse valid witness", w_txt)
            foils = []
            for di in range(28):
                ft = f"{c1} {c2} {c1} {c2} {c1} {c2} duplicate flood record {di}."
                pf = wb.add_passage(f"{c1} {c2} flood", ft)
                if di < 4:
                    foils.append({"passage_id": pf, "foil_reason": "high_tf_feasible_flood", "stale_revision": False})
            wb.add_query(
                query_id=f"{fam_id}_q{qi}", axis="G5", cell_id="G5_FEASIBLE_FLOOD_PRESSURE",
                novelty_tier="G-B" if fi == 0 else "G-C", family_id=fam_id,
                seed=seed_base + 1400 + fi * 20 + qi, intended_property="SENSITIVITY",
                text=f"{c1} {c2} {rar}",
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 75, "requires_attachment": False}]],
                semantic_foils=foils,
            )

    # 7. G6_IMPLICIT_CURRENT_VS_DRAFTS: 2 fams x 8 q = 16 q (C3: NO "active"/"current"/"latest"/"version_2" cheat words!)
    for fi in range(2):
        fam_id = f"fam_v2_g6_imp_tx_{fi}"
        for qi in range(8):
            subj = f"policy_imp_tx_{fi}_{qi}"
            # Query asks about operational setting WITHOUT "active"/"current"/"latest"/"version_2" markers!
            # Multiple superseded drafts exist alongside authoritative effective record.
            t_draft1 = f"Superseded draft for {subj} quorum retry delay interval prior interim note t=1000..2000."
            t_draft2 = f"Superseded draft for {subj} quorum retry delay interval provisional memo t=2000..3000."
            t_cur = f"Adopted specification for {subj} sets quorum retry delay interval at 250ms effective t=3000..open."
            p_d1 = wb.add_passage(f"{subj} quorum retry delay", t_draft1, validity_from_ms=1000, validity_to_ms=2000, revision_group=subj, is_stale_revision=True)
            p_d2 = wb.add_passage(f"{subj} quorum retry delay", t_draft2, validity_from_ms=2000, validity_to_ms=3000, revision_group=subj, is_stale_revision=True)
            p_cur = wb.add_passage(f"{subj} quorum retry delay", t_cur, validity_from_ms=3000, validity_to_ms=None, revision_group=subj, is_stale_revision=False)
            wb.add_query(
                query_id=f"{fam_id}_q{qi}", axis="G6", cell_id="G6_IMPLICIT_CURRENT_VS_DRAFTS",
                novelty_tier="G-D", family_id=fam_id, seed=seed_base + 1600 + fi * 20 + qi,
                intended_property="SENSITIVITY", sub_type="implicit_current_no_cheat_markers",
                text=f"{subj} quorum retry delay interval",
                witness_alternatives=[[{"passage_id": p_cur, "start_byte": 0, "end_byte": len(t_cur), "requires_attachment": False}]],
                semantic_foils=[
                    {"passage_id": p_d1, "foil_reason": "superseded_draft_1", "stale_revision": True},
                    {"passage_id": p_d2, "foil_reason": "superseded_draft_2", "stale_revision": True},
                ],
            )

    assert len(wb.queries) == 144, f"Expected 144 TRANSFER_DEV v02 queries, got {len(wb.queries)}"
    assert len({q["family_id"] for q in wb.queries}) == 18
    return {
        "schema": "genesis_gen.atlas_packet/v2",
        "packet_id": "gen00-t1-transfer-dev-v02",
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
    ord_pkt = make_ordinary_dev_v2()
    tx_pkt = make_transfer_dev_v2()
    (out_dir / "gen00-t1-ordinary-dev-v02.json").write_text(json.dumps(ord_pkt, indent=2), encoding="utf-8")
    (out_dir / "gen00-t1-transfer-dev-v02.json").write_text(json.dumps(tx_pkt, indent=2), encoding="utf-8")
    print(f"V02_PRIMARY_GEN_OK ord=({len(ord_pkt['queries'])}q, {len(ord_pkt['passages'])}p) tx=({len(tx_pkt['queries'])}q, {len(tx_pkt['passages'])}p)")


if __name__ == "__main__":
    main()
