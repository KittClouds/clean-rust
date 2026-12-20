"""Prospective matched public-completeness contracts with immutable fact blocks."""
import copy
from collections import Counter, defaultdict
import unittest

from common import *

ARMS = ('UB09','UB11','UB12')
STYLES = ('direct','paraphrase')
KINDS = ('unlisted_holder','positive_fact_control')
CONTRACTS = ('complete','partial')


def jobs():
    return [{'regions':regions,'positive_status':1,'negative':False,
             'cell_index':2*i,'stratum':'regular'} for regions in (1,2,3) for i in range(20)]


def build_family(job):
    # This uses the exact sealed UB13 generator family with a new namespace and
    # fixed cell arguments. It does not read UB13 outcomes or select its errors.
    witness = frozen('generate',UB13).one_world(job)
    source_obs = witness['observation']
    _,wrong_holder,item = witness['query']
    actual = [r['args'][0] for r in source_obs['observed_relations']
              if r['predicate']=='HOLDS' and r['args'][1]==item]
    assert len(actual)==1 and actual[0]!=wrong_holder
    fid='UB14F:'+canonical_sha([NAMESPACE,job])[:32]
    root='UB14W:'+canonical_sha([fid,witness['attempt']])[:32]
    teacher=frozen('generate',UB13).bank_modules_cached()[1]
    english=frozen('english',BASE)
    compiler=frozen('compiler',UB07)
    selector=frozen('selector',UB09)
    observations={}
    for contract in CONTRACTS:
        obs=copy.deepcopy(source_obs)
        slots=set(map(tuple,obs['complete_slots']))
        slots.discard(('location',item))
        if contract=='complete':slots.add(('location',item))
        obs['complete_slots']=[list(s) for s in sorted(slots)]
        observations[contract]=obs
    assert observations['complete']['observed_relations']==observations['partial']['observed_relations']
    assert set(map(tuple,observations['complete']['complete_slots'])) ^ set(map(tuple,observations['partial']['complete_slots'])) == {('location',item)}
    output=[]
    for style in STYLES:
        variant='base' if style=='direct' else 'paraphrase'
        for kind in KINDS:
            holder=wrong_holder if kind=='unlisted_holder' else actual[0]
            query=('HOLDS',holder,item)
            for contract in CONTRACTS:
                obs=observations[contract]
                rendering=english.render(obs,query,False,root,variant)
                label=('SATISFIED','VIOLATED','UNKNOWN').index(teacher.observable_clause(query,False,obs))
                expected=(1 if contract=='complete' else 2) if kind=='unlisted_holder' else 0
                assert label==expected
                output.append({**rendering,'case_id':root+':'+style+':'+kind+':'+contract,
                    'root_id':root,'family_id':fid,'regions':job['regions'], 'style':style,
                    'kind':kind,'contract':contract,'label':label,
                    'query':list(query),'pair_id':root+':'+style+':'+kind})
            a,b=output[-2:]
            assert a['question']==b['question']
            sa,fa,ca=selector._layout(a['observation_text'])
            sb,fb,cb=selector._layout(b['observation_text'])
            assert [x['text'] for x in fa]==[x['text'] for x in fb]
            assert [x['text'] for x in ca[1:]]==[x['text'] for x in cb[1:]]
            pa,pb=public_clause().public_observation(a['observation_text']),public_clause().public_observation(b['observation_text'])
            display_item=compiler.compile_question(a['question'])['object_or_state']
            assert pa['positive_holds']==pb['positive_holds']
            assert pa['complete_items']-pb['complete_items']=={display_item}
            assert not pb['complete_items']-pa['complete_items']
    return {'family_id':fid,'root_id':root,'job':job,'source_generator_witness':witness,
            'observations':observations,'wrong_holder':wrong_holder,'observed_holder':actual[0],
            'item':item,'meaning':'matched declared public contracts; no claim that a hidden world is identical'},output


def arm_input(row,arm):
    if arm in ('UB11','UB12'):
        return frozen('normalize', UB11 if arm=='UB11' else UB12).normalize(row['observation_text'],row['question'])
    q=frozen('compiler',UB07).compile_question(row['question'])
    return {'observation_text':row['observation_text'],'canonical_question':q['canonical_question'],
        'text':'Observation: '+row['observation_text']+'\nQuestion: '+q['canonical_question'],
        'compiled':q,'operator_id':q['operator_id'],
        'selection_trace':frozen('selector',UB09).select_evidence(row['observation_text'],q['object_or_state'])}


def check_pair_inputs(a,b):
    assert a['canonical_question']==b['canonical_question'] and a['operator_id']==b['operator_id']=='IDENTITY'
    selector=frozen('selector',UB09)
    _,fa,_=selector._layout(a['observation_text']);_,fb,_=selector._layout(b['observation_text'])
    assert [x['text'] for x in fa]==[x['text'] for x in fb]
    assert a['selection_trace']['candidate_fact_count']==b['selection_trace']['candidate_fact_count']==1
    if 'mapping' in a:assert a['mapping']==b['mapping']


class Tests(unittest.TestCase):
    def test_cells(self):
        self.assertEqual(len(jobs()),60)
        self.assertEqual(Counter(j['regions'] for j in jobs()),{1:20,2:20,3:20})

    def test_truth_switch_and_positive_control(self):
        w,rr=build_family(jobs()[0])
        groups=defaultdict(list)
        for r in rr:groups[(r['style'],r['kind'])].append(r)
        for (style,kind),pair in groups.items():
            self.assertEqual([r['label'] for r in pair],[1,2] if kind=='unlisted_holder' else [0,0])
            for arm in ARMS:check_pair_inputs(*(arm_input(r,arm) for r in pair))

    def test_replay_job_order(self):
        job=jobs()[0]
        a,_=build_family(job)
        b,_=build_family(dict(reversed(list(job.items()))))
        self.assertEqual(a,b)


def main():
    parents=verify_inputs(full=True)
    bank=bank_sources()
    result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    OUT.mkdir(parents=True)
    worlds,raw,inputs,unique=[],[],[],[]
    index={};old_ids=set()
    for row in rows(UB09/'CASES-v02.jsonl'):old_ids.update((row['family_id'],row['root_id']))
    for row in rows(UB13/'PUBLIC-CASES.jsonl'):old_ids.update((row['family_id'],row['root_id']))
    for job in jobs():
        w,rr=build_family(job)
        assert w['family_id'] not in old_ids and w['root_id'] not in old_ids
        worlds.append(w);raw.extend(rr)
        for row in rr:
            for arm in ARMS:
                inp=arm_input(row,arm)
                p=public_clause().public_observation(inp['observation_text']);q=inp['compiled']
                assert public_clause().hols_truth(p,q['subject'],q['object_or_state'])==row['label']
                text=inp['text']
                if text not in index:
                    index[text]=len(unique)
                    unique.append({'unique_index':len(unique),'text':text,
                        'observation_text':inp['observation_text'],'canonical_question':inp['canonical_question'],
                        'selection_trace':inp['selection_trace'],'text_sha256':bytes_sha(text.encode())})
                inputs.append({**inp,**{k:row[k] for k in ('case_id','pair_id','root_id','family_id','style','kind','contract','label','regions')},
                    'arm':arm,'unique_index':index[text]})
    assert len(worlds)==60 and len(raw)==480 and len(inputs)==1440
    pair_inputs=defaultdict(dict)
    labels=defaultdict(set)
    for r in inputs:
        pair_inputs[(r['arm'],r['pair_id'])][r['contract']]=r
        labels[r['text']].add(r['label'])
    assert all(len(v)==1 for v in labels.values())
    for v in pair_inputs.values():check_pair_inputs(v['complete'],v['partial'])
    # Explicit collision audit against old TRAIN/DEV and the fresh UB13 panel.
    prior={arm:defaultdict(set) for arm in ARMS}
    for r in rows(UB09/'CASES-v02.jsonl'):
        for arm in ARMS:prior[arm][r['split']].add(arm_input(r,arm)['text'])
    for r in rows(UB13/'CASE-INPUTS.jsonl'):prior[r['arm']]['UB13'].add(r['text'])
    collisions=[{'arm':r['arm'],'case_id':r['case_id'],'root_id':r['root_id'],'prior':s}
                for r in inputs for s,values in prior[r['arm']].items() if r['text'] in values]
    jsonl(OUT/'CONTRACT-FAMILIES.jsonl',worlds)
    jsonl(OUT/'PUBLIC-CASES.jsonl',raw)
    jsonl(OUT/'CASE-INPUTS.jsonl',inputs)
    jsonl(OUT/'UNIQUE-TEXTS.jsonl',unique)
    write(OUT/'COLLISIONS.json',{'canonical_input_rows':collisions,'conflicting_labels':0})
    write(OUT/'PANEL-RECEIPT.json',{'families':60,'rows':480,'arm_inputs':1440,
        'unique_texts':len(unique),'styles':list(STYLES),'regions':{str(k):v for k,v in Counter(w['job']['regions'] for w in worlds).items()},
        'primary_direct_FU_pairs':60,'primary_direct_TT_controls':60,
        'secondary_paraphrase_FU_pairs':60,'secondary_paraphrase_TT_controls':60,
        'tests_passed':result.testsRun,'only_inventory_membership_changed_in_each_pair':True,
        'question_and_all_fact_sentences_identical_within_pair':True,
        'canonical_mappings_and_fact_selection_preserved_within_pair':True,
        'public_label_checks':1440,'protected_evaluation_opened':False,'no_training_or_fitting':True})
    panel={p.name:sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT/'PANEL-FREEZE.json',{'identity':'FF-UB-14','status':'PANEL_AND_PLAN_FROZEN_BEFORE_INFERENCE',
        'panel_sha256':panel,'source_sha256':{p.name:sha(p) for p in HERE.glob('*.py')},'bank_source_sha256':bank,
        'parent_manifest_hashes':{str(p):sha(p/'RUN-MANIFEST.json') for p in parents},
        'primary':'Direct-question FALSE->UNKNOWN joint correctness over 60 families; TRUE->TRUE controls reported separately',
        'secondary':'Same 60 families with passive/paraphrased observation wording; no pooling of dependent styles as independent trials',
        'metrics':'per contract class confusion; pair joint correctness, arbitrary changes, correct transition counts, positive-control false abstention; mean probability changes; per-region pairs; root paired bootstrap',
        'semantic_change':'Public shared location/possession inventory membership for queried item only. No factual sentence changes; no statement about identical hidden worlds.',
        'source_population':'fresh UB14 namespace with sealed UB13 generator; fixed wrong-holder query + observed-holder control; no UB13 failure selection',
        'ABI':'unchanged frozen UB09/UB11/UB12 compiler, normalizer, selector, encoder, own scaler/head and logical operator',
        'no_fitting_or_selection':True,'protected_evaluation_opened':False,
        'replay_tolerances':{'features':1e-4,'probabilities':1e-6}})
    print('PANEL_FROZEN',len(unique),'unique texts; 60 primary switches + 60 positive controls',flush=True)


if __name__=='__main__':main()
