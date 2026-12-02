"""Tokenization, exact novelty, source provenance and immutable population freeze."""
import ast
import shutil
import re
import subprocess
import sys
from collections import Counter
from common import *
from population import generate,audit
from surfaces import packets,mapping,shift_packet,signature,identity,SURFACES
from sources import plans

def build_catalog(tokenizer):
    historical=[dict(form=f,**r) for f in FORMS for r in rows(UB44/(f+'-TEXTS.jsonl'))]
    known={r['text'] for r in historical}; records=[]; bytext={}; groups={}; entries=[]
    table=plans()
    for base in historical:
        for new in (False,True):
            r=shift_packet({k:base[k] for k in ('text','fact','question')}) if new else {k:base[k] for k in ('text','fact','question')}
            if r['text'] in bytext: continue
            key,payload,slot,length=table[base['text']]
            if r['text'] in known:
                key,payload,slot,length=table[r['text']]; provenance='HISTORICAL_R'
            else:
                payload=[shift_packet(p) for p in payload]
                length=max(len(tokenizer(p['text'],truncation=False)['input_ids']) for p in payload)
                key=('FF45_C_TRANSPORT',key); provenance='R_SOURCE_TRANSPORT_NONQUERY_PLUS40'
            groupkey=canonical_sha([key,payload,length]); gid=groups.get(groupkey)
            if gid is None:
                gid=len(entries); groups[groupkey]=gid
                entries.append(dict(group_id=gid,identity=groupkey,payload=payload,length=length,
                    provenance=provenance,original_source=key,targets=[]))
            idx=len(records); bytext[r['text']]=idx
            records.append(dict(feature_id=idx,form=base['form'],**r,source_group=gid,source_slot=slot,
                historical=r['text'] in known,tokenization=signature(tokenizer,r)))
            assert payload[slot]['text']==r['text']
            entries[gid]['targets'].append(dict(feature_id=idx,slot=slot))
    assert len(known)==4680 and len(bytext)==len(records)
    # Input-only sample: 64 complete source batches per historical/new stratum, fixed before inference.
    replay=[]
    for provenance in ('HISTORICAL_R','R_SOURCE_TRANSPORT_NONQUERY_PLUS40'):
        eligible=[e for e in entries if e['provenance']==provenance]
        replay += [e['group_id'] for e in sorted(eligible,key=lambda e:stable([NAMESPACE,'replay',e['identity']]))[:64]]
    return records,entries,replay

def packet_audit(public,truth,catalog):
    lookup={r['text']:r for r in catalog}; result=[]; counts=Counter(); strata=Counter()
    for row,t in zip(public,truth):
        for condition in CONDITIONS:
            menus={s:packets(row,row['start'],s,condition) for s in SURFACES}
            for j in range(12):
                b,c=[lookup[menus[s][j]['text']] for s in ('B','C')]
                same=b['tokenization']['count_signature']==c['tokenization']['count_signature']
                # Fixed stratum definitions: exact total length AND per-mention piece counts.
                stratum='SAME_COUNT_SIGNATURE' if same else 'CHANGED_COUNT_SIGNATURE'
                strata[stratum]+=1
                for s in SURFACES:
                    p=menus[s][j]; v=lookup[p['text']]; critical=j==t['edited_slot']
                    if s=='C' and critical: assert not v['historical'],'CRITICAL_C_NOVELTY_FAILURE'
                    kind='critical' if critical else 'goal_trap' if j==t['trap_slot'] else 'distractor'
                    counts[s+'|'+kind+'|'+('known' if v['historical'] else 'novel')]+=1
                    result.append(dict(case_id=row['case_id'],family_id=row['family_id'],surface=s,
                        condition=condition,premise_id=j,feature_id=v['feature_id'],kind=kind,
                        tokenization_stratum=stratum,frame_sha256=canonical_sha(mapping(row,row['start'],s))))
    assert len(result)==17280
    return result,dict(status='PASS',primary_pointwise_packets=len(result),
        primary_decisions=1440,novelty=dict(sorted(counts.items())),BC_packet_strata=dict(strata),
        critical_C_packets=480,all_critical_C_novel=True,
        stratum_rule='same total token count AND ordered identifier-mention piece counts',truncated_packets=0)

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists()
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8'))
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    verify_parent(); p,t,f=generate(); audit_result=audit(p,t,f)
    OUT.mkdir(); (OUT/'source').mkdir()
    for file in HERE.glob('*.py'): shutil.copy2(file,OUT/'source'/file.name)
    for form in FORMS: shutil.copy2(UB44/(form+'-TEXTS.jsonl'),OUT/(form+'-TEXTS.jsonl'))
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    catalog,batches,replay=build_catalog(tokenizer); packet_rows,novelty=packet_audit(p,t,catalog)
    jsonl(OUT/'PUBLIC.jsonl',p); jsonl(OUT/'EVAL-ORACLE.jsonl',t); jsonl(OUT/'FAMILIES.jsonl',f)
    jsonl(OUT/'CATALOG.jsonl',catalog); jsonl(OUT/'SOURCE-BATCHES.jsonl',batches)
    jsonl(OUT/'PUBLIC-PACKET-AUDIT.jsonl',packet_rows)
    write(OUT/'INPUT-AUDIT.json',audit_result); write(OUT/'NOVELTY-TOKENIZATION-AUDIT.json',novelty)
    for name in ('UB40-head.pt','SELECTOR-SCALER.npz','MODEL-FREEZE.json','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl'):
        shutil.copy2(UB44/name,OUT/name)
    for n in COUNTS:
        for tag in ('PUBLIC','ORACLE'): shutil.copy2(UB44/(f'UB42-{tag}-{n}.jsonl'),OUT/(f'UB42-{tag}-{n}.jsonl'))
    write(OUT/'REPLAY-SAMPLE.json',dict(group_ids=sorted(replay),selection='64 per provenance by input-only SHA256 rank',
        all_scores_replayed_from_committed_features=True,encoder_scope='128 complete source batches, including target and companion rows'))
    # Adapter tests cover aliases outside historical range without changing the sealed parser.
    from runtime import language
    for a in (0,1,2,39,42,79):
        for b in (0,1,2,39,42,79):
            if a!=b:
                for form in FORMS: assert language().parse(language().render(a,b,form)['fact'])==(a,b)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',unit_tests=3,stdout=test.stdout,stderr=test.stderr,parser_alias_tests=90,semantic_roundtrips=audit_result['semantic_roundtrips'],
        nonidentity_B_proven=True,sibling_mapping_identity=True,oracle_not_in_neural_interface=True))
    plan=dict(identity='FF-UB-45',status='FROZEN_BEFORE_MODEL_CONTACT',parent=UB44_MANIFEST,
        primary_hypothesis='Frozen local applicability preserves paired STOP/CONTINUE under out-of-catalog nonquery aliases',
        competing_hypotheses=['Role-based transfer','Familiar-coordinate dependence','Identifier-assignment dependence','Tokenization sensitivity'],
        primary='C mixed both-correct sibling families /60; matched A/B',
        strong_pass='A,B,C mixed60/60;criticalC all novel;zero changed semantic labels;zero invalid primary actions',
        surfaces=dict(A='Original query-relative mapping',B='Nonzero cyclic shift of2..39 by SHA256(family,current,goal)%37+1',
            C='B aliases>=2 shifted+40;current0 andgoal1 fixed'),
        arithmetic='Historical packet uses exact historical R batch/row/padding. New C packet transports the matching B complete source batch, shifting all nonquery aliases+40, retains target row and natural padding. Head64 rows after unchanged scaling.',
        arithmetic_caveat='C has no historical batch provenance. Transport is the one prespecified extension of R; changed token/padding lengths are audited. No K/G compact execution.',
        matched_invariants='Identical packet with identical source provenance must reproduce bitwise; different text may change scores.',
        population=dict(families=60,primary_local_decisions=1440,menu_size=12,entities=40,grammar_views=list(CONDITIONS)),
        secondary='Uncorrected rejecting executor; all reached states rerendered; initial action separately from later STOP',
        statistics=dict(resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='whole family with all repeated views',
            individual_intervals='95% exact Clopper-Pearson',paired_effects=['C-B','B-A','C-A'],
            tokenization_strata=['SAME_COUNT_SIGNATURE','CHANGED_COUNT_SIGNATURE'],no_threshold_search=True),
        disposition_rules=['A mixed failure:CANONICAL_CONTROL_FAILURE','A mixed pass,B mixed failure:IDENTIFIER_ASSIGNMENT_SENSITIVITY',
            'A/B mixed pass,C mixed failure:OUT_OF_CATALOG_IDENTIFIER_TRANSFER_LIMIT',
            'All mixed pass but any uniform cell fails:SURFACE_GRAMMAR_INTERACTION',
            'All cells pass:UNSEEN_IDENTIFIER_SURFACE_TRANSFER_SUPPORTED'],
        replay=read(OUT/'REPLAY-SAMPLE.json'),regressions=['UB42 all sizes4views','720 functional roots4views'],
        prediction_boundary='Inference has no oracle-file access; complete all prediction and rollout commitments before scoring worker',
        input_sha256={x.name:sha(x) for x in OUT.iterdir() if x.is_file()},
        source_sha256={x.name:sha(x) for x in HERE.glob('*.py')},
        training_updates=0,backbone_updates=0,calibration=False,protected_evaluation_opened=False)
    write(OUT/'DESIGN-FREEZE.json',plan)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'; ledger.mkdir(exist_ok=True)
    write(ledger/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-45',artifact=str(OUT),
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),family_ids=[r['family_id'] for r in f],
        generation='60 new families and all matched surfaces',fitting=False,selection='input-only mappings and replay sample',
        thresholding=False,diagnostic_inspection='tokenization/novelty only before model contact',terminal_evaluation='authorized after prediction commit',
        protected_evaluation='CLOSED'))
    print('FF45_PRECONTACT_FROZEN',audit_result,novelty,'catalog',len(catalog),'batches',len(batches),flush=True)

if __name__=='__main__': main()
