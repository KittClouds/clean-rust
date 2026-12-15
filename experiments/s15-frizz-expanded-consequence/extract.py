"""Full-context frozen Qwen cache; restartable create-only root chunks."""
from common import *
from spans import spans,indices
from safetensors import safe_open
def extraction_lock():
    lock();s=read(OUT/'EXTRACTION-SPECIFICATION.json')
    for p,h in s['sources'].items():
        if sha(HERE/p)!=h:raise ValueError('extraction source drift '+p)
    if read(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json')['status']!='PASS':raise ValueError('pre-contact audit incomplete')
def model():
    from transformers import AutoTokenizer,Qwen3_5ForConditionalGeneration
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True);tokenizer.padding_side='right'
    full,info=Qwen3_5ForConditionalGeneration.from_pretrained(MODEL,local_files_only=True,dtype=torch.bfloat16,
        attn_implementation='sdpa',output_loading_info=True)
    if any(info.get(k) for k in ('missing_keys','unexpected_keys','mismatched_keys')):raise ValueError('Qwen loading identity failed')
    full.requires_grad_(False).eval();tower=full.model.language_model
    mapping=read(MODEL/'model.safetensors.index.json')['weight_map'];checked=set()
    for filename in sorted(set(mapping.values())):
        with safe_open(MODEL/filename,framework='pt',device='cpu') as disk:
            for name,p in tower.named_parameters():
                key='model.language_model.'+name
                if mapping.get(key)==filename:
                    if not torch.equal(p.detach(),disk.get_tensor(key).to(p.dtype)):raise ValueError('Qwen parameter mismatch '+name)
                    checked.add(name)
    if len(checked)!=len(list(tower.named_parameters())):raise ValueError('unchecked Qwen weights')
    del full;tower=tower.cuda();return tokenizer,tower,{'parameters_checked':len(checked),'parameter_count':sum(p.numel() for p in tower.parameters())}
@torch.inference_mode()
def forward(tokenizer,tower,texts):
    batch=tokenizer(texts,padding=True,truncation=False,return_offsets_mapping=True,return_tensors='pt')
    offsets=batch.pop('offset_mapping');lengths=batch['attention_mask'].sum(1)
    maximum=max(v['max_tokens'] for v in read(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json')['splits'].values())
    if batch['input_ids'].shape[1]>maximum:raise ValueError('unplanned longer text, no truncation')
    x={k:v.cuda() for k,v in batch.items()};result=tower(**x,use_cache=False,output_hidden_states=False)
    h=result.last_hidden_state
    if h.shape[-1]!=1024 or not torch.isfinite(h).all():raise ValueError('bad Qwen final surface')
    return h,offsets,lengths
@torch.inference_mode()
def qualify():
    extraction_lock();torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    tokenizer,tower,identity=model();longest=read(OUT/'TRAIN-longest-context.json');start=time.perf_counter()
    h,off,n=forward(tokenizer,tower,[longest['text']]);torch.cuda.synchronize();seconds=time.perf_counter()-start
    if int(n[0])!=read(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json')['splits']['TRAIN']['max_tokens']:raise ValueError('longest tokenizer drift')
    del h;sample=next(batches('TRAIN','effects'))['views'];padded,po,pn=forward(tokenizer,tower,[v['input_text'] for v in sample]);controls=[]
    for j,v in enumerate(sample):
        single,so,sn=forward(tokenizer,tower,[v['input_text']]);a=padded[j,:int(pn[j])].float();b=single[0,:int(sn[0])].float()
        rms=float((a-b).square().mean().sqrt()/b.square().mean().sqrt().clamp_min(1e-9));cos=float(torch.nn.functional.cosine_similarity(a.flatten(),b.flatten(),dim=0))
        if rms>.05 or cos<.999:raise ValueError('padding parity failure')
        s=spans(v)
        for _,begin,end in s['world']:indices(po[j].tolist(),begin,end)
        for begin,end in s['candidate']:indices(po[j].tolist(),begin,end)
        indices(po[j].tolist(),*s['goal']);controls.append({'view':j,'relative_RMS':rms,'cosine':cos})
    receipt(OUT/'EXTRACTION-QUALIFICATION.json',{'status':'PASS','full_text':True,'no_truncation':True,'revision':REVISION,
        'weight_identity':identity,'attention':'SDPA','dtype':'BF16','longest_TRAIN_tokens':int(n[0]),'longest_forward_seconds':seconds,
        'padding_controls':controls,'peak_cuda_bytes':torch.cuda.max_memory_allocated(),'protected_evaluation_opened':False})
    print('EXTRACTION QUALIFIED',seconds,'seconds for longest TRAIN context',flush=True)
def pool(h,offsets,bounds):
    return torch.stack([h[indices(offsets,a,b)].float().mean(0).half().cpu() for a,b in bounds])
@torch.inference_mode()
def run():
    extraction_lock()
    if read(OUT/'EXTRACTION-QUALIFICATION.json')['status']!='PASS':raise ValueError('qualification absent')
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False;tokenizer,tower,identity=model();start=time.perf_counter();counts={}
    for split in ('TRAIN','DEV'):
        folder=CACHE/split;folder.mkdir(parents=True,exist_ok=True);chunk=[];first=0
        def consume(group,first):
            p=folder/f'{first:06d}.pt'
            if p.exists():
                old=load(p)
                if [x['root_id'] for x in old]!=[b['root_id'] for b in group]:raise ValueError('restart root prefix mismatch')
                return
            output=[]
            for b in group:
                rendered=[]
                for view in b['views']:
                    h,off,n=forward(tokenizer,tower,[view['input_text']]);s=spans(view);offsets=off[0].tolist();h=h[0,:int(n[0])]
                    rendered.append({'world':pool(h,offsets,[(a,z) for _,a,z in s['world']]),'world_types':[k for k,_,_ in s['world']],
                        'candidate':pool(h,offsets,s['candidate']),'goal':pool(h,offsets,[s['goal']])[0],
                        'entity':pool(h,offsets,s['bindings']),'global':h.float().mean(0).half().cpu(),
                        'tokens':int(n[0]),'text_sha256':hashlib.sha256(view['input_text'].encode()).hexdigest()})
                    del h
                output.append({'root_id':b['root_id'],'family_id':b['family_id'],'views':rendered,
                    'candidate_ids':[a['id'] for a in b['views'][0]['actions']]})
            save(p,output);print('CACHE',split,first,'elapsed',time.perf_counter()-start,flush=True)
        for b in batches(split):
            chunk.append(b)
            if len(chunk)==32:consume(chunk,first);first+=len(chunk);chunk=[]
        if chunk:consume(chunk,first);first+=len(chunk)
        counts[split]=first
    receipt(OUT/'extraction-complete.json',{'status':'PASS','roots':counts,'elapsed_seconds':time.perf_counter()-start,
        'cache_path':str(CACHE),'all_candidates_retained':True,'both_renderings':True,'no_targets_in_features':True,
        'frozen_Qwen_identity':identity,'protected_evaluation_opened':False})
if __name__=='__main__':qualify() if '--qualify' in sys.argv else run()
