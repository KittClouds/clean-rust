"""Freeze the three-transition/five-statement ABI and two-join ordering control."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import generate,catalog,audit,QUESTION

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids,receipts)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,values in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),
        ('TRAIN-TEACHER.jsonl',[r for r in truth if r['split']=='TRAIN']),('EVAL-ORACLE.jsonl',[r for r in truth if r['split']=='EVAL']),
        ('RETRIEVAL-RECEIPT.jsonl',receipts)): jsonl(OUT/n,values)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    for n in ('SCORER-INITIAL.pt','FAMILY-SCHEDULE.npy'): shutil.copy2(UB36/n,OUT/n)
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=3,exit_code=tests.returncode,stdout=tests.stdout,stderr=tests.stderr))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='THREE-TRANSITION-FOUR-FACT-POOL-v1',
        observable_text='One initial candidate;the same four public continuation-channel statements;current/goal query for two additional transitions',
        compiled_fields=['text','question_start','evidence_spans'],pooling='Final question-token mean768D plus union mean over all five statement spans768D',
        never_model_input=['world_id','family_id','correct_candidate','witness','matching_position','terminal_position','ordered_pool_premise_ids','public_statement_forms'],
        ordering=dict(SHARED_POOL='One public input-only permutation shared by both candidates and paired worlds;no candidate-specific association',
            JOIN_ORDERED='Two undirected incidence joins order candidate middle,its terminal,other middle,other terminal;no goal/direction/reachability test'),
        programmed_coarse_retrieval='Public observation channel exposes exactly four downstream facts to all candidates;no candidate-conditioned filtering',
        question=QUESTION,
        structural_credit='Four-fact pool selection is programmed;positive control additionally supplies both candidate-to-middle and middle-to-terminal associations through order',
        protected_evaluation_opened=False))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-37',status='FROZEN_BEFORE_FITTING_AND_NEW_EVAL_SCORING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parent_manifest=UB36_MANIFEST,model_revision=REVISION,population=checks,
        architecture='Same98433parameter1536->64 GELU/dropout.1->1 scorer;frozen151032576parameter UltraBERT;new five-statement joint ABI',
        matched_training=dict(TRAIN_families=200,TRAIN_worlds=400,epochs=200,updates_per_arm=1400,
            family_exposures_per_arm=40000,world_exposures_per_arm=80000,candidate_exposures_per_arm=160000,
            initial_state='Byte-identical UB36 initial net checkpoint',family_sequence='Byte-identical UB36 paired-family schedule on new matched TRAIN families',random_seed=SEED,
            objective='Two-candidate menu CE;no auxiliary labels',optimizer='AdamW,lr.001,weight_decay.01',
            scaling='New shared TRAIN-only mean/std over equal candidate exposures from both arms;no EVAL rows',
            selection='Fixed final epoch200;no EVAL-driven tuning',grammar='Same facts and edge-specific forms across arms;each public edge slot has balanced original/contains/passive marginal support before winner assignment'),
        primary='Fresh mixed-syntax INPUT_ORDER first choices,both-correct pairs,and paired JOIN_ORDERED-minus-SHARED_POOL effects',
        secondary='Nine candidate x uniform-pool grammatical combinations;reversed shared-pool order;candidate identity,middle/terminal positions and first failed menu by grammar',
        prediction_boundary='Freeze both heads and shared scaler;commit scores before EVAL oracle scoring',
        bootstrap=dict(unit='paired independent family',replicates=5000,seed=SEED),
        replay_tolerances=dict(features_absolute=1e-4,checkpoint_parameters=0,scores_absolute=1e-6),
        limits='Prospective three-transition contract,four-fact shared observation channel,five-statement encoding. Ordering control supplies both joins but no direction verdict. Results concern complete frozen-encoder/readout assemblies,not a unique neural algorithm,two separately learned operators,or general graph search.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
