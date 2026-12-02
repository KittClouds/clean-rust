"""Fresh-process replay, fixed-grid interpretation and immutable release."""
import shutil
import time
import numpy as np
from common import *

def replay():
    from engine import Engine
    from selection import select
    from population import generate,probes,audit
    from catalog import build
    from features import witness,context,cache_key
    from precontact import packet_occurrences
    from infer import decisions,score_probes
    from score import metrics
    check_freeze();e=Engine();selection=select(e.tokenizer);assert selection==read(OUT/'ALIAS-SELECTION.json')
    public,truth,families=generate();ps,pt=probes(selection)
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and pt==list(rows(OUT/'PROBE-ORACLE.jsonl'))
    assert audit(public,truth,families,selection)==read(OUT/'INPUT-AUDIT.json')
    cat,groups,ps,sample=build(e.tokenizer,public,ps,selection)
    assert cat==list(rows(OUT/'EVAL-CATALOG.jsonl')) and ps==list(rows(OUT/'PROBE-PUBLIC.jsonl'))
    assert canonical_sha(groups)==canonical_sha(list(rows(OUT/'EVAL-SOURCE-BATCHES.jsonl')))
    assert sample==read(OUT/'REPLAY-SAMPLE.json')['known_R_group_ids']
    archived=iter(rows(OUT/'PUBLIC-PACKET-LEDGER.jsonl'));count=0;lookup={r['text']:r for r in cat}
    for generated in packet_occurrences(public,selection,lookup):assert generated==next(archived);count+=1
    assert next(archived,None) is None
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');targets=0
    for w in rows(OUT/'ENCODER-WITNESSES.jsonl'):
        g=groups[w['group_id']];value,h=witness(e,g);assert h==w['all_rows_sha256']
        for t in g['targets']:
            assert np.array_equal(value[t['slot']].view(np.uint32),raw[t['feature_id']].view(np.uint32));targets+=1
    oldraw={origin:np.load(root/'EVAL-FEATURES.npy',mmap_mode='r') for origin,root in PARENTS.items()}
    cache={r['feature_id']:r for r in rows(OUT/'CACHE-IDENTITIES.jsonl')};ctx=context()
    for r in cat:
        if r['historical']:
            assert np.array_equal(raw[r['feature_id']].view(np.uint32),oldraw[r['origin']][r['parent_feature_id']].view(np.uint32))
            assert cache[r['feature_id']]['cache_identity']==cache_key(r,groups[r['source_group']],ctx)
    e.raw=raw;records,proofs=decisions(e);probe_scores,pr,scaled=score_probes(e)
    assert records==list(rows(OUT/'REQUESTS.jsonl')) and proofs==list(rows(OUT/'PROOFS.jsonl'))
    assert probe_scores==list(rows(OUT/'PROBE-SCORES.jsonl'))
    assert np.array_equal(pr.view(np.uint32),np.load(OUT/'PROBE-RAW-FEATURES.npy').view(np.uint32))
    assert np.array_equal(scaled.view(np.uint32),np.load(OUT/'PROBE-SCALED-FEATURES.npy').view(np.uint32))
    m,d,p,edge,q,f,err=metrics();assert m==read(OUT/'METRICS.json')
    for name,value in (('LOCAL-DECISION-LEDGER.jsonl',d),('PROBE-DECISION-LEDGER.jsonl',p),('DIRECTION-FLIPS.jsonl',edge),
                       ('QUESTION-ONLY-EFFECTS.jsonl',q),('FAMILY-SUCCESS.jsonl',f),('EXECUTION-ERRORS.jsonl',err)):
        assert value==list(rows(OUT/name))
    for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,tokenizer_selection_exact=True,all_worlds_and_probes_regenerated=True,
        all_cache_identities_and_known_feature_values_exact=True,all_public_packet_occurrences_replayed=count,
        repeated_encoder_source_groups=len(list(rows(OUT/'ENCODER-WITNESSES.jsonl'))),reencoded_target_packets=targets,
        all_head_requests_replayed=len(records),all_full_proofs_replayed=len(proofs),all_score_probes_replayed=len(probe_scores),
        all_raw_scaled_probe_arrays_exact=True,all_metrics_and_bootstraps_exact=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');s=read(OUT/'ALIAS-SELECTION.json');rep=read(OUT/'REPLAY.json');ex=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-50: The False Container Counterfactual','',f"**{m['disposition']}**",'',
        'Frozen FF-UB-48 Moving-Current head,98,434 parameters; unchanged UltraBERT, scaler, STOP and argmax. No fitting, calibration, score correction or backbone updates. UB40 remains the canonical reference. Protected evaluation remained closed.','',
        f"Current aliases: **{s['currents']}**. Neighbor aliases: **{s['neighbors']}**. The exact-signature matched Currents are **{s['exact_matched_currents']}**; matched familiar neighbors are **{s['exact_matched_familiar_neighbors']}**; the matched unseen neighbor is **{s['exact_matched_unseen_neighbor']}**, and changed-signature unseen neighbor is **{s['changed_signature_unseen_neighbor']}**.",'',
        'Selection used only tokenizer signatures and existing identifier/catalog membership. All candidate rankings, six-template signatures and selection rules were frozen before neural contact. Exact matches preserve total token count and ordered identifier piece counts across all three grammars and both directions; token IDs can still differ. Unseen means absent from the declared UB49/UB48 feature inventories, not absent from UltraBERT pretraining.','',
        'The graph population contains60 construction-disjoint families, each with matched STOP/CONTINUE siblings. Reversing exactly the Current/Other edge changes the local action; the goal trap, background facts, candidate IDs, syntax assignments and nuisance aliases remain fixed. Every graph is functional, acyclic and publicly complete. All surfaces share each semantic family, so their observations remain clustered.','',
        '## Prespecified fresh endpoints','',
        '| Endpoint, reversed-active grammar | Both actions correct /60 families | Exact95% interval |',
        '|---|---:|---|']
    for name,v in m['primary'].items():
        ci=v['exact_95_interval'];lines.append(f"| {name} | {v['active_paired_families']} | {ci[0]:.3%} to {ci[1]:.3%} |")
    lines+=['',
        'Joint endpoints require every listed matched substitution to pass both sibling actions in the family. The known C17/N16 cell is an inspected-witness recombination control and is excluded from these primary endpoints. Fresh graphs containing that exact inspected packet do not turn it into a fresh local generalization sample.','',
        '| Current / neighbor | Original pairs /60 | Active /60 | Passive /60 | Mixed /60 |',
        '|---|---:|---:|---:|---:|']
    from surfaces import pairs,key
    for c,n in pairs(s):
        label=f'Entity{c} / Entity{n}'+(' (witness)' if (c,n)==(17,16) else '')
        lines.append('| '+label+' | '+' | '.join(str(m['matrix'][key(c,n)+'|'+view]['both_correct']) for view in CONDITIONS)+' |')
    lines+=['','## Fixed-score separation and overlap','',
        '| Prespecified score scope | Valid packets | Invalid packets | Valid winners over STOP | Invalid winners over STOP | Min valid score | Max invalid score | Gap |',
        '|---|---:|---:|---:|---:|---:|---:|---:|']
    for name,v in m['probe_metrics']['distributions'].items():
        lines.append(f"| {name} | {v['valid']} | {v['invalid']} | {v['valid_at_or_above_STOP']} | {v['invalid_at_or_above_STOP']} | {v['min_valid_score']:.6f} | {v['max_invalid_score']:.6f} | {v['min_valid_minus_max_invalid']:.6f} |")
    lines+=['',
        'The gap is min(valid score)−max(invalid score) over the fixed declared packet set. A nonpositive gap documents overlapping score ranges in that finite set. It does not identify a population-wide limit or justify backbone adaptation. A positive gap likewise is not a tested calibration repair. No optimal threshold was computed, selected or applied. All operational predictions retain the original learned STOP and original argmax tie rule.','',
        'The disposition uses ALL_CURRENTS_ORIGINAL_QUERY, where the question asks about the declared Current. The broader ALL_QUESTION_ROLES scope separately includes question-only changes to the neighbor or a third entity. These are score-only diagnostics: a question can legitimately make the unchanged premise applicable or inapplicable, but no complete-world accuracy or executor result is assigned to those mismatched probes.','',
        '## Invalid original-question scores that beat STOP','',
        '| Current | Neighbor | Grammar | Direction | Premise score | STOP margin | Inspected packet |',
        '|---:|---:|---|---|---:|---:|---|']
    pd=list(rows(OUT/'PROBE-DECISION-LEDGER.jsonl'))
    for d in pd:
        if d['question_role']=='CURRENT' and not d['applicable'] and d['premise_wins_two_action_argmax']:
            lines.append(f"| {d['current_alias']} | {d['neighbor_alias']} | {d['form']} | {d['direction']} | {d['score']:.9f} | {d['margin']:.9f} | {d['inspected_witness']} |")
    lines+=['',
        'All missed valid packets, including valid low-margin continuations, remain in PROBE-DECISION-LEDGER.jsonl. DIRECTION-FLIPS.jsonl reports both direction judgments and outgoing-minus-incoming scores. QUESTION-ONLY-EFFECTS.jsonl holds the exact fixed-premise child-query versus parent-query and third-query effects. Those effects demonstrate observable score sensitivity and do not identify a unique internal variable-binding algorithm.','',
        f"The inspected witness reproduced score **{m['probe_metrics']['witness_score']:.9f}**, against unchanged STOP **{m['probe_metrics']['STOP_score']:.9f}**. Its equality with the sealed UB49 witness is **{m['probe_metrics']['inspected_witness_score_exact']}**. Across all fresh-world menu conditions, **{m['exact_world_probe_score_checks']}** edited-premise comparisons yielded **{m['world_probe_score_mismatches']}** mismatches with their corresponding pointwise probes.",'',
        f"Sibling edge reversals and neighbor-only substitutions produced **{m['unchanged_counterfactual_score_checks']}** unchanged-score comparisons and **{m['unchanged_counterfactual_score_mismatches']}** mismatches. This exact equality is engineered by the pointwise cached-feature interface; changing Current or grammar legitimately changes additional packets and is not covered by that invariant.",'',
        '## Execution, rendering and scope','',
        '| Domain | Execution roots | Valid certificates | Oracle-correct | Initial failures | Later failures |',
        '|---|---:|---:|---:|---:|---:|']
    for domain,v in m['semantics'].items():lines.append(f"| {domain} | {v['roots']} | {v['valid']} | {v['oracle_correct']} | {v.get('initial_errors',0)} | {v.get('later_errors',0)} |")
    lines+=['',
        'Full execution is secondary. Initial selection errors and subsequent STOP errors remain distinct; all wrong actions are rejected without fallback. The finite directed-graph parser remains an exact symbolic ceiling. No learned planning or neural necessity is claimed.','',
        'This deliberately intervenes on the identifier renderer. Current and the designated public paired entity receive C and N; Goal remains1; the remaining37 semantic entities receive a fixed, disjoint, historically observed alias set. Background mappings are identical across C/N substitutions and sibling worlds. After a valid move the two participants exchange C/N roles, keeping the same question template. The two query participants are public experimental variables; no applicability mask, correct premise ID or gold path reaches the neural head. Every visible candidate is scored.','',
        'The fixed background aliases exclude all intervention aliases, including Entity0 because it is a Current control. This experiment does not repeat UB48\'s off-current Entity0 decoy test. Its purpose is a narrower direction/identifier counterfactual with background names held fixed. Semantic round trips validate every rendering before contact.','',
        'Known packets inherit complete R source batches, padding and target positions from UB49 first, then UB48. New packets use one fixed four-row source layout. The original1536D pooler/scaler and64-row head are unchanged; probe targets occupy row0 with other standardized rows zero. World head calls retain the full menu before zero padding. The exact world/probe gate tests this arithmetic comparison. Different input texts are not expected to have identical features or logits.','',
        f"The feature registry reused **{ex['known_exact_reused_features']}** exact parent vectors and encoded **{ex['new_features']}** new vectors. Its **{ex['source_groups_twice']}** registered source groups were each encoded twice, for **{ex['actual_encoder_work']['batches']}** actual encoder batches. Registry counts include both declared public query frames and are not counts of independent or necessarily used primary inputs.",'',
        f"Canonical historical regression retained **{m['historical_exact_score_elements']}** exact score elements and all4,320 prior valid executions. The fresh panel contains35 matched alias surfaces and four grammar views, not35×4 independent populations. Family vectors and5,000 whole-family bootstrap resamples preserve that dependence; degenerate differences do not imply zero population error.",'',
        '## Custody and replay','',
        'All world scores, finite-grid probe scores, raw/scaled probe vectors and uncorrected traces were committed before either fresh oracle was opened by the separate scoring worker. Selection, thresholds, checkpoints and sample identities stayed fixed after results. Protected evaluation remained unopened.','',
        f"Fresh-process replay regenerated tokenizer selection, all graphs and probes, every registered mapping and source batch, and **{rep['all_public_packet_occurrences_replayed']}** packet occurrences. It re-encoded **{rep['repeated_encoder_source_groups']}** source groups twice, reproduced **{rep['all_head_requests_replayed']}** world head requests, **{rep['all_full_proofs_replayed']}** executions and **{rep['all_score_probes_replayed']}** score-only probes, and exactly recomputed raw/scaled arrays, certificate checks and bootstrap metrics.",'',
        'The result is a frozen diagnostic. It does not authorize a threshold fix, additional teaching, backbone adaptation or replacement of the canonical UB40 controller. Any repair requires a separate prospective experiment.','',
        f'Parent manifest: `{UB49_MANIFEST}`. Backbone revision: `{REVISION}`. RUN-MANIFEST.json binds this release.','']
    width=None
    for line in lines:
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width,('Markdown table width',line)
        else:width=None
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as handle:handle.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],training_updates=0,backbone_updates=0,no_calibration=True,
        no_automatic_repair=True,UB40_remains_reference=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter();r=replay();r['seconds']=time.perf_counter()-started;write(OUT/'REPLAY.json',r)
    report();check_freeze();ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-50',status='PASS',replay_sha256=sha(OUT/'REPLAY.json'),protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in ledger.glob(NAMESPACE+'-*.json'):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-50',status='COMPLETE_AND_REPLAYED',parent=UB49_MANIFEST,
        training_updates=0,backbone_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-50-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF50_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()
