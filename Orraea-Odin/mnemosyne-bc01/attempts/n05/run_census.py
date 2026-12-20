from __future__ import annotations
import csv, hashlib, json, math, os, re, sys
from pathlib import Path
from collections import Counter, defaultdict
import numpy as np

MAP = Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05\HOLDOUT-AND-SPLIT-MAP.json')
ROOT = Path(r'D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus')
OUT = MAP.parent / 'DEV-CENSUS-RAW.json'
SAMPLE_CAP = 20000

mapping = json.loads(MAP.read_text(encoding='utf-8-sig'))
assert mapping['disposition'] == 'PASS' and mapping['dev_certified_count'] == 20
assert mapping['dev_reserved_overlap_count'] == 0
allowed = {x['run_key']: x for x in mapping['dev_runs']}
actual_dirs = {p.name for p in ROOT.iterdir() if p.is_dir()}
assert actual_dirs == set(allowed), 'certified directory set drift; no payload read'

def table_name(p: Path) -> str:
    n = p.name
    for suffix in ('_inputs.tsv','_nodes.tsv','_events.tsv','_runs.tsv','_context.tsv','_attempts.tsv','_transits.tsv','_episodes.tsv','_features.tsv'):
        if n.endswith(suffix): return suffix[1:-4]
    raise RuntimeError('unmapped TSV family: '+n)

def as_float(s: str):
    if not s or s == r'\N': return None
    try: return float(s)
    except (ValueError, OverflowError): return None

files=[]
for run_key in sorted(allowed):
    run_dir=ROOT/run_key
    for p in sorted(run_dir.rglob('*.tsv')):
        files.append((run_key, allowed[run_key], p, table_name(p)))
assert len(files) == 200, f'expected 200 mapped TSVs, got {len(files)}'

row_counts=Counter(); file_records=[]; schemas={}; cell_counts=Counter(); typed_states=Counter(); column_counts=defaultdict(Counter)
reservoirs=defaultdict(list); reservoir_seen=Counter(); instrument_numeric=defaultdict(lambda: defaultdict(list))
feature_dims=set(); covariance_acc={}; feature_complete=Counter(); transitions=Counter(); state_names=set(); trajectories=defaultdict(list)

def is_dimensionless(table, col):
    c=col.lower()
    return table in ('features','nodes','inputs','attempts','transits','episodes','events') and (
        c.endswith('_atr') or c.endswith('_sigma') or c.endswith('_share') or c.endswith('_efficiency') or c in ('prominence','confidence','mass_share'))

def update_reservoir(key, x):
    n=reservoir_seen[key]+1; reservoir_seen[key]=n
    a=reservoirs[key]
    if len(a)<SAMPLE_CAP: a.append(x)
    else:
        # deterministic pseudo-random replacement from stable hash of (key,n)
        z=int.from_bytes(hashlib.blake2b(f'{key}|{n}'.encode(),digest_size=8).digest(),'little')
        j=z % n
        if j<SAMPLE_CAP: a[j]=x

for run_key, meta, p, table in files:
    rel=str(p.relative_to(ROOT))
    row_n=0; headers=None
    with p.open('r', encoding='utf-8-sig', newline='') as f:
        reader=csv.reader(f, delimiter='\t', quotechar='"')
        headers=next(reader, None)
        if headers is None: raise RuntimeError('empty TSV: '+rel)
        key=(table, tuple(headers))
        schemas.setdefault(table, set()).add(tuple(headers))
        for row in reader:
            row_n += 1
            if len(row)!=len(headers):
                cell_counts['malformed_row_width'] += 1
            if table=='events' and 'previous_state' in headers and 'current_state' in headers:
                d=dict(zip(headers,row)); a=d.get('previous_state',''); b=d.get('current_state','')
                if a and b and a!=r'\N' and b!=r'\N':
                    transitions[(a,b)]+=1; state_names.add(a); state_names.add(b)
                    try: tm=int(float(d.get('market_time','0')))
                    except Exception: tm=0
                    node=d.get('node_id','')
                    trajectories[(run_key,node)].append((tm,a,b))
            for i, col in enumerate(headers):
                v=row[i] if i<len(row) else ''
                column_counts[(table,col)]['cells'] += 1
                if v=='': cell_counts['empty']+=1; column_counts[(table,col)]['empty']+=1; continue
                if v==r'\N': cell_counts['null_token']+=1; column_counts[(table,col)]['null_token']+=1; continue
                if v.upper() in ('NULL','CENSORED','NOT_EVALUABLE','INSUFFICIENT_SUPPORT','OPEN','FROZEN_UNOPENED'):
                    typed_states[v.upper()]+=1; column_counts[(table,col)]['typed:'+v.upper()]+=1
                low=v.strip().lower()
                if low in ('nan','+nan','-nan'):
                    cell_counts['nan']+=1; column_counts[(table,col)]['nan']+=1; continue
                if low in ('inf','+inf','-inf','infinity','+infinity','-infinity'):
                    cell_counts['inf']+=1; column_counts[(table,col)]['inf']+=1; continue
                x=as_float(v)
                if x is None: continue
                if abs(x)>=1.7976931348623155e308:
                    cell_counts['db_max_or_empty_value']+=1; column_counts[(table,col)]['db_max_or_empty_value']+=1; continue
                if x==0.0: cell_counts['numeric_zero']+=1; column_counts[(table,col)]['numeric_zero']+=1
                if math.isfinite(x) and is_dimensionless(table,col):
                    update_reservoir((table,col,'ALL'),x)
                    update_reservoir((table,col,meta['instrument']),x)
    row_counts[table]+=row_n
    file_records.append({'run_key':run_key,'instrument':meta['instrument'],'window_start':meta['window_start'],'window_end_exclusive':meta['window_end_exclusive'],'relative_path':rel,'bytes':p.stat().st_size,'rows':row_n,'table':table})

# Aggregate lifecycle transitions from explicit previous/current-state receipts; never bridge files.
states=sorted(state_names)
mat=np.zeros((len(states),len(states)),dtype=np.int64); ix={s:i for i,s in enumerate(states)}
for (a,b),n in transitions.items(): mat[ix[a],ix[b]]=n
active=[i for i in range(len(states)) if int(mat[i].sum())>0]
P=np.zeros((len(active),len(active)),dtype=float)
for oi,i in enumerate(active):
    row=mat[i,active].astype(float); den=row.sum()
    if den: P[oi,:]=row/den
if len(active)>1:
    eig=np.linalg.eigvals(P); mags=sorted((abs(float(x)) for x in eig),reverse=True)
    spectral_gap=1.0-mags[1]
else: spectral_gap=None

# Explicit within-file/node chains: only links with state continuity and <= one M5 interval.
emp=defaultdict(Counter); n3=Counter()
for vals in trajectories.values():
    vals.sort(key=lambda z:z[0])
    chain=[]
    for tm,a,b in vals:
        if not chain: chain=[a,b]; prev_tm=tm
        elif a==chain[-1] and 0<=tm-prev_tm<=300:
            chain.append(b); prev_tm=tm
        else:
            for q in range(max(0,len(chain)-3)):
                emp[chain[q]][chain[q+3]]+=1; n3[chain[q]]+=1
            chain=[a,b]; prev_tm=tm
    for q in range(max(0,len(chain)-3)):
        emp[chain[q]][chain[q+3]]+=1; n3[chain[q]]+=1

# 3-step divergence vs P^3, over rows with >=1 observed 3-step outcome.
markov_tv={};
if len(active)>0:
    P3=np.linalg.matrix_power(P,3)
    for oi,i in enumerate(active):
        s=states[i]; den=sum(emp[s].values())
        if den:
            observed=np.array([emp[s][states[j]]/den if j<len(states) else 0 for j in active],dtype=float)
            markov_tv[s]=float(0.5*np.abs(observed-P3[oi]).sum())

# Final file hashes are calculated only for the certified DEV allowlist.
for rec,(_,_,p,_) in zip(file_records,files):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''): h.update(chunk)
    rec['sha256']=h.hexdigest()

quantiles={}
for key, vals in reservoirs.items():
    arr=np.asarray(vals,dtype=float)
    quantiles['|'.join(key)]={'population_values_seen':reservoir_seen[key],'sample_n':len(vals),'method':'deterministic reservoir, exact when population<=20000','q':[0.01,0.05,0.25,0.5,0.75,0.95,0.99],'values':[float(x) for x in np.quantile(arr,[.01,.05,.25,.5,.75,.95,.99])] if len(arr) else []}

# Feature-table complete-case covariance rank, no missing-value imputation.
feat_cols=set()
for table, headers_set in schemas.items():
    if table=='features':
        for h in headers_set:
            feat_cols.update(c for c in h if c.lower().endswith('_atr') or c.lower().endswith('_sigma') or c.lower().endswith('_share'))
feat_cols=sorted(feat_cols)
# Re-read only certified features files; complete-case matrix has modest volume.
mat_rows=[]
for run_key,meta,p,table in files:
    if table!='features': continue
    with p.open('r',encoding='utf-8-sig',newline='') as f:
        rd=csv.DictReader(f,delimiter='\t')
        dims=[c for c in feat_cols if c in (rd.fieldnames or [])]
        for row in rd:
            vals=[]
            for c in feat_cols:
                x=as_float(row.get(c,'') or '')
                if x is None or not math.isfinite(x): break
                vals.append(x)
            if len(vals)==len(feat_cols): mat_rows.append((meta['instrument'],vals))
by_inst=defaultdict(list)
for inst,vals in mat_rows: by_inst[inst].append(vals)
rank={}
for inst, rows in sorted(by_inst.items()):
    a=np.asarray(rows,dtype=float)
    if a.ndim==2 and len(a)>1 and a.shape[1]:
        cov=np.cov(a,rowvar=False); ev=np.maximum(np.linalg.eigvalsh(np.atleast_2d(cov)),0); total=float(ev.sum())
        probs=ev/total if total>0 else ev
        erank=float(np.exp(-np.sum(probs[probs>0]*np.log(probs[probs>0])))) if total>0 else 0.0
        rank[inst]={'complete_case_n':len(a),'d':int(a.shape[1]),'feature_columns':feat_cols,'effective_rank_entropy':erank,'participation_ratio':float(total*total/(ev@ev)) if total>0 and float(ev@ev)>0 else 0.0,'top16_variance_fraction':float(ev[-16:].sum()/total) if total>0 else 0.0}

# US500 vs DE40 normalized-feature distribution comparisons using deterministic samples.
comparison={}
for table in ('features','nodes','inputs','attempts','transits','episodes','events'):
    cols=sorted({k[1] for k in reservoirs if k[0]==table and k[2]=='ALL'})
    for col in cols:
        a=reservoirs.get((table,col,'US500'),[]); b=reservoirs.get((table,col,'DE40'),[])
        if a and b:
            aa=np.sort(np.asarray(a)); bb=np.sort(np.asarray(b)); grid=np.sort(np.concatenate([aa,bb])); cdfa=np.searchsorted(aa,grid,side='right')/len(aa); cdfb=np.searchsorted(bb,grid,side='right')/len(bb)
            comparison[f'{table}|{col}']={'US500_n_sample':len(a),'DE40_n_sample':len(b),'US500_median':float(np.median(aa)),'DE40_median':float(np.median(bb)),'median_abs_delta':float(abs(np.median(aa)-np.median(bb))),'empirical_KS_D':float(np.max(np.abs(cdfa-cdfb)))}

out={'contract':'NORTHSTAR_N05_DEV_CENSUS_V1','disposition':'COMPLETED','allowlist_run_count':len(allowed),'input_file_count':len(files),'input_total_bytes':sum(x['bytes'] for x in file_records),'row_counts_by_table':dict(sorted(row_counts.items())),'schema_count_by_table':{k:len(v) for k,v in sorted(schemas.items())},'cell_counts':dict(cell_counts),'typed_state_counts':dict(typed_states),'dimensionless_feature_quantiles':quantiles,'feature_complete_case_rank':rank,'US500_vs_DE40_normalized_distribution':comparison,'structure_lifecycle':{'states':states,'transition_count_matrix':mat.tolist(),'cleared_denominator_active_states':[states[i] for i in active],'outgoing_denominator_by_state':{states[i]:int(mat[i].sum()) for i in active},'spectral_gap_1_minus_abs_lambda2':spectral_gap,'explicit_three_step_sequences_by_start_state':dict(n3),'three_step_total_variation_vs_first_order_markov':markov_tv,'transition_method':'explicit previous_state -> current_state records and within-run/node contiguous event chains; no cross-file/run bridging; chains reset on gaps >300 seconds'},'cross_eye_dependency':{'unit':'run_key window','clusters':sorted({x['run_key'] for x in file_records}),'structure_tables':['inputs','nodes','events'],'auction_tables':['runs','context','attempts','transits','episodes','events','features'],'interpretation':'paired outputs share the same run/window and controller market-time/closed-bar context; treat Structure and Auction as coupled evidence within each run, not independent replications'},'file_bindings':file_records,'null_policy':'empty and \\N counted separately; no imputation; NaN/Inf/DBL_MAX excluded from finite quantiles'}
OUT.write_text(json.dumps(out,sort_keys=True,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
print(json.dumps({'output':str(OUT),'bytes':OUT.stat().st_size,'files':len(files),'input_bytes':out['input_total_bytes'],'rows':out['row_counts_by_table'],'cell_counts':out['cell_counts'],'typed_states':out['typed_state_counts'],'feature_rank':{k:{kk:vv for kk,vv in v.items() if kk!='feature_columns'} for k,v in rank.items()},'transition_states':states,'transition_total':int(mat.sum()),'spectral_gap':spectral_gap,'three_step_tv_keys':list(markov_tv)},sort_keys=True))
