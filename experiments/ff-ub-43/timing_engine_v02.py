"""Timing-only parent parity: encode companions but pool requested outputs only."""
import time
import numpy as np
import torch
from common import *
from engine import Engine as OriginalEngine

class Engine(OriginalEngine):
    def __init__(self):
        super().__init__()
        self.identity['timing_reference_pooling_kernel_sha256']=sha(Path(__file__))
        self.abi=canonical_sha(self.identity)

    def reference_raw(self,packets,cost,audit=False):
        if audit: return super().reference_raw(packets,cost,True)
        groups={}
        for i,r in enumerate(packets):
            key,payload,slot,length=self.table[r['text']]
            if key not in groups: groups[key]=[payload,length,[]]
            groups[key][2].append((i,slot))
        raw=np.empty((len(packets),1536),np.float32)
        for payload,length,targets in groups.values():
            begin=time.perf_counter()
            b=self.tokenizer([r['text'] for r in payload],padding=True,truncation=False,
                return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
            assert b['input_ids'].shape[1]==length
            off=b.pop('offset_mapping').numpy(); special=b.pop('special_tokens_mask').numpy().astype(bool)
            valid=b['attention_mask'].numpy().astype(bool)&~special
            cost['tokenization_ms']+=1000*(time.perf_counter()-begin)
            cost['encoder_sequences']+=len(payload); cost['encoder_batches']+=1
            cost['true_tokens']+=int(b['attention_mask'].sum()); cost['padded_tokens']+=int(b['input_ids'].numel())
            cost['companion_packets']+=len(payload)-len(targets); begin=time.perf_counter()
            with torch.inference_mode(): h=self.encoder(**{k:v.to('cuda') for k,v in b.items()}).last_hidden_state.float()
            torch.cuda.synchronize(); cost['encoding_ms']+=1000*(time.perf_counter()-begin); begin=time.perf_counter()
            for target,slot in targets:
                r=payload[slot]; a=len('Premise: '); end=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
                qm=(off[slot,:,1]>qstart)&valid[slot]; em=(off[slot,:,1]>a)&(off[slot,:,0]<end)&valid[slot]
                assert qm.any() and em.any() and not(qm&em).any()
                q=h[slot,torch.as_tensor(qm,device='cuda')].mean(0); e=h[slot,torch.as_tensor(em,device='cuda')].mean(0)
                raw[target]=torch.cat((q,e)).cpu().numpy()
            cost['pooling_ms']+=1000*(time.perf_counter()-begin)
        return raw
