"""Opened certificates -> separate input/reference spools; no document repair."""
from collections import Counter
from common import *
from bridge import MAPS,old,preserve

def expected(schema,slot,value,scope):
    name=schema['world']['slots'][slot];predicate,kind=MAPS[schema['world']['lane']][name]
    subject=schema['primary_agent'] if kind=='agent' else next(e['id'] for e in schema['entities'] if e['type']==kind)
    obj=next(e['id'] for e in schema['entities'] if e['type']=='key') if name=='key' else schema['primary_agent'] if name=='parcel_held' else schema['locations'].get(str(value)) if name=='location' else None
    return dict(predicate=predicate,subject=subject,object=obj,slot=slot,value=value,
        polarity='UNSPECIFIED' if value is None else 'NEGATIVE' if value==0 and name!='location' else 'AFFIRMATIVE',
        epistemic_status='UNKNOWN' if value is None else 'KNOWN',scope=scope)

def build():
    root=PACKAGE/'corpus';root.mkdir(parents=True,exist_ok=False)
    sources=[('v06',V07.parent/'frizz-semantic-interface-v06-20261009-v01/qualification-handoffs'),('v07',V07/'qualification-handoffs')]
    atoms=[];refs=[];frames=[];frefs=[];inventory=[]
    for version,base in sources:
        ip=base/('inputs-release-v02' if version=='v06' else 'inputs-release-v01')/'inputs.jsonl'
        rp=base/'references-release-v01/references.jsonl'
        ins={r['case_id']:r for r in lines(ip)}
        inventory.append(dict(version=version,inputs=sha(ip),references=sha(rp)))
        for ref in lines(rp):
            if ref['frame'] is None:continue
            original=ins[ref['case_id']]['envelope'];schema=original['schema'];text=original['text'];family=ref['family']
            selected=[];unsupported=[]
            for bi,b in enumerate(ref['annotations']['source_scope_certificates']):
                a,z=b['body_span'];assert 0<=a<=z<=len(text)
                status=b['scope'];p_scope='GOAL' if status=='goal' else 'OBSERVATION' if status in ('current','unknown','correction','adoption') else status.upper()
                for ci,c in enumerate(b['claims']):
                    x,y=c['source_span'];assert text[x:y]==c['quote'],(version,ref['case_id'],ci)
                    if type(c.get('slot')) is not int:continue
                    ident=f'{version}:{ref["case_id"]}:{bi}:{ci}'
                    inp=dict(id=ident,schema=schema,text=text[x:y],source_status=status,
                        source_span=dict(start=x,end=y,quote=text[x:y]),family=family,partition=split(family),lane=ref['lane'])
                    atoms.append(inp);refs.append(dict(id=ident,expected_status='EXTRACTED',
                        propositions=[expected(schema,c['slot'],c['value'],p_scope)],origin_claim=c,reference_kind='authored_claim_canonical_public_ABI'))
                if status in ('current','unknown','goal','offered-actions'):
                    selected.append(dict(text=text[a:z],source_status=status,source_id=b['source_id'],source_span=dict(start=a,end=z,quote=text[a:z])))
                elif status not in ('historical','quoted','reported','hypothetical','superseded','historical-quoted'):
                    unsupported.append(status)
            # Source-precedence inference is deliberately outside this fixture.
            fid=version+':'+ref['case_id']
            frames.append(dict(id=fid,schema=schema,blocks=selected,family=family,partition=split(family),lane=ref['lane'],unsupported_source_selection=unsupported))
            frefs.append(dict(id=fid,frame=ref['frame'],expected_status=ref['status'],
                original_case=ref['case_id'],selection_limit=unsupported,original_document_sha256=digest(text)))
    jsonl(root/'ATOMIC-INPUTS.jsonl',atoms);jsonl(root/'ATOMIC-REFERENCES.jsonl',refs)
    jsonl(root/'FRAME-INPUTS.jsonl',frames);jsonl(root/'FRAME-REFERENCES.jsonl',frefs)
    write(root/'MANIFEST.json',dict(atoms=len(atoms),frames=len(frames),inputs_only_source_selected=True,
        target_bindings_not_inputs=True,original_documents_not_repaired=True,opened_development_only=True,
        sources=inventory,partitions=dict(Counter(r['partition'] for r in atoms)),
        source_selection_unsupported=dict(Counter(s for f in frames for s in f['unsupported_source_selection'])),
        ancestry=preserve()))
    print(dict(atoms=len(atoms),frames=len(frames)),flush=True)
if __name__=='__main__':build()
