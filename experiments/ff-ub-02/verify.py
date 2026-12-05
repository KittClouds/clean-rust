import numpy as np
import torch
from common import *
from pooling import encode,character_span,span_mask

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False
    for name,h in read(BASE/'RUN-MANIFEST.json')['files'].items():assert sha(BASE/name)==h,name
    for name in ['TRAIN.jsonl','DEV.jsonl']:assert sha(OUT/name)==sha(BASE/name)
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    shared=inherited('fit');model=shared.Head().to('cuda')
    model.load_state_dict(torch.load(OUT/'tiny-head.pt',map_location='cuda',weights_only=True)['state']);model.eval()
    f=np.load(OUT/'features.npy');s=np.load(OUT/'TRAIN-SCALER.npz');x=(f-s['mean'])/s['std']
    prob=[]
    with torch.inference_mode():
        for i in range(0,len(x),256):prob.append(model(torch.as_tensor(x[i:i+256],device='cuda')).softmax(-1).cpu().numpy())
    p=np.concatenate(prob);saved=np.load(OUT/'neural-probabilities.npy')
    assert np.array_equal(p.argmax(1),saved.argmax(1))
    assert shared.summarize(examples,p)==read(OUT/'RESULT.json')['neural']
    tok,encoder,info=inherited('extract').load_model();parity=[];span_examples=[]
    for i in range(0,len(examples),max(1,len(examples)//18)):
        q,_,_,_=encode(tok,encoder,[examples[i]]);difference=float(np.max(np.abs(q[0]-f[i])))
        assert np.allclose(q[0],f[i],atol=1e-4,rtol=1e-4)
        parity.append({'case_id':examples[i]['case_id'],'max_abs_feature_difference':difference})
    for view in VIEWS:
        e=next(e for e in examples if e['split']=='DEV' and e['variant']==view)
        inputs=tok(e['text'],return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        mask=span_mask(inputs['offset_mapping'],inputs['special_tokens_mask'],inputs['attention_mask'],[character_span(e)])
        ids=inputs['input_ids'][0][mask[0]];decoded=tok.decode(ids.tolist()).strip()
        assert decoded==e['question'].strip(),(decoded,e['question'])
        span_examples.append({'case_id':e['case_id'],'question':e['question'],'pooled_tokens_decoded':decoded,'token_ids':ids.tolist()})
    write(OUT/'SPAN-AUDIT.json',span_examples)
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'all_predictions_equal':True,
        'all_metrics_equal':True,'max_probability_difference':float(np.abs(p-saved).max()),
        'fresh_feature_checks':parity,'parent_files_unchanged':True,'inputs_byte_identical':True,
        'question_spans_decode_exactly':True,'protected_evaluation_opened':False})
    print('FRESH_REPLAY_PASS',flush=True)

if __name__=='__main__':main()
