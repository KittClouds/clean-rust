"""Bind historical TRAIN and freeze a fresh public panel before model contact."""
import ast
import shutil
from collections import Counter,defaultdict

import numpy as np

from common import *
import panel


def tests():
    panel.LAYOUT.restore()
    q=frozen('compiler',UB07).compile_question('Does Mira hold Orin?')
    assert q['operator_id']=='IDENTITY'
    assert len(panel.jobs())==120
    assert Counter(x['regions'] for x in panel.jobs())=={1:40,2:40,3:40}
    from run import weighted_scale
    x=np.array([[1.,2.],[3.,2.]],np.float32)
    mean,std=weighted_scale(x,np.array([1,3]))
    assert np.allclose(mean,[2.5,2.]) and np.allclose(std,[np.sqrt(.75),1.])


def main():
    from transformers import AutoTokenizer
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    tests(); assert not OUT.exists()
    parents=verify_inputs(full=True)
    for root,expected in ((UB15,UB15_MANIFEST),(UB17,UB17_MANIFEST),(UB18,UB18_MANIFEST),
                          (UB19,UB19_MANIFEST),(UB20,UB20_MANIFEST)):
        assert sha(root/'RUN-MANIFEST.json')==expected
        parents[root]=verify_parent(root,full=True)
    train=list(rows(UB15/'ORIGINAL-TRAIN.jsonl'))+list(rows(UB15/'TEACHING-TRAIN.jsonl'))
    assert len(train)==928
    schedule=np.load(UB15/'TEACHING-SCHEDULE.npy')
    assert schedule.shape==(225,448) and schedule.max()<len(train)
    assert int((schedule<448).sum())==50400
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
    worlds,cases,locks,eligibility=panel.build(tokenizer)
    assert len(cases)==1920 and len(worlds)==120
    assert len({x['family_id'] for x in worlds})==120
    oldfamilies=set(r['family_id'] for r in train); oldtexts=set(r['text'] for r in train); oldseeds=set()
    for root,name in ((UB12,'CASES.jsonl'),(UB13,'CASE-INPUTS.jsonl'),(UB14,'CASE-INPUTS.jsonl'),
                      (LEDGER,'CASE-INPUTS.jsonl'),(UB15,'EVAL.jsonl'),(UB20,'CASES.jsonl')):
        for r in rows(root/name):
            oldfamilies.add(r['family_id']); oldtexts.add(r['text'])
    for root,name in ((UB13,'FAMILIES.jsonl'),(UB14,'CONTRACT-FAMILIES.jsonl'),
                      (UB15,'FAMILIES.jsonl')):
        if (root/name).exists():
            for w in rows(root/name):
                source=w.get('source_generator_witness',w)
                oldseeds.update(c['generator_seed'] for c in source.get('components',[]))
    newseeds=[c['generator_seed'] for w in worlds for c in w['source_generator_witness']['components']]
    assert not oldfamilies.intersection(w['family_id'] for w in worlds)
    assert not oldseeds.intersection(newseeds)
    assert len(newseeds)==len(set(newseeds))
    traintexts={r['text'] for r in train}
    collisions=[dict(case_id=r['case_id'],historical_input=True,training_input=r['text'] in traintexts)
                for r in cases if r['text'] in oldtexts]
    assert not any(r['training_input'] for r in collisions)
    labels=defaultdict(set)
    for r in cases: labels[r['text']].add(r['positive_label'])
    assert all(len(x)==1 for x in labels.values())
    for r in cases:
        assert r['positive_label']==r['label'] and r['operator_id']=='IDENTITY'
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,values in (('TRAIN.jsonl',train),('EVAL.jsonl',cases),('FAMILIES.jsonl',worlds),
                        ('TOKEN-LOCKS.jsonl',locks),('ELIGIBILITY.jsonl',eligibility)):
        jsonl(OUT/name,values)
    shutil.copy2(UB15/'TEACHING-SCHEDULE.npy',OUT/'TRAIN-SCHEDULE.npy')
    shutil.copy2(UB15/'INITIAL-head.pt',OUT/'INITIAL-head.pt')
    questions=sorted({r['canonical_question'] for r in train+cases})
    jsonl(OUT/'QUESTIONS.jsonl',[dict(index=i,text=q,text_sha256=bytes_sha(q.encode()))
                                 for i,q in enumerate(questions)])
    write(OUT/'INPUT-AUDIT.json',dict(train_cases=928,train_original=448,train_teaching=480,
        eval_families=120,eval_rows=len(cases),locked_pairs=len(locks),
        independent_component_seeds=len(newseeds),historical_component_seeds_compared=len(oldseeds),
        historical_component_seed_overlap=0,
        preparation_defects_repaired=['Before freeze/model contact: sealed UB20 helper used a plain locks import; explicitly bound that import to its hash-verified UB20 module. No parent file changed.'],
        train_questions=dict(Counter(r['canonical_question'] for r in train)),
        eval_questions=dict(Counter(r['canonical_question'] for r in cases)),
        unseen_eval_questions=sorted({r['canonical_question'] for r in cases}-{r['canonical_question'] for r in train}),
        historical_canonical_collisions=collisions,train_eval_collisions=0,
        protected_evaluation_opened=False))
    inputs={p.name:sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-21',
        status='FROZEN_BEFORE_FEATURE_EXTRACTION_OR_FITTING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256=inputs,
        parent_manifest_sha256={str(p):sha(p/'RUN-MANIFEST.json') for p in parents},
        model_revision=REVISION,bank_source_sha256=bank_sources(),
        arms={'CONTEXT':'jointly contextual Q plus unchanged contextual E',
              'ISOLATED':'canonical question alone, final non-special question-token mean; unchanged contextual E'},
        isolated_input='Bare compiled positive question, no Observation/Question prefix, no world, same tokenizer specials; one deterministic encoding per exact question form reused by identity',
        data='Exact historical UB15 TRAIN rows and TEACHING schedule; fresh UB21 namespace using pinned UB13/14 generator; 120 independent public families, 1/2/3 regions',
        evaluation='Original base, full paraphrase, UB17-style D, UB20 position-locked L; D/L eligible by tokenizer only before fitting; all four cases required per retained family',
        architecture='1536->64 GELU dropout.1->3;98563 trainable head parameters per arm;151032576 frozen encoder parameters',
        scaling='Both arms apply exposure-weighted TRAIN-only mean/std on identical scheduled rows. Evidence statistics exactly equal. Q statistics fitted per interface. std<1e-6 becomes1. No DEV statistics. This refits contextual scaling versus UB15 and measures complete interface packages.',
        training=dict(epochs=225,exposures_per_epoch=448,updates=900,exposures=100800,
            batch_size=128,optimizer='AdamW',learning_rate=.001,weight_decay=.01,
            seed=SEED,loss='ordinary unweighted positive-proposition cross entropy',
            selection='fixed final epoch; no evaluation checkpoints/thresholds/recipe adjustment'),
        matching='Same raw E, labels, schedule, head architecture, initial state, RNG reset/dropout stream, optimizer and number of updates; only Q feature interface and its TRAIN scaling differ',
        primary='Original competence, paired L-D loss and between-arm difference-in-differences; full paraphrase; F/U paired correctness; TRUE controls',
        secondary='per-class confusion, false certainty/abstention, confidence, per-region, paired prediction transitions, isolated-Q invariance and number of distinct question vectors',
        bootstrap=dict(unit='independent world family',replicates=5000,seed_rule='stable([20261014,key])'),
        limits='Isolated Q may be constant under role coordinates; E remains globally contextual. No automatic promotion or general English claim. One seed/fit per arm; intervals concern families, not training-seed uncertainty.',
        replay_tolerances=dict(features=1e-4,probabilities=1e-6),protected_evaluation_opened=False))
    print('PANEL_FROZEN',len(cases),'rows',len(locks),'locked pairs',len(questions),'question forms',flush=True)


if __name__=='__main__': main()
