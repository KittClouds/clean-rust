"""Canonical R only; exact complete source batches and original 64-row head."""
import platform
import time
import numpy as np
import torch
import transformers
from common import *
from surfaces import packets

class Engine:
    def __init__(self,domain='EVAL'):
        from extract import configure
        configure(); started=time.perf_counter()
        self.tokenizer,self.encoder,self.info=frozen('extract',BASE).load_model()
        Selector=frozen('predict',UB26).Selector
        self.head=Selector().to('cuda'); self.head.load_state_dict(torch.load(OUT/'MOVING-head.pt',weights_only=True,map_location='cpu')['state'])
        self.head.eval(); self.head.requires_grad_(False)
        assert sum(p.numel() for p in self.head.parameters())==98434
        assert all(not p.requires_grad for p in self.encoder.parameters())
        scaler=np.load(OUT/'SELECTOR-SCALER.npz'); self.mean=scaler['mean']; self.std=scaler['std']
        self.stop=np.float32(self.head.stop_bias.detach().cpu()); self.catalog=list(rows(OUT/(domain+'-CATALOG.jsonl')))
        self.lookup={r['text']:r['feature_id'] for r in self.catalog}; self.groups=list(rows(OUT/(domain+'-SOURCE-BATCHES.jsonl')))
        self.raw=None; self.load_seconds=time.perf_counter()-started
        self.probe_block=np.zeros((64,1536),np.float32)
        self.environment=dict(Python=platform.python_version(),Torch=torch.__version__,CUDA=torch.version.cuda,
            Transformers=transformers.__version__,GPU=torch.cuda.get_device_name(),threads=torch.get_num_threads(),
            TF32=False,precision='FP32',head_rows=64,encoder_revision=REVISION)

    def batch(self,group):
        texts=group['payload']
        b=self.tokenizer([r['text'] for r in texts],padding=True,truncation=False,return_offsets_mapping=True,
            return_special_tokens_mask=True,return_tensors='pt')
        assert b['input_ids'].shape[1]==group['length'] and len(texts)==4
        off=b.pop('offset_mapping').numpy(); special=b.pop('special_tokens_mask').numpy().astype(bool)
        valid=b['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=self.encoder(**{k:v.to('cuda') for k,v in b.items()}).last_hidden_state.float()
        raw=np.empty((len(texts),1536),np.float32)
        for i,r in enumerate(texts):
            a=len('Premise: '); end=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            qm=(off[i,:,1]>qstart)&valid[i]; em=(off[i,:,1]>a)&(off[i,:,0]<end)&valid[i]
            assert qm.any() and em.any() and not (qm&em).any()
            q=hidden[i,torch.as_tensor(qm,device='cuda')].mean(0)
            e=hidden[i,torch.as_tensor(em,device='cuda')].mean(0)
            raw[i]=torch.cat((q,e)).cpu().numpy()
        return raw

    def prepare_features(self):
        self.raw=np.empty((len(self.catalog),1536),np.float32); costs=dict(batches=0,sequences=0,padded_tokens=0)
        witnesses=[]
        for group in self.groups:
            value=self.batch(group)
            for target in group['targets']: self.raw[target['feature_id']]=value[target['slot']]
            witnesses.append(dict(group_id=group['group_id'],all_rows_sha256=hashlib.sha256(value.tobytes()).hexdigest()))
            costs['batches']+=1; costs['sequences']+=4; costs['padded_tokens']+=4*group['length']
            if group['group_id']%200==0: print('R_SOURCE_BATCH',group['group_id'],'/',len(self.groups),flush=True)
        assert np.isfinite(self.raw).all()
        return costs,witnesses

    def request(self,row,current,anchor,condition):
        ps=packets(row,current,anchor,condition); ids=[self.lookup[p['text']] for p in ps]
        raw=self.raw[ids]; x=(raw-self.mean)/self.std; n=len(ps)
        block=np.pad(x,((0,64-n),(0,0)))
        with torch.inference_mode(): scores=self.head(torch.as_tensor(block,device='cuda')).cpu().numpy()[:n]
        values=np.concatenate((scores,np.array([self.stop],np.float32)))
        return dict(feature_ids=ids,scores=values.tolist(),choice=int(values.argmax()))

    def probe(self,feature_id,head_slot):
        raw=self.raw[feature_id];scaled=(raw-self.mean)/self.std
        self.probe_block.fill(0);self.probe_block[head_slot]=scaled
        with torch.inference_mode():value=self.head(torch.as_tensor(self.probe_block,device='cuda')).cpu().numpy()[head_slot]
        return float(value),float(self.stop),raw,scaled

    def contrast_request(self,row,current,surface,condition):
        from contrast import alternate,choose
        ps=packets(row,current,surface,condition)
        result=self.request(row,current,surface,condition)
        alternatives=[alternate(p) for p in ps]
        ids=[None if p is None else self.lookup[p['text']] for p in alternatives]
        block=np.zeros((64,1536),np.float32)
        for slot,fid in enumerate(ids):
            if fid is not None:block[slot]=(self.raw[fid]-self.mean)/self.std
        with torch.inference_mode():scores=self.head(torch.as_tensor(block,device='cuda')).cpu().numpy()[:len(ps)]
        alt=[None if fid is None else float(scores[i]) for i,fid in enumerate(ids)]
        delta=[None if v is None else float(result['scores'][i])-v for i,v in enumerate(alt)]
        return dict(result,alternate_feature_ids=ids,alternate_scores=alt,contrasts=delta,relative_choice=choose(delta),
            eligible_count=sum(v is not None for v in ids),Q_STOP_score=0.0)
