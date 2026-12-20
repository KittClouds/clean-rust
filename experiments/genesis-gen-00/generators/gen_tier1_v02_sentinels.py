"""GEN-00 Calibration v02 — Separate Calibration Sentinels + Unobservable/Insufficient Diagnostic Strata.

Constructs:
  1. `gen00-t1-sentinels-v02.json`: 8 sentinel families (32 queries) exercising A1, A2, A4, P1, P2, P3, P4 (depth 32 pure rank), and P5 (greedy pack starvation / dual rescue) with independently specified expected classifications.
  2. `gen00-t1-diag-unobservable-v02.json`: 5 diagnostic families (40 queries) separating 24 zero-overlap answerable queries (disjoint paraphrases, zero repeated queries) and 16 corpus-insufficient (A2) queries from observable generalization gaps (C4).
"""

import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True


class PacketBuilder:
    def __init__(self, start_id: int):
        self.next_id = start_id
        self.passages = []
        self.queries = []

    def add_passage(self, title: str, text: str, attachment_bytes: int = 0, is_stale_revision: bool = False) -> int:
        pid = self.next_id
        self.next_id += 1
        self.passages.append({
            "id": pid,
            "title": title,
            "text": text,
            "attachment_bytes": attachment_bytes,
            "is_stale_revision": is_stale_revision,
        })
        return pid

    def add_query(self, **kwargs):
        self.queries.append(kwargs)


def build_sentinels():
    pb = PacketBuilder(60000)

    # 1. S_A1_ADMISSION (2 q) -> A1QueryAdmissionRejected
    p_a1 = pb.add_passage("Sentinel admission doc", "Admission target beacon nominal.")
    pb.add_query(
        query_id="sent_a1_empty",
        axis="G1",
        cell_id="SENTINEL_A1",
        novelty_tier="SENTINEL",
        family_id="fam_sent_a1",
        seed=70001,
        intended_property="SENTINEL",
        sentinel_role="A1_EMPTY_QUERY",
        expected_status="A1QueryAdmissionRejected",
        text="",
        witness_alternatives=[[{"passage_id": p_a1, "start_byte": 0, "end_byte": 15, "requires_attachment": False}]],
    )
    pb.add_query(
        query_id="sent_a1_toolarge",
        axis="G1",
        cell_id="SENTINEL_A1",
        novelty_tier="SENTINEL",
        family_id="fam_sent_a1",
        seed=70002,
        intended_property="SENTINEL",
        sentinel_role="A1_QUERY_TOO_LARGE_35TOK",
        expected_status="A1QueryAdmissionRejected",
        text=" ".join(f"qtok_{i}" for i in range(35)),
        witness_alternatives=[[{"passage_id": p_a1, "start_byte": 0, "end_byte": 15, "requires_attachment": False}]],
    )

    # 2. S_A2_INSUFFICIENT (4 q) -> A2CorpusAbsentInsufficient
    for i in range(4):
        pd = pb.add_passage(f"Incomplete record {i}", f"Sentinel insufficient anchor_{i} records partial precheck without conclusion.")
        pb.add_query(
            query_id=f"sent_a2_insuff_{i}",
            axis="G3",
            cell_id="SENTINEL_A2",
            novelty_tier="SENTINEL",
            family_id="fam_sent_a2",
            seed=70010 + i,
            intended_property="SENTINEL",
            sentinel_role="A2_CORPUS_INSUFFICIENT",
            expected_status="A2CorpusAbsentInsufficient",
            outcome_insufficient=True,
            text=f"anchor_{i} precheck final verdict certificate",
            witness_alternatives=[],
            semantic_foils=[{"passage_id": pd, "foil_reason": "insufficient_partial_context", "stale_revision": False}],
        )

    # 3. S_A4_PHYSICAL_INFEASIBLE (4 q) -> A4EvidenceBudgetInfeasible
    for i in range(2):
        big_bytes = f"Sentinel byte_infeasible_{i} witness. " + ("x" * 34000)
        p_big = pb.add_passage(f"Byte infeasible {i}", big_bytes)
        pb.add_query(
            query_id=f"sent_a4_bytes_{i}",
            axis="G5",
            cell_id="SENTINEL_A4",
            novelty_tier="SENTINEL",
            family_id="fam_sent_a4",
            seed=70020 + i,
            intended_property="SENTINEL",
            sentinel_role="A4_BYTE_BUDGET_INFEASIBLE",
            expected_status="A4EvidenceBudgetInfeasible",
            text=f"byte_infeasible_{i} witness",
            witness_alternatives=[[{"passage_id": p_big, "start_byte": 0, "end_byte": 32, "requires_attachment": False}]],
        )
    for i in range(2):
        # < 32,768 bytes (~9,500 bytes), > 1,500 tokens (~1,750 tokens)
        big_toks = f"Sentinel token_infeasible_{i} witness. " + ("tok " * 1750)
        p_tok = pb.add_passage(f"Tok infeasible {i}", big_toks)
        pb.add_query(
            query_id=f"sent_a4_tokens_{i}",
            axis="G5",
            cell_id="SENTINEL_A4",
            novelty_tier="SENTINEL",
            family_id="fam_sent_a4",
            seed=70025 + i,
            intended_property="SENTINEL",
            sentinel_role="A4_TOKEN_BUDGET_INFEASIBLE",
            expected_status="A4EvidenceBudgetInfeasible",
            text=f"token_infeasible_{i} witness",
            witness_alternatives=[[{"passage_id": p_tok, "start_byte": 0, "end_byte": 32, "requires_attachment": False}]],
        )

    # 4. S_P1_ZERO_OVERLAP (4 q) -> P1LexicalObservabilityCeiling (no bridge!)
    p1_pairs = [
        ("halting gradient descent loops", "stopping parameter update iterations"),
        ("pruning orphaned snapshot leaves", "trimming unreferenced backup nodes"),
        ("throttling sudden ingress bursts", "capping rapid incoming spikes"),
        ("sealing audited vault manifests", "locking verified storage ledgers"),
    ]
    for i, (qt, wt) in enumerate(p1_pairs):
        pw = pb.add_passage("Opaque paraphrase", wt)
        pf = pb.add_passage("Irrelevant preamble", f"Routine sentinel filler index {i}.")
        pb.add_query(
            query_id=f"sent_p1_zero_{i}",
            axis="G1",
            cell_id="SENTINEL_P1",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p1",
            seed=70030 + i,
            intended_property="SENTINEL",
            sentinel_role="P1_ZERO_OVERLAP_NO_BRIDGE",
            expected_status="P1LexicalObservabilityCeiling",
            is_zero_overlap_control=True,
            text=qt,
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "unrelated_sentinel", "stale_revision": False}],
        )

    # 5. S_P2_REP_AND_TOK (4 q) -> P2RepresentationOrTokenizationFailure
    # 5a: 2 FullRepCollision pairs (foil inserted BEFORE witness so DocumentId ASC puts foil first; oversized ~1250 tok foil + 400 tok witness so greedy fails & full_rep_collision=True!)
    for i in range(2):
        ident = f"identfullrep_{i}"
        pad = " padterm" * 1240
        txt = f"Exact representation stream {ident}.{pad}"
        pf = pb.add_passage(f"Same {ident}", txt)
        pw = pb.add_passage(f"Same {ident}", txt)
        pb.add_query(
            query_id=f"sent_p2_fullrep_{i}",
            axis="G2",
            cell_id="SENTINEL_P2",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p2",
            seed=70040 + i,
            intended_property="SENTINEL",
            sentinel_role="P2C_FULL_REP_COLLISION",
            expected_status="P2RepresentationOrTokenizationFailure",
            is_matched_collision_case=True,
            text=f"{ident} padterm",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 40, "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "identical_phi_qps_tie_eviction", "stale_revision": False}],
        )
    # 5b: 2 pure tokenization split P2a pairs (camelCase vs hyphen/snake with NO other shared query word)
    for i in range(2):
        snake = f"alpha_router_x{i}"
        kebab = f"alpha-router-x{i}"
        wt = f"Diagnostic target: {kebab}."
        pw = pb.add_passage("Kebab only", wt)
        pb.add_query(
            query_id=f"sent_p2_toksplit_{i}",
            axis="G1",
            cell_id="SENTINEL_P2",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p2",
            seed=70045 + i,
            intended_property="SENTINEL",
            sentinel_role="P2A_COMPOUND_SPLIT",
            expected_status="P2RepresentationOrTokenizationFailure",
            text=snake,
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
        )

    # 6. S_P3_ACQUISITION_CUTOFF (4 q) -> P3AcquisitionOrCandidateRecallFailure
    # 6a: 2 coverage-floor kills (1 matching token + 6 OOV -> coverage = 1/7 < 0.2)
    for i in range(2):
        key = f"covkill_anchor_{i}"
        pw = pb.add_passage("Coverage target", f"Single overlap {key} inside target record.")
        pb.add_query(
            query_id=f"sent_p3_covfloor_{i}",
            axis="G5",
            cell_id="SENTINEL_P3",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p3",
            seed=70050 + i,
            intended_property="SENTINEL",
            sentinel_role="P3A_COVERAGE_FLOOR_DEATH",
            expected_status="P3AcquisitionOrCandidateRecallFailure",
            text=f"{key} oov_a_{i} oov_b_{i} oov_c_{i} oov_d_{i} oov_e_{i}",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 30, "requires_attachment": False}]],
        )
    # 6b: 2 menu depth-24 cutoffs (witness buried behind 30 higher-scoring distractors -> rank 31)
    for i in range(2):
        topic = f"depthcut_topic_{i}"
        rare = f"depthcut_sub_{i}"
        pw = pb.add_passage("Buried", f"Isolated note {rare} only.")
        foils = []
        for d in range(30):
            pf = pb.add_passage(f"{topic} {rare}", f"{topic} {rare} {topic} {rare} high rank decoy {d}.")
            if d < 3:
                foils.append({"passage_id": pf, "foil_reason": "menu_depth_cutoff_decoy", "stale_revision": False})
        pb.add_query(
            query_id=f"sent_p3_depth24_{i}",
            axis="G5",
            cell_id="SENTINEL_P3",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p3",
            seed=70055 + i,
            intended_property="SENTINEL",
            sentinel_role="P3D_MENU_DEPTH_24_CUTOFF",
            expected_status="P3AcquisitionOrCandidateRecallFailure",
            text=f"{topic} {rare}",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 20, "requires_attachment": False}]],
            semantic_foils=foils,
        )

    # 7. S_P4_PURE_RANKING_DEPTH32 (4 q) -> P4RankingFailure at depth=32 (`cf_rank_rescue=true, cf_pack_rescue=false`!)
    # Witness sits at rank ~27 (outside selected[..24] yet inside menu@32!).
    for i in range(4):
        topic = f"p4rank_topic_{i}"
        sub = f"p4rank_sub_{i}"
        # 26 distractors match BOTH title & body repeatedly -> ranks 1..26 cleanly! Witness has weak single body hit -> rank 27!
        foils = []
        for d in range(26):
            pf = pb.add_passage(f"{topic} {sub}", f"{topic} {sub} {topic} {sub} decoy_{d}.")
            if d < 3:
                foils.append({"passage_id": pf, "foil_reason": "outranks_witness_beyond_24", "stale_revision": False})
        pw = pb.add_passage("Unweighted note", f"Context includes {sub} amidst filler text " + ("bgword " * 80))
        pb.add_query(
            query_id=f"sent_p4_rank32_{i}",
            axis="G5",
            cell_id="SENTINEL_P4",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p4",
            seed=70060 + i,
            intended_property="SENTINEL",
            sentinel_role="P4_PURE_RANK_RESCUE_AT_DEPTH32",
            expected_status="P4RankingFailure",
            expected_cf_rank_rescue=True,
            expected_cf_pack_rescue=False,
            text=f"{topic} {sub}",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 40, "requires_attachment": False}]],
            semantic_foils=foils,
        )

    # 8. S_P5_PACK_STARVATION (6 q) -> P5PackingFailure (`cf_pack_rescue=true, cf_rank_rescue=true`, dual rescue!)
    # Rank-1 foil matches all 3 query tokens in BOTH weighted title (2.0x) and body with ~1,250 tokens -> outscores
    # Rank-2 true witness (380 tokens, body match only). Greedy packs Rank-1 (1,250 tok), leaving 250 < 380 tokens!
    for i in range(6):
        c1, c2, c3 = f"p5_sigA_{i}", f"p5_sigB_{i}", f"p5_sigC_{i}"
        foil_txt = f"{c1} {c2} {c3} {c1} {c2} {c3} verbose decoy " + ("fill " * 1240)
        pf = pb.add_passage(f"{c1} {c2} {c3}", foil_txt)
        w_txt = f"Complete verified answer {c1} {c2} {c3}. " + ("spec " * 370)
        pw = pb.add_passage("Record note", w_txt)
        pb.add_query(
            query_id=f"sent_p5_pack_{i}",
            axis="G5",
            cell_id="SENTINEL_P5",
            novelty_tier="SENTINEL",
            family_id="fam_sent_p5",
            seed=70070 + i,
            intended_property="SENTINEL",
            sentinel_role="P5_PACKING_STARVATION_DUAL_RESCUE",
            expected_status="P5PackingFailure",
            expected_cf_rank_rescue=True,
            expected_cf_pack_rescue=True,
            text=f"{c1} {c2} {c3}",
            witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": 40, "requires_attachment": False}]],
            semantic_foils=[{"passage_id": pf, "foil_reason": "oversized_rank1_token_starvation", "stale_revision": False}],
        )

    assert len(pb.queries) == 32, f"Expected 32 sentinels, got {len(pb.queries)}"
    return {
        "schema": "genesis_gen.atlas_packet/v2",
        "packet_id": "gen00-t1-sentinels-v02",
        "exposure_status": "CALIBRATION_SENTINEL_V02",
        "depths": [10, 24, 32],
        "primary_depth": 24,
        "item_budget": 24,
        "byte_budget": 32768,
        "token_budget": 1500,
        "multi_field": True,
        "passages": pb.passages,
        "queries": pb.queries,
    }


def build_diag_unobservable():
    """Separates 24 lexically unobservable answerable queries (no repeated query text!) and 16 A2 insufficient queries (C4)."""
    pb = PacketBuilder(65000)

    # 3 distinct families x 8 = 24 unique zero-overlap queries (disjoint concepts, ZERO repeated strings!)
    concepts_24 = [
        # Family 0 (8 unique queries)
        ("detach gradient flow across frozen decoder", "halt error signal inside locked transformer"),
        ("cap transient burst traffic before queue overflow", "throttle incoming load spikes ahead of backlog"),
        ("flush buffered writes prior to node exit", "drain pending changes ahead of server shutdown"),
        ("confirm digest agrees with canonical manifest", "verify checksum matches reference inventory"),
        ("purge expired cache slots automatically", "evict stale memory items periodically"),
        ("quarantine degraded replica outside consensus", "isolate broken shard away from quorum"),
        ("elevate validated build toward canary staging", "promote tested artifact into preview lane"),
        ("compact aged storage chunks densely", "shrink cold archive blocks tightly"),
        # Family 1 (8 unique queries)
        ("suppress oscillatory feedback along actuator link", "dampen resonant vibration through mechanical coupling"),
        ("recalibrate drifting barometer altitude offset", "readjust shifting pressure sensor elevation bias"),
        ("encrypt ephemeral session handshakes cleanly", "cipher shortlived connection negotiations securely"),
        ("defer background compaction until idle window", "postpone maintenance rewriting before quiet period"),
        ("mirror primary ledger across remote region", "replicate main journal onto distant datacenter"),
        ("sanitize malformed unicode control glyphs", "cleanse corrupted character formatting sequences"),
        ("throttle noisy telemetry bursts gracefully", "rate_limit excessive metric floods smoothly"),
        ("revoke compromised signing certificates immediately", "cancel leaked cryptographic credentials promptly"),
        # Family 2 (8 unique queries)
        ("bypass redundant middleware decoding stage", "skip extra proxy parsing step"),
        ("pin critical worker threads onto isolated cores", "bind essential executor tasks over dedicated cpus"),
        ("snapshot consistent database tables atomically", "capture uniform storage state indivisibly"),
        ("escalate persistent hardware parity faults", "forward repeated memory checksum errors"),
        ("hydrate cold standby replicas quickly", "warm inactive backup nodes rapidly"),
        ("trim stale index tombstone segments", "prune old deletion marker blocks"),
        ("align distributed clock drift carefully", "synchronize cluster timer skew precisely"),
        ("split oversized batch payloads evenly", "partition huge request bundles uniformly"),
    ]
    for fi in range(3):
        fam = f"fam_diag_zero_v2_{fi}"
        for qi in range(8):
            qt, wt = concepts_24[fi * 8 + qi]
            pw = pb.add_passage("Paraphrase record", wt)
            pf = pb.add_passage("Generic preamble", f"Diagnostic housekeeping batch_z_{fi}_{qi}.")
            pb.add_query(
                query_id=f"{fam}_q{qi}",
                axis="G1",
                cell_id="DIAG_ZERO_OVERLAP_UNOBSERVABLE",
                novelty_tier="DIAG_UNOBSERVABLE",
                family_id=fam,
                seed=71000 + fi * 20 + qi,
                intended_property="OBSERVABILITY_NEGATIVE_CONTROL",
                is_zero_overlap_control=True,
                text=qt,
                witness_alternatives=[[{"passage_id": pw, "start_byte": 0, "end_byte": len(wt), "requires_attachment": False}]],
                semantic_foils=[{"passage_id": pf, "foil_reason": "unrelated_background", "stale_revision": False}],
            )

    # 2 distinct A2 corpus-insufficient families x 8 = 16 queries (in-domain lexical overlap, missing answer in corpus!)
    for fi in range(2):
        fam = f"fam_diag_a2_insuff_v2_{fi}"
        for qi in range(8):
            anchor = f"missing_spec_d{fi}_c{qi}"
            pd = pb.add_passage(
                f"Draft {anchor}",
                f"Document mentions {anchor} scope and test harness without stating final retention limit or owner signoff.",
            )
            pb.add_query(
                query_id=f"{fam}_q{qi}",
                axis="G3",
                cell_id="DIAG_CORPUS_INSUFFICIENT_A2",
                novelty_tier="DIAG_INSUFFICIENT",
                family_id=fam,
                seed=72000 + fi * 20 + qi,
                intended_property="INSUFFICIENCY_ABSTENTION_CONTROL",
                outcome_insufficient=True,
                text=f"{anchor} final retention limit owner signoff",
                witness_alternatives=[],
                semantic_foils=[{"passage_id": pd, "foil_reason": "insufficient_partial_overlap_only", "stale_revision": False}],
            )

    assert len(pb.queries) == 40
    return {
        "schema": "genesis_gen.atlas_packet/v2",
        "packet_id": "gen00-t1-diag-unobservable-v02",
        "exposure_status": "DIAGNOSTIC_UNOBSERVABLE_CONTROL_V02",
        "depths": [10, 24, 32],
        "primary_depth": 24,
        "item_budget": 24,
        "byte_budget": 32768,
        "token_budget": 1500,
        "multi_field": True,
        "passages": pb.passages,
        "queries": pb.queries,
    }


def main():
    out_dir = Path(r"C:\code land\clean-rust\experiments\genesis-gen-00\data")
    out_dir.mkdir(parents=True, exist_ok=True)
    s_pkt = build_sentinels()
    u_pkt = build_diag_unobservable()
    (out_dir / "gen00-t1-sentinels-v02.json").write_text(json.dumps(s_pkt, indent=2), encoding="utf-8")
    (out_dir / "gen00-t1-diag-unobservable-v02.json").write_text(json.dumps(u_pkt, indent=2), encoding="utf-8")
    print(f"V02_DIAG_SENTINELS_OK sentinels=({len(s_pkt['queries'])}q, {len(s_pkt['passages'])}p) unobs=({len(u_pkt['queries'])}q, {len(u_pkt['passages'])}p)")


if __name__ == "__main__":
    main()
