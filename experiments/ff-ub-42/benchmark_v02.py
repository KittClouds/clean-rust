"""Resident-model menu timing: encode every candidate anew, then score all actions."""
import time
import numpy as np
import torch
from common import *
from extract import configure
from runtime import coordinates,language

def encode_menu(row,condition,tokenizer,encoder):
    n=len(row['facts']); mapping=coordinates(row,row['start'])
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*n
    texts=[language().render(int(mapping[f['child']][6:]),int(mapping[f['parent']][6:]),forms[j]) for j,f in enumerate(row['facts'])]
    lengths=[len(tokenizer(r['text'],truncation=False)['input_ids']) for r in texts]
    assert max(lengths)<=2048
    order=sorted(range(n),key=lambda i:(lengths[i],i)); raw=np.empty((n,1536),np.float32)
    for begin in range(0,n,4):
        ids=order[begin:begin+4]
        batch=tokenizer([texts[i]['text'] for i in ids],padding=True,truncation=False,
            return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        offsets=batch.pop('offset_mapping').numpy(); special=batch.pop('special_tokens_mask').numpy().astype(bool)
        valid=batch['attention_mask'].numpy().astype(bool)&~special
        with torch.inference_mode(): hidden=encoder(**{k:v.to('cuda') for k,v in batch.items()}).last_hidden_state.float()
        for slot,i in enumerate(ids):
            r=texts[i]; a=len('Premise: '); b=a+len(r['fact']); qstart=len('Premise: '+r['fact']+'\nQuestion: ')
            qm=(offsets[slot,:,1]>qstart)&valid[slot]; em=(offsets[slot,:,1]>a)&(offsets[slot,:,0]<b)&valid[slot]
            assert qm.any() and em.any() and not (qm&em).any()
            q=hidden[slot,torch.as_tensor(qm,device='cuda')].mean(0); e=hidden[slot,torch.as_tensor(em,device='cuda')].mean(0)
            raw[i]=torch.cat((q,e)).cpu().numpy()
    return raw,dict(encoder_batch_passes=(n+3)//4,premises_encoded=n,token_lengths=[min(lengths),max(lengths)])

from source_batches_v02 import encode_menu,plans

def main():
    check_freeze(); configure()
    commit=read(OUT/'PREDICTION-COMMIT.json')
    for n,h in commit['files'].items(): assert sha(OUT/n)==h
    plan=read(OUT/'DESIGN-FREEZE.json')['benchmark']; selected=plan['family_ids']
    public={n:list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))) for n in COUNTS}
    cached={n:np.load(OUT/('N'+str(n)+'-mixed-LOGITS.npy'),mmap_mode='r') for n in COUNTS}
    scale=np.load(OUT/'SELECTOR-SCALER.npz'); Selector=frozen('predict',UB26).Selector
    model=Selector().to('cuda'); model.load_state_dict(torch.load(OUT/'UB40-head.pt',weights_only=True,map_location='cpu')['state'])
    model.eval(); model.requires_grad_(False); stop=float(model.stop_bias.detach().cpu())
    loadstart=time.perf_counter(); tokenizer,encoder,_=frozen('extract',BASE).load_model(); loadseconds=time.perf_counter()-loadstart
    assert all(not p.requires_grad for p in encoder.parameters())
    torch.cuda.reset_peak_memory_stats()
    def timed(row):
        torch.cuda.synchronize(); begin=time.perf_counter()
        raw,counts=encode_menu(row,'mixed',tokenizer,encoder)
        x=(raw-scale['mean'])/scale['std']
        padded=np.zeros((64,1536),np.float32); padded[:len(x)]=x
        with torch.inference_mode(): scores=model(torch.as_tensor(padded,device='cuda')).cpu().numpy()[:len(x)]
        values=np.concatenate((scores,np.array([stop],np.float32))); chosen=int(values.argmax())
        torch.cuda.synchronize(); ms=1000*(time.perf_counter()-begin)
        return values,chosen,ms,counts
    plans(); timed(public[36][0])
    records=[]
    for repeat in range(3):
        for family in selected:
            ri=next(i for i,r in enumerate(public[12]) if r['family_id']==family)
            for state in (0,1):
                sizes=sorted(COUNTS,key=lambda n:stable([NAMESPACE,'benchmark-order',repeat,family,state,n]))
                for n in sizes:
                    row=public[n][ri+state]; value,choice,ms,counts=timed(row)
                    reference=cached[n][ri+state,row['start']]
                    delta=float(np.abs(value-reference).max()); assert delta<=1e-4
                    assert choice==int(reference.argmax())
                    records.append(dict(family_id=family,case_id=row['case_id'],menu_size=n,repeat=repeat,
                        milliseconds=ms,selected_action=choice,max_abs_score_delta_from_cache=delta,**counts))
    summary={}
    for n in COUNTS:
        times=[r['milliseconds'] for r in records if r['menu_size']==n]
        summary[str(n)]=dict(measured_menus=len(times),median_ms=float(np.median(times)),p95_ms=float(np.quantile(times,.95)),
            mean_ms=float(np.mean(times)),encoder_batch_passes_per_menu=float(np.mean([r['encoder_batch_passes'] for r in records if r['menu_size']==n])),
            encoder_batch_passes_min_max=[min(r['encoder_batch_passes'] for r in records if r['menu_size']==n),max(r['encoder_batch_passes'] for r in records if r['menu_size']==n)],
            mean_premises_encoded_per_menu=float(np.mean([r['premises_encoded'] for r in records if r['menu_size']==n])))
    jsonl(OUT/'ONLINE-BENCHMARK-ROWS.jsonl',records)
    write(OUT/'ONLINE-BENCHMARK.json',dict(status='PASS',summary=summary,families=selected,repeats=3,grammar='mixed',
        cache_disabled_for_encoding=True,warmups=1,model_load_seconds_excluded=loadseconds,
        timing_scope='render+sealed source-batch lookup+tokenize+fresh encoder batches including companions+pool+original scaling+64-row padded head+STOP arbitration;CUDA synchronized',
        engineering_version='v02-canonical-source-batch-arithmetic',companion_encoding_included=True,head_batch_rows=64,
        prior_attempt='Preserved original variable-menu benchmark failed1e-4 score parity;no tolerance relaxed',
        exact_choice_agreement_with_committed_cache=True,max_abs_score_delta=max(r['max_abs_score_delta_from_cache'] for r in records),
        GPU=torch.cuda.get_device_name(),peak_cuda_allocated_bytes=torch.cuda.max_memory_allocated(),
        peak_cuda_reserved_bytes=torch.cuda.max_memory_reserved(),TF32=False,FP32=True,
        limits='Six prespecified families,three repeats,shared workstation GPU;resident model,no cold-start or service throughput claim',
        protected_evaluation_opened=False))
    print('ONLINE_MENU_BENCHMARK',summary,flush=True)

if __name__=='__main__': main()
