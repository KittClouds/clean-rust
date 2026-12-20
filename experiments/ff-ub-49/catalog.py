"""R source provenance and input-only all-frame coverage, no oracle-selected path."""
import re
from common import *
from surfaces import packets,signature

def plain(p):return {k:p[k] for k in ('fact','question','text')}

class Builder:
    def __init__(self,tokenizer):
        self.tokenizer=tokenizer;self.old={r['text']:r for r in rows(UB48/'EVAL-CATALOG.jsonl')}
        self.oldgroups=list(rows(UB48/'EVAL-SOURCE-BATCHES.jsonl'));self.records=[];self.lookup={};self.groups=[];self.keys={}

    def add(self,p):
        if p['text'] in self.lookup:return
        idx=len(self.records);self.lookup[p['text']]=idx;old=self.old.get(p['text'])
        self.records.append(dict(feature_id=idx,**plain(p),historical=old is not None,
            parent_feature_id=old['feature_id'] if old else None,tokenization=signature(self.tokenizer,p)))

    def finish(self):
        novel=[]
        for r in self.records:
            old=self.old.get(r['text'])
            if old is None:novel.append(r);continue
            original=self.oldgroups[old['source_group']];key=original['identity']
            if key not in self.keys:
                self.keys[key]=len(self.groups);self.groups.append(dict(group_id=len(self.groups),identity=key,
                    payload=original['payload'],length=original['length'],provenance='KNOWN_R',targets=[]))
            gid=self.keys[key];r.update(source_group=gid,source_slot=old['source_slot'])
            self.groups[gid]['targets'].append(dict(feature_id=r['feature_id'],slot=old['source_slot']))
        novel.sort(key=lambda r:(stable([NAMESPACE,'new-R',r['text']]),r['text']))
        for begin in range(0,len(novel),4):
            part=novel[begin:begin+4];payload=[plain(r) for r in part]+[plain(self.records[0])]*(4-len(part))
            length=max(len(self.tokenizer(p['text'])['input_ids']) for p in payload);gid=len(self.groups)
            group=dict(group_id=gid,identity=canonical_sha([payload,length]),payload=payload,length=length,provenance='NEW_R',targets=[])
            for slot,r in enumerate(part):
                r.update(source_group=gid,source_slot=slot);group['targets'].append(dict(feature_id=r['feature_id'],slot=slot))
            self.groups.append(group)
        return self.records,self.groups

def build(tokenizer,public,history):
    b=Builder(tokenizer)
    # Full historical 40-coordinate canonical dictionary covers all regression frames.
    for r in rows(UB48/'EVAL-CATALOG.jsonl'):
        if r['question']=='Which premise gives the immediate container of Entity0? The goal is Entity1.' and max(map(int,re.findall(r'Entity(\d+)',r['text'])))<40:b.add(r)
    for row in public+history:
        for current in range(40):
            if current==row['goal']:continue
            for anchor in ANCHORS:
                for form in FORMS:
                    for p in packets(row,current,anchor,form):b.add(p)
    records,groups=b.finish()
    sample=sorted(g['group_id'] for g in sorted((g for g in groups if g['provenance']=='KNOWN_R'),
        key=lambda g:stable([NAMESPACE,'encoder-replay',g['identity']]))[:64])
    return records,groups,sample
