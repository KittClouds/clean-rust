"""One predeclared R/S/G execution; no semantic labels or applicability masks."""
import time
from collections import defaultdict, OrderedDict
import numpy as np
import torch
from common import *
from base_engine import Engine as Base


def packing(packets, table, lane, replacements):
    """Stable source groups for R/S; (B,L)/original-slot queues for G."""
    groups={}
    for i,r in enumerate(packets):
        key,payload,slot,length=table[r['text']]
        assert len(payload)==4
        if key not in groups: groups[key]=[list(payload),length,[]]
        groups[key][2].append((i,slot))
    if lane in ('R','S'):
        result=[]
        for payload,length,targets in groups.values():
            if lane=='S':
                keep={slot for _,slot in targets}
                payload=[r if j in keep else replacements[r['text']] for j,r in enumerate(payload)]
            result.append((payload,length,targets))
        return result
    assert lane=='G'
    buckets=defaultdict(lambda:[[],[],[],[]])
    for i,r in enumerate(packets):
        _,payload,slot,length=table[r['text']]
        buckets[(len(payload),length)][slot].append(i)
    result=[]
    for (batch,length),queues in sorted(buckets.items()):
        for k in range(max(map(len,queues))):
            targets=[(q[k],slot) for slot,q in enumerate(queues) if k<len(q)]
            filler=packets[min(i for i,_ in targets)]
            payload=[filler]*batch
            for i,slot in targets: payload[slot]=packets[i]
            result.append((payload,length,targets))
    return result


class Engine(Base):
    def __init__(self):
        super().__init__()
        begin=time.perf_counter()
        alltext={r['text']:r for _,payload,_,_ in self.table.values() for r in payload}
        self.lengths={t:len(self.tokenizer(t,truncation=False)['input_ids']) for t in alltext}
        buckets=defaultdict(list)
        for t in sorted(alltext): buckets[self.lengths[t]].append(t)
        self.replacements={}
        for t,r in alltext.items():
            choices=buckets[self.lengths[t]]
            self.replacements[t]=alltext[choices[(choices.index(t)+1)%len(choices)]]
            assert self.replacements[t]['text']!=t
        self.memo=OrderedDict(); self.memo_bytes=0; self.audit_memo=False
        self.witnesses={}; self.replacement_setup_seconds=time.perf_counter()-begin

    def batches(self,packets,lane):
        return packing(packets,self.table,lane,self.replacements)

    def shaped_batch(self,payload,length,targets,cost,audit):
        identity=json.dumps([self.abi,length,[r['text'] for r in payload]],separators=(',',':')).encode()
        key=hashlib.sha256(identity).hexdigest()
        if audit and key in self.memo:
            old,raw=self.memo[key]; assert old==identity
            self.memo.move_to_end(key); cost['audit_exact_batch_hits']+=1
            return raw
        begin=time.perf_counter()
        b=self.tokenizer([r['text'] for r in payload],padding='max_length',max_length=length,
            truncation=False,return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        assert tuple(b['input_ids'].shape)==(4,length)
        off=b.pop('offset_mapping').numpy(); special=b.pop('special_tokens_mask').numpy().astype(bool)
        valid=b['attention_mask'].numpy().astype(bool)&~special
        cost['tokenization_ms']+=1000*(time.perf_counter()-begin)
        cost['encoder_sequences']+=4; cost['encoder_batches']+=1
        cost['true_tokens']+=int(b['attention_mask'].sum()); cost['padded_tokens']+=4*length
        begin=time.perf_counter()
        with torch.inference_mode(): h=self.encoder(**{k:v.to('cuda') for k,v in b.items()}).last_hidden_state.float()
        torch.cuda.synchronize(); cost['encoding_ms']+=1000*(time.perf_counter()-begin)
        begin=time.perf_counter(); raw=np.empty((4,1536),np.float32)
        slots=range(4) if audit else sorted({s for _,s in targets})
        for slot in slots:
            r=payload[slot]; a=len('Premise: '); end=a+len(r['fact']); qs=len('Premise: '+r['fact']+'\nQuestion: ')
            qm=(off[slot,:,1]>qs)&valid[slot]; em=(off[slot,:,1]>a)&(off[slot,:,0]<end)&valid[slot]
            assert qm.any() and em.any() and not (qm&em).any()
            q=h[slot,torch.as_tensor(qm,device='cuda')].mean(0)
            e=h[slot,torch.as_tensor(em,device='cuda')].mean(0)
            raw[slot]=torch.cat((q,e)).cpu().numpy()
        cost['pooling_ms']+=1000*(time.perf_counter()-begin)
        if audit:
            self.memo[key]=(identity,raw.copy()); self.memo_bytes+=len(identity)+raw.nbytes
            while self.memo_bytes>512*1024**2:
                _,(ident,value)=self.memo.popitem(last=False); self.memo_bytes-=len(ident)+value.nbytes
            if self.capture is not None:
                offset=self.capture.tell(); self.capture.write(raw.tobytes())
                self.capture_index.append(dict(key=key,length=length,texts=[r['text'] for r in payload],
                    offset=offset,shape=list(raw.shape),raw_sha256=hashlib.sha256(raw.tobytes()).hexdigest()))
        return raw

    def raw(self,packets,lane,cost,audit):
        if lane=='R' and audit:
            return self.reference_raw(packets,cost,True)
        result=np.empty((len(packets),1536),np.float32)
        for payload,length,targets in self.batches(packets,lane):
            for i,slot in targets:
                r=packets[i]; _,source,oldslot,oldlen=self.table[r['text']]
                assert slot==oldslot and length==oldlen and payload[slot]['text']==r['text']
            if lane=='S':
                _,source,_,_=self.table[packets[targets[0][0]]['text']]
                assert [self.lengths[r['text']] for r in source]==[self.lengths[r['text']] for r in payload]
            values=self.shaped_batch(payload,length,targets,cost,audit)
            for i,slot in targets: result[i]=values[slot]
            cost['companion_packets']+=4-len(targets)
            if audit:
                digest=canonical_sha([lane,length,[r['text'] for r in payload],targets])
                self.witnesses[digest]=dict(lane=lane,padded_length=length,targets=targets,
                    texts=[r['text'] for r in payload],target_slots_preserved=True,
                    all_row_attention_masks_preserved=lane=='S')
        return result

    def request(self,row,current,condition,lane,cache=None,display=None,audit=False):
        torch.cuda.synchronize(); start=time.perf_counter(); cost=self.profile(); begin=time.perf_counter()
        packets,_=self.packets(row,current,condition,display); cost['render_ms']=1000*(time.perf_counter()-begin)
        raw=self.raw(packets,lane,cost,audit); scores,scaled=self.head_scores(raw,'R',cost)
        scores=np.concatenate((scores,np.array([self.stop],np.float32)))
        torch.cuda.synchronize(); cost['milliseconds']=1000*(time.perf_counter()-start)
        cost['cuda_peak_allocated_bytes']=torch.cuda.max_memory_allocated()
        return dict(scores=scores,raw=raw,scaled=scaled,choice=int(scores.argmax()),cost=cost)
