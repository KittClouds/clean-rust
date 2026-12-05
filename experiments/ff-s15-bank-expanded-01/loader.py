"""Training-ready joins and explicit target masks; no diagnostic-truth laundering."""
from campaign import *

def batches(split='TRAIN',stage=None):
    if split not in ('TRAIN','DEV'):raise ValueError('Only authorized TRAIN/DEV populations')
    manifest=read(OUT/f'{split}-MANIFEST.json');allowed=set(read(OUT/'OBSERVATION-CONTRACT-vNext.json')['inputs'])
    for relative,h in sorted(manifest['bindings']['targets'].items()):
        if stage and not Path(relative).name.startswith(stage+'-'):continue
        assert sha(OUT/relative)==h
        pubrel=relative.replace('targets/','public/',1)
        assert sha(OUT/pubrel)==manifest['bindings']['public'][pubrel]
        public=iter(rows(OUT/pubrel))
        for root in rows(OUT/relative):
            target=root['teacher'];safe=[]
            for c in target['candidates']:
                safe.append({'candidate_id':c['candidate_id'],'observable_legality':c['observable_legality'],'observable_permission':c['observable_permission'],
                  'observable_authority':c['observable_authority'],'clauses':[{'clause_id':p['clause_id'],'observable_status':p['observable_status']} for p in c['clauses']],
                  'supervised_canonical':{k:v for k,v in c['canonical'].items() if c['canonical_training_available'][k]}})
            training={'candidates':safe,'fact_query_targets':target['fact_query_targets'],'global':target['global'],
              'selected_action_id':target['selected_action_id'] if target['selected_action_eligible'] else None,'selected_action_mask':target['selected_action_eligible'],
              'optimal_action_ids':target['optimal_action_ids'],'optimal_set_mask':target['optimal_set_available'],'disposition':target['disposition']}
            views=[next(public),next(public)]
            assert all(v['root_id']==root['root_id'] for v in views)
            assert all(set(v['model_inputs'])==allowed for v in views)
            assert all([a['id'] for a in v['model_inputs']['actions']]==[c['candidate_id'] for c in safe] for v in views)
            yield {'root_id':root['root_id'],'family_id':root['family_id'],'views':[v['model_inputs'] for v in views],'targets':training}
        assert next(public,None) is None

if __name__=='__main__':
    count=0
    for split in ('TRAIN','DEV'):
        for batch in batches(split):
            if batch['targets']['disposition']=='UNRESOLVED':assert all(not c['supervised_canonical'] for c in batch['targets']['candidates'])
            count+=1
    print(json.dumps({'loader_smoke':'PASS','roots':count,'no_diagnostic_truth_in_training_batch':True}))
