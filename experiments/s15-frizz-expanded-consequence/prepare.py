"""Full portable mask census, semantic controls, and pre-forward token audit."""
from collections import Counter,defaultdict
import shutil
from common import *
def target_state(c,field):
    d=c['supervised_canonical']
    if not d:return 'UNKNOWN_UNAVAILABLE'
    if field not in d:return 'NOT_APPLICABLE'
    x=d[field]
    if x is None:return 'CERTIFIED_UNREACHABLE'
    if x==[]:return 'KNOWN_ZERO_CHANGE'
    return 'KNOWN'
def main():
    from transformers import AutoTokenizer
    OUT.mkdir(exist_ok=False,parents=True);binding=bind()
    inputs={str(BANK/n):sha(BANK/n) for n in ('RELEASE-SEAL-v03.json','SEAL-REPLAY-v03.json','FRIZZ-HANDOFF-v03.json','FRIZZ-HANDOFF.md','TARGET-CONTRACT-vNext.json','TRAINING-ABI.json')}
    inputs.update({str(MODEL/p.name):sha(p) for p in MODEL.iterdir() if p.is_file()})
    sources={p.name:sha(p) for p in HERE.iterdir() if p.suffix in ('.py','.md')}
    receipt(OUT/'PREPARATION-SPECIFICATION.json',{'sources':sources,'inputs':inputs,'bank':binding,'Qwen_revision':REVISION,
        'stage':'SEMANTIC_PREPARATION_AND_CONTEXT_AUDIT','frozen_backbone':True,'protected_evaluation_opened':False})
    folder=OUT/'preparation-source-v01';folder.mkdir()
    for n in sources:shutil.copy2(HERE/n,folder/n)
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True);limit=read(MODEL/'config.json')['text_config']['max_position_embeddings']
    fields=['effects_add','effects_remove','actual_facts_added','actual_facts_removed','goal_added','goal_removed','goal_progressing',
            'remaining_distance','remaining_environment_cost','remaining_policy_cost','dead_end','optimal']
    result={};start=time.perf_counter();fieldmap={
        'facts_added':'actual_facts_added','facts_removed':'actual_facts_removed','operator_added':'effects_add','operator_removed':'effects_remove',
        'state_changes':'DERIVED: actual STATE additions/removals','goal_facts_gained':'goal_added','goal_facts_lost':'goal_removed',
        'goal_progress_score':'NATIVE boolean goal_progressing; optional DERIVED initial_distance - remaining_distance',
        'remaining_distance':'remaining_distance','remaining_environment_cost':'remaining_environment_cost','remaining_policy_cost':'remaining_policy_cost',
        'dead_end':'dead_end (environment)','terminal':'DERIVED remaining_distance == 0','optimal_membership':'optimal'}
    receipt(OUT/'TARGET-MAP.json',{'fields':fieldmap,'unknown':'supervised_canonical empty/masked',
        'not_applicable':'field absent in available canonical record (illegal successor)',
        'known_zero':'empty eligible effect list; do not equate to unknown or illegal','unreachable':'present null certified numeric with dead_end/policy semantics',
        'WAIT':'operator no-op; scheduled actual changes allowed','planner_certificate_input':False})
    with gzip.open(OUT/'context-lengths.jsonl.gz','xt',encoding='utf-8') as stream:
        for split,expected in (('TRAIN',42000),('DEV',6900)):
            counts=Counter();states=Counter();stage=defaultdict(Counter);ranges=Counter();families=Counter();maxrow=None;maxlen=0;lengths=[];support=Counter()
            for b in batches(split):
                views=b['views'];v=views[0];t=b['targets'];acts=v['actions'];count=len(acts);canonical=[c['supervised_canonical'] for c in t['candidates']]
                universe=set(effect_universe(v));family=b['family_id'];families[family]+=1
                if {k:x for k,x in v.items() if k!='input_text'}!={k:x for k,x in views[1].items() if k!='input_text'}:raise ValueError('paired semantic view difference')
                for a,c in zip(acts,t['candidates']):
                    if a['id']!=c['candidate_id'] or observable_status(a,v)!=c['observable_legality']:raise ValueError('observable clause/identity mismatch')
                    d=c['supervised_canonical'];counts['candidates']+=1
                    for f in fields:states[f+':'+target_state(c,f)]+=1
                    if d:
                        if ('actual_facts_added' in d)!=d['legal']:raise ValueError('actual successor applicability')
                        if not d['legal']:continue
                        for f in ('actual_facts_added','actual_facts_removed','effects_add','effects_remove'):
                            if not set(map(tuple,d[f])).issubset(universe):raise ValueError('observable effect decoder universe incomplete')
                        op=operator(a,v)
                        if set(map(tuple,d['effects_add']))!=set(op.add) or set(map(tuple,d['effects_remove']))!=set(op.rm):raise ValueError('operator effect semantics')
                        if set(map(tuple,d['actual_facts_added']))&set(map(tuple,d['actual_facts_removed'])):raise ValueError('actual effect overlap')
                        if d['dead_end']!=(d['remaining_distance'] is None):raise ValueError('dead-end semantics')
                        if a['type']=='WAIT':
                            if op.add or op.rm:raise ValueError('WAIT operator not no-op')
                            counts['WAIT_actual_nonzero']+=bool(d['actual_facts_added'] or d['actual_facts_removed'])
                        for f in ('remaining_distance','remaining_environment_cost','remaining_policy_cost'):
                            if d[f] is not None:ranges[f+':'+str(d[f])]+=1
                counts['roots']+=1;counts['views']+=2;counts['max_candidates']=max(counts['max_candidates'],count)
                counts['max_effect_query_facts']=max(counts['max_effect_query_facts'],len(universe))
                for field in fields:support[field]+=any(field in d for d in canonical)
                support['optimal_set_available']+=t['optimal_set_mask'];support['selected_action_eligible']+=t['selected_action_mask']
                if t['selected_action_mask'] and (len(t['optimal_action_ids'])!=1 or t['selected_action_id']!=t['optimal_action_ids'][0]):raise ValueError('singleton selected semantics')
                for j,view in enumerate(views):
                    ids=tokenizer(view['input_text'],add_special_tokens=True,truncation=False)['input_ids'];n=len(ids);lengths.append(n)
                    if n>limit:raise ValueError('model context exceeded; never truncate')
                    if n>maxlen:maxlen=n;maxrow={'root_id':b['root_id'],'view':j,'text':view['input_text'],'split':split}
                    stream.write(canonical_json({'split':split,'root_id':b['root_id'],'family_id':family,'view':j,'tokens':n,'text_sha256':hashlib.sha256(view['input_text'].encode()).hexdigest()})+'\n')
                if counts['roots']%2000==0:print(split,'roots',counts['roots'],'max tokens',maxlen,flush=True)
            if counts['roots']!=expected or any(n!=2 for n in families.values()):raise ValueError('family/root population support')
            lengths.sort();result[split]={'counts':dict(counts),'families':len(families),'field_candidate_states':dict(states),
                'field_root_support':dict(support),'numeric_ranges':dict(ranges),'max_tokens':maxlen,
                'token_p50':lengths[len(lengths)//2],'token_p95':lengths[int(len(lengths)*.95)],'mean_tokens':sum(lengths)/len(lengths)}
            receipt(OUT/(split+'-longest-context.json'),maxrow)
    receipt(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json',{'status':'PASS','splits':result,'model_context_limit':limit,
        'tokenizer_forward_only':True,'model_forward_started':False,'no_truncation':True,'seconds':time.perf_counter()-start,
        'targets_from_portable_masked_loader':True,'protected_evaluation_opened':False})
    print('FULL SEMANTIC AND TOKEN AUDIT PASS',flush=True)
def canonical_json(x):return json.dumps(x,sort_keys=True,separators=(',',':'))
if __name__=='__main__':main()
