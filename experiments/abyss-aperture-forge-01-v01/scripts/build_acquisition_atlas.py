from __future__ import annotations
import json,math,pathlib,statistics
ROOT=pathlib.Path(__file__).resolve().parents[1];RES=ROOT/'results';run=json.loads((RES/'AF-01-02-CANDIDATE-RUN-V01.json').read_text());economics=json.loads((RES/'AF-19-WARM-ECONOMICS-REPEATS-V01.json').read_text())['summary'];N=run['rows'];D=run['dimension'];ROW_BYTES=D*4;FILE=run['exact_bytes'];TQ=run['tq4_bytes'];LEDGER=run['residual_ledger_bytes'];PAGE=4096

def page_union(rows):
 pages=set()
 for row in rows:
  a=row*ROW_BYTES;b=(row+1)*ROW_BYTES-1
  pages.update(range(a//PAGE,b//PAGE+1))
 return len(pages)*PAGE
def coalesce(rows,setup_bytes):
 rs=sorted(rows)
 if not rs:return {'bytes':0,'ranges':0,'logical_row_bytes':0}
 # Exact dynamic program over sorted record intervals. Each segment reads its
 # complete enclosing interval and pays setup_bytes once; gaps are never skipped.
 dp=[(0,0,0)]*(len(rs)+1);dp[0]=(0,0,0)
 for end_i in range(1,len(rs)+1):
  best=None
  for start_i in range(end_i):
   lo=rs[start_i]*ROW_BYTES;hi=(rs[end_i-1]+1)*ROW_BYTES
   prior=dp[start_i];candidate=(prior[0]+hi-lo+setup_bytes,prior[1]+hi-lo,prior[2]+1)
   if best is None or candidate<best:best=candidate
  dp[end_i]=best
 return {'cost_bytes_equivalent':dp[-1][0],'read_bytes':dp[-1][1],'ranges':dp[-1][2],'logical_row_bytes':len(rs)*ROW_BYTES}
items=[]
for q in run['queries']:
 rows=q['refined_row_indices'];exact_bytes=len(rows)*ROW_BYTES
 variants={str(s):coalesce(rows,s) for s in [0,4096,16384,65536,1048576]}
 direct_page=math.ceil(FILE/PAGE)*PAGE;selected_pages=page_union(rows)
 items.append({'query':q['query'],'rows':len(rows),'logical_exact_bytes':exact_bytes,'full_exact_bytes':FILE,'selected_4k_page_footprint_bytes':selected_pages,'coalescing_models':variants,'direct_4k_page_footprint_bytes':direct_page,'complete_selective_logical_bytes_excluding_auth':exact_bytes+TQ+LEDGER,'full_direct_logical_bytes':FILE})
med=lambda k:statistics.median(x[k] for x in items)
summary={'schema':'abyss.aperture_forge.acquisition_atlas.v1','campaign':'abyss-aperture-forge-01-v01','source_generation_id':run['source_generation_id'],'space_id':run['space_id'],'record_bytes':ROW_BYTES,'exact_payload_bytes':FILE,'tq4_payload_bytes':TQ,'residual_ledger_bytes':LEDGER,'candidate_rows_fetched_median':statistics.median(x['rows'] for x in items),'logical_exact_bytes_median':statistics.median(x['logical_exact_bytes'] for x in items),'logical_exact_fraction_median':statistics.median(x['logical_exact_bytes'] for x in items)/FILE,'selected_4k_page_footprint_median':statistics.median(x['selected_4k_page_footprint_bytes'] for x in items),'page_footprint_fraction_median':statistics.median(x['selected_4k_page_footprint_bytes'] for x in items)/math.ceil(FILE/PAGE)/PAGE,'complete_selective_bytes_median_excluding_auth':statistics.median(x['complete_selective_logical_bytes_excluding_auth'] for x in items),'complete_selective_vs_direct_fraction':statistics.median(x['complete_selective_logical_bytes_excluding_auth'] for x in items)/FILE,'authentication_adds_to_selected_pages':'median separate-page-proof transport 213,144 bytes plus 2,629,632 selected page bytes; selected-page proof output is not whole-file integrity','fixed_setup_scenarios':'setup_bytes values are algebraic sensitivity inputs (0, 4KiB, 16KiB, 64KiB, 1MiB per contiguous request), not measured device calibration','acquisition_contract':'exact row-to-byte intervals; page footprint is a 4KiB address-union estimate, not physical device traffic; DMA, OS readahead and cache effects unavailable','gap_coalescer':'exact O(m^2) dynamic program minimizes read_bytes + setup_bytes*ranges for the declared serial fixed-setup additive model; direct sequential and untouched layout remain baselines','per_query':items,'result':'MEASURED_LOGICAL_FOOTPRINT; NATIVE_PHYSICAL_IO_UNAVAILABLE'}
(RES/'AF-05-06-ACQUISITION-AND-COALESCING-ATLAS-V01.json').write_text(json.dumps(summary,indent=2,sort_keys=True)+'\n',encoding='utf-8');print(json.dumps({k:v for k,v in summary.items() if k!='per_query'},indent=2,sort_keys=True))

