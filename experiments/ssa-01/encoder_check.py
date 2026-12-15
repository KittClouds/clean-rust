"""Isolated, local-only encoder load contract and CPU repeatability preflight."""
import argparse,os,time,traceback
from common import PACKAGE,MODEL,sha,read,write,SOURCE

def check(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    os.environ['HF_HUB_OFFLINE']='1';os.environ['TRANSFORMERS_OFFLINE']='1'
    os.environ['TOKENIZERS_PARALLELISM']='false'
    clearance=read('C:/phoenix-data/handoffs/ssa-01-chief-20261011-v01/abi-review-v01/SUBSTRATE-REUSE.json')
    receipt=dict(status='STARTED',device='cpu',GPU_lease_used=False,
        model_path=str(MODEL),revision=clearance['local_snapshot_revision'],
        source_sha256=sha(SOURCE/'encoder_check.py'),snapshot={},held_evaluation_contact=False)
    start=time.perf_counter()
    try:
        for f in clearance['byte_inventory']:
            p=MODEL/f['name'];assert p.stat().st_size==f['bytes'] and sha(p)==f['sha256'],p
            receipt['snapshot'][f['name']]=f['sha256']
        print('SNAPSHOT_VERIFIED_LOADING_CPU',flush=True)
        import torch,transformers,sys,hashlib
        from transformers import AutoModelForMaskedLM,AutoTokenizer
        torch.set_num_threads(4);torch.manual_seed(101)
        tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True)
        wrapper,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,
            trust_remote_code=True,attn_implementation='eager',dtype=torch.float32,output_loading_info=True)
        receipt['loading_info']={k:sorted(v) if isinstance(v,set) else v for k,v in info.items()}
        assert not info.get('missing_keys') and not info.get('unexpected_keys') and not info.get('mismatched_keys'),info
        backbone=wrapper.lfm2.eval();backbone.requires_grad_(False)
        text='Nia granted consent. Devon owns the key, but Nia holds it.'
        encoded=tokenizer(text,return_tensors='pt',return_offsets_mapping=True)
        offsets=encoded.pop('offset_mapping').tolist()[0]
        assert encoded['input_ids'].shape[1]<=192
        with torch.inference_mode():
            h=backbone(**encoded,use_cache=False).last_hidden_state
            repeat=backbone(**encoded,use_cache=False).last_hidden_state
        assert torch.equal(h,repeat),'CPU_REPEAT_MISMATCH'
        assert h.shape[-1]==1024 and torch.isfinite(h).all()
        modules=[dict(name=n,in_features=m.in_features,out_features=m.out_features)
                 for n,m in backbone.named_modules() if isinstance(m,torch.nn.Linear) and n.endswith(('q_proj','v_proj'))]
        assert len(modules)>=4,modules
        # Compare a context intervention: this checks the representation path,
        # not semantic discrimination or any acquisition accuracy.
        second=tokenizer(text.replace('owns','holds'),return_tensors='pt')
        with torch.inference_mode():other=backbone(**second,use_cache=False).last_hidden_state
        receipt.update(status='PASS',runtime=dict(python=sys.version,torch=torch.__version__,
            transformers=transformers.__version__,cuda_build=torch.version.cuda),
            parameters=sum(p.numel() for p in backbone.parameters()),shape=list(h.shape),
            token_offsets=offsets,repeat_byte_exact=True,adapter_candidate_modules=modules,
            output_sha256=hashlib.sha256(h.numpy().tobytes()).hexdigest(),
            intervention_shape=list(other.shape),semantic_accuracy_measured=False)
    except Exception as e:
        receipt.update(status='FAIL',error=repr(e),traceback=traceback.format_exc())
    receipt['seconds']=time.perf_counter()-start
    write(root/'RECEIPT.json',receipt);print(receipt['status'],flush=True)
    if receipt['status']!='PASS':raise RuntimeError(receipt['error'])

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');check(p.parse_args().destination)
