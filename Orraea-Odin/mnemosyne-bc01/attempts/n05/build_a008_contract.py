import hashlib,json,math
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
mapj=json.loads((D/'HOLDOUT-AND-SPLIT-MAP.json').read_text(encoding='utf-8-sig'))
causal=json.loads((D/'CAUSAL-AVAILABILITY-CONTRACT.json').read_text(encoding='utf-8-sig'))
census_path=D/'DEV-CENSUS-RAW.json'
raw=json.loads(census_path.read_text(encoding='utf-8-sig'))
chosen=[x for x in mapj['dev_runs'] if x['instrument'] in ('US500','DE40')]
keys={x['run_key'] for x in chosen}
files=[x for x in raw['file_bindings'] if x['run_key'] in keys]
assert len(chosen)==7 and len(files)==70 and all(x['sha256'] for x in files)
# In order of the manifest's half-open windows; raw epoch values remain in the MT5 server coordinate.
primary=sorted([x for x in chosen if x['instrument']=='US500'],key=lambda x:x['window_start'])
transfer=sorted([x for x in chosen if x['instrument']=='DE40'],key=lambda x:x['window_start'])
roles={}
for i,x in enumerate(primary): roles[x['run_key']]=('primary_train' if i<2 else 'primary_validation' if i==2 else 'primary_dev_test')
for i,x in enumerate(transfer): roles[x['run_key']]=('transfer_probe' if i==0 else 'transfer_validation' if i==1 else 'transfer_confirmation')
for group in (primary,transfer):
    assert all(group[i]['window_end_exclusive'] <= group[i+1]['window_start'] for i in range(len(group)-1))
# Verify candidate windows against every holdout bundle, including Phase 13 and Phase 13r metadata.
reserved=[]
for bundle in mapj['separate_sealed_holdout_bundles_metadata_only']:
    reserved.extend(bundle['runs'])
overlaps=[]
for d in chosen:
    for r in reserved:
        if d['instrument']==r['instrument'] and d['window_start']<r['window_end_exclusive'] and r['window_start']<d['window_end_exclusive']:
            overlaps.append([d['run_key'],r['run_key']])
assert not overlaps, overlaps
per_run=[]
for d in sorted(chosen,key=lambda x:(x['instrument'],x['window_start'])):
    ff=[f for f in files if f['run_key']==d['run_key']]
    assert len(ff)==10
    per_run.append({'run_key':d['run_key'],'instrument':d['instrument'],'window_start':d['window_start'],'window_end_exclusive':d['window_end_exclusive'],'role':roles[d['run_key']],'files':len(ff),'source_bytes':sum(f['bytes'] for f in ff),'payload_chunks_4k':sum(math.ceil(f['bytes']/4096) for f in ff),'generation_id':'G-'+d['run_key']})
# File-level chunk count uses a per-file ceiling; no cross-file chunk coalescing is assumed.
file_bindings=[]
for f in sorted(files,key=lambda x:x['relative_path']):
    f2=dict(f); f2['payload_chunk_cap']=4096; f2['payload_chunks']=math.ceil(f['bytes']/4096); f2['eye']='Structure' if f['relative_path'].startswith('MasterStructure_') else 'Auction'; f2['stratum_id']=f"{f['instrument']}|M5|{f2['eye']}"; f2['coupled_cluster_id']=f['run_key']; f2['split_role']=roles[f['run_key']]; file_bindings.append(f2)
obj={'contract':'NORTHSTAR_A008_SLICE_CONTRACT_V1','authority':'proposed exploratory; qualification HOLD','source_partition':'RG2_EXPLORATORY only','source_corpus_sha256':mapj['source_corpus_sha256'],'slice_disposition':'LOCKED_DEV_SLICE; no model fitting occurred','instruments':{'primary':'US500','transfer':'DE40'},'walk_forward_policy':{'boundary_unit':'whole sealed run/window; no row-level random split','primary_US500':[{'role':roles[x['run_key']],'run_key':x['run_key'],'window_start':x['window_start'],'window_end_exclusive':x['window_end_exclusive']} for x in primary],'transfer_DE40':[{'role':roles[x['run_key']],'run_key':x['run_key'],'window_start':x['window_start'],'window_end_exclusive':x['window_end_exclusive']} for x in transfer],'holdout_separation':'All seven windows are DEV_CERTIFIED; overlap check against Phase10.5, Phase13 and Phase13r reserved run metadata yielded 0 intersections.'},'source_budget':{'file_count':len(files),'source_bytes':sum(f['bytes'] for f in files),'chunk_payload_cap_bytes':4096,'chunk_count_rule':'sum over source files ceil(file_bytes/4096); files are not coalesced','payload_chunks':sum(f['payload_chunks'] for f in file_bindings),'generation_count':len(per_run),'generation_policy':'one proposed Cold-H generation per run/window; chunk counts include TSV payload bytes only, before Cold-H headers/index/envelope overhead','by_run':per_run,'read_amplification_reference':'a007 unbuffered aligned-byte result is a prior synthetic benchmark, not measured Northstar-media throughput'},'strata':{'definition':'(instrument, M5 timeframe, eye family); preserve run_key as window identity','eye_families':{'Structure':['MasterStructure inputs','MasterStructure nodes','MasterStructure events'],'Auction':['MasterAuction runs','context','attempts','transits','episodes','events','features']},'cross_eye_coupling':'Structure and Auction files with the same run_key share one coupled evidence cluster; cluster ID is the run_key. Do not count same-window cross-eye agreement as independent replication.'},'causal_firewall':{'availability_time_explicit_in_source_tables':False,'pre_event_columns_admitted':0,'reason':'CAUSAL-AVAILABILITY-CONTRACT source-pin limit; exact producer version and per-invocation availability join must be resolved before any feature is used for fitting.'},'missing_distinction_triggers':{'identity':'same present-state signature with distinct verified history digests and verifier-attested opposite outcomes -> cbwa_v2.Missing_Distinction_Witness origin Historical_Continuation_Divergence','pythagorean_residual':'For an orthonormal split x=x_parallel+x_perp, emit diagnostic when abs(||x||^2-||x_parallel||^2-||x_perp||^2) > 128*D*eps64*max(1,||x||^2); this is a numeric integrity trigger, not a learned OOD threshold.','curvature_ood':'On a later fitted model, reconstitute from H if eta_total>=1, PSD floor fails, or certified gain bound B>declared tolerance; emit Missing_Distinction only if identical present signature plus divergent verified history/outcome is also established. Threshold fitting/calibration is not part of N0.5.'},'input_file_bindings':file_bindings,'input_receipts':{'holdout_map_sha256':hashlib.sha256((D/'HOLDOUT-AND-SPLIT-MAP.json').read_bytes()).hexdigest(),'causal_contract_sha256':hashlib.sha256((D/'CAUSAL-AVAILABILITY-CONTRACT.json').read_bytes()).hexdigest(),'dev_census_sha256':hashlib.sha256(census_path.read_bytes()).hexdigest(),'atr_frame_verification_sha256':hashlib.sha256((D/'ATR-FRAME-VERIFICATION.json').read_bytes()).hexdigest()},'atr_frame_verification':json.loads((D/'ATR-FRAME-VERIFICATION.json').read_text(encoding='utf-8-sig'))}
(D/'A008-SLICE-CONTRACT.json').write_text(json.dumps(obj,sort_keys=True,indent=2)+'\n',encoding='utf-8')
print(json.dumps({'runs':len(chosen),'files':len(files),'bytes':obj['source_budget']['source_bytes'],'chunks':obj['source_budget']['payload_chunks'],'reserved_overlap':len(overlaps),'sha256':hashlib.sha256((D/'A008-SLICE-CONTRACT.json').read_bytes()).hexdigest()}))

