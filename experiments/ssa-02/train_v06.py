"""Matched full-DAG development fits; requires frozen, verified prefit bytes."""
import argparse
import hashlib
import json
import os
import random
import time
import traceback
from pathlib import Path
from common import MODEL, PACKAGE, REVISION, SOURCE, digest, jsonl, lines, read, sha, write

CHIEF_ROOT = Path('C:/phoenix-data/handoffs/ssa-02-chief-20261011-v01')
CHIEF_THREAD = '01a0de04-f3a7-7bb0-9dbe-e7e1a38bb339'


def has_current_proposal(graph):
    """Membership means at least one approved current proposal, not all-current."""
    from graph_v04 import current_proposals
    return bool(current_proposals(graph))


def verify_authorization(binding_path, binding, authorization_path, expected_sha256):
    """Separate Chief-issued receipt; a prefit's own flag never grants contact.

    Pin expected_sha256 from Chief's trusted review message. This is procedural
    custody enforcement, not a cryptographic signature or filesystem ACL claim.
    """
    if not authorization_path or not expected_sha256:
        raise ValueError('CHIEF_EXACT_BINDING_AUTHORIZATION_REQUIRED')
    authorization_path = Path(authorization_path).resolve()
    if not authorization_path.is_relative_to(CHIEF_ROOT.resolve()):
        raise ValueError('CHIEF_RECEIPT_LOCATION_REQUIRED')
    if sha(authorization_path) != expected_sha256:
        raise ValueError('CHIEF_RECEIPT_DIGEST_MISMATCH')
    grant = read(authorization_path)
    conditions = (
        grant.get('issuer_thread_id') == CHIEF_THREAD,
        grant.get('status') == 'APPROVED_MATCHED_DEVELOPMENT_CONTACT',
        grant.get('scope') == 'SSA02_R1_R2_DEVELOPMENT_ONLY',
        grant.get('binding_sha256') == sha(binding_path),
        grant.get('protocol_sha256') == digest(binding['protocol']),
        Path(grant.get('output_root','')).resolve() == Path(binding['output_root']).resolve(),
        grant.get('qualification_authorized') is False,
        grant.get('execution_authorized') is False,
        grant.get('library_workspace_id') == 'ssa-02-chief-20261011-v01',
    )
    seal = grant.get('library_seal_sha256','')
    if not all(conditions) or len(seal) != 64 or any(c not in '0123456789abcdef' for c in seal):
        raise ValueError('CHIEF_RECEIPT_SCOPE_OR_BINDING_MISMATCH')
    return grant


def json_safe(value):
    """Lossless loader metadata normalization; never modifies learned inputs."""
    if isinstance(value, dict): return {k:json_safe(v) for k,v in value.items()}
    if isinstance(value, (set, frozenset)): return sorted((json_safe(v) for v in value), key=lambda v:json.dumps(v,sort_keys=True))
    if isinstance(value, (list, tuple)): return [json_safe(v) for v in value]
    return value


def content_key(graph):
    return digest(sorted((dict(relation=c['relation'], arguments=c['arguments'], value=c['value'])
                          for c in graph['contents']), key=digest))


def contrasts(rows, refs, fit, pairs):
    indexes = {r['id']: i for i,r in enumerate(rows)}; allowed = set(fit); positive = {}; negative = {}
    for specification in pairs:
        a,b = (indexes[k] for k in specification['ids'])
        if not {a,b} <= allowed: continue
        same = content_key(refs[a]) == content_key(refs[b])
        for x,y in ((a,b),(b,a)):
            if same and specification['kind'] in ('OPERATOR','SEMANTIC_INTERVENTION'):
                positive.setdefault(x,y)
            elif not same and specification['kind'] in ('RELATION','ROLE'):
                negative.setdefault(x,y)
    return positive,negative


def verify_binding(path, authorization_path, authorization_sha256):
    binding = read(path)
    if binding.get('status') != 'FROZEN_PREFIT_AWAITING_CHIEF': raise ValueError('PREFIT_REQUIRED')
    verify_authorization(path, binding, authorization_path, authorization_sha256)
    for group in ('source','runtime','model','corpus'):
        for member in binding[group]:
            assert sha(member['path']) == member['sha256'], member['path']
    for key in ('orders','tests','engine','typed_regression'):
        assert sha(binding[key]['path']) == binding[key]['sha256'], binding[key]['path']
    assert sha(binding['chief_review']['path']) == binding['chief_review']['sha256']
    return binding


def run(prefit, authorization_path, authorization_sha256):
    binding = verify_binding(prefit, authorization_path, authorization_sha256); protocol = binding['protocol']
    root = Path(binding['output_root']); root.mkdir(parents=True,exist_ok=False)
    write(root / 'PROSPECTIVE-PROTOCOL.json',dict(**protocol,prefit_path=str(prefit),prefit_sha256=sha(prefit),
        chief_authorization_path=str(authorization_path),chief_authorization_sha256=authorization_sha256))
    receipt = dict(status='STARTED',arms=[]); started=time.perf_counter()
    os.environ.update(HF_HUB_OFFLINE='1',TRANSFORMERS_OFFLINE='1',TOKENIZERS_PARALLELISM='false')
    try:
        import torch
        import transformers
        from transformers import AutoModelForMaskedLM, AutoTokenizer
        from dag_readout_v04 import Readout, token_record, loss, decode, KINDS
        from score_v04 import case,aggregate
        from pairs_v04 import families,pair
        from graph_v04 import signatures
        torch.set_num_threads(protocol['threads']); torch.use_deterministic_algorithms(True)
        corpus=Path(binding['corpus_root']); rows=list(lines(corpus/'INPUTS.jsonl')); refs=list(lines(corpus/'REFERENCES.jsonl'))
        split=read(corpus/'SPLIT.json'); pairs=list(lines(corpus/'PAIRS.jsonl'))
        fit=[i for i,r in enumerate(rows) if split[r['id']]=='TRAIN_FIT']
        val=[i for i,r in enumerate(rows) if split[r['id']]=='TRAIN_VAL']
        assert len(rows)==len(refs) and all(r['id']==g['input_id'] for r,g in zip(rows,refs))
        tokenizer=AutoTokenizer.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True)
        records=[token_record(tokenizer,r,g) for r,g in zip(rows,refs)]
        write(root/'TOKEN-CAPACITY.json',dict(status='PASS',rows=len(records),
              maximum_tokens=max(len(r['offsets']) for r in records),truncation=False,
              input_ids_order_sha256=digest([r['encoded']['input_ids'] for r in records])))
        wrapper,info=AutoModelForMaskedLM.from_pretrained(MODEL,local_files_only=True,trust_remote_code=True,
            attn_implementation='eager',dtype=torch.float32,output_loading_info=True)
        assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'],info
        backbone=wrapper.lfm2.eval().requires_grad_(False); features=[]; cache_start=time.perf_counter()
        with torch.no_grad():
            for i,record in enumerate(records):
                encoded={k:torch.tensor([v]) for k,v in record['encoded'].items()}
                features.append(backbone(**encoded,use_cache=False).last_hidden_state[0].clone())
                if (i+1)%50==0: print('CACHE',i+1,'/',len(records),flush=True)
        cache_seconds=time.perf_counter()-cache_start; del wrapper,backbone
        torch.save(features,root/'FROZEN-FEATURES.pt')
        write(root/'FEATURE-RECEIPT.json',dict(status='PASS',rows=len(rows),seconds=cache_seconds,
              cache_sha256=sha(root/'FROZEN-FEATURES.pt'),load_info=json_safe(info),model_revision=REVISION,
              GPU_used=False,feature_bytes=sum(x.numel()*x.element_size() for x in features),
              model_input='public text and explicit public reference clock only',no_targets_in_encoder=True))
        positives,negatives=contrasts(rows,refs,fit,pairs)
        write(root/'CONTRASTS.json',dict(positive=positives,negative=negatives,fit_only=True))
        def content_embedding(output,record):
            mask=torch.tensor([[v==KINDS.index('CONTENT') for v in t['kind']] for t in record['targets']])
            return output['node_embeddings'][mask].mean(0)
        def operator_distribution(output):
            return torch.cat([output[k].softmax(-1).flatten() for k in
                              ('operator','operator_time','proposition_time','endorsement','source_authority','ref_status','ref_entity')])
        def audit(predictions,indexes):
            scored=[case(rows[i],refs[i],predictions[i]) for i in indexes]
            summary=aggregate(scored); summary['family']=families([rows[i] for i in indexes],scored)
            summary['slices']={}
            for name,predicate in (
                ('goal',lambda g:any(o['type']=='GOAL' for o in g['operators'])),
                ('noncurrent',lambda g:any(o['type'] in ('REPORT','QUOTE','HYPOTHETICAL','UNCERTAIN','EXPLICIT_UNKNOWN','NOT_STATED','INSUFFICIENT_EVIDENCE')
                                         or o['proposition_time']=='PAST' for o in g['operators'])),
                ('has_current_proposal',has_current_proposal),
                ('conjunction',lambda g:bool(g['groups']))):
                summary['slices'][name]=aggregate(s for i,s in zip(indexes,scored) if predicate(refs[i]))
            return summary
        for seed in protocol['seeds']:
            for arm in protocol['arms']:
                directory=root/f'{arm}-seed-{seed}'; directory.mkdir(); torch.manual_seed(seed)
                head=Readout(arm); initial=hashlib.sha256(b''.join(p.detach().numpy().tobytes() for p in head.parameters())).hexdigest()
                optimizer=torch.optim.AdamW(head.parameters(),lr=protocol['head_lr'],weight_decay=protocol['weight_decay'])
                begin=time.perf_counter(); steps=tokens=0; journal=[]
                with (directory/'JOURNAL.jsonl').open('x',encoding='utf-8') as stream:
                    for epoch in range(1,protocol['epochs']+1):
                        order=list(fit); random.Random(seed*100+epoch).shuffle(order); head.train(); numerators={}; denominators={}; total_loss=0.
                        for i in order:
                            optimizer.zero_grad(set_to_none=True); output=head(features[i],records[i]); total,terms,counts=loss(output,records[i]); tokens+=len(records[i]['offsets'])
                            if i in positives:
                                j=positives[i]; other=head(features[j],records[j]); tokens+=len(records[j]['offsets'])
                                a=content_embedding(output,records[i]); b=content_embedding(other,records[j])
                                cosine=torch.nn.functional.cosine_similarity(a,b,dim=0)
                                difference=(operator_distribution(output)-operator_distribution(other)).abs().mean()
                                contrast=1-cosine+torch.relu(.05-difference)
                                if i in negatives:
                                    k=negatives[i]; wrong=head(features[k],records[k]); tokens+=len(records[k]['offsets'])
                                    c=content_embedding(wrong,records[k]); nc=torch.nn.functional.cosine_similarity(a,c,dim=0)
                                    contrast=contrast+torch.relu(nc-cosine+protocol['contrast_margin'])
                                terms['contrast']=contrast; counts['contrast']=1; total=total+protocol['contrast_weight']*contrast
                            assert torch.isfinite(total),(arm,seed,epoch,i)
                            total.backward(); torch.nn.utils.clip_grad_norm_(head.parameters(),protocol['gradient_clip']); optimizer.step()
                            steps+=1; total_loss+=float(total.detach())
                            for key,value in terms.items():
                                numerators[key]=numerators.get(key,0.)+float(value.detach())*counts[key]
                                denominators[key]=denominators.get(key,0)+counts[key]
                        check=dict(epoch=epoch,steps=steps,tokens=tokens,order_sha256=digest([rows[i]['id'] for i in order]),
                                   mean_total_fit_loss=total_loss/len(fit),individual_losses={k:dict(numerator=numerators[k],denominator=denominators[k],mean=numerators[k]/denominators[k]) for k in denominators})
                        if epoch%4==0:
                            head.eval()
                            with torch.no_grad(): predictions=[decode(head,x,r) for x,r in zip(features,records)]
                            check['fit']=audit(predictions,fit); check['validation']=audit(predictions,val)
                            print(arm,seed,epoch,'VAL graph',check['validation']['graph_exact_cases'],'/',len(val),
                                  'meaning',check['validation']['meaning_exact_cases'],'promotions',check['validation']['false_operative_promotions'],flush=True)
                        journal.append(check); stream.write(json.dumps(check,sort_keys=True)+'\n'); stream.flush(); os.fsync(stream.fileno())
                jsonl(directory/'PREDICTIONS.jsonl',predictions); torch.save(head.state_dict(),directory/'HEAD.pt')
                indexes={r['id']:i for i,r in enumerate(rows)}; paired=[]
                for specification in pairs:
                    ids=[indexes[k] for k in specification['ids']]
                    paired.append(dict(family=specification['family'],partition=split[rows[ids[0]]['id']],
                        **pair([rows[i] for i in ids],[refs[i] for i in ids],[predictions[i] for i in ids],{e['id']:e['id'] for e in rows[ids[1]]['entities']})))
                jsonl(directory/'PAIRS.jsonl',paired)
                cost=dict(arm=arm,seed=seed,seconds=time.perf_counter()-begin,steps=steps,tokens=tokens,initial_sha256=initial,
                          head_parameters=sum(p.numel() for p in head.parameters()),checkpoint_sha256=sha(directory/'HEAD.pt'),
                          final_fit=journal[-1]['fit'],final_validation=journal[-1]['validation'],GPU_used=False,
                          backbone_updated=False,action_supervision=False)
                write(directory/'RECEIPT.json',cost); receipt['arms'].append(cost)
        for seed in protocol['seeds']:
            paired=[r for r in receipt['arms'] if r['seed']==seed]
            assert len({r['initial_sha256'] for r in paired})==1
            assert len({(r['steps'],r['tokens'],r['head_parameters']) for r in paired})==1
        receipt.update(status='PASS',all_conditions_matched=True,runtime=dict(torch=torch.__version__,transformers=transformers.__version__),
                       qualification_contact=False,GPU_used=False,execution_authorized=False)
    except Exception as error:
        receipt.update(status='FAIL',error=repr(error),traceback=traceback.format_exc())
    receipt['seconds']=time.perf_counter()-started; write(root/'RECEIPT.json',receipt)
    print('MATCHED',receipt['status'],flush=True)
    if receipt['status']!='PASS': raise RuntimeError(receipt['error'])


if __name__=='__main__':
    parser=argparse.ArgumentParser(); parser.add_argument('prefit'); parser.add_argument('chief_authorization'); parser.add_argument('chief_authorization_sha256')
    args=parser.parse_args(); run(Path(args.prefit),Path(args.chief_authorization),args.chief_authorization_sha256)
