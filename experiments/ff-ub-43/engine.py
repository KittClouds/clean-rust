"""Three immutable arithmetic paths; no oracle or semantic eligibility checks."""
import time
import platform
from collections import OrderedDict
import numpy as np
import torch
import transformers
import tokenizers
from common import *
from runtime import coordinates,language
from sources import plans

class Store:
    def __init__(self): self.feature={}; self.blocks=OrderedDict(); self.ledger=[]; self.peak_bytes=0
    def size(self):
        return sum(len(v[0])+v[1].nbytes+v[2].nbytes for v in self.feature.values())+sum(len(v[0])+v[1].nbytes for v in self.blocks.values())
    def put(self,key,identity,raw,scaled):
        if key in self.feature: assert self.feature[key][0]==identity,'CACHE_COLLISION'
        a,b=raw.copy(),scaled.copy(); a.flags.writeable=b.flags.writeable=False
        self.feature[key]=(identity,a,b)
    def get(self,key,identity):
        value=self.feature.get(key)
        if value: assert value[0]==identity,'CACHE_COLLISION'
        return value

class Engine:
    def __init__(self):
        setup_started=time.perf_counter()
        from extract import configure
        configure(); self.table=plans(); self.catalog={r['text']:(a,i) for a in FORMS for i,r in enumerate(rows(OUT/(a+'-TEXTS.jsonl')))}
        start=time.perf_counter(); self.tokenizer,self.encoder,self.info=frozen('extract',BASE).load_model()
        self.load_seconds=time.perf_counter()-start; Selector=frozen('predict',UB26).Selector
        self.head=Selector().to('cuda'); self.head.load_state_dict(torch.load(OUT/'UB40-head.pt',weights_only=True,map_location='cpu')['state'])
        self.head.eval(); self.head.requires_grad_(False); assert sum(p.numel() for p in self.head.parameters())==98434
        assert all(not p.requires_grad for p in self.encoder.parameters())
        scale=np.load(OUT/'SELECTOR-SCALER.npz'); self.mean=scale['mean']; self.std=scale['std']; self.stop=np.float32(self.head.stop_bias.detach().cpu())
        self.identity=read(OUT/'CACHE-IDENTITY.json')
        self.identity['runtime']=dict(Python=platform.python_version(),Torch=torch.__version__,CUDA=torch.version.cuda,
            Transformers=transformers.__version__,Tokenizers=tokenizers.__version__,
            GPU=torch.cuda.get_device_name(),capability=torch.cuda.get_device_capability(),threads=torch.get_num_threads(),
            cudnn=torch.backends.cudnn.version(),TF32=False,deterministic_algorithms=torch.are_deterministic_algorithms_enabled())
        self.abi=canonical_sha(self.identity)
        self.reference=None; self.memo=OrderedDict(); self.memo_bytes=0; self.audit_memo=False; self.hit_ledger=[]
        self.capture=None; self.capture_index=[]
        self.setup_seconds=time.perf_counter()-setup_started

    def packets(self,row,current,condition,display=None):
        mapping=coordinates(row,current); n=len(row['facts']); indices=list(range(n)) if display is None else display
        syntax=row['public_statement_forms'] if condition=='mixed' else [condition]*n
        values=[]
        for j in indices:
            f=row['facts'][j]; r=language().render(int(mapping[f['child']][6:]),int(mapping[f['parent']][6:]),syntax[j])
            values.append(dict(premise_id=f['premise_id'],**r))
        values.sort(key=lambda r:r['premise_id'])
        assert [r['premise_id'] for r in values]==list(range(n))
        frame=[(row['names'][k],mapping[k]) for k in range(40)]
        return values,frame

    def profile(self):
        return dict(encoder_sequences=0,encoder_batches=0,true_tokens=0,padded_tokens=0,companion_packets=0,
            feature_lookups=0,feature_hits=0,feature_misses=0,head_block_lookups=0,head_block_hits=0,
            audit_exact_batch_hits=0,render_ms=0.,tokenization_ms=0.,encoding_ms=0.,pooling_ms=0.,scaling_ms=0.,head_ms=0.,cache_ms=0.)

    def batch(self,texts,cost):
        # Audit-only exact whole-batch memo. Disabled in every timing lane.
        identity=json.dumps([self.abi,[r['text'] for r in texts]],separators=(',',':')).encode()
        key=hashlib.sha256(identity).hexdigest()
        if self.audit_memo and key in self.memo:
            prior,raw=self.memo[key]; assert prior==identity,'BATCH_HASH_COLLISION'; self.memo.move_to_end(key)
            cost['audit_exact_batch_hits']+=1; return raw.copy()
        begin=time.perf_counter()
        b=self.tokenizer([r['text'] for r in texts],padding=True,truncation=False,return_offsets_mapping=True,
            return_special_tokens_mask=True,return_tensors='pt')
        off=b.pop('offset_mapping').numpy(); special=b.pop('special_tokens_mask').numpy().astype(bool)
        valid=b['attention_mask'].numpy().astype(bool)&~special
        cost['tokenization_ms']+=1000*(time.perf_counter()-begin)
        cost['encoder_sequences']+=len(texts); cost['encoder_batches']+=1
        cost['true_tokens']+=int(b['attention_mask'].sum()); cost['padded_tokens']+=int(b['input_ids'].numel())
        assert b['input_ids'].shape[1]<=2048
        begin=time.perf_counter()
        with torch.inference_mode(): h=self.encoder(**{k:v.to('cuda') for k,v in b.items()}).last_hidden_state.float()
        torch.cuda.synchronize(); cost['encoding_ms']+=1000*(time.perf_counter()-begin); begin=time.perf_counter()
        raw=np.empty((len(texts),1536),np.float32)
        for i,r in enumerate(texts):
            a=len('Premise: '); end=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            qm=(off[i,:,1]>qstart)&valid[i]; em=(off[i,:,1]>a)&(off[i,:,0]<end)&valid[i]
            assert qm.any() and em.any() and not (qm&em).any()
            q=h[i,torch.as_tensor(qm,device='cuda')].mean(0); e=h[i,torch.as_tensor(em,device='cuda')].mean(0)
            raw[i]=torch.cat((q,e)).cpu().numpy()
        cost['pooling_ms']+=1000*(time.perf_counter()-begin)
        if self.capture is not None:
            offset=self.capture.tell(); self.capture.write(raw.tobytes())
            self.capture_index.append(dict(key=key,texts=[r['text'] for r in texts],offset=offset,shape=list(raw.shape),
                raw_sha256=hashlib.sha256(raw.tobytes()).hexdigest()))
        if self.audit_memo:
            self.memo[key]=(identity,raw.copy()); self.memo_bytes+=len(identity)+raw.nbytes
            while self.memo_bytes>128*1024**2:
                _,(ident,old)=self.memo.popitem(last=False); self.memo_bytes-=len(ident)+old.nbytes
        return raw

    def reference_raw(self,packets,cost,audit=False):
        if audit:
            assert self.reference is not None
            return np.stack([self.reference[FORMS.index(self.catalog[r['text']][0]),self.catalog[r['text']][1]] for r in packets])
        groups={}
        for i,r in enumerate(packets):
            key,payload,slot,length=self.table[r['text']]
            if key not in groups: groups[key]=[payload,[]]
            groups[key][1].append((i,slot))
        raw=np.empty((len(packets),1536),np.float32)
        for payload,targets in groups.values():
            values=self.batch(payload,cost)
            for i,slot in targets: raw[i]=values[slot]
            cost['companion_packets']+=len(payload)-len(targets)
        return raw

    def head_scores(self,raw,lane,cost,cache=None,scaled=None):
        begin=time.perf_counter(); x=(raw-self.mean)/self.std if scaled is None else scaled
        cost['scaling_ms']+=1000*(time.perf_counter()-begin); n=len(raw)
        block=x if lane=='K' else np.pad(x,((0,64-n),(0,0)))
        identity=key=None
        if cache is not None:
            begin=time.perf_counter(); identity=self.abi.encode()+block.tobytes(order='C'); key=hashlib.sha256(identity).hexdigest()
            cost['head_block_lookups']+=1; old=cache.blocks.get(key)
            if old:
                assert old[0]==identity,'HEAD_BLOCK_COLLISION'; cost['head_block_hits']+=1
                cost['cache_ms']+=1000*(time.perf_counter()-begin)
                return old[1][:n].copy(),x
            cost['cache_ms']+=1000*(time.perf_counter()-begin)
        begin=time.perf_counter()
        with torch.inference_mode(): value=self.head(torch.as_tensor(block,device='cuda')).cpu().numpy()
        cost['head_ms']+=1000*(time.perf_counter()-begin)
        if cache is not None:
            cache.blocks[key]=(identity,value.copy())
            while len(cache.blocks)>32: cache.blocks.popitem(last=False)
        return value[:n],x

    def feature_identity(self,r,frame):
        key,payload,slot,length=self.table[r['text']]
        value=dict(ABI=self.abi,canonical_text=r['text'],mapping=frame,source_batch=key,source_position=slot,
            source_texts=[v['text'] for v in payload],padded_length=length)
        identity=json.dumps(value,sort_keys=True,separators=(',',':')).encode()
        return hashlib.sha256(identity).hexdigest(),identity

    def request(self,row,current,condition,lane,cache=None,display=None,audit=False):
        torch.cuda.synchronize(); started=time.perf_counter(); cost=self.profile(); begin=time.perf_counter()
        packets,frame=self.packets(row,current,condition,display); cost['render_ms']=1000*(time.perf_counter()-begin)
        n=len(packets)
        if lane=='R': raw=self.reference_raw(packets,cost,audit); scores,x=self.head_scores(raw,'R',cost)
        elif lane=='K':
            lengths=[len(self.tokenizer(r['text'],truncation=False)['input_ids']) for r in packets]
            order=sorted(range(n),key=lambda i:(lengths[i],packets[i]['premise_id'])); raw=np.empty((n,1536),np.float32)
            for begin in range(0,n,12):
                ids=order[begin:begin+12]; values=self.batch([packets[i] for i in ids],cost)
                for j,i in enumerate(ids): raw[i]=values[j]
            scores,x=self.head_scores(raw,'K',cost)
        elif lane=='C':
            assert cache is not None; raw=np.empty((n,1536),np.float32); x=np.empty_like(raw); missing=[]; identities=[]
            begin=time.perf_counter()
            for i,r in enumerate(packets):
                key,identity=self.feature_identity(r,frame); identities.append((key,identity)); cost['feature_lookups']+=1
                old=cache.get(key,identity); hit=old is not None
                cache.ledger.append(dict(key=key,identity_sha512=hashlib.sha512(identity).hexdigest(),hit=hit,
                    text_sha256=hashlib.sha256(r['text'].encode()).hexdigest(),mapping=canonical_sha(frame)))
                if hit: raw[i]=old[1]; x[i]=old[2]; cost['feature_hits']+=1
                else: missing.append(i); cost['feature_misses']+=1
            cost['cache_ms']+=1000*(time.perf_counter()-begin)
            if missing:
                values=self.reference_raw([packets[i] for i in missing],cost,audit)
                begin=time.perf_counter(); scaled=(values-self.mean)/self.std; cost['scaling_ms']+=1000*(time.perf_counter()-begin)
                begin=time.perf_counter()
                for j,i in enumerate(missing):
                    raw[i]=values[j]; x[i]=scaled[j]; key,identity=identities[i]; cache.put(key,identity,values[j],scaled[j])
                cost['cache_ms']+=1000*(time.perf_counter()-begin)
            scores,x=self.head_scores(raw,'R',cost,cache,x); cache.peak_bytes=max(cache.peak_bytes,cache.size())
        else: raise ValueError(lane)
        values=np.concatenate((scores,np.array([self.stop],np.float32))); choice=int(values.argmax())
        torch.cuda.synchronize(); cost['milliseconds']=1000*(time.perf_counter()-started)
        cost['cache_payload_bytes']=cache.size() if cache is not None else 0
        cost['cuda_peak_allocated_bytes']=torch.cuda.max_memory_allocated()
        return dict(scores=values,raw=raw,scaled=x,choice=choice,cost=cost)

    def prepare_reference(self):
        costs=self.profile(); raw=np.empty((3,len(self.catalog)//3,1536),np.float32); groups={}
        for text,(form,i) in self.catalog.items():
            key,payload,slot,length=self.table[text]
            if key not in groups: groups[key]=[payload,[]]
            groups[key][1].append((FORMS.index(form),i,slot))
        for gi,(payload,targets) in enumerate(groups.values()):
            value=self.batch(payload,costs)
            for form,i,slot in targets: raw[form,i]=value[slot]
            if gi%200==0: print('REFERENCE_SOURCE_BATCH',gi,'/',len(groups),flush=True)
        self.reference=raw; return raw,costs
