"""Runnable input-only semantic graph proposal interface, isolated CPU process."""
import argparse,os,time
from common import *
from semantic import validate_input

def infer(inputs,checkpoint,arm,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);start=time.perf_counter()
    os.environ['HF_HUB_OFFLINE']='1';os.environ['TRANSFORMERS_OFFLINE']='1';os.environ['TOKENIZERS_PARALLELISM']='false'
    import torch,transformers
    from transformers import AutoModelForMaskedLM,AutoTokenizer
    from structured import GraphHead,token_record,decode,add_adapter
    from matched import lexical_features
    checkpoint=Path(checkpoint)
    rows=list(lines(inputs));assert len({r['id'] for r in rows})==len(rows)
    for row in rows:validate_input(row)
    torch.set_num_threads(4)
    tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True)
    head=GraphHead();head.load_state_dict(torch.load(checkpoint/'HEAD.pt',map_location='cpu',weights_only=True));head.eval()
    backbone=None
    if arm!='LEXICAL':
        wrapper,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True,
            attn_implementation='eager',dtype=torch.float32,output_loading_info=True)
        assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'],info
        backbone=wrapper.lfm2.eval().requires_grad_(False)
        if arm=='A2':
            add_adapter(backbone)
            weights=torch.load(checkpoint/'ADAPTER.pt',map_location='cpu',weights_only=True)
            expected={n for n,p in backbone.named_parameters() if p.requires_grad}
            assert set(weights)==expected,'ADAPTER_PARAMETER_CONTRACT'
            for n,p in backbone.named_parameters():
                if n in weights:p.data.copy_(weights[n])
    outputs=[];tokens=0
    for row in rows:
        record=token_record(tokenizer,row);tokens+=len(record['encoded']['input_ids'])
        with torch.no_grad():
            hidden=lexical_features(record) if arm=='LEXICAL' else backbone(**{k:torch.tensor([v]) for k,v in record['encoded'].items()},use_cache=False).last_hidden_state[0]
            outputs.append(decode(head,hidden,record))
    jsonl(root/'PREDICTIONS.jsonl',outputs)
    write(root/'PREDICTION-COMMIT.json',dict(arm=arm,ordered_ids=[r['id'] for r in rows],
        input_path=str(inputs),input_sha256=sha(inputs),output_sha256=sha(root/'PREDICTIONS.jsonl'),
        head_sha256=sha(checkpoint/'HEAD.pt'),adapter_sha256=sha(checkpoint/'ADAPTER.pt') if arm=='A2' else None,
        rows=len(rows),tokens=tokens,seconds=time.perf_counter()-start,device='cpu',
        references_loaded=False,operational_context_not_encoded=True,execution_authorized=False,
        source_sha256={p.name:sha(p) for p in SOURCE.glob('*.py')},
        runtime=dict(torch=torch.__version__,transformers=transformers.__version__)))
    print('INPUT_ONLY_COMMITTED',arm,len(rows),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('inputs');p.add_argument('checkpoint');p.add_argument('arm',choices=['A1','A2','LEXICAL']);p.add_argument('destination')
    a=p.parse_args();infer(Path(a.inputs),a.checkpoint,a.arm,a.destination)
