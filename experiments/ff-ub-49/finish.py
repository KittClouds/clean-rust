"""Fresh-process reconstruction, immutable diagnostic report and release."""
import shutil
import time
import numpy as np
from common import *

def replay():
    from engine import Engine
    from features import witness,cache_context
    from population import generate,inspected,audit
    from catalog import build
    from infer import decisions
    from score import metrics
    check_freeze();e=Engine();public,truth,families=generate();history=inspected()
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert history==list(rows(OUT/'INSPECTED-PUBLIC.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    assert audit(public,truth,families,history)==read(OUT/'INPUT-AUDIT.json')
    cat,groups,sample=build(e.tokenizer,public,history)
    assert cat==list(rows(OUT/'EVAL-CATALOG.jsonl'))
    assert canonical_sha(groups)==canonical_sha(list(rows(OUT/'EVAL-SOURCE-BATCHES.jsonl')))
    assert sample==read(OUT/'REPLAY-SAMPLE.json')['known_R_group_ids']
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');checks=0
    for row in rows(OUT/'ENCODER-WITNESSES.jsonl'):
        group=groups[row['group_id']];value,h=witness(e,group);assert h==row['all_rows_sha256']
        for target in group['targets']:
            assert np.array_equal(value[target['slot']].view(np.uint32),raw[target['feature_id']].view(np.uint32));checks+=1
    old=np.load(UB48/'EVAL-FEATURES.npy',mmap_mode='r')
    context=cache_context();cache_rows={r['feature_id']:r for r in rows(OUT/'CACHE-IDENTITIES.jsonl')}
    for r in cat:
        if r['historical']:
            assert np.array_equal(raw[r['feature_id']].view(np.uint32),old[r['parent_feature_id']].view(np.uint32))
            g=groups[r['source_group']]
            assert cache_rows[r['feature_id']]['cache_identity']==canonical_sha(dict(context,text=r['text'],source_batch=g['identity'],source_slot=r['source_slot']))
    e.raw=raw;records,proofs=decisions(e)
    assert records==list(rows(OUT/'REQUESTS.jsonl')) and proofs==list(rows(OUT/'PROOFS.jsonl'))
    m,d,i,delta,p,f=metrics();assert m==read(OUT/'METRICS.json')
    for name,data in (('TERMINAL-DECISION-LEDGER.jsonl',d),('ENTRY-IDENTITY-LEDGER.jsonl',i),('IDENTIFIER-FEATURE-DIFFERENCES.jsonl',delta),
                      ('FAILING-PACKETS.jsonl',p),('FAMILY-SUCCESS.jsonl',f)):assert data==list(rows(OUT/name))
    for name,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items():assert sha(OUT/name)==h
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,all_public_families_and_graph_targets_regenerated=True,
        all_mappings_and_source_batches_regenerated=True,all_known_cached_features_verified_exact=True,
        reencoded_source_groups=len(list(rows(OUT/'ENCODER-WITNESSES.jsonl'))),reencoded_target_packets=checks,
        each_encoder_group_repeated_twice_bit_exact=True,all_head_requests_replayed=len(records),all_proofs_replayed=len(proofs),
        all_entry_checks_margins_certificates_and_bootstraps_exact=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');rep=read(OUT/'REPLAY.json');ex=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-49: The Terminal Rebinding Audit','',f"**{m['disposition']}**",'',
        'Frozen FF-UB-48 Moving-Current descendant, frozen UltraBERT and original UB28 scaler. Zero training, calibration or backbone updates. UB40 remains the canonical reference; this audit does not promote a replacement. Protected evaluation remained closed.','',
        'The primary population contains60 fresh independent families. The same Goal→Previous→Terminal graph is evaluated at five Current identifiers and four grammar views. Direct entry starts at Terminal; the uncorrected rollout starts at Previous. Initial operation correctness, reaching the terminal, terminal STOP and final certificate validity remain separate.','',
        '| Current | Original STOP /60 | Active /60 | Passive /60 | Mixed /60 | Mixed exact 95% interval |',
        '|---|---:|---:|---:|---:|---|']
    for anchor in ANCHORS:
        counts=[m['matrix']['FRESH|'+str(anchor)+'|'+c]['direct_STOP_correct'] for c in CONDITIONS]
        ci=m['matrix']['FRESH|'+str(anchor)+'|mixed']['direct_exact_95_interval']
        lines.append('| Entity'+str(anchor)+' | '+' | '.join(map(str,counts))+f' | {ci[0]:.3%} to {ci[1]:.3%} |')
    lines+=['',
        'These are terminal-state successes, not the initial STOP/CONTINUE pairs reported by UB48. Both routes repeat the same state and are not independent trials. All identifier and grammar views are clustered with their family. Current17 mixed direct terminal correctness is the prespecified primary endpoint; other anchors are matched diagnostic controls.','',
        '| Current / grammar | Rollouts reaching terminal /60 | Reached STOP correct /60 | Both route STOP correct /60 | Minimum direct STOP margin |',
        '|---|---:|---:|---:|---:|']
    for anchor in ANCHORS:
        for c in CONDITIONS:
            v=m['matrix']['FRESH|'+str(anchor)+'|'+c]
            lines.append(f"| Entity{anchor} / {c} | {v['reached_terminal_coverage']} | {v['reached_STOP_correct']} | {v['both_entry_STOP_correct']} | {v['STOP_margins']['minimum']:.6f} |")
    lines+=['','## Entry-route and rebinding evidence','',
        f"Across fresh and inspected cases, **{m['entry_identity_comparisons']}** reached/direct comparisons produced **{m['entry_identity_failures']}** entry-identity failures. The ledger separately verifies rendered packets, feature IDs, complete R source-batch provenance and all13 score bits. Identity is checked even where the decision is incorrect.",'',
        'The learned scorer is pointwise and stateless. Its direct and reached calls use the same immutable, provenance-bound encoder features and execute the head separately. Their equality is engineered by this interface. It does not demonstrate whole-document context processing or an emergent recurrent memory. Independent repeated encoder witnesses test the declared numerical environment; the experiment does not re-encode every candidate at every request.','',
        'Initial versus terminal frames legitimately differ: the semantic Current changes from Previous to Terminal, while the chosen Current alias remains fixed. The renderer consistently reassigns all affected entities and its Entity0 decoy. The question string stays fixed for a given anchor, but premise strings can change. REBINDING-AUDIT.jsonl records every mapping and decoy change; the public packet ledger and feature arrays retain the exact tokenization and neural inputs.','',
        'Identifier comparisons therefore intervene on a complete injective query frame, including collision handling and decoy placement. They do not isolate a single numeral, tokenization effect or transformer mechanism. Errors and margin changes are grouped by exact packet, syntax, source position and token-count signature.','',
        '## Exact packets responsible for terminal errors','',
        '| Population | Packet | Occurrences | Premise score | STOP |',
        '|---|---|---:|---:|---:|']
    for p in rows(OUT/'FAILING-PACKETS.jsonl'):
        v=p['occurrences'];s=v[0];text=p['text'].replace('\n',' / ')
        lines.append(f"| {p['domain']} | {text} | {len(v)} | {s['score']:.9f} | {s['STOP_score']:.9f} |")
    lines+=['',
        'The complete occurrences and full13-way distributions are retained. A shared packet is a repeated local observation, not an additional independent family. A high-scoring invalid candidate is an observable readout error; it does not establish that direction information is absent from the frozen features. No threshold was lowered, learned head changed or action corrected.','',
        '## Inspected history and preservation','',
        'The two FF-UB-48 failure families were explicitly classified as inspected history before contact. All three previously rejected Current17 rollouts were reproduced exactly, including their scores and traces. Their direct-terminal counterparts are scored independently; they are excluded from fresh-family confidence intervals.','',
        f"Canonical historical functional-containment and UB42 regression executions retained **{m['canonical_historical_exact_score_elements']}** bit-identical score elements and unchanged valid certificates. The inspected-history comparisons retained **{m['inspected_exact_score_elements']}** exact score elements. Rejected executions remain rejected; their safeguards do not count as correct learned STOP decisions.",'',
        '| Population | Execution roots | Valid certificates | Oracle-correct executions |',
        '|---|---:|---:|---:|']
    for domain,v in m['semantics'].items():lines.append(f"| {domain} | {v['roots']} | {v['valid']} | {v['oracle_correct']} |")
    lines+=['','## Feature and exposure custody','',
        f"The source registry contains **{ex['known_exact_reused_features']}** features reused exactly from sealed UB48 and **{ex['new_features']}** newly encoded features. Every cache identity binds text, model revision, head, scaler, extraction code and complete numerical source provenance. Fresh graph families do not imply novel local texts. This audit makes no new-local-language transfer claim.",'',
        f"The prespecified encoder witness set contains **{ex['independent_repeat_source_groups']}** complete source groups, each independently encoded twice. Known outputs match the parent bit-for-bit; new outputs are archived under fixed R source batches. Actual encoder work was **{ex['actual_encoder_work']['batches']}** batches and **{ex['actual_encoder_work']['sequences']}** sequences. All entry-route head calls were freshly executed in FP32 with TF32 disabled and the unchanged64-row head shape.",'',
        'All predictions and uncorrected certificates were committed before the separate metric worker opened the fresh oracle. The finite directed-graph checker remains an exact symbolic ceiling. Neither neural necessity nor general planning is claimed. The five anchors were selected prospectively from the existing investigation, with no post-result alias search or sample replacement.','',
        'Statistics use5,000 whole-family resamples, keeping all anchors, views and routes together. Exact binomial intervals describe individual60-family success rates. Degenerate all-pass bootstrap differences do not imply zero population error. Signed margins and raw/scaled feature changes remain descriptive and do not set a new threshold.','',
        f"Fresh-process replay regenerated graphs, mappings and provenance; re-encoded **{rep['reencoded_source_groups']}** source groups twice ({rep['reencoded_target_packets']} target packets); verified all known cached arrays; and reproduced **{rep['all_head_requests_replayed']}** head requests and **{rep['all_proofs_replayed']}** execution traces, including statistics and certificate checks.",'',
        'No subsequent teaching, feature probe, adapter or backbone change is authorized automatically. The next intervention requires its own prospective protocol.','',
        f'Parent manifest: `{UB48_MANIFEST}`. Backbone revision: `{REVISION}`. RUN-MANIFEST.json binds this sealed diagnostic result.','']
    width=None
    for line in lines:
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width,('Markdown table width',line)
        else:width=None
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as handle:handle.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],training_updates=0,backbone_updates=0,UB40_remains_reference=True,
        no_automatic_next_experiment=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter();result=replay();result['seconds']=time.perf_counter()-started;write(OUT/'REPLAY.json',result)
    report();check_freeze();ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-49',status='PASS',replay_sha256=sha(OUT/'REPLAY.json'),protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in ledger.glob(NAMESPACE+'-*.json'):shutil.copy2(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-49',status='COMPLETE_AND_REPLAYED',parent=UB48_MANIFEST,
        training_updates=0,backbone_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-49-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF49_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()
