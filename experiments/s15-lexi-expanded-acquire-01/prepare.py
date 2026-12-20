from core import *
from teacher import observable_clause

def extract_symbols():
 from transformers import AutoTokenizer,AutoModel
 tok=AutoTokenizer.from_pretrained(MODEL,local_files_only=True)
 m=AutoModel.from_pretrained(MODEL,local_files_only=True,dtype=torch.float32).eval().to(DEVICE)
 for p in m.parameters():p.requires_grad_(False)
 texts=['entity identity '+s if s.startswith('e') and s[1:].isdigit() else 'state symbol '+s for s in SYMBOL]
 vectors=[]
 with torch.inference_mode():
  for i in range(0,len(texts),32):
   inputs=tok(texts[i:i+32],return_tensors='pt',padding=True).to(DEVICE);out=m(**inputs).last_hidden_state
   mask=inputs['attention_mask'];last=mask.sum(1)-1
   vectors.append(torch.cat((out[torch.arange(len(last),device=DEVICE),last],(out*mask[:,:,None]).sum(1)/mask.sum(1)[:,None]),1).cpu())
 v=torch.cat(vectors).numpy();v=(v-v.mean(0))/np.maximum(v.std(0),1e-5);v[0]=0
 np.save(OUT/'lfm-symbols.npy',v);del m
 if DEVICE=='cuda':torch.cuda.empty_cache()

def main():
 OUT.mkdir(parents=True,exist_ok=True);seal=read(BANK/'RELEASE-SEAL-v03.json')
 assert read(BANK/'SEAL-REPLAY-v03.json')['status']=='PASS'
 assert all(sha(BANK/p)==h for p,h in seal['files'].items())
 receipts={};class_counts=np.zeros((len(PRED)*2,3),np.int64)
 for split in ('TRAIN','DEV'):
  facts=[];qs=[];ys=[];cs=[];fo=[0];qo=[0];meta=[]
  man=read(BANK/f'{split}-MANIFEST.json')
  for relative,h in sorted(man['bindings']['targets'].items()):
   for r in rows(BANK/relative):
    o=r['observation'];t=r['teacher'];q,c,factors=queries(o);f=memory(o)
    labels=[]
    for item in t['candidates']:labels += [STATUS.index(p['observable_status']) for p in item['clauses']]
    labels += [STATUS.index(v['status']) for v in t['fact_query_targets']]
    assert len(q)==len(labels)
    for query,label in zip(q,labels):
     key=(PRED[query[0]],*[SYMBOL[x] for x in query[1:4] if x]);expected=observable_clause(key,bool(query[4]),o)
     assert STATUS[label]==expected,'Public-only target replay failure'
     if split=='TRAIN':class_counts[query[0]*2+query[4],label]+=1
    facts.extend(f);qs.extend(q);ys.extend(labels);cs.extend(c);fo.append(len(facts));qo.append(len(qs))
    meta.append({'root_id':r['root_id'],'family_id':r['family_id'],'stage':r['stage'],'sibling':r['sibling'],'index':r['index'],
      'types':[a['action_type'] for a in t['candidates']],'ids':[a['candidate_id'] for a in t['candidates']],
      'true_status':[a['observable_legality'] for a in t['candidates']],
      'authority':[a['observable_authority'] for a in t['candidates']],
      'permissions':[a['observable_permission'] for a in t['candidates']],
      'goal_progress':[a['canonical'].get('goal_progressing') if a['canonical_training_available']['legal'] else None for a in t['candidates']],
      'competent':[a['canonical']['decision_competent'] if a['canonical_training_available']['legal'] else None for a in t['candidates']]})
  folder=OUT/'data'/split;folder.mkdir(parents=True)
  for name,a in [('facts',np.asarray(facts,np.int16)),('queries',np.asarray(qs,np.int16)),('labels',np.asarray(ys,np.int8)),('candidate',np.asarray(cs,np.int16)),('fact_offsets',np.asarray(fo,np.int64)),('query_offsets',np.asarray(qo,np.int64))]:np.save(folder/(name+'.npy'),a)
  with (folder/'meta.jsonl').open('x') as f:
   for m in meta:f.write(json.dumps(m)+'\n')
  receipts[split]={'roots':len(meta),'queries':len(qs),'facts':len(facts),'candidates':sum(len(m['ids']) for m in meta),'paired_renderings':2*len(meta)}
  print(split,receipts[split],flush=True)
 weights=np.zeros_like(class_counts,dtype=np.float32)
 for i,c in enumerate(class_counts):
  present=c>0
  if present.any():weights[i,present]=c.sum()/present.sum()/c[present]
 np.save(OUT/'class_weights.npy',weights)
 abi={'bank_release_identity':seal['release_identity'],'bank_seal_sha256':sha(BANK/'RELEASE-SEAL-v03.json'),'roots':receipts,
  'model_inputs':['positive active observed relation tuples','public complete slots','public action/gate-derived clause queries','public entity identity/role symbols','negative-clause flag'],
  'excluded':['canonical_pass','canonical state','optimal labels','cost/distances','goal_progress/competence targets','teacher answers','family/stage/identity metadata from feature tensors'],
  'applicability':'Only actual public-schema clauses emitted; WAIT empty conjunction; no truth-derived applicability mask',
  'renderer':'Typed-channel invariance by construction: each paired schema renderer maps to identical structured tensors; not evidence of text-only parsing robustness',
  'counterfactual':'Both siblings grouped by family across splits, hidden twins identical tensors/observable targets',
  'substrate':{n:sha(MODEL/n) for n in ('config.json','tokenizer.json','model.safetensors')},
  'surface':'Frozen LFM final+mean encodings of declared identity/value symbols; no whole-world hidden-state extraction, no backbone training. Explicit orthogonal identity coordinates retain relational binding.',
  'scope':'Structured acquisition interface; not a continuation of old raw-local P6 probes and not a backbone-capacity comparison',
  'authority':'Legality/permission/abstention evaluated; goal relevance/competence not trained in this grounding-only phase, WAIT legal cannot claim competent',
  'TRAIN_factor_class_counts':class_counts.tolist(),'weights':'TRAIN-only per predicate/sign class balance; root-normalized average source losses'}
 write(OUT/'ABI.json',abi);extract_symbols();print('ABI_AND_SYMBOL_CACHE_READY',flush=True)

if __name__=='__main__':main()
