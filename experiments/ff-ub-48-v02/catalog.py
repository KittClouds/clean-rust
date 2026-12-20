"""Explicit R batch provenance; disjoint TRAIN/EVAL extraction manifests."""
from common import *
from surfaces import packets,signature

def plain(p):return {k:p[k] for k in ('fact','question','text')}

class Builder:
    def __init__(self,tokenizer):
        self.tokenizer=tokenizer;self.old={r['text']:r for r in rows(UB47/'CATALOG.jsonl')}
        self.oldgroups=list(rows(UB47/'SOURCE-BATCHES.jsonl'));self.records=[];self.lookup={};self.groups=[];self.groupkeys={}

    def add(self,p):
        if p['text'] in self.lookup:return self.lookup[p['text']]
        idx=len(self.records);self.lookup[p['text']]=idx;old=self.old.get(p['text'])
        self.records.append(dict(feature_id=idx,**plain(p),historical=old is not None,
            parent_feature_id=old['feature_id'] if old else None,tokenization=signature(self.tokenizer,p)))
        return idx

    def finish(self):
        novel=[]
        for r in self.records:
            old=self.old.get(r['text'])
            if old is None:novel.append(r);continue
            group=self.oldgroups[old['source_group']];key=group['identity']
            if key not in self.groupkeys:
                self.groupkeys[key]=len(self.groups)
                self.groups.append(dict(group_id=len(self.groups),identity=key,payload=group['payload'],length=group['length'],
                    provenance='KNOWN_R',targets=[],parent_group=old['source_group']))
            gid=self.groupkeys[key];r.update(source_group=gid,source_slot=old['source_slot'])
            self.groups[gid]['targets'].append(dict(feature_id=r['feature_id'],slot=old['source_slot']))
        # New inputs receive one fixed declared R source shape. No packing search.
        novel.sort(key=lambda r:(stable([NAMESPACE,'new-source',r['text']]),r['text']))
        filler=plain(self.records[0])
        for start in range(0,len(novel),4):
            values=novel[start:start+4];payload=[plain(r) for r in values]+[filler]*(4-len(values))
            length=max(len(self.tokenizer(p['text'])['input_ids']) for p in payload);gid=len(self.groups)
            group=dict(group_id=gid,identity=canonical_sha([payload,length]),payload=payload,length=length,
                provenance='NEW_R_SOURCE',targets=[])
            for slot,r in enumerate(values):
                r.update(source_group=gid,source_slot=slot);group['targets'].append(dict(feature_id=r['feature_id'],slot=slot))
            self.groups.append(group)
        return self.records,self.groups

def training(tokenizer,states):
    import numpy as np
    b=Builder(tokenizer)
    # Exact original prefix is used for the unchanged arm and canonical exposures.
    for form in FORMS:
        for r in rows(UB40/(form+'-TEXTS.jsonl')):b.add(r)
    ids=np.empty((3,3,1600,12),np.int32)
    for ai,anchor in enumerate(ANCHORS):
        for fi,form in enumerate(FORMS):
            for si,s in enumerate(states):ids[ai,fi,si]=[b.add(p) for p in packets(s['public'],s['current'],anchor,form)]
    records,groups=b.finish();return records,groups,ids

def evaluation(tokenizer,public):
    b=Builder(tokenizer)
    # Include entire canonical pair catalog for unchanged historical regressions.
    for form in FORMS:
        for r in rows(UB40/(form+'-TEXTS.jsonl')):b.add(r)
    # Engineering v02: historical menus require canonical goal-source packets too.
    for record in rows(UB47/'CATALOG.jsonl'):
        if record['question']=='Which premise gives the immediate container of Entity0? The goal is Entity1.':b.add(record)
    for row in public:
        for current in range(40):
            if current==row['goal']:continue
            for form in FORMS:
                for p in packets(row,current,row['anchor'],form):b.add(p)
    return b.finish()
