from g7_metrics import *
import subprocess

def train(spec):
    torch.manual_seed(SEED);model=Grounder(len(spec['names']));opt=torch.optim.AdamW(model.parameters(),lr=.001,weight_decay=.0001)
    pi=torch.tensor(spec['class_prevalence_TRAIN'],dtype=torch.float32);_,_,off=e6.packed('TRAIN');start=time.perf_counter();curves=[]
    for epoch in range(20):
        order=np.arange((len(off)-1)//2);np.random.default_rng(SEED+epoch).shuffle(order);total=0;nb=0;model.train()
        for at in range(0,len(order),8):
            roots=order[at:at+8];rows=np.stack((2*roots,2*roots+1),-1).ravel();args=batch('TRAIN',rows)
            z=model(*args[:4]);l=factor_loss(z,args[4],pi)
            if not torch.isfinite(l):raise ValueError('Nonfinite grounding loss')
            opt.zero_grad(set_to_none=True);l.backward()
            if not all(torch.isfinite(p.grad).all() for p in model.parameters()):raise ValueError('Nonfinite grounding gradient')
            opt.step();total+=float(l.detach());nb+=1
        curves.append({'epoch':epoch+1,'balanced_clause_CE':total/nb})
        print('P6G_EPOCH',epoch+1,round(total/nb,5),round(time.perf_counter()-start,1),flush=True)
    artifact={'state':model.state_dict(),'curves':curves,'seconds':time.perf_counter()-start,'parameters':sum(p.numel() for p in model.parameters())}
    torch.save(artifact,OUT/'model.pt');return model,artifact

def main():
    torch.set_num_threads(4);spec=prepare()
    # Freeze and save references BEFORE new fitting, as requested.
    reference={s:baselines(s) for s in ['TRAIN','DEV']};write(OUT/'FROZEN-OBSERVABLE-BASELINES.json',reference)
    model,a=train(spec);measured={}
    for split in ('TRAIN','DEV'):
        z=infer(model,split);np.save(OUT/(split+'-logits.npy'),z);schema=arrays(split)[0];cl,p=predicted(z,schema);np.save(OUT/(split+'-status.npy'),p)
        measured[split]=record(split,p,cl)
    key='exact_same_type_observable_status_set';best=max(reference['DEV'],key=lambda n:reference['DEV'][n]['sets'][key]);b=reference['DEV'][best];m=measured['DEV']
    interval=bootstrap(m['_same_type_correct_rows'],b['_same_type_correct_rows']);survives=interval['gain']>=.10 and interval['bootstrap95'][0]>0
    disposition='OBSERVABLE_RELATIONAL_GROUNDING_SURVIVES' if survives else 'OBSERVABLE_RELATIONAL_GROUNDING_FAILURE'
    args=batch('DEV',np.arange(16))
    with torch.no_grad():
        for _ in range(3):model(*args[:4])
        start=time.perf_counter()
        for _ in range(10):model(*args[:4])
    import ctypes
    class Memory(ctypes.Structure):
        _fields_=[('cb',ctypes.c_ulong),('PageFaultCount',ctypes.c_ulong),*[(n,ctypes.c_size_t) for n in ['PeakWorkingSetSize','WorkingSetSize','QuotaPeakPagedPoolUsage','QuotaPagedPoolUsage','QuotaPeakNonPagedPoolUsage','QuotaNonPagedPoolUsage','PagefileUsage','PeakPagefileUsage']]]
    memory=Memory();memory.cb=ctypes.sizeof(memory);ctypes.windll.psapi.GetProcessMemoryInfo(ctypes.windll.kernel32.GetCurrentProcess(),ctypes.byref(memory),memory.cb)
    result={'measured':measured,'strongest_frozen_baseline':best,'primary_paired_comparison':interval,'survival_primary_pass':survives,
      'secondary_AT_macro_F1_gain_vs6F':m['AT_clauses']['macro_F1']-reference['DEV']['Phase6F']['AT_clauses']['macro_F1'],
      'secondary_false_certainty_not_increased':m['false_certainty_rate_on_true_unknown']<=b['false_certainty_rate_on_true_unknown'],
      'disposition':disposition,'training':{k:v for k,v in a.items() if k!='state'},
      'cost':{'CPU4_forward_16_renderer_rows_seconds':(time.perf_counter()-start)/10,'candidates_in_timed_batch':int(args[1].sum()),'peak_working_set_bytes':memory.PeakWorkingSetSize,'shared_host':True,'feature_preparation_excluded':True,'GPU_used':False},'protected_evaluation_opened':False,'production_promotion':False}
    write(OUT/'RESULT.json',result)
    lines=['# Phase 6G — observable relational grounding','',f'**Disposition: {disposition}.**','',
      '| DEV metric | Strongest frozen baseline | Phase6G |','|---|---:|---:|',
      f"| Same-type observable status exact | {b['sets'][key]:.2%} | {m['sets'][key]:.2%} |",
      f"| Full observable status exact | {b['sets']['exact_observable_status_vector']:.2%} | {m['sets']['exact_observable_status_vector']:.2%} |",
      f"| False certainty on true unresolved | {b['false_certainty_rate_on_true_unknown']:.2%} | {m['false_certainty_rate_on_true_unknown']:.2%} |",'',
      f"Primary paired-root gain {interval['gain']:.2%};95% interval {interval['bootstrap95']}. Strongest frozen comparator {best}. Survival requires +10points and positive lower bound; secondary AT recovery and false certainty separately reported.",'',
      'Public-text-only derivation: operational record grammar and explicit gate rules; direct confidence100 active tick0 assertions certify. Reports do not certify; absent facts remain UNKNOWN. Slot exclusivity follows BANK conflict algebra. No hidden facts, canonical fact IDs or closed-slot markers are inputs. NA is computed only from public action/gate schema. This is an explicitly conservative observation contract, not a claim to infer unobserved absence.','',
      'One128-wide,2-head cross-attention layer over frozen entity-local fact tokens, residual candidate path, small FFN, factor3-class outputs.20fixedepochs, TRAIN-only token normalization and class balance; no threshold tuning. Same exhaustive1,333TRAIN/333DEV root panel, paired renderings. Frozen binary baselines cannot emit unresolved and therefore have100% false certainty on that scope. Any improvement must be interpreted with that limitation.','',
      'The executable observable derivation is a perfect symbolic instrument baseline by construction; the neural block is not required to produce these labels. Gains over frozen binary models do not isolate architecture from the changed target contract. Selection removes only certain-illegal candidates and retains unresolved ones; exact logged selection remains distinct from clause reconstruction.','',
      f"Cost: {a['parameters']:,} parameters; {a['seconds']:.1f}s training CPU4. Runtime/memory, class support, AT/STATE clauses, per-clause exact applicable roots, observable scopes and all selection denominators in RESULT.json. Protected evaluation unopened; no backbone changes or production promotion."]
    (OUT/'REPORT.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')
    write(OUT/'MANIFEST.json',{'files':{str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*') if p.is_file() and p.name not in ['MANIFEST.json','REPLAY.json','FINAL-STATUS.json']}})
    subprocess.run([sys.executable,'-B',str(HERE/'replay_g7.py')],check=True)
    write(OUT/'FINAL-STATUS.json',{'status':'SEALED_AND_FRESH_PROCESS_REPLAYED','disposition':disposition,'manifest_sha256':sha(OUT/'MANIFEST.json'),'replay_sha256':sha(OUT/'REPLAY.json'),'protected_evaluation_opened':False})
    print('PHASE6G_SEALED',flush=True)
if __name__=='__main__':main()
