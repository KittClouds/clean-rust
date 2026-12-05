"""Fixed-dose CPU A1/A2/lexical comparison on versioned development only."""
import os,time,argparse,random,traceback,hashlib
from common import *

def lexical_features(record,width=1024):
    import torch
    ids=record['encoded']['input_ids'];out=torch.zeros(len(ids),width)
    for i in range(len(ids)):
        for delta in range(-2,3):
            j=i+delta
            if 0<=j<len(ids):out[i,(ids[j]*2654435761+(delta+2)*97531)%width]+=1/5
    return out

def run(corpus,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    corpus=PACKAGE/corpus
    protocol=dict(device='cpu',GPU_lease_used=False,arms=['A1','A2','LEXICAL'],seeds=[101,211],
        epochs=16,batch_size=1,max_tokens=192,head_lr=.001,adapter_lr=.0001,
        optimizer='AdamW',weight_decay=.01,gradient_clip=1.,
        loss='sum of individually mean-reduced semantic-task CE, no action supervision',
        selection='fixed epoch 16; compare seed means on family-disjoint TRAIN-val; no dose search',
        adapter='rank8 zero-delta q/v in last two attention blocks only',
        tokens_and_exposures_matched=True,model_input='text and public registry only',
        corpus_manifest_sha256=sha(corpus/'MANIFEST.json'),
        source_sha256={p.name:sha(p) for p in SOURCE.glob('*.py')},
        held_evaluation_contact=False,development_targets_not_independently_SSA_adjudicated=True)
    write(root/'PROSPECTIVE-PROTOCOL.json',protocol)
    os.environ['HF_HUB_OFFLINE']='1';os.environ['TRANSFORMERS_OFFLINE']='1';os.environ['TOKENIZERS_PARALLELISM']='false'
    start=time.perf_counter();receipt=dict(status='STARTED',arms=[])
    try:
        import torch,transformers
        from transformers import AutoTokenizer,AutoModelForMaskedLM
        from structured import GraphHead,token_record,loss,decode,add_adapter
        from score import case,aggregate
        torch.set_num_threads(4)
        rows=list(lines(corpus/'INPUTS.jsonl'));refs=list(lines(corpus/'REFERENCES.jsonl'));split=read(corpus/'SPLIT.json')
        tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True)
        records=[token_record(tokenizer,r,g) for r,g in zip(rows,refs)]
        fit=[i for i,r in enumerate(rows) if split[r['id']]=='TRAIN_FIT'];val=[i for i,r in enumerate(rows) if split[r['id']]=='TRAIN_VAL']
        assert {rows[i]['family'] for i in fit}.isdisjoint({rows[i]['family'] for i in val})
        def load():
            model,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True,
                attn_implementation='eager',dtype=torch.float32,output_loading_info=True)
            assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'],info
            return model.lfm2.eval().requires_grad_(False)
        tensors=[{k:torch.tensor([v]) for k,v in r['encoded'].items()} for r in records]
        backbone=load();features=[]
        with torch.no_grad():
            for t in tensors:features.append(backbone(**t,use_cache=False).last_hidden_state[0])
        del backbone
        lexical=[lexical_features(r) for r in records]
        write(root/'INPUT-CONTRACT.json',dict(fit=len(fit),validation=len(val),family_disjoint=True,
            maximum_tokens=max(len(r['encoded']['input_ids']) for r in records),
            registry_order_randomized=True,referent_ids_and_names_randomized=True,action_inputs_excluded=True))
        for seed in protocol['seeds']:
            for arm in protocol['arms']:
                d=root/f'{arm}-seed-{seed}';d.mkdir()
                torch.manual_seed(seed);head=GraphHead()
                initial=hashlib.sha256(b''.join(p.detach().numpy().tobytes() for p in head.parameters())).hexdigest()
                backbone=load() if arm=='A2' else None
                modules=add_adapter(backbone) if backbone is not None else []
                groups=[dict(params=list(head.parameters()),lr=protocol['head_lr'])]
                adapter_params=[p for p in backbone.parameters() if p.requires_grad] if backbone is not None else []
                if adapter_params:groups.append(dict(params=adapter_params,lr=protocol['adapter_lr']))
                opt=torch.optim.AdamW(groups,weight_decay=protocol['weight_decay']);journal=[];tokens=0;steps=0;begin=time.perf_counter()
                def hidden(i,grad=False):
                    if arm=='LEXICAL':return lexical[i]
                    if arm=='A1':return features[i]
                    if grad:return backbone(**tensors[i],use_cache=False).last_hidden_state[0]
                    with torch.no_grad():return backbone(**tensors[i],use_cache=False).last_hidden_state[0]
                for epoch in range(1,17):
                    order=list(fit);random.Random(seed*100+epoch).shuffle(order);head.train();epoch_loss=0.
                    for i in order:
                        opt.zero_grad(set_to_none=True);output=head(hidden(i,True),records[i]);total,_=loss(output,records[i])
                        assert torch.isfinite(total),(arm,seed,epoch,i)
                        total.backward();torch.nn.utils.clip_grad_norm_([*head.parameters(),*adapter_params],protocol['gradient_clip']);opt.step()
                        epoch_loss+=float(total.detach());tokens+=len(records[i]['encoded']['input_ids']);steps+=1
                    check=dict(epoch=epoch,steps=steps,tokens=tokens,mean_fit_loss=epoch_loss/len(fit))
                    if epoch%4==0:
                        head.eval()
                        with torch.no_grad():preds={i:decode(head,hidden(i),records[i]) for i in range(len(rows))}
                        check['fit']=aggregate(case(rows[i],refs[i],preds[i]) for i in fit)
                        check['validation']=aggregate(case(rows[i],refs[i],preds[i]) for i in val)
                        print(arm,seed,epoch,'VAL',check['validation']['joint']['correct'],'/',check['validation']['joint']['expected'],flush=True)
                    journal.append(check)
                jsonl(d/'JOURNAL.jsonl',journal);jsonl(d/'PREDICTIONS.jsonl',(preds[i] for i in range(len(rows))))
                torch.save(head.state_dict(),d/'HEAD.pt')
                if adapter_params:
                    torch.save({n:p.detach() for n,p in backbone.named_parameters() if p.requires_grad},d/'ADAPTER.pt')
                cost=dict(arm=arm,seed=seed,steps=steps,tokens=tokens,seconds=time.perf_counter()-begin,
                    head_initial_sha256=initial,head_parameters=sum(p.numel() for p in head.parameters()),
                    adapter_parameters=sum(p.numel() for p in adapter_params),adapter_modules=modules,
                    final_fit=journal[-1]['fit'],final_validation=journal[-1]['validation'],
                    head_sha256=sha(d/'HEAD.pt'),semantic_only=True,GPU_used=False)
                write(d/'RECEIPT.json',cost);receipt['arms'].append(cost)
                del backbone,head,opt
        for seed in protocol['seeds']:
            rs=[r for r in receipt['arms'] if r['seed']==seed]
            assert len({r['head_initial_sha256'] for r in rs})==1
            assert len({(r['steps'],r['tokens']) for r in rs})==1
        receipt.update(status='PASS',runtime=dict(torch=torch.__version__,transformers=transformers.__version__),
            equalized_initialization_steps_tokens=True,held_evaluation_contact=False,execution_authorized=False)
    except Exception as e:receipt.update(status='FAIL',error=repr(e),traceback=traceback.format_exc())
    receipt['seconds']=time.perf_counter()-start;write(root/'RECEIPT.json',receipt);print(receipt['status'],flush=True)
    if receipt['status']!='PASS':raise RuntimeError(receipt['error'])

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('corpus');p.add_argument('destination');a=p.parse_args();run(a.corpus,a.destination)
