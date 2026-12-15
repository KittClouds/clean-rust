"""Frozen-logit readout autopsy with prospective TRAIN-val selection and audit."""
from collections import defaultdict, Counter
import argparse
import time
import numpy as np
from core import *


def ratio(a,b): return float(a/b) if b else None


class Metric:
    def __init__(self):
        self.count=np.zeros(4,dtype=np.int64)
        self.candidates=self.exact=self.roots=self.root_exact=0
        self.root_balanced_exact=0.
        self.nonempty=self.nonempty_exact=self.empty=self.empty_exact=0
        self.contradictory_labels=self.contradictory_candidates=0
        self.view_disagree=self.view_labels=self.view_exact=0
        self.families=set()

    def add(self,y,p,p0,p1,family):
        self.families.add(family)
        self.count += [int((~y & ~p).sum()),int((~y & p).sum()),
                       int((y & ~p).sum()),int((y & p).sum())]
        exact=(y==p).reshape(len(y),-1).all(1)
        nonempty=y.reshape(len(y),-1).any(1)
        self.candidates+=len(y);self.exact+=int(exact.sum())
        self.roots+=1;self.root_exact+=int(exact.all())
        self.root_balanced_exact+=float(exact.mean())
        self.nonempty+=int(nonempty.sum());self.nonempty_exact+=int(exact[nonempty].sum())
        self.empty+=int((~nonempty).sum());self.empty_exact+=int(exact[~nonempty].sum())
        if y.ndim==3:
            contradiction=p[...,0]&p[...,1]
            self.contradictory_labels+=int(contradiction.sum())
            self.contradictory_candidates+=int(contradiction.any(1).sum())
        self.view_disagree+=int((p0!=p1).sum());self.view_labels+=p0.size
        self.view_exact+=int((p0==p1).reshape(len(y),-1).all(1).sum())

    def report(self):
        tn,fp,fn,tp=map(int,self.count)
        return {'tn':tn,'fp':fp,'fn':fn,'tp':tp,'precision':ratio(tp,tp+fp),
                'recall':ratio(tp,tp+fn),'micro_F1':ratio(2*tp,2*tp+fp+fn),
                'positive_prevalence':ratio(tp+fn,tn+fp+fn+tp),
                'candidate_exact':ratio(self.exact,self.candidates),
                'root_balanced_candidate_exact':ratio(self.root_balanced_exact,self.roots),
                'root_exact':ratio(self.root_exact,self.roots),
                'nonempty_candidate_exact':ratio(self.nonempty_exact,self.nonempty),
                'empty_candidate_exact':ratio(self.empty_exact,self.empty),
                'nonempty_candidates':self.nonempty,'empty_candidates':self.empty,
                'exact_candidates':self.exact,'exact_roots':self.root_exact,
                'contradictory_labels':self.contradictory_labels,
                'contradictory_candidates':self.contradictory_candidates,
                'contradictory_candidate_rate':ratio(self.contradictory_candidates,self.candidates),
                'cross_renderer_label_disagreement':ratio(self.view_disagree,self.view_labels),
                'cross_renderer_candidate_set_agreement':ratio(self.view_exact,self.candidates),
                'candidates':self.candidates,'roots':self.roots,'families':len(self.families),
                'labels':tn+fp+fn+tp}


def evaluate(samples,calibration,methods=METHODS,stratify=False):
    metrics={method:{name:Metric() for name in (*FIELDS,'actual_joint','operator_joint')} for method in methods}
    strata={method:defaultdict(lambda:np.zeros(4,dtype=np.int64)) for method in methods}
    supports={method:defaultdict(set) for method in methods}
    actions={method:defaultdict(lambda:[0,0,0,0]) for method in methods}
    for row in samples:
        logits,y,legal=arrays(row)
        if not legal.any(): continue
        original=row['logits'].numpy()
        for method in methods:
            p=decode(row,logits,method,calibration)
            views=[decode(row,a,method,calibration) for a in original]
            for k,name in enumerate(FIELDS):
                metrics[method][name].add(y[legal,:,k],p[legal,:,k],
                    views[0][legal,:,k],views[1][legal,:,k],row['family_id'])
            for first,name in ((0,'actual_joint'),(2,'operator_joint')):
                metrics[method][name].add(y[legal,:,first:first+2],p[legal,:,first:first+2],
                    views[0][legal,:,first:first+2],views[1][legal,:,first:first+2],row['family_id'])
            if not stratify: continue
            for i,action in enumerate(row['actions']):
                if not legal[i]: continue
                name=action['type']
                exact=bool((p[i,:,:2]==y[i,:,:2]).all())
                cell=actions[method][name]
                cell[0]+=1;cell[1]+=exact;cell[2]+=int(y[i,:,:2].any());cell[3]+=int(exact and y[i,:,:2].any())
                for j,key in enumerate(row['keys']):
                    sig=row['structure']['signatures'][i][j]
                    for k,field in enumerate(FIELDS):
                        templates=calibration['role_templates'].get(name+'/'+str(k))
                        role='unsupported' if templates is None else ('matched' if sig in templates else 'mismatched')
                        if k<2 and row['structure']['scheduled'][j]: role='scheduled'
                        count=np.zeros(4,dtype=np.int64);count[int(y[i,j,k])*2+int(p[i,j,k])]=1
                        keys=(f'action/{name}/{field}', f'predicate/{key[0]}/{field}',
                              f'action_predicate/{name}/{key[0]}/{field}',f'role/{role}/{field}',
                              f'argument_signature/{name}/{sig}/{field}')
                        for group in keys:
                            strata[method][group]+=count
                            supports[method][group].add(row['family_id'])
            # Renderers get their own actual single-view counts, never duplicated paired mean.
            for index,view in enumerate(views):
                for k,field in enumerate(FIELDS):
                    a,b=y[legal,:,k],view[legal,:,k]
                    group=f'renderer/{row["metadata"][index]["renderer"]}/{field}'
                    strata[method][group]+=[int((~a&~b).sum()),int((~a&b).sum()),int((a&~b).sum()),int((a&b).sum())]
                    supports[method][group].add(row['family_id'])
    return {'metrics':{m:{n:v.report() for n,v in panel.items()} for m,panel in metrics.items()},
            'strata':{m:{k:{'tn':int(v[0]),'fp':int(v[1]),'fn':int(v[2]),'tp':int(v[3]),
                            'families':len(supports[m][k])} for k,v in sorted(panel.items())} for m,panel in strata.items()},
            'action_exact':{m:{k:{'candidates':v[0],'exact_candidates':v[1],
                                'candidate_exact':ratio(v[1],v[0]),'nonempty_candidates':v[2],
                                'nonempty_candidate_exact':ratio(v[3],v[2])} for k,v in sorted(panel.items())} for m,panel in actions.items()}}


def distribution(samples):
    strata=defaultdict(lambda:np.zeros((4,2,18),dtype=np.int64))
    edges=np.array([-np.inf,-20,-12,-8,-6,-4,-2,0,1,2,3,4,5,6,8,10,12,20,np.inf])
    roots=Counter(); candidates=Counter(); known_zero=np.zeros(4,dtype=np.int64)
    ceiling=Counter(); collisions=Counter(); examples=[]; maximum=0.
    semantic=Counter()
    for row in samples:
        logits,y,legal=arrays(row)
        roots[row['partition']]+=1
        candidates['total']+=len(legal);candidates['scored_legal']+=int(legal.sum())
        if not legal.any(): semantic['no_applicable_legal_successor_roots']+=1;continue
        known_zero+=(~y[legal].any(1)).sum(0)
        for k in range(4):
            for value in (False,True):
                for group in ('all',row['partition']):
                    strata[group][k,int(value)] += np.histogram(logits[legal,:,k][y[legal,:,k]==value],bins=edges)[0]
        mixed_candidate=np.zeros(len(legal),bool)
        for group in row['structure']['collisions']:
            differences=np.ptp(row['logits'].numpy()[:,:,group,:],axis=2)
            maximum=max(maximum,float(np.abs(differences).max()))
            pred=row['keys'][group[0]][0]
            mixed=(y[:,group,:2]!=y[:,group[0]:group[0]+1,:2]).any((1,2))&legal
            mixed_candidate |= mixed
            collisions[pred+'/groups']+=1
            collisions[pred+'/mixed_legal_candidates']+=int(mixed.sum())
            for k in range(4):
                positive=y[legal][:,group,k].sum(1)
                collisions[pred+'/'+FIELDS[k]+'/unavoidable_wrong_labels']+=int(np.minimum(positive,len(group)-positive).sum())
            if mixed.any() and len(examples)<12:
                i=int(np.flatnonzero(mixed)[0])
                examples.append({'root':row['root_id'],'family':row['family_id'],'keys':[row['keys'][j] for j in group],
                    'action':row['actions'][i], 'truth':y[i,group].astype(int).tolist(),
                    'logits':logits[i,group].tolist()})
        ceiling['legal_candidates']+=int(legal.sum());ceiling['impossible_actual_exact_candidates']+=int(mixed_candidate.sum())
        semantic['actual_gold_contradictory_labels']+=int((y[legal,:,0]&y[legal,:,1]).sum())
        semantic['operator_gold_contradictory_labels']+=int((y[legal,:,2]&y[legal,:,3]).sum())
        for i,action in enumerate(row['actions']):
            if not legal[i]:continue
            if action['type']=='WAIT':
                semantic['WAIT_candidates']+=1
                semantic['WAIT_operator_nonempty']+=int(y[i,:,2:].any())
                semantic['WAIT_actual_nonempty']+=int(y[i,:,:2].any())
                semantic['WAIT_scheduled']+=int(row['structure']['any_schedule'])
                if not row['structure']['any_schedule']:
                    semantic['WAIT_unscheduled_actual_nonempty']+=int(y[i,:,:2].any())
        for j,present in enumerate(row['structure']['observed']):
            if present is True:semantic['gold_ADD_on_explicit_true']+=int(y[legal,j,0].sum())
            if present is False:semantic['gold_REMOVE_on_explicit_false']+=int(y[legal,j,1].sum())
    return {'root_supports':dict(roots),'candidate_supports':dict(candidates),
            'known_zero_field_candidates':known_zero.tolist(),
            'histogram_edges':['-inf',*edges[1:-1].tolist(),'inf'],
            'logit_histograms':{k:v.tolist() for k,v in strata.items()},
            'fact_encoder_collision_counts':dict(collisions),'collision_ceiling_counts':dict(ceiling),
            'collision_maximum_logit_difference':maximum,'collision_examples':examples,
            'target_consistency_checks':dict(semantic)}


def compute(samples,calibration,selection):
    result={'calibration_sha256':sha(OUT/'CALIBRATION.json'), 'selection':selection,
            'distribution':distribution(samples),'populations':{}}
    for population in ('TRAIN_fit_probe','TRAIN_val_select','TRAIN_val_audit','TRAIN_val_combined'):
        subset=[r for r in samples if r['partition']==population or
                (population=='TRAIN_val_combined' and r['partition'].startswith('TRAIN_val_'))]
        print('ANALYZE',population,len(subset),flush=True)
        # Rich stratification only on the genuinely audit half; aggregate metrics for all.
        result['populations'][population]=evaluate(subset,calibration,
                stratify=population=='TRAIN_val_audit')
    return result


def main(mode):
    from collect import guard
    guard();start=time.perf_counter();samples=list(rows())
    if mode=='analyze':
        calibration=fixed_calibration(samples)
        receipt(OUT/'CALIBRATION.json',calibration)
        select=[r for r in samples if r['partition']=='TRAIN_val_select']
        panel=evaluate(select,calibration,methods=METHODS[:6])['metrics']
        method=max(METHODS[:6],key=lambda m:(panel[m]['actual_joint']['root_balanced_candidate_exact'],
                         panel[m]['actual_joint']['micro_F1'] or 0,-METHODS.index(m)))
        selection={'selected_existing_information_method':method,'select_metrics':panel,
                   'audit_not_used_for_selection':True,'calibration_sha256':sha(OUT/'CALIBRATION.json')}
        receipt(OUT/'SELECTION.json',selection)
        result=compute(samples,calibration,selection)
        receipt(OUT/'RESULTS.json',result)
        receipt(OUT/'ANALYSIS-RUNTIME.json',{'seconds':time.perf_counter()-start,'gradient_updates':0})
    else:
        calibration=read(OUT/'CALIBRATION.json');selection=read(OUT/'SELECTION.json')
        actual=compute(samples,calibration,selection)
        if actual!=read(OUT/'RESULTS.json'):raise ValueError('fresh-process metric replay mismatch')
        receipt(OUT/'ANALYSIS-REPLAY.json',{'status':'PASS','fresh_process':True,
                'all_saved_roots':len(samples),'results_sha256':sha(OUT/'RESULTS.json'),
                'contract_sha256':sha(OUT/'CONTRACT.json'),'seconds':time.perf_counter()-start})
    print(mode.upper(),'COMPLETE',round(time.perf_counter()-start,1),flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('mode',choices=['analyze','replay'])
    main(parser.parse_args().mode)
