"""Preparation-only input-only DAG runner. Requires Chief's exact execution grant.

No targets, scorer, training, projection or action execution in this module.
Selected checkpoints/comparison must be specified by Chief before release.
"""
import argparse
import hashlib
import json
import os
import sys
import time
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
UPSTREAM = SOURCE.parent / 'ssa-02'
sys.path.insert(0, str(UPSTREAM))
from common import read, sha, digest, write, jsonl

CHIEF_ROOT = Path('C:/phoenix-data/handoffs/ssa-02-chief-20261011-v01')
CHIEF_ID = '01a0de04-f3a7-7bb0-9dbe-e7e1a38bb339'
PUBLIC_FIELDS = {'id','family','text','entities','source_span','source_status','reference_time'}


def public_input(row):
    from graph_v04 import validate_input
    if not isinstance(row,dict) or set(row)-PUBLIC_FIELDS:
        raise ValueError('NONPUBLIC_OR_UNDECLARED_INPUT_FIELDS')
    validate_input(row)
    row['text'].encode('utf-8',errors='strict')
    return row


def input_rows(path):
    """Strict UTF-8; do not repair punctuation, mojibake, names or offsets."""
    from common import unique
    data=Path(path).read_bytes(); text=data.decode('utf-8',errors='strict')
    rows=[public_input(json.loads(line,object_pairs_hook=unique)) for line in text.splitlines() if line.strip()]
    if not rows or len({r['id'] for r in rows}) != len(rows): raise ValueError('INPUT_IDS')
    return rows


def fidelity(row):
    text=row['text']
    return dict(id=row['id'],characters=len(text),utf8_bytes=len(text.encode('utf-8')),
                utf8_sha256=hashlib.sha256(text.encode('utf-8')).hexdigest(),
                source_span=row.get('source_span',[0,len(text)]),normalization_applied=False,
                replacement_character_count=text.count('\ufffd'))


def json_safe(value):
    if isinstance(value,dict): return {k:json_safe(v) for k,v in value.items()}
    if isinstance(value,(set,frozenset)): return sorted((json_safe(v) for v in value),key=lambda v:json.dumps(v,sort_keys=True))
    if isinstance(value,(list,tuple)): return [json_safe(v) for v in value]
    return value


def verify(manifest_path,grant_path,grant_sha256):
    """Fail closed before opening input bodies, weights or creating output."""
    grant_path=Path(grant_path).resolve()
    if not grant_path.is_relative_to(CHIEF_ROOT.resolve()): raise ValueError('CHIEF_GRANT_LOCATION')
    if sha(grant_path)!=grant_sha256: raise ValueError('CHIEF_GRANT_DIGEST')
    grant=read(grant_path); manifest=read(manifest_path)
    if (grant.get('issuer_thread_id')!=CHIEF_ID or grant.get('status')!='AUTHORIZED_INPUT_ONLY_INFERENCE'
        or grant.get('manifest_sha256')!=sha(manifest_path)
        or grant.get('scope')!='SSA02_FROZEN_QUALIFICATION_INPUT_ONLY'
        or grant.get('reference_access_authorized') is not False
        or grant.get('action_execution_authorized') is not False
        or grant.get('output_root')!=manifest.get('output_root')):
        raise ValueError('CHIEF_GRANT_SCOPE_OR_MANIFEST')
    if manifest.get('status')!='FROZEN_INPUT_ONLY_QUALIFICATION': raise ValueError('MANIFEST_NOT_FROZEN')
    if manifest.get('comparison_resolved') is not True or manifest.get('development_replay_passed') is not True:
        raise ValueError('PRECEDING_GATES_REQUIRED')
    if manifest.get('procedure')!=dict(device='cpu',threads=4,dtype='float32',attention='eager',batch_size=1,retries=0):
        raise ValueError('PROCEDURE_MISMATCH')
    for member in manifest['members']:
        if sha(member['path'])!=member['sha256']: raise ValueError('BOUND_BYTE_MISMATCH:'+member['path'])
    names=[arm['name'] for arm in manifest['arms']]
    if not names or len(set(names))!=len(names) or any(Path(n).name!=n or n in ('.','..') for n in names):
        raise ValueError('ARM_IDENTITIES')
    for arm in manifest['arms']:
        if arm['kind'] not in ('R1','R2') or sha(arm['checkpoint'])!=arm['checkpoint_sha256']:
            raise ValueError('CHECKPOINT_IDENTITY')
    if sha(manifest['inputs']['path'])!=manifest['inputs']['sha256']: raise ValueError('INPUT_FILE_IDENTITY')
    if Path(manifest['output_root']).exists(): raise ValueError('OUTPUT_ROOT_EXISTS')
    return manifest


def run(manifest_path,grant_path,grant_sha256):
    manifest=verify(manifest_path,grant_path,grant_sha256)
    rows=input_rows(manifest['inputs']['path']); root=Path(manifest['output_root']); root.mkdir(parents=True,exist_ok=False)
    write(root/'ATTEMPT.json',dict(status='STARTED',manifest_sha256=sha(manifest_path),grant_sha256=grant_sha256,
          ordered_ids=[r['id'] for r in rows],references_loaded=False,action_execution=False))
    started=time.perf_counter(); receipt=dict(status='STARTED',arms=[],references_loaded=False,action_execution=False)
    try:
        os.environ.update(HF_HUB_OFFLINE='1',TRANSFORMERS_OFFLINE='1',TOKENIZERS_PARALLELISM='false')
        import torch
        from transformers import AutoTokenizer,AutoModelForMaskedLM
        from dag_readout_v04 import Readout,token_record,decode,unresolved_graph
        torch.set_num_threads(4); torch.use_deterministic_algorithms(True)
        tokenizer=AutoTokenizer.from_pretrained(manifest['model_path'],local_files_only=True,trust_remote_code=True)
        records=[]
        for row in rows:
            try: records.append(token_record(tokenizer,row))
            except ValueError as error:
                if str(error)!='OVERLENGTH_NO_TRUNCATION': raise
                records.append(None)
        wrapper,info=AutoModelForMaskedLM.from_pretrained(manifest['model_path'],local_files_only=True,
            trust_remote_code=True,dtype=torch.float32,attn_implementation='eager',output_loading_info=True)
        if info['missing_keys'] or info['unexpected_keys'] or info['mismatched_keys']: raise ValueError('MODEL_LOADING_KEYS')
        backbone=wrapper.lfm2.eval().requires_grad_(False); features=[]
        with torch.no_grad():
            for record in records:
                if record is None: features.append(None); continue
                encoded={k:torch.tensor([v]) for k,v in record['encoded'].items()}
                features.append(backbone(**encoded,use_cache=False).last_hidden_state[0].clone())
        del wrapper,backbone
        jsonl(root/'SOURCE-FIDELITY.jsonl',(fidelity(row) for row in rows))
        write(root/'MODEL-CONTACT.json',dict(load_info=json_safe(info),rows=len(rows),GPU_used=False,
              public_text_and_clock_only=True,targets_loaded=False,maximum_tokens=max((len(r['offsets']) for r in records if r),default=0)))
        for arm in manifest['arms']:
            head=Readout(arm['kind']); head.load_state_dict(torch.load(arm['checkpoint'],map_location='cpu',weights_only=True),strict=True); head.eval()
            with torch.no_grad():
                predictions=[unresolved_graph(row,'OVER_CAPACITY') if record is None else decode(head,hidden,record)
                             for row,record,hidden in zip(rows,records,features)]
            path=root/(arm['name']+'.PREDICTIONS.jsonl'); jsonl(path,predictions)
            receipt['arms'].append(dict(name=arm['name'],path=str(path),sha256=sha(path),rows=len(predictions),
                                       checkpoint_sha256=arm['checkpoint_sha256']))
        write(root/'PREDICTION-COMMIT.json',dict(status='ALL_NAMED_ARMS_COMMITTED',arms=receipt['arms'],
              ordered_ids=[r['id'] for r in rows],input_sha256=manifest['inputs']['sha256'],manifest_sha256=sha(manifest_path),
              references_loaded=False,operational_targets_loaded=False,reference_release_authorized=False))
        receipt['status']='PASS'
    except Exception as error:
        import traceback
        receipt.update(status='FAIL',error=repr(error),traceback=traceback.format_exc())
    receipt['seconds']=time.perf_counter()-started; write(root/'RECEIPT.json',receipt)
    if receipt['status']!='PASS': raise RuntimeError(receipt['error'])


if __name__=='__main__':
    parser=argparse.ArgumentParser(); parser.add_argument('manifest',type=Path); parser.add_argument('chief_grant',type=Path)
    parser.add_argument('chief_grant_sha256'); args=parser.parse_args(); run(args.manifest,args.chief_grant,args.chief_grant_sha256)
