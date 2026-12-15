"""Benchmark-only arithmetic parity: replay each feature's sealed source batch."""
from functools import lru_cache
import numpy as np
import torch
from common import *
from runtime import coordinates,language

@lru_cache(maxsize=None)
def source_groups(root,form):
    receipt=read(root/'EXTRACTION.json')
    if root==UB25:
        groups=receipt['premise']['batch_groups']; path=root/'PREMISE-TEXTS.jsonl'
    elif root==UB26:
        groups=receipt[form]['batch_groups']; path=root/(form+'-TEXTS.jsonl')
    else:
        groups=receipt['arms'][form]['new_extraction']['batch_groups']; path=root/(form+'-TEXTS.jsonl')
    texts=list(rows(path)); byid={}
    for group in groups:
        key=(str(root),form,tuple(group['indices']))
        payload=[texts[j] for j in group['indices']]
        for slot,j in enumerate(group['indices']): byid[j]=(key,payload,slot,group['padded_length'])
    return byid

@lru_cache(maxsize=1)
def plans():
    # Only public text and extraction batch provenance;no feature values or labels.
    r28=read(UB28/'EXTRACTION.json')['arms']; counts=[len(list(rows(r/'original-TEXTS.jsonl'))) for r in (UB28,UB40,UB41)]
    table={}
    for form in FORMS:
        current=list(rows(OUT/(form+'-TEXTS.jsonl')))
        for i,text in enumerate(current):
            if i<counts[0]:
                cache=r28[form]['cache_rows']
                if str(i) in cache:
                    path,j=cache[str(i)]; root=Path(path)
                else: root,j=UB28,i
            elif i<counts[1]: root,j=UB40,i
            elif i<counts[2]: root,j=UB41,i
            else: root,j=UB42,i
            entry=source_groups(root,form)[j]
            assert entry[1][entry[2]]['text']==text['text']
            table[text['text']]=entry
    return table

def encode_menu(row,condition,tokenizer,encoder):
    mapping=coordinates(row,row['start']); n=len(row['facts'])
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*n
    wanted=[language().render(int(mapping[f['child']][6:]),int(mapping[f['parent']][6:]),forms[j]) for j,f in enumerate(row['facts'])]
    groups={}; table=plans()
    for target,text in enumerate(wanted):
        key,payload,slot,length=table[text['text']]
        if key not in groups: groups[key]=dict(payload=payload,length=length,targets=[])
        groups[key]['targets'].append((target,slot))
    raw=np.empty((n,1536),np.float32); encoded=0; lengths=[]
    for group in groups.values():
        texts=group['payload']; encoded+=len(texts); lengths.append(group['length'])
        batch=tokenizer([r['text'] for r in texts],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        assert batch['input_ids'].shape[1]==group['length']
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for target,slot in group['targets']:
            r=texts[slot]; a=len('Premise: '); b=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            qm=(offsets[slot,:,1]>qstart)&valid[slot]; em=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and em.any() and not (qm&em).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0); e=hidden[slot,torch.as_tensor(em,device='cuda')].mean(0)
            raw[target]=torch.cat((q,e)).cpu().numpy()
    return raw,dict(encoder_batch_passes=len(groups),premises_encoded=encoded,requested_premises=n,
        companion_premises_encoded=encoded-n,token_lengths=[min(lengths),max(lengths)])
