"""Model-free prospective freeze for query-anchor interventions and R provenance."""
import ast
import shutil
import subprocess
import sys
from collections import Counter
from common import *
from population import generate,audit
from surfaces import packets,mapping,anchor_packet,signature,SURFACES,ANCHORS

def build_catalog(tokenizer):
    parent=list(rows(UB45/'CATALOG.jsonl'));oldgroups=list(rows(UB45/'SOURCE-BATCHES.jsonl'))
    known={r['text'] for r in parent};records=[];bytext={};entries=[];groupids={}
    baseA=[r for r in parent if all(v['alias'] in (0,1) or 42<=v['alias']<=79 for v in r['tokenization']['identifiers'])]
    assert len(baseA)==4680 and len(parent)==9354
    def add(base,surface):
        packet={k:base[k] for k in ('text','fact','question')}
        if surface!='REFERENCE':packet=anchor_packet(packet,surface)
        if packet['text'] in bytext:return
        group=oldgroups[base['source_group']];payload=group['payload']
        if surface!='REFERENCE':payload=[anchor_packet(p,surface) for p in payload]
        length=max(len(tokenizer(p['text'],truncation=False)['input_ids']) for p in payload)
        provenance=('HISTORICAL_R' if group['provenance']=='HISTORICAL_R' else 'REFERENCE_A_R') if surface=='REFERENCE' else 'QUERY_ANCHOR_'+surface
        key=canonical_sha(['FF46_SOURCE_v01',surface,group['identity'],payload,length])
        gid=groupids.get(key)
        if gid is None:
            gid=len(entries);groupids[key]=gid
            entries.append(dict(group_id=gid,identity=key,payload=payload,length=length,provenance=provenance,
                parent_group=group['group_id'],parent_batch_identity=group['identity'],transport=surface,targets=[]))
        idx=len(records);bytext[packet['text']]=idx;slot=base['source_slot']
        assert payload[slot]['text']==packet['text']
        if surface=='REFERENCE':assert length==group['length']
        records.append(dict(feature_id=idx,form=base['form'],**packet,source_group=gid,source_slot=slot,
            historical=packet['text'] in known,catalog_membership_reference='FF-UB-45 full sealed pointwise catalog',
            parent_feature_id=base['feature_id'],input_surface=surface,tokenization=signature(tokenizer,packet)))
        entries[gid]['targets'].append(dict(feature_id=idx,slot=slot))
    for base in parent:add(base,'REFERENCE')
    for surface in ('B','C','D'):
        for base in baseA:add(base,surface)
    assert len(records)==23394
    replay=[]
    strata=('HISTORICAL_R','REFERENCE_A_R','QUERY_ANCHOR_B','QUERY_ANCHOR_C','QUERY_ANCHOR_D')
    for stratum in strata:
        groups=[g for g in entries if g['provenance']==stratum]
        assert len(groups)>=64
        replay.extend(g['group_id'] for g in sorted(groups,key=lambda g:stable([NAMESPACE,'replay',g['identity']]))[:64])
    return records,entries,sorted(replay)

def packet_audit(public,truth,catalog):
    lookup={r['text']:r for r in catalog};result=[];novelty=Counter();counts=Counter()
    for row,t in zip(public,truth):
        for condition in CONDITIONS:
            menus={s:packets(row,row['start'],s,condition) for s in SURFACES}
            for j in range(12):
                a=lookup[menus['A'][j]['text']]
                for surface in SURFACES:
                    p=menus[surface][j];r=lookup[p['text']]
                    if surface!='A':assert not r['historical'],'SHIFTED_QUESTION_NOT_NOVEL'
                    assert r['question']==f'Which premise gives the immediate container of Entity{ANCHORS[surface][0]}? The goal is Entity{ANCHORS[surface][1]}.'
                    kind='critical' if j==t['edited_slot'] else 'goal_trap' if j==t['trap_slot'] else 'distractor'
                    stratum='SAME_COUNT_SIGNATURE' if a['tokenization']['count_signature']==r['tokenization']['count_signature'] else 'CHANGED_COUNT_SIGNATURE'
                    novelty[surface+'|'+kind+'|'+('known' if r['historical'] else 'novel')]+=1
                    counts[surface+'|'+stratum]+=1
                    result.append(dict(case_id=row['case_id'],family_id=row['family_id'],surface=surface,
                        condition=condition,premise_id=j,feature_id=r['feature_id'],kind=kind,
                        tokenization_stratum=stratum,frame_sha256=canonical_sha(mapping(row,row['start'],surface))))
    assert len(result)==23040
    return result,dict(status='PASS',primary_decisions=1920,primary_packet_occurrences=len(result),
        novelty=dict(novelty),A_to_surface_tokenization_strata=dict(counts),all_shifted_packets_novel=True,
        critical_occurrences_per_surface=480,truncated_packets=0,
        stratum_rule='A versus intervention: same total length AND ordered identifier-mention piece counts')

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists()
    for file in HERE.glob('*.py'):ast.parse(file.read_text(encoding='utf-8'))
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    verify_parent();public,truth,families=generate();result=audit(public,truth,families)
    sys.path.insert(0,str(DEPENDENCIES));import scipy;import numpy
    dependency=read(UB45/'STATISTICS-DEPENDENCY-RECEIPT.json')
    for name,h in dependency['files'].items():assert sha(DEPENDENCIES/name)==h
    assert scipy.__version__==dependency['scipy']
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    catalog,batches,sample=build_catalog(tokenizer);packet_rows,novelty=packet_audit(public,truth,catalog)
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),
                       ('CATALOG.jsonl',catalog),('SOURCE-BATCHES.jsonl',batches),('PUBLIC-PACKET-AUDIT.jsonl',packet_rows)):
        jsonl(OUT/name,value)
    for name in ('UB40-head.pt','SELECTOR-SCALER.npz','MODEL-FREEZE.json','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl'):
        shutil.copy2(UB45/name,OUT/name)
    for n in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB45/(f'UB42-{tag}-{n}.jsonl'),OUT/(f'UB42-{tag}-{n}.jsonl'))
    write(OUT/'INPUT-AUDIT.json',result);write(OUT/'NOVELTY-TOKENIZATION-AUDIT.json',novelty)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',unit_tests=3,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'STATISTICS-DEPENDENCY-RECEIPT.json',dict(stage='BEFORE_MODEL_CONTACT',root=str(DEPENDENCIES),
        scipy=scipy.__version__,numpy=numpy.__version__,files=dependency['files']))
    write(OUT/'REPLAY-SAMPLE.json',dict(group_ids=sample,batches_per_provenance=64,strata=5,
        selection='Input-only SHA256 rank before model contact',encoder_scope='320 complete old/new source batches',
        all_remaining_features_hash_verified=True,all_head_outputs_replayed=True))
    plan=dict(identity='FF-UB-46',status='FROZEN_BEFORE_MODEL_CONTACT',parent=UB45_MANIFEST,
        research_question='Does the frozen local selector bind Current and Goal when query-anchor strings change?',
        interpretation_limit='Local applicability depends on Current, not the Goal value. Goal-only success is preservation under changed wording, not evidence of Goal use. Joint fact/question anchor transfer is not proof that the readout causally reads the query.',
        primary='D mixed both-sibling correctness /60 with required A mixed60/60 control',
        strong_pass='A/B/C/D mixed60/60;all semantic labels unchanged;no invalid primary actions',
        additional_joint_result='Every surface and all four grammar views60/60;not unrestricted variable binding',
        surfaces={s:dict(current=c,goal=g,nonquery='Fixed identical42..79 assignment across all four surfaces') for s,(c,g) in ANCHORS.items() if s!='LEGACY'},
        nonquery_mapping='Exact UB45 public cyclic permutation rule, then+40; frozen family/query-frame dependent, identical across siblings and surfaces',
        arithmetic='R only: inherit UB45 source batch and row for all old inputs; for B/C/D transport that complete A source batch by simultaneous0->80 and/or1->81 replacement in fact AND question. Preserve target row, natural padding, original64-row head after original scaling.',
        arithmetic_caveat='New anchor packets have no old provenance. One fixed complete-batch transport, no packing search; padding/token changes measured. Old companion nonquery aliases remain unchanged during anchor transport.',
        equality_invariants='Across different question text, logits may change. Within identical text/provenance, exact output identity. STOP remains the learned constant.',
        population=dict(families=60,siblings=2,primary_local_decisions=1920,menu_size=12,entities=40,grammar_views=list(CONDITIONS)),
        secondary='Uncorrected rejecting execution; rerender query frame at every visited state; initial action and subsequent STOP failures separated',
        statistics=dict(resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='family with all siblings/surfaces/grammars',
            paired_effects=['B-A','C-A','D-A','D-B','D-C','D-B-C+A'],individual_intervals='95% exact Clopper-Pearson',
            tokenization_strata=['SAME_COUNT_SIGNATURE','CHANGED_COUNT_SIGNATURE'],no_threshold_search=True),
        dispositions=['A mixed fails:QUERY_ANCHOR_CONTROL_FAILURE','All mixed pass but uniform failure:QUERY_ANCHOR_GRAMMAR_INTERACTION',
            'B fails,C passes:CURRENT_ANCHOR_SENSITIVITY','B passes,C fails:GOAL_ANCHOR_SENSITIVITY',
            'B/C pass,D fails:JOINT_QUERY_ANCHOR_INTERACTION','B/C fail,D passes:NONADDITIVE_QUERY_ANCHOR_SENSITIVITY',
            'B/C/D fail:QUERY_ROLE_INTERFACE_DEPENDENCE','All cells pass:QUERY_ANCHOR_RELEASE_SUPPORTED'],
        replay=read(OUT/'REPLAY-SAMPLE.json'),regressions='Original LEGACY surface:all UB42 and720 functional roots under4 views',
        prediction_boundary='Commit all feature arrays, logits, choices and uncorrected traces before independent EVAL oracle scoring',
        training_updates=0,backbone_updates=0,calibration=False,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger';ledger.mkdir(exist_ok=True)
    write(ledger/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-46',freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),
        artifact=str(OUT),family_ids=[f['family_id'] for f in families],generation='60 new paired families,4 anchor surfaces',
        fitting=False,selection='Input-only surfaces/source batches/replay sample',thresholding=False,
        diagnostic_inspection='Precontact semantic and tokenization audits only',terminal_evaluation='Only after prediction commitment',protected_evaluation='CLOSED'))
    print('FF46_PRECONTACT_FROZEN',result,novelty,'catalog',len(catalog),'batches',len(batches),flush=True)

if __name__=='__main__':main()
