"""Versioned semantic reinterpretation of OPENED v09, never historical replacement."""
import argparse,copy,random
from common import *
from semantic import claim,graph,RELATIONS
from anchors import population
from referents import rename

MAP={'HAS_KEY':'HOLDS','HELD':'HOLDS','VERIFIED':'IDENTITY_VERIFIED','REFUNDED':'REFUND_COMPLETED',
    'MOVEMENT_AUTHORIZED':'PERMITTED','PERMITTED_TO_REFUND':'PERMITTED','REFUND_REQUESTED':'REQUESTED',
    'TRANSFERRED_TO':'TRANSFERRED','TRUSTED_BY':'TRUSTS'}

def reinterpret(row,ref):
    """Reviewed conventions, not a new assertion that historical targets are perfect."""
    out=dict(id=row['id'],text=row['text'],entities=row['schema']['entities'],
        source_status='SOURCE_SELECTED',source_span=[0,len(row['text'])],
        operational_context=dict(schema=row['schema']),family=row['schema']['primary_agent'],kind=ref['kind'])
    cs=[];unresolved=[];changes=[]
    for p in ref['propositions']:
        relation=MAP.get(p['predicate'],p['predicate'])
        if relation not in RELATIONS:
            unresolved.extend(dict(span=s,reason='UNRESOLVED_RELATION') for s in p['evidence_intervals']);continue
        args=dict(p['arguments'])
        if 'door' in args:args['object']=args.pop('door')
        if 'parcel' in args:args['object']=args.pop('parcel')
        if p['predicate']=='TRUSTED_BY':
            # X trusted by Y means Y trusts X, not the old unary BANK owner.
            args=dict(agent=args['other_agent'],recipient=args['agent']);changes.append('TRUST_DIRECTION_EXPLICITLY_REVIEWED')
        scope=p['source_scope'];speech=p['speech_role'];time='PAST' if scope=='HISTORICAL' or relation=='TRANSFERRED' else 'PRESENT'
        knowledge='EXPLICIT_UNKNOWN' if p['knowledge']=='UNKNOWN' else 'KNOWN'
        if p['knowledge'] not in ('KNOWN','UNKNOWN','REPORTED','QUOTED') or set(args)!=set(RELATIONS[relation]) or any(v is None for v in args.values()):
            unresolved.extend(dict(span=s,reason='UNRESOLVED_REFERENCE') for s in p['evidence_intervals']);continue
        if 'reports:' in row['text'] and any(c in row['text'] for c in ('“','‘')):
            unresolved.extend(dict(span=s,reason='UNSUPPORTED_NESTED_SOURCE') for s in p['evidence_intervals']);continue
        value='movement' if p['predicate']=='MOVEMENT_AUTHORIZED' else 'refund' if p['predicate'] in ('PERMITTED_TO_REFUND','REFUND_REQUESTED') else None
        spans=[list(s) for s in p['evidence_intervals']]
        # Explicitly re-review assertion tails that historical v09 collapsed into
        # one selected interval. No invented current holder is supplied.
        for j,(a,z) in enumerate(spans):
            selected=row['text'][a:z]
            if ';' in selected:
                boundary=a+selected.index(';');tail_start=boundary+1
                while tail_start<z and row['text'][tail_start].isspace():tail_start+=1
                tail=row['text'][tail_start:z];spans[j]=[a,boundary]
                if 'separate actor' in tail:
                    unresolved.append(dict(span=[tail_start,z],reason='UNRESOLVED_RELATION'))
                elif relation=='DELIVERED' and 'unstated' in tail:
                    cs.append(claim('DELIVERED',args,[tail_start,z],polarity='UNSPECIFIED',knowledge='NOT_STATED'))
                elif relation in ('REQUESTED','PERMITTED','TRUSTS'):
                    missing='REFUND_COMPLETED' if relation=='REQUESTED' else 'CONSENT' if relation=='PERMITTED' else 'IDENTITY_VERIFIED'
                    owner=p['arguments']['agent']
                    cs.append(claim(missing,dict(agent=owner),[tail_start,z],polarity='UNSPECIFIED',knowledge='NOT_STATED'))
                else:unresolved.append(dict(span=[tail_start,z],reason='UNRESOLVED_REFERENCE'))
                changes.append('TAIL_NOT_SILENTLY_OMITTED')
        c=claim(relation,args,spans[0],polarity=p['polarity'],knowledge=knowledge,scope=scope,time=time,speech=speech,value=value)
        c['evidence_intervals']=spans;cs.append(c)
    # Evidence for a later conjunct includes its leading connective. This is an
    # explicit target-extent convention, not a runtime grammar admission gate.
    allspans=sorted((s,c) for c in cs for s in c['evidence_intervals'])
    for (left,_),(right,_) in zip(allspans,allspans[1:]):
        gap=row['text'][left[1]:right[0]]
        if gap.strip().lower() in ('and','but','although'):
            start=left[1]
            while row['text'][start].isspace():start+=1
            right[0]=start;changes.append('CONNECTIVE_INCLUDED_IN_CONSTITUENT_EVIDENCE')
    return out,graph(out,cs,unresolved),changes

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    oldinputs=V09/'chief-comparison-v01/INPUTS.jsonl';oldrefs=V09/'chief-released-evidence/references.jsonl'
    refs={r['id']:r for r in lines(oldrefs)};rows=[];graphs=[];review=[]
    for r in lines(oldinputs):
        row,g,changes=reinterpret(r,refs[r['id']]);rows.append(row);graphs.append(g)
        review.append(dict(id=row['id'],original_reference_sha256=digest(refs[r['id']]),
            changes=changes,acquisition_status=g['acquisition_status'],
            reference_authority='Chief-authored opened v09 + disclosed Frizz semantic reinterpretation; not independent SSA adjudication'))
    hand,handrefs=population()
    for r,g in zip(hand,handrefs):r['family']='hand-fixture-development-only';r['kind']='hand';rows.append(r);graphs.append(g)
    families={r['family'] for r in rows if r['kind']!='hand'}
    # Entire originating catalogues stay together, stricter than old pair families.
    validation=set()
    for lane in ('planning','policy_tools'):
        group=sorted({r['family'] for r in rows if r.get('operational_context',{}).get('schema',{}).get('world',{}).get('lane')==lane},key=digest)
        validation.update(group[:4])
    split={r['id']:'TRAIN_VAL' if r['family'] in validation else 'TRAIN_FIT' for r in rows}
    renames=[];newrows=[];newgraphs=[]
    for r,g in zip(rows,graphs):
        nr,ng,receipt=rename(r,g);newrows.append(nr);newgraphs.append(ng);renames.append(dict(id=r['id'],**receipt))
    rows=newrows;graphs=newgraphs
    jsonl(root/'INPUTS.jsonl',rows);jsonl(root/'REFERENCES.jsonl',graphs);jsonl(root/'REVIEW.jsonl',review);jsonl(root/'REFERENT-REMAP.jsonl',renames)
    write(root/'SPLIT.json',split)
    write(root/'MANIFEST.json',dict(status='DEVELOPMENT_ONLY',rows=len(rows),opened_rows=128,
        catalogue_families=len(families),validation_catalogues=len(validation),fit=sum(x=='TRAIN_FIT' for x in split.values()),
        validation=sum(x=='TRAIN_VAL' for x in split.values()),historical_input_sha256=sha(oldinputs),
        historical_reference_sha256=sha(oldrefs),source_sha256=sha(SOURCE/'development.py'),
        original_v08_owner_certificates_used=False,historical_packages_modified=False,
        targets_independently_SSA_adjudicated=False,construction_patterns_not_held_out_in_development=True,
        fresh_Chief_cases_remain_unopened=True,inputs_sha256=sha(root/'INPUTS.jsonl'),
        references_sha256=sha(root/'REFERENCES.jsonl'),split_sha256=sha(root/'SPLIT.json')))
    print('DEVELOPMENT_READY',len(rows),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
