"""Capped CPU frozen-feature/head fit. No independent qualification claim."""
import os,time,argparse,traceback
from common import *

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    protocol=dict(arm='A1_FEASIBILITY_ONLY',device='cpu',seed=101,steps=100,
        examples=26,batch_size=1,max_tokens=192,optimizer='AdamW',lr=.003,
        weight_decay=.01,loss='sum of per-task mean cross-entropy; no action supervision',
        target_origin='FRIZZ_AUTHORED_HAND_ANCHORS_NOT_INDEPENDENTLY_ADJUDICATED',
        model_input='text and public registered entities only',GPU_lease_used=False,
        held_evaluation_contact=False,source_sha256={p.name:sha(p) for p in SOURCE.glob('*.py')})
    write(root/'PROSPECTIVE-PROTOCOL.json',protocol)
    os.environ['HF_HUB_OFFLINE']='1';os.environ['TRANSFORMERS_OFFLINE']='1';os.environ['TOKENIZERS_PARALLELISM']='false'
    start=time.perf_counter();receipt=dict(status='STARTED')
    try:
        import torch,transformers
        from transformers import AutoTokenizer,AutoModelForMaskedLM
        from structured import GraphHead,token_record,loss,decode,add_adapter
        from anchors import population
        from score import case,aggregate
        torch.set_num_threads(4);torch.manual_seed(protocol['seed'])
        rows,refs=population();assert len(rows)==protocol['examples']
        jsonl(root/'INPUTS.jsonl',rows);jsonl(root/'SEMANTIC-REFERENCES.jsonl',refs)
        tok=AutoTokenizer.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True)
        wrapper,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,
            trust_remote_code=True,attn_implementation='eager',dtype=torch.float32,output_loading_info=True)
        assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'],info
        backbone=wrapper.lfm2.eval().requires_grad_(False)
        records=[token_record(tok,r,g) for r,g in zip(rows,refs)]
        features=[];extraction=time.perf_counter()
        for record in records:
            tensors={k:torch.tensor([v]) for k,v in record['encoded'].items()}
            with torch.no_grad():features.append(backbone(**tensors,use_cache=False).last_hidden_state[0])
        receipt['extraction_seconds']=time.perf_counter()-extraction
        head=GraphHead();opt=torch.optim.AdamW(head.parameters(),lr=protocol['lr'],weight_decay=protocol['weight_decay'])
        journal=[];train=time.perf_counter();tokens=0
        for step in range(protocol['steps']):
            i=step%len(records);record=records[i];opt.zero_grad(set_to_none=True)
            output=head(features[i],record);total,parts=loss(output,record)
            assert torch.isfinite(total)
            total.backward();torch.nn.utils.clip_grad_norm_(head.parameters(),1.0);opt.step()
            tokens+=len(record['encoded']['input_ids'])
            journal.append(dict(step=step+1,input_id=rows[i]['id'],loss=float(total.detach()),tasks={k:float(v.detach()) for k,v in parts.items()}))
        jsonl(root/'FIT-JOURNAL.jsonl',journal)
        head.eval()
        with torch.no_grad():predictions=[decode(head,h,r) for h,r in zip(features,records)]
        jsonl(root/'PREDICTIONS.jsonl',predictions)
        metrics=aggregate(case(r,g,p) for r,g,p in zip(rows,refs,predictions))
        write(root/'TRAIN-FIT.json',metrics)
        torch.save(head.state_dict(),root/'HEAD.pt')
        # Validate adapter installation, zero-delta identity, gradients and frozen
        # base flags without training another architecture or changing the snapshot.
        base_inputs={k:torch.tensor([v]) for k,v in records[0]['encoded'].items()}
        names=add_adapter(backbone)
        with torch.no_grad():adapted=backbone(**base_inputs,use_cache=False).last_hidden_state[0]
        assert torch.equal(adapted,features[0]),'ZERO_ADAPTER_NOT_IDENTITY'
        trainable=[(n,p) for n,p in backbone.named_parameters() if p.requires_grad]
        assert len(trainable)==8 and all('.down.' in n or '.up.' in n for n,p in trainable)
        backbone(**base_inputs,use_cache=False).last_hidden_state.square().mean().backward()
        assert all(p.grad is not None and torch.isfinite(p.grad).all() for n,p in trainable)
        receipt.update(status='PASS',head_parameters=sum(p.numel() for p in head.parameters()),
            training_seconds=time.perf_counter()-train,steps=100,exposures=100,tokens=tokens,
            training_fit=metrics,adapter_modules=names,adapter_parameters=sum(p.numel() for n,p in trainable),
            zero_adapter_identity=True,adapter_gradients_finite=True,
            runtime=dict(torch=torch.__version__,transformers=transformers.__version__),
            head_sha256=sha(root/'HEAD.pt'),independent_accuracy_measured=False,
            full_matched_comparison_started=False)
    except Exception as e:receipt.update(status='FAIL',error=repr(e),traceback=traceback.format_exc())
    receipt['seconds']=time.perf_counter()-start;write(root/'RECEIPT.json',receipt)
    print(receipt['status'],flush=True)
    if receipt['status']!='PASS':raise RuntimeError(receipt['error'])

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
