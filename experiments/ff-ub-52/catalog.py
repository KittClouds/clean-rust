"""Cumulative exact R provenance plus fixed source batches for genuinely new packets."""
import re
from common import *
from surfaces import signature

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

def regression_rows():
    oldcat=list(rows(UB51/'EVAL-CATALOG.jsonl'));pub={r['probe_id']:r for r in rows(UB51/'PROBE-PUBLIC.jsonl')}
    public=[];expected=[]
    for r in rows(UB51/'PROBE-SCORES.jsonl'):
        p=pub[r['probe_id']];pid='HISTORY:'+r['probe_id']
        public.append(dict(regression_id=pid,**plain(p)));expected.append(dict(regression_id=pid,score=r['score'],STOP_score=r['STOP_score']))
    for r in rows(UB51/'REQUESTS.jsonl'):
        if r['domain']=='FRESH' and r['policy']=='Q' and r['initial'] and r['surface']=='C17_N16' and r['condition']=='contains' and r['case_id'].endswith(':STOP'):
            slot=r['selected_action']
            for name,fid,value in [('ACTUAL',r['feature_ids'][slot],r['scores'][slot]),('ALTERNATE',r['alternate_feature_ids'][slot],r['alternate_scores'][slot])]:
                pid='FF51_GOAL_TRAP:'+name;public.append(dict(regression_id=pid,**plain(oldcat[fid])));expected.append(dict(regression_id=pid,score=value,STOP_score=r['scores'][-1]))
            break
    assert len(public)==len(expected)==632
    return public,expected

def build(tokenizer,public,regressions):
    b=Builder(tokenizer);probes=[dict(p,feature_id=b.add(p)) for p in public]
    reg=[dict(p,feature_id=b.add(p)) for p in regressions]
    catalog,groups=b.finish()
    candidates=[g for g in groups if g['origin']=='UB51']
    sample=sorted(g['group_id'] for g in sorted(candidates,key=lambda g:stable([NAMESPACE,'witness',g['identity']]))[:32])
    return catalog,groups,probes,reg,sample
