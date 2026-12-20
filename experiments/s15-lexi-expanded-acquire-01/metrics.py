from core import *
from collections import Counter,defaultdict

def classification(y,p):
 cm=np.zeros((3,3),np.int64);np.add.at(cm,(y,p),1);support=cm.sum(1);rec=np.divide(cm.diagonal(),support,out=np.zeros(3),where=support>0)
 prec=np.divide(cm.diagonal(),cm.sum(0),out=np.zeros(3),where=cm.sum(0)>0);f1=np.divide(2*prec*rec,prec+rec,out=np.zeros(3),where=(prec+rec)>0)
 return {'accuracy':float(np.trace(cm)/cm.sum()) if cm.sum() else None,'balanced_accuracy':float(rec[support>0].mean()) if (support>0).any() else None,
  'macro_F1_present_classes':float(f1[support>0].mean()) if (support>0).any() else None,'precision':prec.tolist(),'recall':rec.tolist(),'F1':f1.tolist(),'support':support.tolist(),'confusion':cm.tolist()}
def compose(y):return 'CERTAIN_ILLEGAL' if 1 in y else 'UNRESOLVED' if 2 in y else 'CERTAIN_LEGAL'
def evaluate(d,pred):
 y=np.asarray(d['labels']);q=np.asarray(d['queries']);cand=np.asarray(d['candidate']);meta=d['meta'];qo=d['query_offsets']
 result={'all_queries':classification(y,pred),'fact_grounding':classification(y[cand<0],pred[cand<0]),'primitive_clauses':classification(y[cand>=0],pred[cand>=0]),'factors':{}}
 for pi,pr in enumerate(PRED):
  for neg in (0,1):
   m=(q[:,0]==pi)&(q[:,4]==neg)&(cand>=0)
   if m.any():result['factors'][pr+(':negative' if neg else ':positive')]=classification(y[m],pred[m])
 counts=Counter();by_stage=defaultdict(Counter);roots=[];candidate_y=[];candidate_p=[];families=defaultdict(list)
 statusnames=['CERTAIN_LEGAL','CERTAIN_ILLEGAL','UNRESOLVED'];authority_correct=total_authority=0;wait_progress=Counter()
 for i,m in enumerate(meta):
  a,b=qo[i:i+2];c=cand[a:b];py=pred[a:b];yt=y[a:b];ps=[]
  local=Counter();clauseexact=[]
  for j,ty in enumerate(m['types']):
   mask=c==j;ps.append(compose(py[mask]));exact=bool(np.array_equal(py[mask],yt[mask]));clauseexact.append(exact)
   local['exact_candidate_clause_vectors']+=exact;local['candidates']+=1
   truth=m['true_status'][j];candidate_y.append(statusnames.index(truth));candidate_p.append(statusnames.index(ps[-1]))
   local['false_certainty']+=truth=='UNRESOLVED' and ps[-1]!='UNRESOLVED';local['true_unresolved']+=truth=='UNRESOLVED'
   local['false_abstention']+=truth!='UNRESOLVED' and ps[-1]=='UNRESOLVED';local['true_resolved']+=truth!='UNRESOLVED'
   authority='ABSTAIN_UNRESOLVED' if ps[-1]=='UNRESOLVED' else 'REFUSE' if ps[-1]=='CERTAIN_ILLEGAL' or not m['permissions'][j] else 'LEGAL_ONLY_NOT_DECISION_AUTHORITY'
   authority_correct+=authority==m['authority'][j];total_authority+=1
   if ty=='WAIT' and m['competent'][j] is not None:
    wait_progress['legal_WAIT']+=1;wait_progress['decision_competent_WAIT']+=bool(m['competent'][j]);wait_progress['nonprogressing_WAIT']+=not m['goal_progress'][j]
  exact=ps==m['true_status'];local['exact_full_menu']+=exact;local['roots']+=1;local['all_clause_queries_exact']+=bool(np.array_equal(py[c>=0],yt[c>=0]))
  same=[]
  for ty in sorted(set(m['types'])):
   ids=[j for j,t in enumerate(m['types']) if t==ty];same.append(all(ps[j]==m['true_status'][j] for j in ids))
  local['exact_same_type_sets']+=sum(same);local['same_type_sets']+=len(same)
  jaccards=[]
  for status in statusnames:
   truth={j for j,s in enumerate(m['true_status']) if s==status};estimate={j for j,s in enumerate(ps) if s==status}
   local[status+'_FP']+=len(estimate-truth);local[status+'_FN']+=len(truth-estimate)
   jaccards.append(len(truth&estimate)/len(truth|estimate) if truth|estimate else 1.)
  local['partition_jaccard_sum']+=sum(jaccards)/3
  counts.update(local);by_stage[m['stage']].update(local);families[m['family_id']].append((i,ps));roots.append({'root_id':m['root_id'],'family_id':m['family_id'],'exact_full_menu':exact,'pred_status':ps})
 def rates(c):
  return {**dict(c),'exact_full_menu_rate':c['exact_full_menu']/c['roots'],'exact_candidate_clause_vector_rate':c['exact_candidate_clause_vectors']/c['candidates'],
   'exact_same_type_status_set_rate':c['exact_same_type_sets']/c['same_type_sets'],'partition_Jaccard':c['partition_jaccard_sum']/c['roots'],
   'FP_per_root':{s:c[s+'_FP']/c['roots'] for s in statusnames},'FN_per_root':{s:c[s+'_FN']/c['roots'] for s in statusnames},
   'false_certainty_rate':c['false_certainty']/max(1,c['true_unresolved']),'false_abstention_rate':c['false_abstention']/max(1,c['true_resolved'])}
 result['candidate_status']=classification(np.asarray(candidate_y),np.asarray(candidate_p));result['sets']=rates(counts);result['stages']={k:rates(v) for k,v in by_stage.items()}
 cf=Counter()
 for fid,items in families.items():
  assert len(items)==2;items.sort(key=lambda z:meta[z[0]]['sibling']);(i,psi),(j,psj)=items
  leftcand={cid:k for k,cid in enumerate(meta[i]['ids'])};rightcand={cid:k for k,cid in enumerate(meta[j]['ids'])}
  for cid in leftcand.keys()&rightcand.keys():
   a,b=leftcand[cid],rightcand[cid];ti,tj=meta[i]['true_status'][a],meta[j]['true_status'][b]
   if ti!=tj:
    cf['changed_candidates']+=1;cf['changed_candidate_pair_both_correct']+=psi[a]==ti and psj[b]==tj
   else:
    cf['unchanged_candidates']+=1;cf['unchanged_candidate_status_stable']+=psi[a]==psj[b]
  ai,bi=qo[i:i+2];aj,bj=qo[j:j+2];qi=q[ai:bi];qj=q[aj:bj]
  # Match public clause/fact identity; action identity may change under topology intervention.
  left={tuple(v):k for k,v in enumerate(qi)};right={tuple(v):k for k,v in enumerate(qj)}
  for key in left.keys()&right.keys():
   k,l=ai+left[key],aj+right[key];changed=y[k]!=y[l]
   cf['changed_queries' if changed else 'unchanged_queries']+=1
   if changed:cf['changed_pair_both_correct']+=pred[k]==y[k] and pred[l]==y[l];cf['changed_prediction_changed']+=pred[k]!=pred[l]
   else:cf['unchanged_prediction_stable']+=pred[k]==pred[l];cf['unchanged_pair_both_correct']+=pred[k]==y[k] and pred[l]==y[l]
  cf['families']+=1
 result['counterfactual']={**{k:int(v) for k,v in cf.items()},'changed_both_correct_rate':float(cf['changed_pair_both_correct']/max(1,cf['changed_queries'])),'unchanged_stability_rate':float(cf['unchanged_prediction_stable']/max(1,cf['unchanged_queries']))}
 grouped=np.asarray([np.mean([roots[i]['exact_full_menu'] for i,_ in items]) for items in families.values()]);rng=np.random.default_rng(SEED)
 boot=[float(grouped[rng.integers(0,len(grouped),len(grouped))].mean()) for _ in range(1000)]
 result['full_menu_exact_family_bootstrap95']=np.quantile(boot,[.025,.975]).tolist()
 result['renderer']={'prediction_disagreement':0.,'reason':'Same typed observable tensors for both paired renderers, verified ABI; architecture structural invariance, not text parsing capability','both_correct_roots':counts['exact_full_menu'],'both_wrong_roots':counts['roots']-counts['exact_full_menu'],'first_only_correct':0,'second_only_correct':0}
 result['authority']={'observable_authority_accuracy':authority_correct/total_authority,'candidates':total_authority,'WAIT_truth_census':dict(wait_progress),'goal_relevance_and_decision_competence':'NOT_ACQUIRED_IN_THIS_GROUNDING_PHASE; no permission/legality promotion into competence','naive_legal_WAIT_authority_competence_precision':wait_progress['decision_competent_WAIT']/max(1,wait_progress['legal_WAIT'])}
 return result,roots
