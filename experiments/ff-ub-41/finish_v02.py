"""Fresh-process deterministic replay, independent certificates and release seal."""
import time
import numpy as np
from common import *

def independent_certificate(row,p):
    if not p['valid']: return p['label']==3
    current=row['start']; seen={current}; edges={f['premise_id']:(f['child'],f['parent']) for f in row['facts']}
    used=[]
    for step in p['steps']:
        assert step['current']==current and step['accepted']
        pid=step['choice']
        if pid==12:
            assert not any(a==current for a,b in edges.values())
            assert p['label']==(1 if row['complete'][current] else 2)
            assert p['supporting']==used
            return True
        a,b=edges[pid]; assert a==current and b not in seen
        used.append(pid); current=b; seen.add(b)
    assert current==row['goal'] and p['label']==0 and p['supporting']==used
    return True

def replay():
    from data import generate,catalogs,audit,closure
    from extract import encode
    from predict import compute
    from score import calculate,committed
    check_freeze(); verify_parent(); committed()
    public,truth,families=generate(); history=list(rows(OUT/'HISTORICAL-PUBLIC.jsonl'))
    for n,v in (('PUBLIC-GRAPHS.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families)):
        assert v==list(rows(OUT/n))
    texts,ids=catalogs(public,history)
    assert json.loads(json.dumps(audit(public,truth,families,history,texts,ids)))==read(OUT/'INPUT-AUDIT.json')
    for n,v in ids.items(): assert np.array_equal(v,np.load(OUT/(n+'-STATE-IDS.npy')))
    for n in ('HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','HISTORICAL-SYNTAX.jsonl'):
        assert sha(OUT/n)==sha(UB40/n)
    for root,source,target in ((UB40,'TEACHING-head.pt','UB40-head.pt'),(UB28,'TEACHING-head.pt','UB28-head.pt'),
        (UB40,'SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        assert sha(root/source)==sha(OUT/target)
    deltas={}
    for a in FORMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); old=np.load(UB40/(a+'-FEATURES.npy'),mmap_mode='r')
        assert np.array_equal(raw[:len(old)],old)
        # Always include newly appended contexts, plus a fixed old-prefix sample.
        new=list(range(len(old),len(raw))); sample=new+sorted(range(len(old)),key=lambda i:stable(['UB41-replay',a,i]))[:24]
        value,_=encode(a,sample)
        delta=max(float(np.abs(value[i]-raw[i]).max()) for i in sample); assert delta<=1e-4
        deltas[a]=dict(samples=len(sample),new_contexts=len(new),max_abs=delta)
    p,z,s,cost=compute(); saved=np.load(OUT/'CATALOG-SCORES.npz'); differences={}
    for arm in MODELS: assert np.array_equal(s[arm],saved[arm])
    certificates=0; independent_local_checks=0; history_checks=0
    for name,pr in p.items():
        file=name.replace('|','-'); assert pr==list(rows(OUT/(file+'-PREDICTIONS.jsonl')))
        delta=float(np.abs(z[name]-np.load(OUT/(file+'-LOGITS.npy'))).max()); assert delta<=1e-6
        differences[name]=delta
        population=public if '|FRESH|' in name else history
        for row,pred in zip(population,pr):
            assert independent_certificate(row,pred); certificates+=int(pred['valid'])
        if '|FRESH|' in name:
            for row,t in zip(public,truth):
                reach=closure(row); assert not reach[row['start'],row['goal']]
                actions=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
                assert (actions[0] if actions else 12)==t['local_target']; independent_local_checks+=1
        else:
            for row,t in zip(history,rows(OUT/'HISTORICAL-ORACLE.jsonl')):
                reach=closure(row); cur=row['start']; nxt={f['child']:f['parent'] for f in row['facts']}
                if reach[cur,row['goal']]: label=0
                else:
                    seen=set()
                    while cur in nxt: assert cur not in seen; seen.add(cur); cur=nxt[cur]
                    label=1 if row['complete'][cur] else 2
                assert label==t['label']; history_checks+=1
    m,r,e=calculate(p,z,s)
    assert m==read(OUT/'METRICS.json') and r==list(rows(OUT/'PAIRED-SCORES.jsonl')) and e==list(rows(OUT/'ERRORS.jsonl'))
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,engineering_replay_version='v02-JSON-slot-key-normalization',all_population_and_catalogs_reproduced=True,
        all_parent_backbone_head_scaler_bytes_unchanged=True,feature_replay=deltas,
        all_scalar_scores_exact=True,logit_max_abs_differences=differences,all_uncorrected_rollouts_exact=True,
        metrics_margins_errors_and_family_bootstraps_exact=True,accepted_certificates_checked=certificates,
        independent_fresh_local_checks=independent_local_checks,independent_historical_label_checks=history_checks,
        no_training=True,no_fallback=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); ext=read(OUT/'EXTRACTION.json')
    main=m['results']['mixed']['UB40']; perfect=all(m['results'][c]['UB40']['local']['both_siblings_correct']==60 for c in CONDITIONS)
    preserved=all(m['results'][c]['UB40']['history']['correct']==720 for c in CONDITIONS)
    status='LOCAL_STOP_CONTINUE_CONFLICT_PASSED' if perfect else 'LOCAL_TERMINAL_CONFLICT_HAS_RESIDUAL'
    lines=['# FF-UB-41: the terminal conflict test','',f'**{status}**','',
        f"Frozen UB40 teaching selector: **{main['local']['both_siblings_correct']}/60 mixed-syntax pairs** have both local actions correct. No training, calibration or selection. All unchanged candidate inputs and scores, the incoming goal trap and learned STOP score are exactly identical across siblings.",'',
        '## Contract and attribution','',
        'Sixty independently seeded fresh families supply120 primary states and60 fresh single-incoming terminal controls. A contains Goalâ†’Current and Otherâ†’Current: STOP is correct. B reverses exactly the second edge to Currentâ†’Other: selecting that premise is correct. Names, public coordinates, question,12 candidate IDs/slots, syntax assignments and all other facts remain fixed. Both graphs are acyclic and strictly functional, with complete public records. Neither current can reach Goal; the correct final outcome is FALSE in both siblings. This is local action applicability, not learned global reachability.','',
        'Each current/goal frame uses the exact UB40/UB28 pointwise text, current0/goal1 coordinate ABI and final-layer question768+premise768 feature surface. Twelve independently encoded premises compete against the learned STOP scalar. The exact UB40 teaching and UB28 direction-taught heads,98,434 parameters each, and original TRAIN scaler are copied unchanged. No join, applicability mask, path, role label or family marker is supplied to the learned head. The old rejecting executor only checks a chosen action; it never substitutes a correct action or falls back.','',
        'All sources, public populations, preparation-only oracles, hypotheses and model hashes were frozen before inference. The input-only worker committed every score and uncorrected trace before EVAL-oracle metric scoring. Preparation validates synthetic graph semantics separately. Protected evaluation remains closed. UB28 is a historical comparison, not a new matched training arm.','',
        '## Primary paired local decisions','',
        '| Grammar | UB40 STOP /60 | UB40 CONTINUE /60 | UB40 pairs /60 | UB28 pairs /60 | UB40 min STOP margin | UB40 min outgoing margin |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for c in CONDITIONS:
        x=m['results'][c]['UB40']['local']; old=m['results'][c]['UB28']['local']
        lines.append(f"| {c} | {x['STOP_correct']} | {x['CONTINUE_correct']} | {x['both_siblings_correct']} | {old['both_siblings_correct']} | {x['A_STOP_minus_best_premise']['min']:.6f} | {x['B_outgoing_minus_best_other_action']['min']:.6f} |")
    ci=m['results']['mixed']['UB40_minus_UB28_pair_rate']
    lines+=['',f"Mixed paired-rate difference UB40 minus UB28: {100*ci['estimate']:+.2f}pp;95% family bootstrap [{100*ci['lo95']:+.2f},{100*ci['hi95']:+.2f}],5,000 resamples of60 independent families. All grammar renderings and siblings share those same units. All-success nonparametric intervals can degenerate; they do not establish perfect population performance.",'',
        'The terminal margin is STOP minus the best of all12 premises. The continuation margin is the edited outward score minus the best competing premise or STOP. METRICS.json also retains outgoing-minus-STOP and edited-score-change summaries; PAIRED-SCORES.jsonl retains every13-way score vector, input feature ID, choice and margin. ERRORS.jsonl preserves local and later rollout failures.','',
        '## Exact equivalence audit','',
        'For each of60 pairs under each grammar, all11 unchanged premise packets and STOP receive bit-identical scores;maximum absolute difference is0. The incoming Goalâ†’Current sentence and score remain fixed. Only the reversed premise score is allowed to change. Raw feature IDs agree for every unchanged candidate. Deduplicated pointwise encoding mechanically guarantees this equality: it is an implementation assertion, not evidence of robust whole-document contextual reasoning. The empirical result is whether the edited score crosses the fixed action boundary.','',
        f"All180 full public graph identities and60 family seeds are new relative to checked ancestors ({a['prior_graph_keys_checked']} previous functional graph keys). Many local canonical packets are reused; this is fresh-menu/world testing, not unseen-local-text or unseen-grammar transfer. Mixed menus contain four statements of each taught construction; syntax and slot placement are input-only and shared across siblings. All40 public identity coordinates remain fixed. Finite parsing, canonicalization, graph verification and final completeness logic are engineered.",'',
        '## Separate secondary execution and preservation','',
        '| Grammar | UB40 full sibling pairs /60 | Later STOP correct /60 | Single-incoming local STOP /60 | Single-incoming valid rollout /60 | Historical roots /720 |',
        '|---|---:|---:|---:|---:|---:|']
    for c in CONDITIONS:
        x=m['results'][c]['UB40']; s=x['secondary']
        lines.append(f"| {c} | {s['both_uncorrected_rollouts_correct']} | {s['downstream_STOP_teacher_forced_correct']} | {s['single_incoming_local_STOP_correct']} | {s['single_incoming_valid_rollouts']} | {x['history']['correct']} |")
    lines+=['','The continuation sibling must take its valid outward move, then independently STOP at Other. Teacher-forced later STOP and actually executed later STOP are recorded separately. Local correctness is the primary endpoint even if a later action fails. Every accepted certificate is independently replayed. Both modelsâ€™ historical720 roots /180 families at depths3â€“5 are already inspected regression evidence; full TFU/INVALID confusion remains in METRICS.json.','',
        '## Runtime, replay and disposition','',
        'The initial replay preserved in engineering/REPLAY-FAILURE-v01.txt failed on audit-table equality because JSON serializes numeric object keys as strings. Versioned finish_v02.py normalizes those two slot-count tables through JSON before comparison. No input, model, feature, prediction, metric, tolerance or scientific hypothesis changes. All original frozen sources and the failed replay remain preserved.','',
        f"Feature preparation: {ext['total_seconds']:.3f}s including any model loading; original UB40 raw-feature prefix retained exactly. EXTRACTION.json records new contexts, encoder batch groups and peak CUDA allocation; INFERENCE-COST.json records cached-head scoring time and STOP bias. This phase makes no new online serving-latency claim. Training updates:0. Both head and scaler hashes appear in MODEL-FREEZE.json. Their parent training curves remain sealed in UB40/UB28 rather than being regenerated.",'',
        'Fresh-process replay regenerates the population/catalogs/audits, checks all parent/model/checkpoint/scaler bytes, re-encodes every appended context plus24 old contexts per grammar, reproduces scalar scores, all-state logits, uncorrected rollouts, margins, errors and family bootstraps, and independently validates graph labels, local targets and accepted certificates. REPLAY.json records exact differences. RUN-MANIFEST.json and RELEASE-IDENTITY.json seal the package.','',
        'A pass supports the frozen controller switching between no supported move and one valid move while the misleading incoming goal relationship is held constant, over these finite menus. It does not demonstrate general abstention, global planning, unseen grammar, neural necessity or a unique internal decision algorithm. The programmed finite graph rule remains an exact correctness ceiling. No post-result repair is performed.','',
        f'Model revision `{REVISION}`. Parent UB40 manifest `{UB40_MANIFEST}`. Parent UB28 manifest `{UB28_MANIFEST}`. Literature motivations and their limited relevance are linked in LITERATURE-NOTE.md.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=status,all_grammar_local_pairs_perfect=perfect,
        historical_competence_preserved=preserved,training_updates=0,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-41',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parents=dict(UB40=UB40_MANIFEST,UB28=UB28_MANIFEST),parameters_per_head=98434,training_updates=0,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-41-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
