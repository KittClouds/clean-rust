from __future__ import annotations
import json, math, os, pathlib, statistics, subprocess, time
ROOT=pathlib.Path(__file__).resolve().parents[1]
EXE=pathlib.Path(r'D:\abyss-aperture-forge-01-target\release\abyss-aperture-forge-01.exe')
RESULT=ROOT/'results'/'AF-01-02-CANDIDATE-RUN-V01.json'
if not EXE.is_file():raise SystemExit(f'missing release binary {EXE}')
rounds=[]
for i in range(8):
    env=os.environ.copy();env['AF_ORDER_SEED']=str(20261213+i*7919);env['AF_BASELINE_FIRST']='true' if i%2==0 else 'false'
    proc=subprocess.run([str(EXE)],env=env,capture_output=True,text=True,check=True)
    run=json.loads(RESULT.read_text(encoding='utf-8'))
    rounds.append({'round':i,'query_order_seed':int(env['AF_ORDER_SEED']),'direct_first':env['AF_BASELINE_FIRST']=='true','stdout':proc.stdout.strip(),'queries':run['queries']})
def percentile(values,p):
    xs=sorted(values)
    return xs[min(len(xs)-1,max(0,math.ceil(p*len(xs))-1))]
cand=[];direct=[];tqdiag=[];exact_bytes=[];page_bytes=[];refined=[]
by_query={}
for r in rounds:
    for q in r['queries']:
        i=q['query_index']; entry=by_query.setdefault(i,{'query':q['query'],'candidate_ns':[],'direct_ns':[],'tq4_diagnostic_ns':[],'refined_rows':[],'logical_bytes':[],'page_bytes':[]})
        candidate=q['query_prepare_ns']+q['aperture_elapsed_ns']+q['refinement_elapsed_ns']
        entry['candidate_ns'].append(candidate);entry['direct_ns'].extend(q['direct_baseline_samples_ns']);entry['tq4_diagnostic_ns'].append(q['tq4_diagnostic_elapsed_ns']);entry['refined_rows'].append(q['rows_refined']);entry['logical_bytes'].append(q['exact_logical_bytes']);entry['page_bytes'].append(q['exact_page_footprint_bytes'])
        cand.append(candidate);direct.extend(q['direct_baseline_samples_ns']);tqdiag.append(q['tq4_diagnostic_elapsed_ns']);exact_bytes.append(q['exact_logical_bytes']);page_bytes.append(q['exact_page_footprint_bytes']);refined.append(q['rows_refined'])
summary={'schema':'abyss.aperture_forge.warm_economics.v1','campaign':'abyss-aperture-forge-01-v01','population':'frozen admitted W1 actual-source diagnostic cohort; 865 x 768; 12 exposed queries; k=10','measurement':'release binary, same host, 8 process rounds, query order shuffled by fixed recorded seeds; direct full scan measured 7 times per query; candidate/direct phase order alternated by round; warm mmap/page cache; no controlled cold I/O or device-byte attribution','candidate_boundary':'query preparation + exact decoded-center interval scoring + adaptive exact-row refinement; excludes one-time hash verification and residual-atlas construction, which are recorded separately; excludes TQ4 approximate scorer diagnostic','candidate_ns':{'count':len(cand),'p50':statistics.median(cand),'p95_nearest_rank':percentile(cand,.95),'min':min(cand),'max':max(cand)},'direct_exact_ns':{'count':len(direct),'p50':statistics.median(direct),'p95_nearest_rank':percentile(direct,.95),'min':min(direct),'max':max(direct)},'tq4_approximate_diagnostic_ns':{'count':len(tqdiag),'p50':statistics.median(tqdiag),'p95_nearest_rank':percentile(tqdiag,.95),'min':min(tqdiag),'max':max(tqdiag)},'candidate_to_direct_p50_ratio':statistics.median(cand)/statistics.median(direct),'refinement':{'rows_per_query_min':min(refined),'median':statistics.median(refined),'max':max(refined),'median_fraction':statistics.median(refined)/865,'logical_exact_bytes_median':statistics.median(exact_bytes),'logical_bytes_fraction_of_full_exact':statistics.median(exact_bytes)/2657280,'mapped_4k_page_footprint_bytes_median':statistics.median(page_bytes),'page_footprint_fraction_of_full':statistics.median(page_bytes)/math.ceil(2657280/4096)/4096,'full_exact_bytes_per_query':2657280,'tq4_bytes':345856,'residual_ledger_bytes':865*8},'fixed_build_costs_ns':{'input_hash_and_open_validation':json.loads(RESULT.read_text())['input_open_and_validation_ns'],'residual_atlas_construction':json.loads(RESULT.read_text())['residual_construction_ns']},'results_by_query':{str(i):{'query':v['query'],'candidate_p50_ns':statistics.median(v['candidate_ns']),'direct_p50_ns':statistics.median(v['direct_ns']),'refined_rows_median':statistics.median(v['refined_rows']),'exact_logical_bytes_median':statistics.median(v['logical_bytes']),'page_footprint_bytes_median':statistics.median(v['page_bytes'])} for i,v in by_query.items()},'rounds':[{'round':r['round'],'query_order_seed':r['query_order_seed'],'direct_first':r['direct_first']} for r in rounds]}
( ROOT/'results'/'AF-19-WARM-ECONOMICS-REPEATS-V01.json').write_text(json.dumps({'summary':summary,'raw_rounds':rounds},indent=2,sort_keys=True)+'\n',encoding='utf-8')
print(json.dumps(summary,indent=2,sort_keys=True))
