"""Prospective freeze: one new head, exact UB21 TRAIN, new independent panel."""
import ast
import shutil
from collections import Counter,defaultdict

import numpy as np

from common import *
import panel
from relevant import catalog,select


def tests():
    from run import weighted_scale
    mean,std=weighted_scale(np.array([[1.,2.],[3.,2.]],np.float32),np.array([1,3]))
    assert np.allclose(mean,[2.5,2.]) and np.allclose(std,[np.sqrt(.75),1.])
    assert len(panel.jobs())==120
    # Same visible item evidence for different queried holders: never answer-filter.
    source=list(rows(UB22/'TRAIN.jsonl'))[0]
    a=select(source); other=dict(source,canonical_question='Does Entity999 hold '+a['item']+'?')
    b=select(other)
    assert a['fact_texts']==b['fact_texts'] and a['closure_texts']==b['closure_texts']
    assert a['text']!=b['text']
    assert a['local_trace']==b['local_trace']
    for spans in a['local_trace'].values():
        for s in spans: assert a['observation_text'][s['start']:s['end']]==s['text']


def main():
    from transformers import AutoTokenizer
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists()
    parents=verify_inputs(full=True)
    pinned=((UB14,'2a6b86b21e62e3819fa8e3efbe590ae45ac33ce063d7f06f15735a245fc7cd61'),
        (LEDGER,'962b9410427d9679a04bb74261ce9046abe841a35c3dbbfb54c14af30ca33b86'),
        (UB15,UB15_MANIFEST),(UB17,UB17_MANIFEST),(UB18,UB18_MANIFEST),
        (UB19,UB19_MANIFEST),(UB20,UB20_MANIFEST),(UB21,UB21_MANIFEST),(UB22,UB22_MANIFEST))
    for root,h in pinned:
        assert sha(root/'RUN-MANIFEST.json')==h
        parents[root]=verify_parent(root,full=True)
    tests()
    train=list(rows(UB22/'TRAIN.jsonl')); assert len(train)==928
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    worlds,cases,locks,eligibility=panel.build(tokenizer)
    unique,links,traces=catalog(train,cases)
    train_full_texts={r['text'] for r in train}
    oldtexts=set(train_full_texts); oldfamilies={r['family_id'] for r in train}
    for root,name in ((UB12,'CASES.jsonl'),(UB13,'CASE-INPUTS.jsonl'),(UB14,'CASE-INPUTS.jsonl'),
        (LEDGER,'CASE-INPUTS.jsonl'),(UB15,'EVAL.jsonl'),(UB20,'CASES.jsonl'),(UB21,'EVAL.jsonl'),(UB22,'EVAL.jsonl')):
        for r in rows(root/name): oldtexts.add(r['text']); oldfamilies.add(r['family_id'])
    assert not oldfamilies.intersection(w['family_id'] for w in worlds)
    oldseeds=set()
    for root,name in ((UB13,'FRESH-WORLDS.jsonl'),(UB14,'CONTRACT-FAMILIES.jsonl'),
        (LEDGER,'FIT-FAMILIES.jsonl'),(UB15,'FAMILIES.jsonl'),(UB21,'FAMILIES.jsonl'),(UB22,'FAMILIES.jsonl')):
        for w in rows(root/name):
            oldseeds.update(c['generator_seed'] for c in w.get('source_generator_witness',w).get('components',[]))
    newseeds=[c['generator_seed'] for w in worlds for c in w['source_generator_witness']['components']]
    assert not oldseeds.intersection(newseeds) and len(newseeds)==len(set(newseeds))
    collisions=[r['case_id'] for r in cases if r['text'] in oldtexts]
    assert not any(r['text'] in train_full_texts for r in cases)
    labelsets=defaultdict(set)
    for r in cases: labelsets[r['text']].add(r['positive_label'])
    assert all(len(s)==1 for s in labelsets.values())
    for lock in locks:
        d,l=lock['D_index'],lock['L_index']
        assert links['EVAL'][d]==links['EVAL'][l], 'excluded rewrites entered relevant context'
    # Context-level duplicates are expected after filtering, including D/L by construction.
    relevant_train={links['TRAIN'][i] for i in range(len(train))}
    relevant_overlap=[r['case_id'] for i,r in enumerate(cases) if links['EVAL'][i] in relevant_train]
    relevant_labels=defaultdict(set)
    for partition,rr in (('TRAIN',train),('EVAL',cases)):
        for i,r in enumerate(rr): relevant_labels[links[partition][i]].add(r['positive_label'])
    assert all(len(s)==1 for s in relevant_labels.values()), 'conflicting filtered-context labels'
    for i,r in enumerate(cases): r['relevant_context_seen_in_train']=links['EVAL'][i] in relevant_train
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,rr in (('EVAL.jsonl',cases),('FAMILIES.jsonl',worlds),('TOKEN-LOCKS.jsonl',locks),
        ('ELIGIBILITY.jsonl',eligibility),('RELEVANT-TEXTS.jsonl',unique),('SELECTION-TRACES.jsonl',traces)):
        jsonl(OUT/name,rr)
    for name in ('TRAIN.jsonl','TRAIN-SCHEDULE.npy','INITIAL-head.pt','QUESTIONS.jsonl'):
        shutil.copy2(UB22/name,OUT/name)
    write(OUT/'RELEVANT-LINKS.json',links)
    write(OUT/'INPUT-AUDIT.json',dict(eval_families=120,eval_rows=len(cases),train_cases=928,
        locked_pairs=len(locks),relevant_unique_texts=len(unique),
        relevant_train_eval_exact_overlaps=len(relevant_overlap),relevant_overlap_cases=relevant_overlap,
        historical_full_input_collisions=collisions,full_train_eval_collisions=0,
        independent_component_seeds=len(newseeds),historical_seeds_compared=len(oldseeds),seed_overlap=0,
        train_question_forms=dict(Counter(r['canonical_question'] for r in train)),
        selection_uses_only='observable strings and compiled item name; frozen UB09 selector',
        relevant_closure_policy='same three public closure spans as existing evidence pool; full inventory-list bytes retained, no truth-directed pruning',
        D_L_relevant_input_equality_checks=len(locks),protected_evaluation_opened=False))
    inputs={p.name:sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-23',
        status='FROZEN_BEFORE_ENCODER_OR_HEAD_CONTACT',source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256=inputs,parent_manifest_sha256={str(p):sha(p/'RUN-MANIFEST.json') for p in parents},
        model_revision=REVISION,bank_source_sha256=bank_sources(),
        candidate='One LOCAL head: Q and E pooled from the same single selected-context encoder forward; Q question mean, E half fact mean plus half closure mean, closure only for zero selected facts',
        comparators='Exact frozen UB22 RELEVANT head/scaler; no retraining',
        selection='Fixed public item-conditioned selector; no holder-answer matching. Role coordinates assigned from full observation before filtering and never rerun. Retain verbatim selected fact/closure wording and source order; no intro/unselected facts.',
        scaling='Q mean/std copied exactly from frozen UB22. Changed E mean/std fitted using the same exposure-weighted TRAIN-only algorithm; std<1e-6 becomes1. Local TRAIN Q re-encoding must match sealed UB22 Q within1e-4, with any floating batch drift recorded. No DEV statistics.',
        training=dict(epochs=225,exposures_per_epoch=448,updates=900,exposures=100800,
            batch_size=128,optimizer='AdamW',learning_rate=.001,weight_decay=.01,seed=SEED,
            loss='ordinary unweighted positive-proposition cross entropy',selection='fixed final epoch'),
        initialization='Exact frozen UB21 initial head bytes;98563-parameter1536->64 GELU dropout.1->3',
        evaluation='New UB23 namespace and120 independent public families balanced40 at1/2/3 regions; base,full paraphrase,D,L. Eligibility frozen before training; no protected evaluation.',
        primary='Original competence, full paraphrase accuracy/TRUE controls/UNKNOWN recall and completeness pairs; D->L exact prediction/probability stability checked as engineered invariance, not a capability gain',
        bootstrap=dict(unit='independent family',replicates=5000,seed_rule='stable([20261014,key])'),
        limits='Both local streams have engineered D/L invariance by exact selected-input identity and reuse. Competence is the substantive comparison. Q interface unchanged with bounded numeric re-encoding drift; E interface/scaling and refitted head constitute the package. Controlled selector supplies structure; one fixed-seed head, no arbitrary-English claim.',
        replay_tolerances=dict(features=1e-4,probabilities=1e-6),protected_evaluation_opened=False))
    print('DESIGN_FROZEN',len(cases),'EVAL',len(unique),'relevant contexts',len(locks),'locks',flush=True)


if __name__=='__main__': main()

