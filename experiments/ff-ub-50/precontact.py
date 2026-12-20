"""Prospective local counterfactual matrix and fresh graph firewall."""
import ast
import shutil
import subprocess
import sys
from common import *
from selection import select
from population import generate,probes,audit
from surfaces import pairs,key,packets,mapping
from catalog import build

def packet_occurrences(public,selection,lookup):
    for row in public:
        for c,n in pairs(selection):
            surface=key(c,n)
            for condition in CONDITIONS:
                for phase,current in (('INITIAL',row['start']),('PARTNER_QUERY',row['paired_entity'])):
                    for p in packets(row,current,surface,condition,selection):
                        r=lookup[p['text']]
                        yield dict(case_id=row['case_id'],family_id=row['family_id'],surface=surface,condition=condition,
                            phase=phase,premise_id=p['premise_id'],form=p['form'],feature_id=r['feature_id'],parent_cache_member=r['historical'])

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists();verify_parent()
    for p in HERE.glob('*.py'):ast.parse(p.read_text())
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True);selection=select(tokenizer)
    public,truth,families=generate();ps,pt=probes(selection);result=audit(public,truth,families,selection)
    catalog,groups,ps,sample=build(tokenizer,public,ps,selection);lookup={r['text']:r for r in catalog}
    occ=packet_occurrences(public,selection,lookup)
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('PROBE-PUBLIC.jsonl',ps),
                       ('PROBE-ORACLE.jsonl',pt),('EVAL-CATALOG.jsonl',catalog),('EVAL-SOURCE-BATCHES.jsonl',groups),('PUBLIC-PACKET-LEDGER.jsonl',occ)):
        jsonl(OUT/name,value)
    write(OUT/'ALIAS-SELECTION.json',selection);write(OUT/'INPUT-AUDIT.json',result)
    for name in ('MOVING-head.pt','SELECTOR-SCALER.npz','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','STATISTICS-DEPENDENCY-RECEIPT.json'):
        shutil.copy2(UB49/name,OUT/name)
    for count in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB49/(f'UB42-{tag}-{count}.jsonl'),OUT/(f'UB42-{tag}-{count}.jsonl'))
    old=list(rows(UB49/'FAILING-PACKETS.jsonl'))
    witness=next(p for p in old if p['domain']=='FRESH' and 'Entity17 immediately contains Entity16.' in p['text'])
    write(OUT/'INSPECTED-WITNESS.json',dict(parent=UB49_MANIFEST,**witness))
    write(OUT/'MODEL-FREEZE.json',dict(status='EXACT_FROZEN_UB48_MOVING_HEAD',artifacts={n:sha(OUT/n) for n in ('MOVING-head.pt','SELECTOR-SCALER.npz')},
        no_training=True,no_threshold_change=True,UB40_remains_canonical=True))
    write(OUT/'REPLAY-SAMPLE.json',dict(known_R_group_ids=sample,new_R_group_ids=[g['group_id'] for g in groups if g['provenance']=='NEW_R'],
        rule='Up to32 known complete source groups per parent by input-only hash rank,plus every new source group;each encoded twice'))
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',stdout=tests.stdout,stderr=tests.stderr))
    plan=dict(identity='FF-UB-50',status='FROZEN_BEFORE_NEURAL_CONTACT',parent=UB49_MANIFEST,
        question='Is the inspected false-container score an isolated identifier/grammar island or a broader valid-invalid overlap?',
        intervention='Direction flips,neighbor substitutions,Current substitutions,taught grammar,and fixed-premise question-only changes',
        selection=selection,selection_uses='Tokenizer signatures and historical identifier/catalog membership only;no neural scores or labels',
        representation='Experimental injective paired-role frame:Current C,public partner N,Goal1,37 fixed disjoint nuisance aliases;same backgrounds across every surface and sibling. On transition C/N swap semantic participants. Feature dimensions,question template,pooler,scaler and head unchanged.',
        population=result,probe_occurrences=len(ps),probe_contract='Finite score-only factorial:all C/N pairs x3 forms x2 directions x3 question roles. No complete-world accuracy or executor for question-only mismatches.',
        primary_endpoints=['Current17 matched-familiar-neighbor active joint paired families /60','Current17 token-matched unseen-neighbor active paired families /60',
            'Current17 changed-signature unseen-neighbor active paired families /60','Matched-Current active joint paired families /60 withNeighbor16'],
        world_primary='Both STOP and CONTINUE initial actions correct;all35 surfaces and4views reported;C17_N16 is inspected-witness recombination,excluded from fresh-primary sums',
        secondary='Uncorrected full execution and subsequent STOP;initial error versus later failure reported separately',
        score_primary='Signed score minus original STOP;direction-pair correctness;question child-versus-parent effects;max invalid and min valid score forCurrent17 QC,all QC,andall question roles',
        overlap_rule='Report fixed finite score ranges and min-valid minus max-invalid gaps only. No optimal threshold computation,no score adjustment,no decision repair.',
        disposition_scope='ALL_CURRENTS_ORIGINAL_QUERY;all-question-role overlap is a separate extended diagnostic',
        arithmetic='Canonical R,FP32 TF32off,frozen1536D interface. Known pointwise features inherit exact UB49 then UB48 provenance;new inputs fixed4-row source batches. Every world and probe head execution has64rows;probe target row0.',
        catalog='All12 candidates for both public declared query participants. No applicability mask,gold path or oracle-selected premise;executor rejects wrong actions without fallback.',
        score_identity_gate='Edited world premise must equal its matching original-question probe score exactly. Known witness must equal sealed UB49 score.',
        counterfactual_identity_gate='All unchanged premise logits and STOP must remain exact across sibling edge reversals and neighbor-only substitutions with Current fixed.',
        statistical=dict(resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='whole60families,all surfaces,siblings andgrammar clustered',
            intervals='95% exact Clopper-Pearson family rates',effects='Surface mixed paired accuracy versus inspected witness surface,explicitly descriptive'),
        dispositions=['SCORE_OR_RENDERING_INTERFACE_MISMATCH','FINITE_LOCAL_SCORE_OVERLAP','ISOLATED_FALSE_POSITIVE_WITHIN_TESTED_GRID','BROADER_FALSE_POSITIVE_BOUNDARY'],
        preservation='4320 historical canonical executions;inspected packet marked separately. No reference promotion,teaching,calibration or backbone changes.',
        replay='Regenerate tokenizer selection,graphs,probes andregistry;allregisteredencoderwitnesses twice;allknowncachedfeatures;allheadscores/prooftraces;independentmetric andfinalhashvalidation',
        training_updates=0,backbone_updates=0,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-50',artifact=str(OUT),
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),generation='60construction-disjoint paired families andfinite score matrix',
        fitting=False,selection='Tokenizer and public metadata only',thresholding=False,protected_evaluation='CLOSED'))
    print('FF50_FROZEN','Current',selection['currents'],'Neighbor',selection['neighbors'],result,'probes',len(ps),'catalog',len(catalog),flush=True)

if __name__=='__main__':main()
