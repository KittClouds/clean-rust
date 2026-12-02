"""Seal semantic population and entry-equivalence protocol before model contact."""
import ast
import shutil
import subprocess
import sys
from common import *
from population import generate,inspected,audit,direct
from surfaces import mapping,packets,decoy
from catalog import build

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists();verify_parent()
    for file in HERE.glob('*.py'):ast.parse(file.read_text(encoding='utf-8'))
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    public,oracle,families=generate();history=inspected();result=audit(public,oracle,families,history)
    catalog,batches,sample=build(tokenizer,public,history);lookup={r['text']:r for r in catalog}
    rebinding=[];occurrences=[]
    for row in public+history:
        for anchor in ANCHORS:
            before=mapping(row,row['start'],anchor);after=mapping(row,row['terminal_entry'],anchor)
            rebinding.append(dict(domain=row['domain'],case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,
                previous_current=row['start'],terminal=row['terminal_entry'],initial_mapping=before,terminal_mapping=after,
                initial_Entity0_decoy=None if anchor==0 else decoy(row,row['start']),
                terminal_Entity0_decoy=None if anchor==0 else decoy(row,row['terminal_entry']),
                changed_semantic_entity_aliases=[k for k in before if before[k]!=after[k]]))
            for condition in CONDITIONS:
                for phase,current in (('INITIAL',row['start']),('TERMINAL',row['terminal_entry'])):
                    for p in packets(row,current,anchor,condition):
                        r=lookup[p['text']]
                        occurrences.append(dict(domain=row['domain'],case_id=row['case_id'],family_id=row['family_id'],anchor=anchor,
                            condition=condition,phase=phase,premise_id=p['premise_id'],form=p['form'],feature_id=r['feature_id'],
                            historical=r['historical'],Entity0_is_subject=p['fact'].startswith('Entity0 ') if p['form']!='contains' else p['fact'].endswith(' Entity0.')))
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',oracle),('FAMILIES.jsonl',families),('INSPECTED-PUBLIC.jsonl',history),
                       ('EVAL-CATALOG.jsonl',catalog),('EVAL-SOURCE-BATCHES.jsonl',batches),('REBINDING-AUDIT.jsonl',rebinding),
                       ('PUBLIC-PACKET-OCCURRENCES.jsonl',occurrences)):
        jsonl(OUT/name,value)
    for name in ('MOVING-head.pt','SELECTOR-SCALER.npz','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','STATISTICS-DEPENDENCY-RECEIPT.json'):
        shutil.copy2(UB48/name,OUT/name)
    for n in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB48/(f'UB42-{tag}-{n}.jsonl'),OUT/(f'UB42-{tag}-{n}.jsonl'))
    write(OUT/'INPUT-AUDIT.json',result);write(OUT/'TEST-RECEIPT.json',dict(status='PASS',stdout=test.stdout,stderr=test.stderr))
    write(OUT/'REPLAY-SAMPLE.json',dict(known_R_group_ids=sample,rule='First64 known complete source batches by input-only namespace hash rank',
        new_R_group_ids=[g['group_id'] for g in batches if g['provenance']=='NEW_R'],all_head_outputs=True))
    write(OUT/'MODEL-FREEZE.json',dict(status='EXACT_SEALED_UB48_MOVING_DESCENDANT_NO_FITTING',
        artifacts={name:sha(OUT/name) for name in ('MOVING-head.pt','SELECTOR-SCALER.npz')},
        UB40_remains_canonical_reference=True,backbone_updates=0,training_updates=0))
    plan=dict(identity='FF-UB-49',status='PROSPECTIVE_FROZEN_BEFORE_MODEL_CONTACT',parent=UB48_MANIFEST,
        question='Does terminal STOP depend on entry route or on the re-rendered query identifier frame?',
        primary='Fresh Current17 mixed direct terminal STOP /60, with rollout reach coverage and matched reached-terminal STOP /60 separately',
        primary_identity='For every reached terminal:full packets,feature/source provenance and all13 scores must equal direct entry bit-for-bit,even for incorrect actions',
        population=dict(fresh_families=60,matched_Current_anchors=list(ANCHORS),grammar_views=list(CONDITIONS),
            fresh_direct_terminal_decisions=1200,fresh_rollout_roots=1200,inspected_history_families=2),
        construction='Same Goal->Previous->Terminal graph with10 disjoint nuisance edges. Direct changes only entry state to Terminal;rollout starts at Previous. All records complete,40entities,12premises,functional DAG.',
        entry_contract='No forced correct step. If learned initial selection fails,the rollout remains rejected and no reached-terminal comparison is claimed. Direct terminal is independently queried.',
        identifier_contract='Exact sealed UB48 moving renderer for anchors0,9,80,17,90;Goal1;Entity0 noncurrent decoy in shifted frames. Same graph and syntax across anchors. Full-frame alias effects,not a single isolated token intervention.',
        arithmetic='Canonical R full4-row source batches and target positions;original64-row head,FP32 TF32off. No compact runtime.',
        cache='Known frozen encoder features reused exactly from sealed UB48 with full source/model/extraction/scaler/head provenance.64 predeclared known R groups and all new groups independently encoded twice;all known outputs must match parent exactly. Every entry-route head call is freshly executed.',
        no_information_addition='Model sees question/premise text only. All40 public current frames enumerated;no applicability mask,gold path or executor fallback.',
        inspection='Two exposed FF48 families and3 residual failures retained separately;all scientific primary counts from60 new seeded families. Novel graphs do not imply novel local text.',
        statistical=dict(resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='whole60families,all anchors/routes/grammar clustered',
            effects='Each anchor minus0 direct terminal success and margin;exact Clopper-Pearson family intervals'),
        dispositions=['ENTRY_ROUTE_OR_INTERFACE_MISMATCH','INITIAL_REACH_COVERAGE_LIMIT','TERMINAL_REBINDING_SUPPORTED_ON_FRESH_PANEL','IDENTIFIER_DEPENDENT_TERMINAL_SCORE_BOUNDARY','TERMINAL_POLICY_GENERALIZATION_LIMIT'],
        preservation='Historical4320 canonical roots plus exact FF48 Current17 traces in2 inspected families;preserve rejected traces,never repair actions',
        replay='Regenerate all inputs/mappings/catalogs;repeat registered encoder witnesses;all head outputs,entry equivalence,graphs,certificates,statistics;independent final inventory validation',
        training_updates=0,backbone_updates=0,threshold_calibration=False,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-49',artifact=str(OUT),
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),generation='60fresh families;2inspected history families',fitting=False,
        selection='Fixed Current anchors and input-only seeds,batches and witness sample',thresholding=False,protected_evaluation='CLOSED'))
    print('FF49_PRECONTACT_FROZEN',result,'catalog',len(catalog),'batches',len(batches),'known witnesses',len(sample),flush=True)

if __name__=='__main__':main()
