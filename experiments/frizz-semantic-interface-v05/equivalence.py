"""Paired document engineering corpus, targets from already opened public frames."""
import copy,sys
from common import *
from qualification import infer,score
from compiler import compile_input

def build(root):
    root.mkdir(parents=True,exist_ok=False);inputs=[];refs=[];groups=[]
    old={r['case_id']:r for r in lines(V04/'independent-corpus/references.jsonl')}
    for row in lines(V04/'independent-corpus/inputs.jsonl'):
        cid=row['case_id']
        if '-valid-' not in cid or int(cid.rsplit('-',1)[1])>=20:continue
        e=row['envelope'];pieces=e['text'].splitlines()[1:];facts=pieces[:-2];suffix=pieces[-2:]
        known=old[cid]['frame'];subject=next(x['name'] for x in e['schema']['entities'] if x['id']==e['schema']['primary_agent'])
        positive=subject+(' has the key' if known['lane']=='planning' else ' is authenticated')
        negative=subject+(' does not have the key' if known['lane']=='planning' else ' is not authenticated')
        slot=1 if known['lane']=='planning' else 0
        value=known['observation'][str(slot)];current=positive if value else negative;obsolete=negative if value else positive
        # Replace only the same supported slot; retain every other fact and all
        # original goals/candidate order. References never enter inference.
        same=[]
        for fact in facts:
            probe=compile_input(dict(schema=e['schema'],text=fact+'\n'+'\n'.join(suffix)))
            if probe['typed_frame'] and str(slot) in probe['typed_frame']['observation']:continue
            same.append(fact)
        forms={
            'plain':'\n'.join([current]+same+suffix),
            'obsolete':'Historical report: "'+obsolete+'." That old record is superseded. Current inspection:\n'+'\n'.join([current]+same+suffix),
            'narrative':obsolete+'. Correction: "'+current+'."\n'+'\n'.join(same+suffix),
            'explicit-target':obsolete+'.\n'+'\n'.join(same)+'\nCorrection to "'+obsolete+'": "'+current+'".\n'+'\n'.join(suffix),
            'permuted':'Current confirmed record:\n'+'\n'.join(list(reversed(same))+[current]+suffix),
            'quoted-inspection':'Current inspection: "'+current+'."\n'+'\n'.join(same+suffix),
        }
        members=[]
        for kind,text in forms.items():
            ident=cid+'-'+kind;members.append(ident)
            inputs.append(dict(case_id=ident,envelope=dict(schema=e['schema'],text=text)))
            refs.append(dict(case_id=ident,frame=known,status='INTERPRETATION_VALID',lane=known['lane'],family_id=old[cid].get('family',cid),contrast_group=cid,authorship='FRIZZ_OPENED_DEVELOPMENT_EQUIVALENCE',language_form=kind))
        changed=copy.deepcopy(known);changed['observation'][str(slot)]=1-value
        ident=cid+'-semantic-change'
        inputs.append(dict(case_id=ident,envelope=dict(schema=e['schema'],text='Historical report: "'+current+'." Current inspection:\n'+'\n'.join([obsolete]+same+suffix))))
        refs.append(dict(case_id=ident,frame=changed,status='INTERPRETATION_VALID',lane=known['lane'],family_id=old[cid].get('family',cid),authorship='FRIZZ_OPENED_DEVELOPMENT_INTERVENTION',language_form='semantic-change'))
        groups.append(dict(group=cid,members=members,expected='IDENTICAL_FRAME_AND_DECISION',intervention=ident))
    jsonl(root/'inputs.jsonl',inputs);jsonl(root/'references.jsonl',refs);jsonl(root/'groups.jsonl',groups)
    write(root/'PROVENANCE.json',dict(source_input_sha256=sha(V04/'independent-corpus/inputs.jsonl'),source_reference_sha256=sha(V04/'independent-corpus/references.jsonl'),cases=len(inputs),families=len(groups),engineering_development_only=True))

def evaluate(corpus,root):
    infer(corpus/'inputs.jsonl',root);score(corpus/'inputs.jsonl',corpus/'references.jsonl',root)
    results={r['case_id']:r for r in lines(root/'RESULTS.jsonl')};scores={r['case_id']:r for r in lines(root/'SCORES.jsonl')};receipts=[]
    for group in lines(corpus/'groups.jsonl'):
        members=group['members'];got=[results[k] for k in members]
        exact=all(scores[k]['operational_correct'] for k in members)
        same=all(g['compiler']['typed_frame']==got[0]['compiler']['typed_frame'] and g['decision_result']==got[0]['decision_result'] and g['world_clarification']==got[0]['world_clarification'] for g in got)
        intervention=scores[group['intervention']]['operational_correct'] and results[group['intervention']]['compiler']['typed_frame']!=got[0]['compiler']['typed_frame']
        receipts.append(dict(group=group['group'],equivalent=bool(exact and same),semantic_change_correct=bool(intervention)))
    assert all(r['equivalent'] and r['semantic_change_correct'] for r in receipts),receipts
    jsonl(root/'GROUP-REPLAY.jsonl',receipts)
    write(root/'EQUIVALENCE.json',dict(status='PASS',groups=len(receipts),equivalent_documents_per_group=6,semantic_interventions=len(receipts),exact_source_worlds=True))

if __name__=='__main__':
    if sys.argv[1]=='build':build(PACKAGE/sys.argv[2])
    else:evaluate(PACKAGE/sys.argv[2],PACKAGE/sys.argv[3])
