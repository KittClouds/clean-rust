"""Prospective semantic, tokenization, novelty and attribution-probe freeze."""
import ast
import shutil
import subprocess
import sys
from collections import Counter
from common import *
from population import generate,audit
from surfaces import packets,mapping,select_familiar,SURFACES
from catalog import build

def packet_audit(public,truth,catalog,familiar):
    lookup={r['text']:r for r in catalog};values=[];counts=Counter();strata=Counter();novel_exposure=0
    for row,t in zip(public,truth):
        for condition in CONDITIONS:
            menus={s:packets(row,row['start'],s,condition,familiar) for s in SURFACES}
            assert any('Entity82' in p['fact'] for p in menus['N'])
            novel_exposure+=1
            for j in range(12):
                a=lookup[menus['A'][j]['text']]
                for s in SURFACES:
                    r=lookup[menus[s][j]['text']]
                    st='SAME_COUNT_SIGNATURE' if a['tokenization']['count_signature']==r['tokenization']['count_signature'] else 'CHANGED_COUNT_SIGNATURE'
                    kind='critical' if j==t['edited_slot'] else 'goal_trap' if j==t['trap_slot'] else 'distractor'
                    counts[s+'|'+kind+'|'+('cumulative_known' if r['historical'] else 'cumulative_novel')]+=1
                    strata[s+'|'+st]+=1
                    values.append(dict(case_id=row['case_id'],family_id=row['family_id'],surface=s,condition=condition,
                        premise_id=j,feature_id=r['feature_id'],kind=kind,tokenization_stratum=st,
                        frame_sha256=canonical_sha(mapping(row,row['start'],s,familiar))))
    assert len(values)==23040 and novel_exposure==480
    return values,dict(status='PASS',primary_decisions=1920,primary_packet_occurrences=len(values),
        novelty=dict(counts),A_to_surface_count_strata=dict(strata),N_menus_with_Entity82=novel_exposure,truncation=False,
        familiarity='F identifier is in original2..39;F questions may be novel. U80 was not in selector teaching but is already in UB46 cumulative catalog. N82 absent from cumulative catalog.',
        stratum_rule='A versus intervention: same total length and ordered per-identifier piece counts')

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists()
    for file in HERE.glob('*.py'):ast.parse(file.read_text(encoding='utf-8'))
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    verify_parent();tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    selection=select_familiar(tokenizer);familiar=selection['selected_alias']
    public,truth,families=generate();result=audit(public,truth,families,familiar)
    catalog,groups,probes,probe_truth,sample=build(tokenizer,public,familiar)
    packet_rows,novelty=packet_audit(public,truth,catalog,familiar)
    dependency=read(UB46/'STATISTICS-DEPENDENCY-RECEIPT.json')
    for name,h in dependency['files'].items():assert sha(DEPENDENCIES/name)==h
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('CATALOG.jsonl',catalog),
                       ('SOURCE-BATCHES.jsonl',groups),('PUBLIC-PACKET-AUDIT.jsonl',packet_rows),('PROBE-PUBLIC.jsonl',probes),('PROBE-ORACLE.jsonl',probe_truth)):
        jsonl(OUT/name,value)
    write(OUT/'FAMILIAR-ANCHOR-SELECTION.json',selection);write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'NOVELTY-TOKENIZATION-AUDIT.json',novelty)
    for name in ('UB40-head.pt','SELECTOR-SCALER.npz','MODEL-FREEZE.json','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','STATISTICS-DEPENDENCY-RECEIPT.json'):
        shutil.copy2(UB46/name,OUT/name)
    for n in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB46/(f'UB42-{tag}-{n}.jsonl'),OUT/(f'UB42-{tag}-{n}.jsonl'))
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',unit_tests=3,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'REPLAY-SAMPLE.json',dict(group_ids=sample,selection='Up to64 complete source batches per input-provenance by input-only hash rank',
        encoder_scope='All declared provenance strata, sampled source batches;remaining features hash-verified',all_head_outputs_replayed=True))
    plan=dict(identity='FF-UB-47',status='FROZEN_BEFORE_MODEL_CONTACT',parent=UB46_MANIFEST,
        question='Fixed Entity0 dependence versus familiar nonzero Current versus training-unseen Current80 and nonquery82 control',
        primary='Mixed paired STOP/CONTINUE correctness for A,F,U,N /60;A required control;F versus U principal attribution comparison',
        familiar_anchor=selection,surfaces=dict(A='Current0 Goal1,nonquery42..79',F=f'Current{familiar},all other public identities unchanged',
            U='Current80,all other public identities unchanged',N='Current0;first visible nonquery identity becomes82,label-independent;Goal1'),
        novelty_baselines=['Original pre-anchor UB44 exact-input catalog','Cumulative UB46 exact-input catalog','Frozen selector teaching identifier vocabulary'],
        probe_contract='960 score-only occurrences:60 families x4 grammar views x four crossed0/80 question/premise cells. No graph-world accuracy or executor for probes.',
        probe_score='Original scaler,64-row head;one target at its original edited-premise row,other standardized rows zero;retain target logit and STOP difference only',
        probe_effects=['sQ0P0-sQ80P0','sQ80P80-sQ0P80','half sum of two alignment effects','sQ80P0-sQ80P80'],
        probe_identity_gate='Q0P0 equals world A outward score;Q80P80 equals world U outward score at same head row',
        arithmetic='Known packets inherit exact UB46 R full source batches/slots. New F packets use simultaneous0<->F permutation;N uses selectedAlias<->82. Cross probes change premise0/80 and question0/80 separately in each row of the complete A source batch. Natural padding;FP32 TF32off;original64-row head.',
        no_mask_or_gold_path='Catalog enumerates every public current entity,not an oracle path;scorer sees only text/frozen features. Verifier rejects without correction.',
        statistics=dict(resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='whole60 families,all sibling/surface/grammar and probe cells clustered',
            world_effects=['F-A','U-A','N-A','F-U'],individual_intervals='95% exact Clopper-Pearson',probe_effects='Per-family grammar means plus per-view distributions'),
        dispositions=['A mixed fails:ANCHOR_ATTRIBUTION_CONTROL_FAILURE','F passes,U fails:UNSEEN_CURRENT_RENDERING_SENSITIVITY',
            'F/U fail,N passes:FIXED_CURRENT_ANCHOR_DEPENDENCE_SUPPORTED','F/U/N fail:CURRENT_ANCHOR_AND_NOVEL_EXPOSURE_SENSITIVITY',
            'F fails,U passes:FAMILIAR_CURRENT_RENDERING_SENSITIVITY','F/U/N pass:CURRENT_ANCHOR_TRANSFER_SUPPORTED',
            'F/U pass,N fails:NONQUERY_NOVEL_EXPOSURE_SENSITIVITY'],
        interpretation='F failure with tokenizer-count matching strengthens evidence against generic unseen-number effects. Crossing tests observable scoring responses,not a unique internal algorithm. Token lengths and contextual positions can still differ;no diagnostic probe fitting.',
        population=dict(families=60,world_initial_decisions=1920,score_only_probe_occurrences=960,menu_size=12,entities=40,grammar_views=list(CONDITIONS)),
        replay=read(OUT/'REPLAY-SAMPLE.json'),regressions='Canonical LEGACY UB42 and720 historical roots under4 views',
        commit_boundary='All world and probe features/scores/traces committed before either oracle scoring phase',
        training_updates=0,backbone_updates=0,calibration=False,adapter_implementation=False,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger';ledger.mkdir(exist_ok=True)
    write(ledger/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-47',freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),artifact=str(OUT),
        generation='60 new paired families plus separately identified score probes',fitting=False,thresholding=False,
        selection='Tokenizer-only F choice;public-only N identity and source batches',diagnostic_inspection='Input audits before contact',
        terminal_evaluation='Only after all predictions committed',protected_evaluation='CLOSED'))
    print('FF47_PRECONTACT_FROZEN','F=',familiar,'catalog',len(catalog),'batches',len(groups),'replay',len(sample),novelty,flush=True)

if __name__=='__main__':main()
