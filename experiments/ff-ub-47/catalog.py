"""Input-only source-batch registry; no feature values or model scores."""
import re
from common import *
from surfaces import packets,mapping,first_nonquery,swap_packet,cross_packet,signature,SURFACES,CELLS

def plain(r):return {k:r[k] for k in ('fact','question','text')}

class Builder:
    def __init__(self,tokenizer):
        self.tokenizer=tokenizer;self.parent=list(rows(UB46/'CATALOG.jsonl'))
        self.known={r['text']:r for r in self.parent};self.oldgroups=list(rows(UB46/'SOURCE-BATCHES.jsonl'))
        self.records=[];self.lookup={};self.groups=[];self.groupkeys={}
        self.pre_anchor={r['text'] for f in FORMS for r in rows(UB44/(f+'-TEXTS.jsonl'))}
        assert not any(re.search(r'Entity82\b',text) for text in self.known)

    def add(self,packet,base,form,transport,transform):
        if packet['text'] in self.lookup:return self.lookup[packet['text']]
        known=self.known.get(packet['text']);parent=known or self.known[base['text']]
        original=self.oldgroups[parent['source_group']];payload=original['payload']
        if known is None:payload=[transform(p) for p in payload]
        length=max(len(self.tokenizer(p['text'],truncation=False)['input_ids']) for p in payload)
        provenance='KNOWN_R' if known is not None else transport
        key=canonical_sha(['FF47_SOURCE_v01',original['identity'],payload,length])
        gid=self.groupkeys.get(key)
        if gid is None:
            gid=len(self.groups);self.groupkeys[key]=gid
            self.groups.append(dict(group_id=gid,identity=key,payload=payload,length=length,provenance=provenance,
                parent_group=original['group_id'],parent_batch_identity=original['identity'],transport=provenance,targets=[]))
        idx=len(self.records);self.lookup[packet['text']]=idx;slot=parent['source_slot']
        assert payload[slot]['text']==packet['text']
        if known is not None:assert length==original['length']
        self.records.append(dict(feature_id=idx,form=form,**plain(packet),source_group=gid,source_slot=slot,
            historical=known is not None,pre_anchor_catalog_member=packet['text'] in self.pre_anchor,
            parent_feature_id=parent['feature_id'],provenance=provenance,tokenization=signature(self.tokenizer,packet)))
        self.groups[gid]['targets'].append(dict(feature_id=idx,slot=slot))
        return idx

def build(tokenizer,public,familiar):
    b=Builder(tokenizer)
    for form in FORMS:
        for r in rows(UB44/(form+'-TEXTS.jsonl')):b.add(r,r,form,'KNOWN_R',lambda p:p)
    # Enumerate all public query frames, not an oracle-selected path or applicability mask.
    for row in public:
        for current in range(40):
            if current==row['goal']:continue
            ma=mapping(row,current,'A',familiar);target=first_nonquery(row,current);old_alias=int(ma[target][6:])
            for form in FORMS:
                base=packets(row,current,'A',form,familiar)
                for surface in SURFACES:
                    values=base if surface=='A' else packets(row,current,surface,form,familiar)
                    alias=familiar if surface=='F' else 80 if surface=='U' else 82
                    source=old_alias if surface=='N' else 0
                    for p,a in zip(values,base):
                        transform=lambda r,x=source,y=alias:swap_packet(r,x,y)
                        b.add(p,a,form,'WORLD_'+surface,transform)
    probes=[];probe_truth=[]
    for row in public:
        outgoing=[f for f in row['facts'] if f['child']==row['start']]
        if not outgoing:continue
        assert len(outgoing)==1;slot=outgoing[0]['premise_id']
        for condition in CONDITIONS:
            base=packets(row,row['start'],'A',condition,familiar)[slot]
            for cell in CELLS:
                q,p=(int(x[1:]) for x in cell.split('_'))
                packet=cross_packet(plain(base),q,p)
                idx=b.add(packet,base,base['form'],'CROSS_'+cell,lambda r,q=q,p=p:cross_packet(r,q,p))
                probe_id=row['family_id']+':'+condition+':'+cell
                probes.append(dict(probe_id=probe_id,family_id=row['family_id'],case_id=row['case_id'],condition=condition,
                    cell=cell,question_current=q,premise_current=p,head_slot=slot,feature_id=idx,**packet))
                # Sealed score-only diagnostic annotation, never a complete-world target.
                probe_truth.append(dict(probe_id=probe_id,expected_local_applicability=q==p,not_a_world=True))
    assert len(probes)==len(probe_truth)==960
    sample=[]
    for provenance in sorted({g['provenance'] for g in b.groups}):
        groups=[g for g in b.groups if g['provenance']==provenance]
        sample.extend(g['group_id'] for g in sorted(groups,key=lambda g:stable([NAMESPACE,'replay',g['identity']]))[:64])
    return b.records,b.groups,probes,probe_truth,sorted(sample)
