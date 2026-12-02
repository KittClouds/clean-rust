"""Fresh-process score replay and bounded scientific release."""
import shutil,time
import numpy as np
from common import *

def cell(value):return str(value).replace('|','/').replace('\n',' ')
def table(lines,headers,data):
    lines.append('| '+' | '.join(map(cell,headers))+' |');lines.append('|'+'|'.join(['---']*len(headers))+'|')
    for values in data:
        assert len(values)==len(headers)
        lines.append('| '+' | '.join(map(cell,values))+' |')
    lines.append('')

def replay():
    from engine import Engine
    from selection import select
    from population import generate,audit
    from catalog import regression_rows,build
    from features import witness,context,cache_key
    from precontact import novelty
    from infer import predict
    from score import metrics
    check_freeze();verify_parent();e=Engine();selection=select(e.tokenizer)
    assert selection==read(OUT/'GOAL-SELECTION.json')
    public,truth,families,graphs=generate(selection);reg,expected=regression_rows()
    for name,value in [('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('GRAPHS.jsonl',graphs),('REGRESSION-EXPECTED.jsonl',expected)]:assert value==list(rows(OUT/name)),name
    assert audit(public,truth,families,graphs,selection)==read(OUT/'INPUT-AUDIT.json')
    cat,groups,public,reg,sample=build(e.tokenizer,public,reg)
    for name,value in [('EVAL-CATALOG.jsonl',cat),('EVAL-SOURCE-BATCHES.jsonl',groups),('PROBE-PUBLIC.jsonl',public),('REGRESSION-PUBLIC.jsonl',reg)]:assert value==list(rows(OUT/name)),name
    assert novelty(public,cat)==read(OUT/'NOVELTY-AUDIT.json') and sample==read(OUT/'REPLAY-SAMPLE.json')['known_R_group_ids']
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');count=0;targets=0
    for w in rows(OUT/'ENCODER-WITNESSES.jsonl'):
        g=groups[w['group_id']];value,h=witness(e,g);assert h==w['all_rows_sha256'];count+=1
        for t in g['targets']:
            assert np.array_equal(value[t['slot']].view(np.uint32),raw[t['feature_id']].view(np.uint32));targets+=1
        if count%200==0:print('REPLAY_ENCODER',count,flush=True)
    old={origin:np.load(root/'EVAL-FEATURES.npy',mmap_mode='r') for origin,root in PARENTS.items()};ctx=context()
    cache={r['feature_id']:r for r in rows(OUT/'CACHE-IDENTITIES.jsonl')}
    for r in cat:
        if r['historical']:
            assert np.array_equal(raw[r['feature_id']].view(np.uint32),old[r['origin']][r['parent_feature_id']].view(np.uint32))
            assert cache[r['feature_id']]['cache_identity']==cache_key(r,groups[r['source_group']],ctx)
    e.raw=raw;all_scores,ps,rs=predict(e)
    for name,value in [('CATALOG-SCORES.jsonl',all_scores),('PROBE-SCORES.jsonl',ps),('REGRESSION-SCORES.jsonl',rs)]:assert value==list(rows(OUT/name)),name
    m,c,ef,f=metrics();assert m==read(OUT/'METRICS.json')
    for name,value in [('CONTRAST-LEDGER.jsonl',c),('GOAL-INTERVENTION-LEDGER.jsonl',ef),('FAMILY-SUCCESS.jsonl',f)]:assert value==list(rows(OUT/name)),name
    cost=read(OUT/'INFERENCE-COST.json');assert cost['unique_head_calls']==len(cat) and cost['head_rows']==64*len(cat)
    for name,h in read(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json')['files'].items():assert sha(DEPENDENCIES/name)==h
    return dict(status='PASS',fresh_process=True,all_populations_and_tokenizer_selection_exact=True,
        source_groups_reencoded_twice=count,reencoded_target_features=targets,all_cached_features_and_identities_exact=True,
        all_head_scores_exact=True,unique_head_scores=len(cat),score_occurrences=len(ps),regression_occurrences=len(rs),
        all_contrasts_and_feature_movements_exact=True,all_family_metrics_and_bootstraps_exact=True,
        no_new_policy=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json');sel=read(OUT/'GOAL-SELECTION.json');ex=read(OUT/'EXTRACTION.json');rep=read(OUT/'REPLAY.json')
    old=m['primary_witness'];new=m['primary_neutral'];g=sel['matched_neutral'];g2=sel['changed_neutral']
    lines=['# FF-UB-52: The Goal-Role Collision Audit','',f"**{m['disposition']}**",'',
        'Frozen FF48 Moving-Current scorer, 98,434 parameters, original TRAIN-only scaler and frozen UltraBERT. Score-only diagnostic: no new policy, arbitration, threshold, fitted parameter, backbone update or reference promotion. UB40 remains canonical; protected evaluation remained closed.','',
        f'The primary counterfactual holds `Entity17 immediately contains Entity1.` fixed. It compares the query-role contrast with Goal=Entity1 against the same contrast with Goal=Entity{g}. The alternate question changes Current from Entity17 to Entity1. Under Goal1 this alternate has Current=Goal; under the neutral Goal both queries have distinct roles.','',
        '## Prespecified witness comparison','']
    table(lines,['Goal field','Score, query17','Score, query1','Contrast query17 minus query1','Incoming direction correct'],[
        ['Entity1',f"{old['anchor_score']:.9f}",f"{old['other_score']:.9f}",f"{old['contrast']:.9f}",old['strict_direction_correct']],
        ['Entity'+str(g),f"{new['anchor_score']:.9f}",f"{new['other_score']:.9f}",f"{new['contrast']:.9f}",new['strict_direction_correct']]])
    lines += [f"The contrast shift is **{new['contrast']-old['contrast']:+.9f} logits**. Negative is the correct strict ordering for this incoming premise; exact zero is recorded as an indeterminate error. These are inspected-witness diagnostics, not independent fresh-world successes.",'',
        f'Neutral Goal identifiers were selected before neural contact from 2..127 using tokenizer metadata only. Entity{g} is the smallest eligible identifier preserving token counts and character/token offsets across all 12 witness direction/grammar/query packets. Entity{g2} is the prespecified segmentation-changing control with minimum positive token-count distance, then smallest numeric value. Complete rankings and signatures are in GOAL-SELECTION.json. No alternative alias range was searched after scoring.','',
        '## Direction and grammar controls on the same witness pair','']
    data=[]
    for direction in ('IN','OUT'):
        for form in FORMS:
            for view in ('OTHER','ANCHOR','EXTERNAL1','NEUTRAL_MATCHED','NEUTRAL_CHANGED'):
                d=m['witness'][direction+'|'+form+'|'+view]
                data.append([direction,form,view,'Entity'+str(d['goal_alias']),f"{d['contrast']:.9f}",d['strict_direction_correct']])
    table(lines,['Edge direction','Grammar','Goal view','Goal','Contrast','Correct strict sign'],data)
    lines += ['Goal=ANCHOR makes the anchor question collide instead. The non-goal-neighbor controls use Entity16 rather than Entity1, and the fixed witness-centered alias grid also contains Current0,9,18,15,80,90. Detailed comparisons remain in CONTRAST-LEDGER.jsonl. Duplicate Goal strings under different named views produce exactly the same packets and are not new independent observations.','',
        '## Fresh graph-family blocks','',
        'Sixty independently seeded blocks use 40 semantic entities and 12 premises each. Every block has a terminal base graph and two separately direction-reversed variants; all three are functional and acyclic. Each block contributes a goal-neighbor edge and a non-goal-neighbor edge. Only their individual focal statements enter the neural encoder. No joint document, menu selection, search or rollout is evaluated. Changing the question Goal does not change the local label: applicability means the queried entity is the directed child.','',
        'Thirty blocks draw distinct anchor/neighbor assignments from Entity2..39; thirty use Entity42..79. The selected neutral identifiers are excluded. Fresh seeds and complete graph keys have no prior matches; topology novelty is not claimed. Exact local text overlap is reported separately in NOVELTY-AUDIT.json. Graph freshness does not establish local-packet novelty.','']
    data=[]
    for stratum,views in m['fresh_joint'].items():
        for view,v in views.items():
            ci=v['exact_95_interval'];data.append([stratum,view,f"{v['joint_correct']}/{v['families']}",f'{ci[0]:.3%} to {ci[1]:.3%}'])
    table(lines,['Identifier stratum','Goal view','All 12 contrasts correct per family','Exact 95% interval'],data)
    effect=m['fresh_neutral_minus_OTHER_effect'];ci=effect['stratified_family_bootstrap_95_interval']
    lines += [f"Matched-neutral minus Goal=OTHER mean within-family direction accuracy was **{100*effect['mean_accuracy_difference']:+.3f} percentage points**, with a stratified family-cluster 95% bootstrap interval of **{100*ci[0]:+.3f} to {100*ci[1]:+.3f}**. The 5,000 resamples keep all goals, query roles, grammar, directions and edge kinds within a family together, sampling 30 families per range stratum. Repeated scores are not thousands of independent cases. Intervals do not certify zero population error.",'',
        'GOAL-INTERVENTION-LEDGER.jsonl preserves every goal-change contrast shift, both fixed-premise query scores, correctness, sign changes, token-count/offset matching and raw/standardized movement in the question and evidence halves. Counts are matched by construction for the exact witness neutral intervention; they are measured, not assumed, on fresh substitutions.','',
        '## Attribution and limits','',
        'A witness sign reversal supports a Goal-field interaction in the frozen representation/readout under the tested inputs. It does not identify a transformer mechanism or uniquely establish that Current=Goal causes the failure. Goal substitution changes token identities; the matched control holds token counts and offsets still, not representations. Generalization across the other grammars, directions, edge kinds and fresh assignments must be assessed from their own results. If the witness inversion persists, the observed problem extends beyond that one role coincidence under the chosen neutral intervention.','',
        'Current=Goal is deliberately a score-only question condition. In a normal execution that has already reached Goal, the executor need not consult a next-premise selector. This experiment audits a counterfactual query generated by the relative comparison operator; it does not claim an operational STOP failure in an already-completed world. No replacement Q rule is selected, no raw/Q combination is installed, and no trap is excluded by name. The finite grammar is independently parsable, so neural necessity is not established.','',
        '## Arithmetic, preservation and custody','',
        f"All **{m['preservation_exact_scores']}** historical scores and their learned STOP values matched FF51 exactly: its 630 inspected finite-grid probe occurrences plus the actual/alternate goal-trap witness. Encoder source-batch identity, target row and padding are inherited for known packets. New packets use a predeclared input-hash order in four-row source batches. The original 1,536-dimensional pooler/scaler and 64-row head remain unchanged, with each diagnostic target at row0 and all other standardized rows zero. No compact runtime or post-EVAL numerical tuning was used.",'',
        f"The registry reused **{ex['known_exact_reused_features']}** exact parent vectors and extracted **{ex['new_features']}** new vectors. Extraction processed **{ex['actual_encoder_work']['batches']}** batches, **{ex['actual_encoder_work']['sequences']}** sequences and **{ex['actual_encoder_work']['padded_tokens']}** padded tokens, including twice-encoded witnesses. These are preparation/validation costs, not a production latency benchmark.",'',
        'Tokenizer selection, family seeds, full intervention grid, neutral aliases, arithmetic, scoring and statistics were frozen before neural contact. The inference worker scores every registered packet unconditionally and does not read the fresh oracle. All logits and features were committed before the separate scoring worker checked labels and constructed contrasts. Semantic parsing validates construction and scorer labels, and never chooses a neural action. Protected evaluation remained unopened.','',
        f"Fresh-process replay regenerated all inputs, alias selection and catalogs; encoded **{rep['source_groups_reencoded_twice']}** source groups twice; verified every cached vector and identity; reproduced **{rep['unique_head_scores']}** unique scores, **{rep['score_occurrences']}** score occurrences and **{rep['regression_occurrences']}** regression occurrences; and recomputed every contrast, feature-movement diagnostic and family bootstrap exactly.",'',
        f'Parent manifest: `{UB51_MANIFEST}`. Backbone revision: `{REVISION}`. RUN-MANIFEST.json binds the final release.','']
    width=None
    for line in lines:
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width
        else:width=None
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f:f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=m['disposition'],no_new_policy=True,no_reference_promotion=True,
        no_training=True,no_threshold_search=True,no_backbone_updates=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter();r=replay();r['seconds']=time.perf_counter()-started;write(OUT/'REPLAY.json',r)
    report();check_freeze();ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-REPLAY.json'),dict(experiment='FF-UB-52',status='PASS',replay_sha256=sha(OUT/'REPLAY.json'),protected_evaluation='CLOSED'))
    (OUT/'exposure-ledger').mkdir()
    for file in ledger.glob(NAMESPACE+'-*.json'):shutil.copyfile(file,OUT/'exposure-ledger'/file.name)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-52',status='COMPLETE_AND_REPLAYED',parent=UB51_MANIFEST,
        files=files,training_updates=0,no_new_policy=True,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-52-20261018-v01',run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json'),sealed_path=str(OUT)))
    print('FF52_SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()
