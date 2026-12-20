"""Create-only, precontact closure freeze for SSA-02 Phase 2 inference v04."""
from __future__ import annotations
import ast
import concurrent.futures
import hashlib
import importlib.metadata
import json
import os
import platform
import sys
import time
from pathlib import Path

PREP=Path(r'C:\code land\clean-rust\experiments\ssa-02-qualification').resolve()
UPSTREAM=Path(r'C:\code land\clean-rust\experiments\ssa-02').resolve()
CHALLENGE=Path(r'C:\phoenix-data\challenges\ssa-02-phase2-20261012-v07').resolve()
CHIEF=Path(r'C:\phoenix-data\handoffs\ssa-02-phase2-chief-20261012-v01').resolve()
FREEZE=Path(r'C:\phoenix-data\challenges\ssa-02-chief-20261012-v01\custody\inference-freeze-v04').resolve()
MANIFEST=CHIEF/'inference-manifest-v04.json'
INPUTS=CHALLENGE/'public/inputs.jsonl'
INPUT_MANIFEST=CHALLENGE/'protocol/INPUT-MANIFEST-V01.json'
ARM_MANIFEST=CHALLENGE/'protocol/arm-manifest.json'
PROTOCOL=CHALLENGE/'protocol/QUALIFICATION-PROTOCOL-V02.md'
CHALLENGE_MANIFEST=CHALLENGE/'CUSTODY-MANIFEST.json'
CHALLENGE_VERIFY=Path(r'C:\phoenix-data\engineering\ssa-02-phase2-preparation-v01\CHALLENGE-CUSTODY-VERIFY-RECEIPT-V01.json')
UNIT_TEST_RECEIPT=Path(r'C:\phoenix-data\engineering\ssa-02-phase2-preparation-v01\INFERENCE-UNIT-TEST-RECEIPT-V02.json')
EVALUATOR=Path(r'C:\phoenix-data\engineering\ssa-02-production-evaluator-v04-20261012').resolve()
EVALUATOR_VERIFY=Path(r'C:\phoenix-data\engineering\ssa-02-phase2-preparation-v01\EVALUATOR-VERIFY-RECEIPT-V01.json')
DEVELOPMENT=Path(r'C:\phoenix-target-overgraph\ssa-02-20261011-v01')
CHIEF_OLD=Path(r'C:\phoenix-data\challenges\ssa-02-chief-20261011-v01')
MODEL=Path(r'D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M').resolve()
HF_MODULES=Path(r'C:\Users\shuga\.cache\huggingface\modules').resolve()
PYTHON=Path(sys.executable).resolve()
PYTHON_ROOT=PYTHON.parent
OUTPUT_ROOT=Path(r'C:\phoenix-target-overgraph\ssa-02-phase2-20261012-v07\qualification-run-v01').resolve()
EXPECTED_INPUT='8078e19a672634f317b612b971b4eb954c37ed61bfbb1794da91e9f7655556ec'
EXPECTED_PROTOCOL='7a64a127da197c4e46a604760fb539840eed0f6799f8117479d1dfa765cb9f97'
EXPECTED_ARMS=[
 {'name':'R1-seed-211','kind':'R1','checkpoint':(DEVELOPMENT/'matched-development-v03/R1-seed-211/HEAD.pt').as_posix(),'checkpoint_sha256':'730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad'},
 {'name':'R2-seed-211','kind':'R2','checkpoint':(DEVELOPMENT/'matched-development-v03/R2-seed-211/HEAD.pt').as_posix(),'checkpoint_sha256':'4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749'},
]


def canonical(value):
 return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode('utf-8')

def sha_bytes(data): return hashlib.sha256(data).hexdigest()
def sha_file(path):
 h=hashlib.sha256()
 with Path(path).open('rb',buffering=0) as f:
  for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
 return h.hexdigest()
def member(path):
 path=Path(path).resolve()
 if not path.is_file() or is_reparse(path):raise RuntimeError('MISSING_OR_LINKED:'+str(path))
 return {'path':str(path),'sha256':sha_file(path),'bytes':path.stat().st_size}
def is_reparse(path):
 st=path.stat(follow_symlinks=False)
 return path.is_symlink() or bool(getattr(st,'st_file_attributes',0)&0x400)
def walk_files(root):
 root=Path(root).resolve()
 if not root.is_dir() or is_reparse(root):raise RuntimeError('INVALID_ROOT:'+str(root))
 result=[]
 for directory,dirs,names in os.walk(root,followlinks=False):
  base=Path(directory);kept=[]
  for name in dirs:
   p=base/name
   if is_reparse(p):raise RuntimeError('REPARSE_DIR:'+str(p))
   kept.append(name)
  dirs[:]=kept
  for name in names:
   p=base/name
   if is_reparse(p):raise RuntimeError('REPARSE_FILE:'+str(p))
   result.append(p.resolve())
 return result
def source_imports(path):
 tree=ast.parse(path.read_text(encoding='utf-8'),filename=str(path)); names=set(); dynamic=[]
 for node in ast.walk(tree):
  if isinstance(node,ast.Import):names.update(a.name.split('.',1)[0] for a in node.names)
  elif isinstance(node,ast.ImportFrom) and node.module:names.add(node.module.split('.',1)[0])
  if isinstance(node,ast.Call) and isinstance(node.func,ast.Name) and node.func.id in {'__import__','eval','exec'}:dynamic.append((node.lineno,node.func.id))
  if isinstance(node,ast.Call) and isinstance(node.func,ast.Attribute) and node.func.attr=='import_module':dynamic.append((node.lineno,'import_module'))
 return names,dynamic
def local_closure():
 available={p.stem:p for p in UPSTREAM.glob('*.py')}
 start=PREP/'infer_dag_v04.py'; pending=[start]; reached={}; dynamic=[]
 while pending:
  path=pending.pop(); name=path.stem
  if name in reached:continue
  reached[name]=path
  imports,dyn=source_imports(path);dynamic.extend({'path':str(path),'line':line,'call':call} for line,call in dyn)
  for module in imports:
   if module in available and module not in reached:pending.append(available[module])
 if 'infer' in reached or any('train' in name.casefold() for name in reached):raise RuntimeError('FORBIDDEN_LOCAL_MODULE:'+str(sorted(reached)))
 if dynamic:raise RuntimeError('DYNAMIC_IMPORT:'+str(dynamic))
 return reached,dynamic

def verify_challenge():
 doc=json.loads(CHALLENGE_MANIFEST.read_text(encoding='utf-8'))
 if doc.get('schema')!='SSA02_PHASE2_CHALLENGE_CUSTODY_MANIFEST_V01' or doc.get('challenge_id')!='ssa-02-phase2-20261012-v07':raise RuntimeError('CHALLENGE_ID')
 if doc.get('status')!='PREPARATION_CUSTODY_SEALED_NO_EXECUTION_GRANTS' or doc.get('input_sha256')!=EXPECTED_INPUT:raise RuntimeError('CHALLENGE_STATUS_OR_INPUT')
 expected={item['path']:item for item in doc['files']}
 actual={p.relative_to(CHALLENGE).as_posix():p for p in walk_files(CHALLENGE) if p!=CHALLENGE_MANIFEST.resolve()}
 if set(actual)!=set(expected):raise RuntimeError('CHALLENGE_MEMBER_SET')
 for rel,path in actual.items():
  item=expected[rel]
  if path.stat().st_size!=item['bytes'] or sha_file(path)!=item['sha256']:raise RuntimeError('CHALLENGE_MEMBER_HASH:'+rel)
 if sha_file(INPUTS)!=EXPECTED_INPUT:raise RuntimeError('INPUT_BYTES')
 rows=[json.loads(line) for line in INPUTS.read_text(encoding='utf-8').splitlines() if line.strip()]
 if len(rows)!=200 or any(set(row)!={'id','text','entities','completeness','source_status','reference_time'} for row in rows):raise RuntimeError('PUBLIC_INPUT_SCHEMA')
 if len({row['id'] for row in rows})!=200 or [row['id'] for row in rows]!=sorted(row['id'] for row in rows):raise RuntimeError('PUBLIC_ID_ORDER')
 report=json.loads(CHALLENGE_VERIFY.read_text(encoding='utf-8'))
 if report.get('status')!='PASS' or report.get('manifest_sha256')!=sha_file(CHALLENGE_MANIFEST):raise RuntimeError('CHALLENGE_INDEPENDENT_RECEIPT')
 return doc,rows

def verify_evaluator():
 src=EVALUATOR/'SOURCE-MANIFEST.json';delivery=EVALUATOR/'DELIVERY-MANIFEST.json';rehearsal=EVALUATOR/'runs/REHEARSAL-RECEIPT.json'
 audit=json.loads(EVALUATOR_VERIFY.read_text(encoding='utf-8'))
 if (audit.get('status')!='PASS' or audit.get('source_manifest_sha256')!=sha_file(src)
     or audit.get('delivery_manifest_sha256')!=sha_file(delivery)
     or audit.get('rehearsal_receipt_sha256')!=sha_file(rehearsal)
     or audit.get('protected_or_real_challenge_contact') is not False
     or audit.get('grants_issued') is not False):raise RuntimeError('EVALUATOR_INDEPENDENT_AUDIT')
 if sha_file(src)!='196659425f0d32e79edeabbd22ba5213581eecd9129db1d4cd914d57f1870306':raise RuntimeError('EVALUATOR_SOURCE_ID')
 if sha_file(rehearsal)!='cb63c1bfd29f0ca8ab205c3f648d21533a98c1df0a83f1d74a73ef370cc20699':raise RuntimeError('EVALUATOR_REHEARSAL_ID')
 d=json.loads(delivery.read_text(encoding='utf-8'))
 if d.get('status')!='PREPARATION_SYNTHETIC_ONLY_NOT_AUTHORIZED' or d.get('grants_issued') is not False:raise RuntimeError('EVALUATOR_DELIVERY_STATUS')
 return [src,delivery,rehearsal,EVALUATOR_VERIFY]

def validate_history():
 evidence={
  'comparison_ruling':PREP/'COMPARISON-RULING-v01.md',
  'development_replay_receipt':CHIEF_OLD/'custody/development-replay-v01/REPLAY-RECEIPT-v03.json',
  'abi_approval_event':CHIEF_OLD/'custody/ABI-APPROVAL-EVENT-v01.json',
  'abi_source':UPSTREAM/'graph_v04.py',
  'r1_checkpoint':DEVELOPMENT/'matched-development-v03/R1-seed-211/HEAD.pt',
  'r1_checkpoint_receipt':DEVELOPMENT/'matched-development-v03/R1-seed-211/RECEIPT.json',
  'r2_checkpoint':DEVELOPMENT/'matched-development-v03/R2-seed-211/HEAD.pt',
  'r2_checkpoint_receipt':DEVELOPMENT/'matched-development-v03/R2-seed-211/RECEIPT.json',
 }
 expected={'comparison_ruling':'23e61dd2273ecdcda1511beaa702cf554744c006f2971f5eb3526aa88891a492',
  'development_replay_receipt':'16a4bce4f9a6ebba1c6088446f960a2712160027ee684bc6e90e84c20941cb85',
  'abi_source':'49c0d43992caa249ac7406246a50692124796b15838d67f79ef0eea57561e62f',
  'r1_checkpoint':'730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad',
  'r2_checkpoint':'4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749'}
 rows=[]
 for name,path in evidence.items():
  row=member(path)
  if name in expected and row['sha256']!=expected[name]:raise RuntimeError('HISTORICAL_IDENTITY:'+name)
  rows.append(row)
 replay=json.loads(evidence['development_replay_receipt'].read_text(encoding='utf-8'))
 if replay.get('verdict')!='PASS' or replay.get('qualification_contact') is not False or replay.get('protected_evaluation_opened') is not False:raise RuntimeError('DEVELOPMENT_REPLAY_STATE')
 event=json.loads(evidence['abi_approval_event'].read_text(encoding='utf-8'))['event']
 if event.get('event')!='sha256:16ed2c46ccae8084a0bc80224c587d593fe94ceff42057d9ed924750f77113e6':raise RuntimeError('ABI_EVENT')
 if sha_file(evidence['abi_source'])!='49c0d43992caa249ac7406246a50692124796b15838d67f79ef0eea57561e62f':raise RuntimeError('ABI_SOURCE')
 for arm in EXPECTED_ARMS:
  receipt=json.loads(Path(arm['checkpoint']).with_name('RECEIPT.json').read_text(encoding='utf-8'))
  if receipt.get('checkpoint_sha256')!=arm['checkpoint_sha256']:raise RuntimeError('CHECKPOINT_RECEIPT:'+arm['name'])
 return rows,event

def add_tree(collected,root,label,groups):
 paths=walk_files(root); print(f'INVENTORY {label}: {len(paths)} files',flush=True)
 started=time.monotonic(); done=0; total=0
 with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
  futures={pool.submit(member,p):p for p in paths}
  for future in concurrent.futures.as_completed(futures):
   row=future.result();key=row['path'].casefold()
   if key in collected and collected[key]['sha256']!=row['sha256']:raise RuntimeError('DUPLICATE_MEMBER:'+row['path'])
   collected[key]=row;done+=1;total+=row['bytes']
   if done%3000==0:print(f'  hashed {done}/{len(paths)}',flush=True)
 print(f'  {label} complete bytes={total} seconds={time.monotonic()-started:.1f}',flush=True)
 groups.append({'name':label,'path':str(Path(root).resolve()),'files':len(paths),'bytes':total})

def main():
 if FREEZE.exists() or MANIFEST.exists():raise SystemExit('REFUSE_EXISTING_FREEZE_OR_MANIFEST')
 if OUTPUT_ROOT.exists():raise SystemExit('REFUSE_EXISTING_OUTPUT_ROOT')
 if sys.version_info[:2]!=(3,13) or sys.flags.isolated!=1 or sys.flags.dont_write_bytecode!=1:raise RuntimeError('REQUIRED_PYTHON_FLAGS')
 expected_cache=str(OUTPUT_ROOT/'.pycache')
 if sys.pycache_prefix!=expected_cache:raise RuntimeError('PYTHON_CACHE_PREFIX_MISMATCH:'+str(sys.pycache_prefix))
 challenge,rows=verify_challenge(); evaluator_members=verify_evaluator(); history,event=validate_history(); reached,dynamic=local_closure()
 test_receipt=json.loads(UNIT_TEST_RECEIPT.read_text(encoding='utf-8'))
 if (test_receipt.get('status')!='PASS' or test_receipt.get('tests_passed')!=11
     or test_receipt.get('runner_sha256')!=sha_file(PREP/'infer_dag_v04.py')
     or test_receipt.get('test_sha256')!=sha_file(PREP/'test_input_only_v04.py')
     or test_receipt.get('model_contact') is not False or test_receipt.get('grants_issued') is not False):
  raise RuntimeError('INPUT_RUNNER_TEST_RECEIPT')
 if sha_file(INPUT_MANIFEST)!= 'e73c75ec1506c7eb1177e8bfa9c146f9d7d707f9567f92eaa58db9d851f9c40d':raise RuntimeError('INPUT_MANIFEST_ID')
 arm_doc=json.loads(ARM_MANIFEST.read_text(encoding='utf-8'))
 if [x.get('name') for x in arm_doc.get('arms',[])]!=[x['name'] for x in EXPECTED_ARMS]:raise RuntimeError('ARM_MANIFEST')
 protocol_sha=sha_file(PROTOCOL)
 if protocol_sha!=EXPECTED_PROTOCOL:raise RuntimeError('PROTOCOL_ID')
 collected={};groups=[]
 for path in reached.values():
  row=member(path);collected[row['path'].casefold()]=row
 history_paths=[Path(row['path']) for row in history]
 history_paths += [PREP/'infer_dag_v04.py',PREP/'test_input_only_v04.py',PREP/'freeze_inference_v04.py',UNIT_TEST_RECEIPT,CHALLENGE_VERIFY,
                   Path(r'C:\phoenix-data\engineering\ssa-02-phase2-preparation-v01\verify_challenge_custody_v01.py'),
                   EVALUATOR_VERIFY,
                   Path(r'C:\phoenix-data\engineering\ssa-02-phase2-preparation-v01\verify_evaluator_delivery_v01.py')]
 history_paths += evaluator_members
 for path in history_paths:
  row=member(path);collected[row['path'].casefold()]=row
 for root,label in ((MODEL,'model_tokenizer'),(HF_MODULES,'transformers_dynamic_cache'),(PYTHON_ROOT,'complete_python_runtime')):
  add_tree(collected,root,label,groups)
 FREEZE.mkdir(parents=True,exist_ok=False);CHIEF.mkdir(parents=True,exist_ok=True)
 inventory=FREEZE/'CLOSURE-MEMBERS-v04.jsonl'
 members=sorted(collected.values(),key=lambda x:x['path'].casefold())
 with inventory.open('xb') as f:
  for row in members:f.write(canonical(row)+b'\n')
  f.flush();os.fsync(f.fileno())
 inventory_member=member(inventory)
 inputs_member=member(INPUTS);input_manifest_member=member(INPUT_MANIFEST);arm_member=member(ARM_MANIFEST);protocol_member=member(PROTOCOL);challenge_member=member(CHALLENGE_MANIFEST)
 challenge_receipt=member(CHALLENGE_VERIFY);evaluator_receipt=member(EVALUATOR_VERIFY)
 receipt={
  'schema':'SSA02_INFERENCE_CLOSURE_AUDIT_V04','status':'PASS_PRECONTACT_CLOSURE',
  'challenge_id':challenge['challenge_id'],'challenge_manifest_sha256':challenge_member['sha256'],
  'challenge_custody_verification_receipt_sha256':challenge_receipt['sha256'],
  'qualification_input_contact':False,'qualification_reference_contact':False,'model_contact':False,'tokenizer_contact':False,'grants_issued':False,
  'local_source_modules':[{'name':n,'path':str(p),'sha256':sha_file(p),'bytes':p.stat().st_size} for n,p in sorted(reached.items())],
  'dynamic_import_sites':dynamic,'complete_membership_roots':[{'path':str(MODEL),'scope':'all descendants'},{'path':str(HF_MODULES),'scope':'all descendants'},{'path':str(PYTHON_ROOT),'scope':'all descendants'}],
  'member_inventory_path':str(inventory),'member_inventory_sha256':sha_file(inventory),'member_count':len(members),'member_bytes':sum(x['bytes'] for x in members),
  'root_inventory':groups,'selected_arms':EXPECTED_ARMS,'development_replay_receipt_sha256':next(x['sha256'] for x in history if Path(x['path'])==CHIEF_OLD/'custody/development-replay-v01/REPLAY-RECEIPT-v03.json'),
  'comparison_ruling_sha256':next(x['sha256'] for x in history if Path(x['path'])==PREP/'COMPARISON-RULING-v01.md'),
  'semantic_abi':{'version':'SSA_SEMANTIC_GRAPH_0_2_AMENDMENT_2','approval_event':'sha256:16ed2c46ccae8084a0bc80224c587d593fe94ceff42057d9ed924750f77113e6','approval_seal':'sha256:3aea3e7437abeeae40cc012dfce9f289c775e2f606a73550c92a41fbedbf5d4e','source_sha256':'49c0d43992caa249ac7406246a50692124796b15838d67f79ef0eea57561e62f'},
  'evaluator':{'source_manifest_sha256':sha_file(EVALUATOR/'SOURCE-MANIFEST.json'),'delivery_manifest_sha256':sha_file(EVALUATOR/'DELIVERY-MANIFEST.json'),'synthetic_rehearsal_sha256':sha_file(EVALUATOR/'runs/REHEARSAL-RECEIPT.json'),'independent_verification_receipt_sha256':evaluator_receipt['sha256']},
  'input':{'path':str(INPUTS),'sha256':inputs_member['sha256'],'bytes':inputs_member['bytes'],'rows':len(rows),'fields':sorted(rows[0]),'classification':'PUBLIC_OBSERVATION_ONLY'},
  'protocol_sha256':protocol_sha,'procedure':{'device':'cpu','threads':4,'dtype':'float32','attention':'eager','batch_size':1,'retries':0,'deterministic_algorithms':True,'offline_model_loading':True,'python_flags':['-I','-B','-X','pycache_prefix='+expected_cache]},
  'runtime':{'python':sys.version,'executable':str(PYTHON),'platform':platform.platform(),'machine':platform.machine(),'processor':platform.processor(),'cwd':str(PREP),'sys_path':[str(UPSTREAM)]+[str(Path(x).resolve()) for x in sys.path if Path(x or os.getcwd()).resolve()!=PREP],'pythonpath':os.environ.get('PYTHONPATH'),'pythonhome':os.environ.get('PYTHONHOME'),'pythonuserbase':os.environ.get('PYTHONUSERBASE'),'path_sha256':sha_bytes((os.environ.get('PATH') or '').encode('utf-8')),'pycache_prefix':sys.pycache_prefix,'isolated':int(sys.flags.isolated),'dont_write_bytecode':int(sys.flags.dont_write_bytecode)},
 }
 receipt_path=FREEZE/'CLOSURE-RECEIPT-v04.json';data=canonical(receipt)+b'\n'
 with receipt_path.open('xb') as f:f.write(data);f.flush();os.fsync(f.fileno())
 receipt_member=member(receipt_path)
 # Exact supplements are the only files outside the inventoried executable/evidence closure.
 supplements=[receipt_member,inputs_member,input_manifest_member,arm_member,protocol_member,challenge_member,inventory_member]
 all_members=sorted(members+supplements,key=lambda x:x['path'].casefold())
 manifest={
  'schema':'SSA02_PHASE2_INPUT_ONLY_INFERENCE_MANIFEST_V04','status':'FROZEN_PHASE2_INPUT_ONLY_QUALIFICATION_V04',
  'challenge_id':challenge['challenge_id'],'challenge_root':'sha256:'+challenge_member['sha256'],'challenge_manifest_sha256':challenge_member['sha256'],'challenge_manifest_member':challenge_member,
  'inputs':{**inputs_member,'rows':200,'families':50,'classification':'PUBLIC_OBSERVATION_ONLY'},
  'input_manifest_member':input_manifest_member,'input_manifest':{'schema':'SSA02_PHASE2_INPUT_MANIFEST_V01','input_path':str(INPUTS),'input_sha256':inputs_member['sha256'],'input_bytes':inputs_member['bytes'],'rows':200,'classification':'PUBLIC_OBSERVATION_ONLY','fields':sorted(rows[0]),'group_fields_present':False},
  'arm_manifest_member':arm_member,'protocol_member':protocol_member,'protocol_sha256':protocol_sha,
  'arms':EXPECTED_ARMS,'model_path':str(MODEL),'hf_modules_cache':str(HF_MODULES),'output_root':str(OUTPUT_ROOT),
  'procedure':{'device':'cpu','threads':4,'dtype':'float32','attention':'eager','batch_size':1,'retries':0,'deterministic_algorithms':True,'offline_model_loading':True,'python_flags':['-I','-B','-X','pycache_prefix='+expected_cache]},
  'runtime':receipt['runtime'],'semantic_abi':receipt['semantic_abi'],
  'closure':{'status':'PASS_PRECONTACT_CLOSURE','members_path':str(inventory),'members_sha256':inventory_member['sha256'],'membership_roots':[str(MODEL),str(HF_MODULES),str(PYTHON_ROOT)],'receipt_member':receipt_member,'inventory_member':inventory_member},
  'development_replay_passed':True,'comparison_resolved':True,'semantic_abi_approved':True,'inference_closure_passed':True,'challenge_authoring_passed':True,'challenge_adjudication_passed':True,'reference_firewall_passed':True,
  'reference_access_authorized':False,'model_contact_authorized':False,'action_execution_authorized':False,'closed_original_challenge_dependency':False,'grant_issued':False,
  'expected_outputs':['ATTEMPT.json','SOURCE-FIDELITY.jsonl','MODEL-CONTACT.json','R1-seed-211.PREDICTIONS.jsonl','R2-seed-211.PREDICTIONS.jsonl','PREDICTION-COMMIT.json','RECEIPT.json'],
  'members':all_members,
 }
 manifest_data=json.dumps(manifest,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode('utf-8')+b'\n'
 with MANIFEST.open('xb') as f:f.write(manifest_data);f.flush();os.fsync(f.fileno())
 print('INFERENCE_FREEZE_V04_PASS_PRECONTACT',flush=True)
 print('members='+str(len(all_members))+' bytes='+str(sum(x['bytes'] for x in all_members)),flush=True)
 print('challenge_root=sha256:'+challenge_member['sha256'],flush=True)
 print('manifest='+str(MANIFEST)+' sha256='+sha_bytes(manifest_data),flush=True)
 print('receipt='+str(receipt_path)+' sha256='+sha_bytes(data),flush=True)

if __name__=='__main__':main()

