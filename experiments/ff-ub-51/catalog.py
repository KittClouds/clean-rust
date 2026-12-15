"""Cumulative exact R provenance plus fixed source batches for genuinely new packets."""
import re
from common import *
from surfaces import packets,pairs,key,signature
from contrast import alternate

def plain(p):return {k:p[k] for k in ('fact','question','text')}

class Builder:
    def __init__(self,tokenizer):
        self.tokenizer=tokenizer;self.old={};self.oldgroups={};self.records=[];self.lookup={};self.groups=[];self.keys={}
        for origin,root in PARENTS.items():
            self.oldgroups[origin]=list(rows(root/'EVAL-SOURCE-BATCHES.jsonl'))
            for r in rows(root/'EVAL-CATALOG.jsonl'):self.old.setdefault(r['text'],(origin,r))

    def add(self,p):
        if p['text'] in self.lookup:return self.lookup[p['text']]
        idx=len(self.records);self.lookup[p['text']]=idx;known=self.old.get(p['text'])
        self.records.append(dict(feature_id=idx,**plain(p),historical=known is not None,
            origin=known[0] if known else None,parent_feature_id=known[1]['feature_id'] if known else None,
            tokenization=signature(self.tokenizer,p)))
        return idx

    def finish(self):
        novel=[]
        for r in self.records:
            if not r['historical']:novel.append(r);continue
            origin,p=self.old[r['text']];old=self.oldgroups[origin][p['source_group']];k=(origin,old['identity'])
            if k not in self.keys:
                self.keys[k]=len(self.groups);self.groups.append(dict(group_id=len(self.groups),identity=old['identity'],origin=origin,
                    parent_group=p['source_group'],payload=old['payload'],length=old['length'],provenance='KNOWN_R',targets=[]))
            gid=self.keys[k];r.update(source_group=gid,source_slot=p['source_slot'])
            self.groups[gid]['targets'].append(dict(feature_id=r['feature_id'],slot=p['source_slot']))
        novel.sort(key=lambda r:(stable([NAMESPACE,'new-R',r['text']]),r['text']))
        for start in range(0,len(novel),4):
            part=novel[start:start+4];payload=[plain(r) for r in part]+[plain(self.records[0])]*(4-len(part))
            length=max(len(self.tokenizer(p['text'])['input_ids']) for p in payload);gid=len(self.groups)
            group=dict(group_id=gid,identity=canonical_sha([payload,length]),origin=None,payload=payload,length=length,provenance='NEW_R',targets=[])
            for slot,r in enumerate(part):
                r.update(source_group=gid,source_slot=slot);group['targets'].append(dict(feature_id=r['feature_id'],slot=slot))
            self.groups.append(group)
        return self.records,self.groups

def build(tokenizer,public,probe_rows,selection):
    b=Builder(tokenizer)
    def add_pair(p):
        fid=b.add(p);a=alternate(p)
        if a is not None:b.add(a)
        return fid
    for origin,r in b.old.values():
        if r['question']=='Which premise gives the immediate container of Entity0? The goal is Entity1.' and max(map(int,re.findall(r'Entity(\d+)',r['text'])))<40:add_pair(r)
    for row in public:
        for current in (row['start'],row['paired_entity']):
            for c,n in pairs(selection):
                for form in FORMS:
                    for p in packets(row,current,key(c,n),form,selection):add_pair(p)
    probes=[]
    for p in probe_rows:probes.append(dict(p,feature_id=add_pair(p)))
    catalog,groups=b.finish();sample=[]
    for origin in PARENTS:
        candidates=[g for g in groups if g['origin']==origin]
        sample.extend(g['group_id'] for g in sorted(candidates,key=lambda g:stable([NAMESPACE,'witness',origin,g['identity']]))[:32])
    return catalog,groups,probes,sorted(sample)
