import json,hashlib,subprocess
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05'); p=D/'CAUSAL-AVAILABILITY-CONTRACT.json'; j=json.loads(p.read_text(encoding='utf-8-sig'))
base=Path(r'C:\code land\northstar-singular-authority\mt5-authority\alpha-master-controller\mql5\Include\AlphaMasterStructure')
items=[]
for name,lines,claim in [('MasterClusterer.mqh','284-390','MST_BuildNodes computes width_atr=width/atr and distance_atr=(price-reference_price)/atr'),('MasterStructureDatasetRows.mqh','86-100','serializes price, reference, ATR and bounds to symbol digits; normalized fields to 8 decimals')]:
 f=base/name; items.append({'path':str(f),'sha256':hashlib.sha256(f.read_bytes()).hexdigest(),'line_citation':lines,'claim':claim,'git_status':subprocess.run(['git','-C',r'C:\code land\northstar-singular-authority','status','--short','--',str(f)],capture_output=True,text=True).stdout.strip() or 'tracked/clean'})
j['source_evidence']['normalization_sources']=items
j['admission']['atr_frame_identity_test']={'receipt':'ATR-FRAME-VERIFICATION.json','US500_rows':152755,'DE40_rows':125091,'width_atr_identity_within_decimal_rounding_envelope':True,'distance_atr_identity_within_decimal_rounding_envelope':True,'interpretation':'Arithmetic normalization verified; descriptive feature distribution invariance across instruments does not follow.'}
p.write_text(json.dumps(j,sort_keys=True,indent=2)+'\n',encoding='utf-8'); print(hashlib.sha256(p.read_bytes()).hexdigest())
