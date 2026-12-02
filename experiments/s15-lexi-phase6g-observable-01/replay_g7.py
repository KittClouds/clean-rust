from g7_metrics import *

def main():
    torch.set_num_threads(4);spec=read(OUT/'SPEC.json');result=read(OUT/'RESULT.json');checks={}
    for n,h in read(OUT/'MANIFEST.json')['files'].items():
        if sha(OUT/n)!=h:raise ValueError('Sealed artifact changed '+n)
    for n,h in spec['sources'].items():
        if sha(HERE/n)!=h:raise ValueError('Source changed '+n)
    for mapping in [spec['parents'],spec['pinned_observation_sources']]:
        for n,h in mapping.items():
            if sha(n)!=h:raise ValueError('Parent source changed')
    a=torch.load(OUT/'model.pt',weights_only=True,map_location='cpu');model=Grounder(len(spec['names']));model.load_state_dict(a['state'])
    Act=sys.modules['bank2.sim'].Act
    for split in ['TRAIN','DEV']:
        z=infer(model,split);old=np.load(OUT/(split+'-logits.npy'));difference=float(np.max(np.abs(z-old)))
        if difference!=0:raise ValueError('Inference replay mismatch')
        y,statuses,tokens,toff=arrays(split);d,ps=public_material(split);_,_,off=e6.packed(split)
        for i,p in enumerate(ps):
            parsed=parse(p);rows=clause_rows(p,parsed,Act);expected=np.full((len(rows),len(spec['names'])),NA,np.int8)
            for j,row in enumerate(rows):
                for n,v in row.items():expected[j,spec['names'].index(n)]=v
            if not np.array_equal(expected,y[off[i]:off[i+1]]):raise ValueError('Public-only target replay')
            if not np.array_equal(token_features(d,i,p,parsed),tokens[toff[i]:toff[i+1]]):raise ValueError('Public-only token replay')
        cl,pred=predicted(z,y);replayed=record(split,pred,cl)
        temp=OUT/(split+'-temporary-replay.json');write(temp,replayed)
        if read(temp)!=result['measured'][split]:raise ValueError('All metric replay')
        temp.unlink()
        if not np.array_equal(compose(y),statuses):raise ValueError('Status composition replay')
        checks[split]={'public_derivation_replayed':True,'public_fact_tokens_replayed':True,'all_metrics_replayed':True,'logit_difference':difference,'rows':len(ps),'roots':len(ps)//2}
    write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'checks':checks,'protected_evaluation_opened':False})
    print('PUBLIC_TARGET_TOKEN_INFERENCE_METRIC_REPLAY_PASS',flush=True)
if __name__=='__main__':main()
