"""Opened cases and small authored regressions, never independent qualification."""
from copy import deepcopy
from util import *
from ancestor import call

def build():
    root=PACKAGE/'development-corpus-v02';root.mkdir(parents=True,exist_ok=False)
    inputs=[];references=[]
    prior_inputs={r['id']:r for r in lines(V08/'audit-v01/ATOMIC-INPUTS.jsonl')}
    prior_refs={r['id']:r for r in lines(V08/'corpus/ATOMIC-REFERENCES.jsonl')}
    for r in prior_inputs.values():
        inputs.append(dict(r,kind='atomic'));references.append(prior_refs[r['id']])
    for r in lines(V08/'corpus/contrasts-v03/CONTRAST-INPUTS.jsonl'):
        inputs.append(dict(r,kind='composition' if r['category']=='composition' else 'atomic'))
    references.extend(lines(V08/'corpus/contrasts-v03/CONTRAST-REFERENCES.jsonl'))
    policy=deepcopy(next(r['schema'] for r in inputs if r['lane']=='policy_tools'))
    planning=deepcopy(next(r['schema'] for r in inputs if r['lane']=='planning'))
    for schema in (policy,planning):
        if not any(e['type']=='agent' and e['id']!=schema['primary_agent'] for e in schema['entities']):
            schema['entities'].append(dict(id='second-agent',name='Noah',type='agent',aliases=[]))
        for e in schema['entities']:
            if e['id']==schema['primary_agent']:e['name']='Mira';e['aliases']=[]
            elif e['type']=='agent':e['name']='Noah';e['aliases']=[]
    def prop(s,name,value,role='OBSERVATION',subject=None):
        p=call('corpus','expected',s,s['world']['slots'].index(name),value,role)
        if subject:p['subject']=subject
        return p
    def add(name,text,s,ps=(),status='EXTRACTED',source='current',kind='atomic',candidates=(),category='predicate'):
        ident='v09-dev:'+name
        inputs.append(dict(id=ident,text=text,schema=s,source_status=source,source_span=dict(start=0,end=len(text),quote=text),
            family='v09-authored:'+category,lane=s['world']['lane'],kind=kind,category=category))
        references.append(dict(id=ident,expected_status=status,propositions=list(ps),candidates=list(candidates),reference_kind='self_authored_explicit_contrast'))
    for slot in ('authenticated','verified','eligible','refunded'):
        for value in (0,1):add(slot+str(value),'Mira is '+('not ' if value==0 else '')+slot+'.',policy,[prop(policy,slot,value)])
        add(slot+'-unknown','It is unknown whether Mira is '+slot+'.',policy,[prop(policy,slot,None)],category='knowledge')
    add('consent-true','Mira has consented to the operation.',policy,[prop(policy,'consent',1)])
    add('consent-false','Mira has not consented to the operation.',policy,[prop(policy,'consent',0)])
    add('consent-unknown','It is unknown whether Mira has consented to the operation.',policy,[prop(policy,'consent',None)],category='knowledge')
    add('consent-unknown-literal',"Mira's consent status is unknown.",policy,[prop(policy,'consent',None)],category='knowledge')
    add('verified-identity',"Mira's identity has been verified.",policy,[prop(policy,'verified',1)])
    add('consent-noun','Mira has given affirmative consent.',policy,[prop(policy,'consent',1)])
    add('consent-literal','Consent from Mira is affirmative.',policy,[prop(policy,'consent',1)])
    add('permission-not-completion','Mira is authorized for a refund.',policy,status='UNSUPPORTED_INPUT',category='ABI')
    add('reported-consent','Noah reports that Mira has consented to the operation.',policy,[prop(policy,'consent',1,'REPORTED_CLAIM')],category='scope')
    add('reported-reverse','Mira reports that Noah has consented to the operation.',policy,[prop(policy,'consent',1,'REPORTED_CLAIM','second-agent')],category='binding')
    add('historical-consent','Yesterday, Mira has consented to the operation.',policy,[prop(policy,'consent',1,'HISTORICAL')],category='scope')
    add('composition','Mira is authenticated and eligible.',policy,[prop(policy,'authenticated',1),prop(policy,'eligible',1)],kind='composition',category='composition')
    add('goals','The goal is that Mira is eligible and Mira has consented to the operation.',policy,[prop(policy,'eligible',1,'GOAL'),prop(policy,'consent',1,'GOAL')],source='goal',kind='composition',category='composition')
    add('unsupported-conjunct','Mira is authenticated and the moon is edible.',policy,status='UNSUPPORTED_INPUT',kind='composition',category='composition')
    add('contradiction','Mira has consented to the operation and Mira has not consented to the operation.',policy,status='CONTRADICTORY_INPUT',kind='composition',category='composition')
    add('no-sentence-inheritance','Mira is authenticated. Eligible.',policy,status='UNSUPPORTED_INPUT',kind='composition',category='composition')
    key=next(e['name'] for e in planning['entities'] if e['type']=='key')
    add('possession',f'Mira possesses {key}.',planning,[prop(planning,'key',1)],category='relation')
    add('negative-possession',f'Mira does not possess {key}.',planning,[prop(planning,'key',0)],category='relation')
    add('ownership',f'{key} belongs to Mira.',planning,status='UNSUPPORTED_INPUT',category='relation')
    add('transfer',f'Mira gave {key} to Noah.',planning,status='UNSUPPORTED_INPUT',category='relation')
    add('historical-possession',f'Mira used to have {key}.',planning,[prop(planning,'key',1,'HISTORICAL')],category='scope')
    add('permission','Mira is authorized to move.',planning,[prop(planning,'permit',1)],category='relation')
    cs=policy['candidates'][:3]
    wanted=[dict(candidate_id=c['id'],type=c['type'],roles=c['roles']) for c in cs]
    add('menu','Offered actions: '+', '.join(c['label'] for c in cs)+'.',policy,kind='menu',source='offered-actions',candidates=wanted,category='composition')
    add('menu-condition','Offered actions: '+', '.join(c['label'] for c in cs)+' if consent is assumed.',policy,status='UNSUPPORTED_INPUT',kind='menu',source='offered-actions',category='composition')
    jsonl(root/'INPUTS.jsonl',inputs);jsonl(root/'REFERENCES.jsonl',references)
    write(root/'MANIFEST.json',dict(cases=len(inputs),opened_prior_atomic=330,opened_prior_controls=29,
        new_self_authored=len(inputs)-359,independent=False,training=False,original_reference_subject_defects_disclosed=514,
        prior_seal_sha256=sha(V08/'SEALED.json')))
    print(dict(cases=len(inputs)),flush=True)
if __name__=='__main__':build()

