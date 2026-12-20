import numpy as np
import torch
from common import *
from pooling import encode,role_spans
from head import Head

def main():
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    torch.backends.cudnn.allow_tf32=False;verify_parent(BASE);verify_parent(PARENT)
    for name in ['TRAIN.jsonl','DEV.jsonl']:assert sha(OUT/name)==sha(PARENT/name)
    examples=list(rows(OUT/'TRAIN.jsonl'))+list(rows(OUT/'DEV.jsonl'))
    model=Head().to('cuda');model.load_state_dict(torch.load(OUT/'tiny-head.pt',map_location='cuda',weights_only=True)['state']);model.eval()
    f=np.load(OUT/'features.npy');s=np.load(OUT/'TRAIN-SCALER.npz');x=(f-s['mean'])/s['std'];p=[]
    with torch.inference_mode():
        for i in range(0,len(x),256):p.append(model(torch.as_tensor(x[i:i+256],device='cuda')).softmax(-1).cpu().numpy())
    p=np.concatenate(p);saved=np.load(OUT/'neural-probabilities.npy')
    assert np.array_equal(p.argmax(1),saved.argmax(1))
    assert frozen('fit').summarize(examples,p)==read(OUT/'RESULT.json')['neural']
    tok,encoder,_=frozen('extract').load_model();parity=[];audits=[]
    for i in range(0,len(examples),max(1,len(examples)//18)):
        v,_,_,_=encode(tok,encoder,[examples[i]]);d=float(np.abs(v[0]-f[i]).max())
        assert np.allclose(v[0],f[i],atol=1e-4,rtol=1e-4)
        parity.append({'case_id':examples[i]['case_id'],'max_abs':d})
    pooling=frozen('pooling',PARENT)
    # Decode every pooled role span, rather than checking only named examples.
    for e in examples:
        inputs=tok(e['text'],return_offsets_mapping=True,return_special_tokens_mask=True,return_tensors='pt')
        start,_=pooling.character_span(e);spans=role_spans(e['question']);decoded={}
        for role in ['subject','question','object']:
            a,b=spans[role]
            mask=pooling.span_mask(inputs['offset_mapping'],inputs['special_tokens_mask'],inputs['attention_mask'],[(start+a,start+b)])
            text=tok.decode(inputs['input_ids'][0][mask[0]].tolist()).strip()
            assert text==e['question'][a:b],(e['case_id'],role,text,e['question'][a:b])
            decoded[role]=text
        audits.append({'case_id':e['case_id'],'decoded':decoded,'third_slot_kind':spans['object_kind']})
    jsonl(OUT/'SPAN-AUDIT.jsonl',audits)
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'all_predictions_and_metrics_equal':True,
        'fresh_feature_checks':parity,'all_role_spans_decode_exactly':len(audits),
        'parents_unchanged':True,'dataset_bytes_identical':True,'protected_evaluation_opened':False})
    print('FRESH_REPLAY_PASS',flush=True)

if __name__=='__main__':main()
