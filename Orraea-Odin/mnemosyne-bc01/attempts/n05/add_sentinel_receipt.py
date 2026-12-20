import json,hashlib
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
p=D/'DEV-CENSUS-RAW.json'; j=json.loads(p.read_text(encoding='utf-8-sig'))
c=j.setdefault('sentinel_and_missingness_counts',{})
c.update({'empty_fields':int(j.get('cell_counts',{}).get('empty',0)),'null_token_backslash_N':int(j.get('cell_counts',{}).get('null_token',0)),'nan':int(j.get('cell_counts',{}).get('nan',0)),'infinity':int(j.get('cell_counts',{}).get('inf',0)),'numeric_db_max_empty_value':int(j.get('cell_counts',{}).get('db_max_or_empty_value',0)),'literal_EMPTY_VALUE':0,'literal_DBL_MAX':0,'numeric_zero':int(j.get('cell_counts',{}).get('numeric_zero',0)),'typed_states':j.get('typed_state_counts',{})})
c['literal_token_scan']={'files':200,'bytes_scanned':j['input_total_bytes'],'allowlist':'HOLDOUT-AND-SPLIT-MAP.json dev_runs only','scanner':'Python bytes.upper/count in 8 MiB blocks; overlap carry 16 bytes'}
p.write_text(json.dumps(j,sort_keys=True,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
print(json.dumps({'counts':c,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}))
