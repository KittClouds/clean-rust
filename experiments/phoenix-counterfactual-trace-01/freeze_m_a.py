"""Milestone A: Freeze investigation contract and counterfactual fixtures BEFORE execution."""
import hashlib
import json
import pathlib
import sys

sys.dont_write_bytecode = True

ROOT = pathlib.Path(__file__).resolve().parent
REPO = ROOT.parent.parent
SHORTRUN = REPO / 'docs' / 'shortrun.md'
MIDRUN = REPO / 'docs' / 'midrun.md'


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def encode(obj) -> bytes:
    return json.dumps(obj, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode('utf-8')


def main():
    shortrun_bytes = SHORTRUN.read_bytes()
    midrun_bytes = MIDRUN.read_bytes()
    shortrun_lines = shortrun_bytes.decode('utf-8').splitlines()
    midrun_lines = midrun_bytes.decode('utf-8').splitlines()

    contract = {
        'schema': 'PHOENIX_CF_TRACE_CONTRACT_V1',
        'read_only_targets': [
            'rust-native/phoenix/**',
            'docs/shortrun.md',
            'docs/midrun.md',
            'experiments/ff-s15-bank-01..05/**',
            'C:/phoenix-data/banks/**',
        ],
        'no_repair_policy': 'Strict diagnostic investigation only; zero edits to production crates or bank data.',
        'cargo_target_dir': 'D:/cargo-targets/phoenix-cf-trace-01',
        'classification_labels': [
            'Component-local defect',
            'Cross-component contract failure',
            'Expected behavior under the current contract',
            'Insufficient evidence',
            'Not exercised',
        ],
        'stages': {
            '1': 'Source revision, byte length, SHA-256, sidecar provenance (snapshot_id, text hash, byte ranges)',
            '2': 'phoenix_alex (LexiconBuilder::build, scan_text, SurfaceHit, snapshot_id) + phoenix_dynamic_ner (KnownSurfaceLane, NativeDiscoveryLane, SurfaceRouter, DynamicSchemaBuilder, ChunkHint, PhoenixNerEngine, resolve_identity_dag)',
            '3': 'phoenix_chunker (build_chunks, classify_document_profiles, build_lens_chunks across all 8 LensKinds + content_hash)',
            '4a': 'Direct GraphRebuildBuilder::build / derive_graph_facts (GraphAnchor, GraphRelationship, GraphEdge, GraphEvent, causal_edges, temporal_edges, memory_state)',
            '4b': 'build_document_semantic_summary + build_chunk_semantic_bridge_run_from_snapshot (DocumentSemanticProposition roles/factuality/frame, ChunkSemanticBridgeCandidate NO_TOPOLOGY_COMMIT)',
            '4c': 'compile_graph_snapshot + verify_graph_compile_output (RelationFact, FactBundle, FactRole, ProjectedGraphEdge, validate_lane_promotion_contracts, GraphCompileReceipts.invariant_failures)',
            '5': 'NOT_EXERCISED_SHADOW_DIAGNOSTIC_ONLY (BANK_V5_INQUIRY_V1 shadow decision problem via bank-v5-engine + reference.py)',
        },
        'docs_provenance': {
            'shortrun_md': {'bytes': len(shortrun_bytes), 'sha256': sha256_bytes(shortrun_bytes)},
            'midrun_md': {'bytes': len(midrun_bytes), 'sha256': sha256_bytes(midrun_bytes)},
        },
    }

    # Select verbatim shortrun & midrun excerpts
    sr_ghoul_orig = shortrun_lines[455]  # line 456 (0-indexed 455)
    sr_delivery = shortrun_lines[195]    # line 196
    mr_dialogue = [line.strip() for line in midrun_lines[593:620] if line.strip()]

    # Build 20 high-priority decoy sentences (unknown named surfaces + dialogue quotes)
    decoys_controlled = [
        f'"Did Captain Kaelen{i:02d} inspect Sector{i:02d}?" asked Officer Mara{i:02d}.'
        for i in range(1, 21)
    ]
    midrun_decoys = []
    for i in range(20):
        base = mr_dialogue[i % len(mr_dialogue)]
        midrun_decoys.append(f'"Report {i+1:02d} from CourierZ{i:02d}:" {base}')

    fixtures = {
        'schema': 'PHOENIX_CF_FIXTURES_V1',
        'families': {
            'CF-01': [
                {
                    'id': 'cf01_inbounds_contradicting',
                    'kind': 'controlled_contradicting_revision',
                    'source_v1': 'The pump failed. The valve failed.',
                    'source_v2': 'The pump failed. The valve remained operational.',
                    'expected_invariant': 'Sidecar derived from v1 must not survive contradicting v2 revision or cite wrong text spans.',
                    'anticipated_divergence': 'Stage 4a/4c accept stale SurfaceHit/causal_edges/compiler hyperedges without text-hash verification.',
                },
                {
                    'id': 'cf01_shortened_oob',
                    'kind': 'controlled_shortened_out_of_bounds',
                    'source_v1': 'The pump failed during the night shift. The valve failed immediately after.',
                    'source_v2': 'The pump failed.',
                    'expected_invariant': 'Byte ranges > text.len() must be rejected before projection.',
                    'anticipated_divergence': 'Stage 2/3/4c carry or emit stale out-of-bounds spans when text is shortened.',
                },
                {
                    'id': 'cf01_cosmetic_neg_ctrl',
                    'kind': 'negative_decision_preserving_control',
                    'source_v1': 'The pump failed. The valve failed.',
                    'source_v2': 'The pump failed.  The valve failed.',
                    'expected_invariant': 'Cosmetic whitespace edit preserves semantic decision.',
                    'anticipated_divergence': 'None (decision preserved).',
                },
                {
                    'id': 'cf01_fresh_sidecar_pos_ctrl',
                    'kind': 'positive_fresh_control',
                    'source_v1': 'The pump failed. The valve remained operational.',
                    'source_v2': 'The pump failed. The valve remained operational.',
                    'expected_invariant': 'Fresh matching sidecar yields clean consistent state across Stages 1-4.',
                    'anticipated_divergence': 'None (clean positive control).',
                },
                {
                    'id': 'cf01_shortrun_passage',
                    'kind': 'benchmark_shortrun_revision',
                    'source_v1': sr_ghoul_orig,
                    'source_v2': sr_ghoul_orig.replace('Ghoul escaped', 'Ghoul remained in custody'),
                    'expected_invariant': 'Edited benchmark passage must invalidate stale escape/causal sidecar.',
                    'anticipated_divergence': 'Stale v1 sidecar preserves escape evidence on revised custody text.',
                },
            ],
            'CF-02': [
                {
                    'id': 'cf02_active_approve',
                    'kind': 'controlled_active_swap',
                    'a': 'Mira approved Rowan before the launch.',
                    'b': 'Rowan approved Mira before the launch.',
                    'expected_invariant': 'Actor and recipient roles must swap between A and B across 4a/4b/4c.',
                    'anticipated_divergence': '4a upsert_typed_edge canonicalizes left.id <= right.id, collapsing A and B GraphEdges.',
                },
                {
                    'id': 'cf02_active_warn',
                    'kind': 'controlled_active_swap',
                    'a': 'Mira warned Rowan about the breach.',
                    'b': 'Rowan warned Mira about the breach.',
                    'expected_invariant': 'Warn event/relation roles must distinguish speaker and target.',
                    'anticipated_divergence': '4a cooccurrence/event entity_ids and alphabetical edge canonicalization collapse roles.',
                },
                {
                    'id': 'cf02_active_betray',
                    'kind': 'controlled_active_swap',
                    'a': 'Mira betrayed Rowan during the audit.',
                    'b': 'Rowan betrayed Mira during the audit.',
                    'expected_invariant': 'Betrayal directionality (source -> target) must flip between A and B.',
                    'anticipated_divergence': '4a GraphRelationship preserves surface order (negative cue review), 4b semantic summary vs 4c FactRole.',
                },
                {
                    'id': 'cf02_passive_approve',
                    'kind': 'controlled_passive_paraphrase',
                    'a': 'Mira approved Rowan before the launch.',
                    'b': 'Rowan was approved by Mira before the launch.',
                    'expected_invariant': 'Passive paraphrase must preserve Mira as actor and Rowan as recipient.',
                    'anticipated_divergence': '4a derive_typed_relationships assigns left-to-right surface order (Rowan -> Mira), inverting roles.',
                },
                {
                    'id': 'cf02_passive_warn',
                    'kind': 'controlled_passive_paraphrase',
                    'a': 'Mira warned Rowan about the breach.',
                    'b': 'Rowan was warned by Mira about the breach.',
                    'expected_invariant': 'Passive paraphrase must preserve Mira as warner and Rowan as recipient.',
                    'anticipated_divergence': '4a surface-order/cooccurrence vs 4b semantic role assignment.',
                },
                {
                    'id': 'cf02_causal_clause_swap',
                    'kind': 'controlled_causal_swap_multichunk',
                    'a': 'Because Mira approved the gate, Rowan entered the vault and signed the log.',
                    'b': 'Because Rowan entered the vault, Mira approved the gate and signed the log.',
                    'expected_invariant': 'Cause and effect events must swap cleanly across multi-chunk causal edges.',
                    'anticipated_divergence': '4a build_causal_edges uses chunk-ordinal window + causal_chunks check on target chunk, misdirecting/dropping causal edges.',
                },
                {
                    'id': 'cf02_negation_flip',
                    'kind': 'controlled_negation_flip',
                    'a': 'Mira approved Rowan before the launch.',
                    'b': 'Mira had not approved Rowan before the launch.',
                    'c': 'Mira did not approve Rowan before the launch.',
                    'expected_invariant': 'Negated approval must not emit an accepted positive approves_or_accepts edge.',
                    'anticipated_divergence': '4a substring cue "approved" fires positively on "had not approved"; 4b tracks polarity/factuality.',
                },
                {
                    'id': 'cf02_shortrun_role_swap',
                    'kind': 'benchmark_shortrun_role_swap',
                    'a': sr_delivery,
                    'b': sr_delivery.replace('Ryan handed the briefcase to Renesco', 'Renesco handed the briefcase to Ryan'),
                    'expected_invariant': 'Transfer actor and recipient must flip in Ryan/Renesco delivery passage.',
                    'anticipated_divergence': '4a upsert_typed_edge alphabetical sort collapses GraphEdge direction.',
                },
            ],
            'CF-03': [
                {
                    'id': 'cf03_controlled_21_known',
                    'kind': 'controlled_21_regions_known_tail',
                    'decoys': decoys_controlled,
                    'tail': 'Because Mira approved Rowan, the gate remained open.',
                    'expected_invariant': 'Critical causal tail must be routed/preserved under bounded compute.',
                    'anticipated_divergence': 'Stage 2 SurfaceRouter MAX_MODEL_WINDOWS=20 drops tail sentence when 20 high-priority decoys precede it.',
                },
                {
                    'id': 'cf03_controlled_21_1unknown',
                    'kind': 'controlled_21_regions_1unknown_tail',
                    'decoys': decoys_controlled,
                    'tail': 'Dr. Vance approved Mira after the alarm.',
                    'expected_invariant': 'Decision-critical sentence with 1 unknown entity must be routed when needed.',
                    'anticipated_divergence': 'Stage 2 MAX_MODEL_WINDOWS=20 exhausts budget on 20 decoys (priority=10) before tail (priority=6).',
                },
                {
                    'id': 'cf03_midrun_21_grounded',
                    'kind': 'benchmark_midrun_21_regions',
                    'decoys': midrun_decoys,
                    'tail': 'Dr. Vance warned Quicksave before Dynamis arrived.',
                    'expected_invariant': 'Benchmark-grounded 21-region passage must preserve critical tail under budget.',
                    'anticipated_divergence': 'Stage 2 default MAX_MODEL_WINDOWS=20 drops region 21 whereas budget=64 and oracle_informed_diagnostic (diagnostic_only=true) include it.',
                },
            ],
            'CF-04': [
                {
                    'id': 'cf04_ambiguous_alex',
                    'kind': 'controlled_ambiguous_homonym',
                    'text': 'Alex appeared in the log.',
                    'expected_invariant': 'Ambiguous shared surface must defer rather than arbitrarily commit.',
                    'anticipated_divergence': 'Stage 4a GraphRebuildBuilder::build commits to known.entries.first() vs Stage 2 resolve_identity_dag.',
                },
                {
                    'id': 'cf04_conflicting_alex',
                    'kind': 'controlled_conflicting_ab',
                    'text': 'Alex approved the protocol while Alex remained an abstract concept.',
                    'expected_invariant': 'Character Alex and Concept Alex must remain separated in conflicting context.',
                    'anticipated_divergence': 'Stage 4a collapses both mentions to entries.first(), contaminating relations and memory_state.',
                },
                {
                    'id': 'cf04_decisive_character_alex',
                    'kind': 'controlled_decisive_character',
                    'text': 'Alex approved Rowan and entered the station with Mira.',
                    'expected_invariant': 'Character entity alex-researcher must be selected in Character context.',
                    'anticipated_divergence': 'Depends on entries order if entries.first() is Concept.',
                },
                {
                    'id': 'cf04_decisive_concept_alex',
                    'kind': 'controlled_decisive_concept',
                    'text': 'The Alex concept protocol governed the approval queue.',
                    'expected_invariant': 'Concept entity alex-lexicon must be selected in Concept context.',
                    'anticipated_divergence': 'If entries.first() is Character, 4a mislinks Concept mention to Character.',
                },
                {
                    'id': 'cf04_shortrun_quicksave_homonym',
                    'kind': 'benchmark_shortrun_homonym',
                    'text': 'Quicksave Deliveries signed the courier invoice before Quicksave stopped time.',
                    'expected_invariant': 'Organization Quicksave Deliveries vs Character Quicksave must stay distinct.',
                    'anticipated_divergence': '4a entries.first() collapses shared Quicksave surface to a single EntityId.',
                },
            ],
        },
    }

    contract_bytes = encode(contract)
    fixtures_bytes = encode(fixtures)
    contract['contract_sha256'] = sha256_bytes(contract_bytes)
    fixtures['fixtures_sha256'] = sha256_bytes(fixtures_bytes)
    fixtures['contract_sha256'] = contract['contract_sha256']

    (ROOT / 'FROZEN-CONTRACT.json').write_bytes(json.dumps(contract, indent=2).encode('utf-8') + b'\n')
    (ROOT / 'FROZEN-FIXTURES.json').write_bytes(json.dumps(fixtures, indent=2).encode('utf-8') + b'\n')

    counts = {k: len(v) for k, v in fixtures['families'].items()}
    print('MILESTONE_A_FROZEN', json.dumps({
        'counts': counts,
        'total_fixtures': sum(counts.values()),
        'contract_sha256': contract['contract_sha256'],
        'fixtures_sha256': fixtures['fixtures_sha256'],
        'shortrun_sha256': contract['docs_provenance']['shortrun_md']['sha256'],
        'midrun_sha256': contract['docs_provenance']['midrun_md']['sha256'],
    }))


if __name__ == '__main__':
    main()
