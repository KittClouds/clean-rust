import csv,json,math,hashlib
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
m=json.loads((D/'HOLDOUT-AND-SPLIT-MAP.json').read_text(encoding='utf-8-sig'))
root=Path(r'D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus')
res={}
for inst in ('US500','DE40'):
  rows=0; width_ok=0; dist_ok=0; width_max=0.0; dist_max=0.0; digit_counts={}
  for d in m['dev_runs']:
    if d['instrument']!=inst: continue
    run=root/d['run_key']; rf=list(run.rglob('MasterAuction_*_runs.tsv')); nf=list(run.rglob('MasterStructure_*_nodes.tsv')); assert len(rf)==len(nf)==1
    with rf[0].open('r',encoding='utf-8-sig',newline='') as h: runrow=next(csv.DictReader(h,delimiter='\t'))
    digits=int(runrow['digits']); digit_counts[str(digits)]=digit_counts.get(str(digits),0)+1; eps=0.5*(10.0**(-digits)); rounded_feature=5.0e-9
    with nf[0].open('r',encoding='utf-8-sig',newline='') as h:
      for r in csv.DictReader(h,delimiter='\t'):
        try: lo=float(r['lower']); hi=float(r['upper']); w=float(r['width_atr']); atr=float(r['atr']); price=float(r['price']); ref=float(r['reference_price']); dist=float(r['distance_atr'])
        except (ValueError,TypeError): continue
        if not all(map(math.isfinite,(lo,hi,w,atr,price,ref,dist))) or atr<=eps: continue
        rows+=1; atrlo=atr-eps; atrhi=atr+eps
        raww=hi-lo; wl=max(0.0,raww-2*eps); wh=raww+2*eps; wlo=wl/atrhi-rounded_feature; whi=wh/atrlo+rounded_feature
        rawd=price-ref; nl=rawd-2*eps; nh=rawd+2*eps; vals=(nl/atrlo,nl/atrhi,nh/atrlo,nh/atrhi); dlo=min(vals)-rounded_feature; dhi=max(vals)+rounded_feature
        rw=max(wlo-w,0.0,w-whi); rd=max(dlo-dist,0.0,dist-dhi); width_max=max(width_max,rw); dist_max=max(dist_max,rd)
        if rw==0: width_ok+=1
        if rd==0: dist_ok+=1
  res[inst]={'rows_checked':rows,'width_atr_within_decimal_rounding_envelope':width_ok,'distance_atr_within_decimal_rounding_envelope':dist_ok,'width_envelope_match_rate':width_ok/rows if rows else None,'distance_envelope_match_rate':dist_ok/rows if rows else None,'max_outside_envelope_width_residual':width_max,'max_outside_envelope_distance_residual':dist_max,'digits_histogram_by_run':digit_counts,'rounding_model':'price/reference/lower/upper/atr serialized to symbol digits; width_atr/distance_atr to 8 decimals'}
obj={'contract':'N05_ATR_FRAME_IDENTITY_CHECK_V1','method':'Checks serialized MasterStructure nodes against source-defined ATR normalization with the declared decimal-rounding envelope; only US500 and DE40 DEV_CERTIFIED node files opened.','result_by_instrument':res,'interpretation':'Arithmetic frame normalization only; it does not imply matching feature distributions across instruments.'}
p=D/'ATR-FRAME-VERIFICATION.json'; p.write_text(json.dumps(obj,sort_keys=True,indent=2)+'\n',encoding='utf-8'); print(json.dumps(res,sort_keys=True)); print(hashlib.sha256(p.read_bytes()).hexdigest())
