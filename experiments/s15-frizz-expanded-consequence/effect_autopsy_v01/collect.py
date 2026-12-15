"""Create-only TRAIN consequence-head recorder; never extracts backbone states."""
import sys
import time
import gzip
import json
import argparse
from collections import Counter, defaultdict
from core import *
sys.path.insert(0, str(LEGACY))
import torch
from common import load, effect_universe, BANK
from acquisition import Acquisition
from observable_features_v02 import observable_features
from fit import device_dict


def bindings():
    paths = [REDUCED/'main/epoch-16.pt', REDUCED/'TRAIN-SPLIT.json',
             REDUCED/'CONTRACT.json', PACKAGE/'SEALED.json', PACKAGE/'SEAL-REPLAY-v01.json',
             PACKAGE/'ARTIFACT-MANIFEST.json', OLD/'PUBLIC-TRAIN-VOCABULARY.json',
             BANK/'TRAIN-MANIFEST.json', BANK/'RELEASE-SEAL-v03.json',
             BANK/'SEAL-REPLAY-v03.json', BANK/'TARGET-CONTRACT-vNext.json']
    return {str(p): sha(p) for p in paths if p.exists()}


def freeze():
    replay=read(PACKAGE/'SEAL-REPLAY-v01.json')
    if (replay['status'] != 'PASS_SEALED_ACQUISITION_HASH_AND_SAVED_METRIC_REPLAY' or
        replay['seal_sha256']!=sha(PACKAGE/'SEALED.json') or
        replay['manifest_sha256']!=sha(PACKAGE/'ARTIFACT-MANIFEST.json')):
        raise ValueError('completed campaign replay is not PASS')
    if sha(REDUCED/'main/epoch-16.pt') != '42437a5a02d82bd70aee803dd2fb481ee0f7f329314fcbbd2b22f20bcd8f533a':
        raise ValueError('wrong sealed checkpoint')
    manifest=read(PACKAGE/'ARTIFACT-MANIFEST.json')
    for name in ('acquisition.py','model.py','common.py','observable_features_v02.py',
                 'planned_losses.py','consequence_metrics.py','fit.py','spans.py'):
        path=LEGACY/name
        if sha(path)!=manifest['files'][str(path)]:raise ValueError('sealed legacy source drift')
    split = read(REDUCED/'TRAIN-SPLIT.json')
    families = partition(split)
    contract = {
        'identity': OUT.name, 'question': 'Effect readout calibration versus role binding',
        'inputs': bindings(), 'sources': {str(p): sha(p) for p in sorted(SRC.glob('*.py'))},
        'legacy_sources': {str(LEGACY/n): sha(LEGACY/n) for n in (
            'acquisition.py', 'model.py', 'common.py', 'observable_features_v02.py',
            'planned_losses.py', 'consequence_metrics.py', 'fit.py', 'spans.py')},
        'families': families, 'family_counts': dict(Counter(families.values())),
        'population': 'Existing fixed fit probe plus all original TRAIN-val; not full TRAIN-fit',
        'selection_split': 'SHA256 AUTOPSY_VAL_V01 sorted alternating family halves',
        'methods': METHODS, 'threshold_grid': GRID,
        'calibration': 'Global thresholds maximize equal-root candidate joint exact on fit probe; predicate F1 with >=50 positive fit families',
        'selection': 'Select existing-information method (first six) by actual equal-root candidate joint exact, then micro F1, then declared order; freeze before audit',
        'role_panel': 'TRAIN-fit positive predicate/role/literal templates, scheduled actual keys exempt; extra symbolic binding information, not latent recovery',
        'mask': 'Original legal_successor_mask only; unknown and inapplicable excluded, known empty included',
        'fields': FIELDS, 'actual_vs_operator': 'Actual includes scheduled full transition; operator is action effect list, possibly already true/false',
        'WAIT': 'Operator zero; actual forced zero only without scheduled observations',
        'consistency': 'Exclusive pairs, ADD forbidden on explicit public true, REMOVE forbidden on explicit public false; absence not false',
        'forward': 'Frozen main epoch16, original float32 head arithmetic, two cached views per selected root; no backbone contact',
        'replay': 'All saved-output analysis recomputed fresh process, plus first 64 roots bit-exact frozen-head forward',
        'budget': {'gradients': 0, 'fits': 0, 'backbone_extractions': 0, 'new_DEV_contact': 0,
                   'protected_evaluation_opened': False, 'roots': 4314, 'families': 2157},
        'tests': 'test_autopsy.py must pass before recording',
        'unchanged_campaign': 'No edits to old sources, contracts, checkpoints, caches, receipts or seals'}
    receipt(OUT/'CONTRACT.json', contract)
    print('FROZEN', contract['family_counts'], flush=True)


def guard():
    spec = read(OUT/'CONTRACT.json')
    for group in ('inputs', 'sources', 'legacy_sources'):
        for path, expected in spec[group].items():
            if sha(path) != expected: raise ValueError('input/source drift '+path)
    return spec


def metadata():
    selected = set(read(OUT/'CONTRACT.json')['families'])
    result = defaultdict(list)
    manifest = read(BANK/'TRAIN-MANIFEST.json')
    for relative, expected in sorted(manifest['bindings']['public'].items()):
        if not relative.startswith('public/TRAIN/'):
            raise ValueError('non-TRAIN metadata path')
        path = BANK/relative
        if sha(path) != expected: raise ValueError('public TRAIN drift')
        with gzip.open(path, 'rt', encoding='utf-8') as stream:
            for line in stream:
                row = json.loads(line)
                if row['family_id'] in selected:
                    result[row['root_id']].append({
                        'stage': row['curriculum_stage'], 'renderer': row['renderer_family'],
                        'family_id': row['family_id'],
                        'text_sha256':sha_text(row['model_inputs']['input_text'])})
    if len(result) != 4314 or any(len(v)!=2 for v in result.values()):
        raise ValueError('metadata population mismatch')
    return dict(result)


def model():
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.manual_seed(0)
    vocab = read(OLD/'PUBLIC-TRAIN-VOCABULARY.json')
    checkpoint = load(REDUCED/'main/epoch-16.pt')
    net = Acquisition(vocab, 'main').cuda().eval()
    net.load_state_dict(checkpoint['model'])
    return net, vocab


def predict(net, vocab, cached, target):
    predictions = []
    for view, saved in zip(target['public_views'], cached['views'], strict=True):
        if sha_text(view['input_text']) != saved['text_sha256']:
            raise ValueError('text binding drift')
        x = observable_features(view, saved, vocab)
        predictions.append(net(device_dict(x, 'cuda'))['effects'].float().cpu())
    return torch.stack(predictions)


def sha_text(text):
    return hashlib.sha256(text.encode()).hexdigest()


def record():
    start = time.perf_counter()
    spec = guard()
    meta = metadata()
    receipt(OUT/'TRAIN-METADATA.json', meta)
    net, vocab = model()
    chunks, count, names = {}, 0, set()
    split = read(REDUCED/'TRAIN-SPLIT.json')
    with torch.inference_mode():
        for name in sorted(split['target_chunk_bindings']):
            tp = CACHE/'TRAIN-targets'/name
            if sha(tp) != split['target_chunk_bindings'][name]: raise ValueError('target binding')
            targets = load(tp)
            indices = [i for i,t in enumerate(targets) if t['family_id'] in spec['families']]
            if not indices: continue
            cp = CACHE/'TRAIN'/name
            if sha(cp) != split['cache_chunk_bindings'][name]: raise ValueError('cache binding')
            cached = load(cp)
            batch = []
            for i in indices:
                c,t = cached[i],targets[i]
                if c['root_id'] != t['root_id'] or c['candidate_ids'] != t['candidate_ids']:
                    raise ValueError('root/candidate join')
                keys = effect_universe(t['public_views'][0])
                if keys != effect_universe(t['public_views'][1]): raise ValueError('paired fact ABI')
                logits = predict(net,vocab,c,t)
                y = t['teachers']['effects'].bool()
                if logits.shape != (2,*y.shape) or not torch.isfinite(logits).all():
                    raise ValueError('effect prediction ABI')
                public = t['public_views'][0]
                ordered_meta=[]
                for saved in c['views']:
                    matches=[m for m in meta[t['root_id']] if m['text_sha256']==saved['text_sha256']]
                    if len(matches)!=1:raise ValueError('renderer/text join')
                    ordered_meta.append(matches[0])
                batch.append({'root_id':t['root_id'], 'family_id':t['family_id'],
                              'partition':spec['families'][t['family_id']], 'metadata':ordered_meta,
                              'keys':keys, 'actions':public['actions'], 'logits':logits,
                              'truth':y, 'legal':t['teachers']['legal_successor_mask'],
                              'structure':structures(public,keys), 'source_chunk':name,
                              'source_index':i})
                if t['root_id'] in names: raise ValueError('duplicate root')
                names.add(t['root_id'])
            dest = OUT/'predictions'/name
            dest.parent.mkdir(parents=True,exist_ok=True)
            if dest.exists(): raise ValueError('preserve completed predictions')
            torch.save(batch,dest)
            chunks[name] = sha(dest)
            count += len(batch)
            if count//200 != (count-len(batch))//200:
                print('RECORDED',count,'seconds',round(time.perf_counter()-start,1),flush=True)
    if count!=4314: raise ValueError('incomplete population')
    guard()
    receipt(OUT/'TRAIN-PREDICTIONS.json', {'chunks':chunks, 'roots':count,
            'families':2157, 'contract_sha256':sha(OUT/'CONTRACT.json'),
            'seconds':time.perf_counter()-start, 'peak_GPU_allocated_bytes':torch.cuda.max_memory_allocated(),
            'peak_GPU_reserved_bytes':torch.cuda.max_memory_reserved(),
            'torch':torch.__version__, 'GPU':torch.cuda.get_device_name(),
            'no_backbone_contact':True,'no_gradients':True,'no_DEV_contact':True})
    print('RECORD COMPLETE',count,flush=True)


def replay():
    guard()
    net,vocab = model()
    largest,count = 0.,0
    cached_name = None
    with torch.inference_mode():
        for row in rows():
            name = row['source_chunk']
            if name!=cached_name:
                cached = load(CACHE/'TRAIN'/name)
                target = load(CACHE/'TRAIN-targets'/name)
                cached_name = name
            i = row['source_index']
            new = predict(net,vocab,cached[i],target[i])
            largest=max(largest,float((new-row['logits']).abs().max()))
            if not torch.equal(new,row['logits']): raise ValueError('non-bit-exact forward replay')
            count+=1
            if count==64: break
    receipt(OUT/'FORWARD-REPLAY.json', {'status':'PASS','roots':count,
              'maximum_absolute_error':largest,'prediction_index_sha256':sha(OUT/'TRAIN-PREDICTIONS.json'),
              'contract_sha256':sha(OUT/'CONTRACT.json'),'fresh_process':True})
    print('FORWARD REPLAY PASS',count,largest,flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('mode',choices=['freeze','record','replay'])
    mode=parser.parse_args().mode
    {'freeze':freeze,'record':record,'replay':replay}[mode]()
