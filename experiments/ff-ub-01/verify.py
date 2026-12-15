import numpy as np
import torch
from torch import nn
from common import *
from fit import Head,summarize
from extract import load_model,encode

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    f=np.load(OUT/'features.npy');s=np.load(OUT/'TRAIN-SCALER.npz');lex=np.load(OUT/'lexical-features.npy')
    result=read(OUT/'RESULT.json');receipt={}
    for name,model,x,file,key in [('tiny-head',Head(),(f-s['mean'])/s['std'],'neural-probabilities.npy','neural'),
                                ('lexical',nn.Linear(8192,3),lex,'lexical-probabilities.npy','lexical')]:
        model.load_state_dict(torch.load(OUT/(name+'.pt'),map_location='cpu',weights_only=True)['state'])
        model.to('cuda').eval();prob=[]
        with torch.inference_mode():
            for i in range(0,len(x),256):prob.append(model(torch.as_tensor(x[i:i+256],device='cuda')).softmax(-1).cpu().numpy())
        p=np.concatenate(prob);saved=np.load(OUT/file)
        assert np.array_equal(p.argmax(1),saved.argmax(1))
        assert summarize(examples,p)==result[key]
        receipt[name]={'predictions_equal':True,'all_metrics_equal':True,
                       'max_probability_difference':float(np.max(np.abs(p-saved))),'checkpoint_sha256':sha(OUT/(name+'.pt'))}
    tok,model,info=load_model();parity=[]
    # Validate actual loaded weights against original safetensors, not just config names.
    from safetensors import safe_open
    samples=['embed_tokens.weight','layers.0.self_attn.q_proj.weight','norm.weight']
    with safe_open(MODEL/'model.safetensors',framework='pt',device='cpu') as tensors:
        state=model.state_dict()
        for name in samples:assert torch.equal(state[name].cpu(),tensors.get_tensor('ultrabert.'+name))
    for i in range(0,len(examples),max(1,len(examples)//18)):
        v,_=encode(tok,model,[examples[i]['text']]);difference=float(np.max(np.abs(v[0]-f[i])))
        assert np.allclose(v[0],f[i],atol=1e-4,rtol=1e-4)
        parity.append({'case_id':examples[i]['case_id'],'max_abs_feature_difference':difference})
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'readouts':receipt,
         'fresh_feature_checks':parity,'loaded_weight_samples_equal_original_safetensors':samples,
         'protected_evaluation_opened':False})
    print('FRESH_REPLAY_PASS',flush=True)

if __name__=='__main__':main()
