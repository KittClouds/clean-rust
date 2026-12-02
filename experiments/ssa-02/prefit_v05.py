"""Complete immutable fit-preflight identity, without model/tokenizer execution."""
import importlib.metadata as metadata
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from common import MODEL,PACKAGE,SOURCE,REVISION,ENGINE,lines,read,sha,digest,write
from graph_v04 import validate,VERSION


def member(path):
    path=Path(path).resolve()
    return dict(path=str(path),bytes=path.stat().st_size,sha256=sha(path))


def run():
    chief=Path('C:/phoenix-data/challenges/ssa-02-chief-20261011-v01/custody/review-v03/SEMANTIC-REVIEW-03.md')
    assert 'APPROVED_FOR_MATCHED_DEVELOPMENT_IMPLEMENTATION' in chief.read_text(encoding='utf-8-sig')
    corpus=PACKAGE/'development-v04'; manifest=read(corpus/'MANIFEST.json')
    for name,expected in manifest['files'].items(): assert sha(corpus/name)==expected
    rows=list(lines(corpus/'INPUTS.jsonl')); refs=list(lines(corpus/'REFERENCES.jsonl')); split=read(corpus/'SPLIT.json')
    for r,g in zip(rows,refs): validate(r,g)
    assert len(rows)==len(refs)==manifest['rows']
    run_tests=subprocess.run([sys.executable,'-m','unittest','discover','-s',str(SOURCE),'-p','test_*.py'],
                             cwd=SOURCE,text=True,capture_output=True)
    assert run_tests.returncode==0,run_tests.stdout+run_tests.stderr
    source_paths=sorted([*SOURCE.glob('*.py'),*SOURCE.glob('*.md')])
    # Bind installed code/native libraries and distribution RECORD metadata.
    names=('torch','transformers','tokenizers','safetensors','numpy','huggingface_hub',
           'regex','packaging','filelock','PyYAML','tqdm','requests','fsspec','sympy','networkx',
           'jinja2','httpx','httpcore','anyio','typing_extensions','certifi','charset_normalizer','idna','urllib3')
    runtime_paths={Path(sys.executable).resolve()}; versions={}
    for name in names:
        try: distribution=metadata.distribution(name)
        except metadata.PackageNotFoundError:
            if name in ('torch','transformers','tokenizers','safetensors','numpy','huggingface_hub'):
                raise
            versions[name]='ABSENT_OPTIONAL_NOT_USED'; continue
        versions[name]=distribution.version
        for entry in distribution.files or []:
            path=Path(distribution.locate_file(entry)).resolve()
            if path.is_file() and '__pycache__' not in path.parts and path.suffix not in ('.pyc','.pyo'):
                runtime_paths.add(path)
    stdlib=Path(sys.base_prefix)/'Lib'
    for directory,children,files in os.walk(stdlib):
        children[:]=[name for name in children if name not in ('site-packages','__pycache__')]
        runtime_paths.update((Path(directory)/name).resolve() for name in files if name.endswith('.py'))
    runtime_paths.update(p.resolve() for p in (Path(sys.base_prefix)/'DLLs').glob('*') if p.is_file())
    model_paths=sorted(p for p in MODEL.rglob('*') if p.is_file() and '.cache' not in p.parts and '__pycache__' not in p.parts)
    print('HASHING',len(runtime_paths),'runtime files;',len(model_paths),'model files',flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        runtime=list(pool.map(member,sorted(runtime_paths))); model=list(pool.map(member,model_paths))
    assert sha(MODEL/'model.safetensors')=='e2365f4805d311697d46c9aa326e50862466dab0b62c94b67c22b61aa779e45d'
    protocol=dict(arms=['R1','R2'],seeds=[101,211],epochs=16,batch_size=1,device='cpu',threads=4,
        head_lr=.001,optimizer='AdamW',weight_decay=.01,gradient_clip=1.,backbone_frozen=True,
        adapter_used=False,same_initialization=True,maximum_tokens=192,nodes_per_constituent=12,width=192,
        selection='fixed epoch16; compare full graph fidelity, current commitments and coverage; no fresh-data tuning',
        contrast_weight=.1,contrast_margin=.25,check_epochs=[4,8,12,16],action_supervision=False,
        losses='same individually mean-reduced coordinate CE/BCE plus explicit fit-only contrast selection',
        input='public text plus explicit public reference clock; public registry for pointers only',
        head_difference='R1 whole-constituent pooling versus R2 learned localized node pooling; identical parameter tensors',
        old_checkpoints_used=False,qualification_contact=False,
        scoring_slice='has_current_proposal := bool(graph_v04.current_proposals(reference)); mixed frames included; no claim entire frame is current',
        trainer='train_v05.py',chief_receipt_scope='SSA02_R1_R2_DEVELOPMENT_ONLY')
    fit=[r['id'] for r in rows if split[r['id']]=='TRAIN_FIT']
    orders={}
    # Actual runner uses shuffle, not sample; bind every exact prospective order.
    import random
    for seed in protocol['seeds']:
        orders[str(seed)]=[]
        for epoch in range(1,17):
            order=list(fit); random.Random(seed*100+epoch).shuffle(order); orders[str(seed)].append(order)
    root=PACKAGE/'prefit-v05'; root.mkdir(exist_ok=False)
    write(root/'TEST-RECEIPT.json',dict(returncode=0,command=run_tests.args,stdout=run_tests.stdout,stderr=run_tests.stderr,
                                     tests=[str(p) for p in SOURCE.glob('test_*.py')],model_inference=0,tokenizer_calls=0))
    write(root/'ORDERS.json',orders)
    write(root/'BINDING.json',dict(status='FROZEN_PREFIT_AWAITING_CHIEF',model_contact_authorized=False,
        authorization='conditional program-owner approval only; separate Chief-issued exact-binding authorization required before contact',
        chief_review=member(chief),source=[member(p) for p in source_paths],runtime=runtime,model=model,
        corpus=[member(p) for p in sorted(corpus.iterdir()) if p.is_file()],runtime_versions=versions,
        python=sys.version,model_revision=REVISION,semantic_graph_version=VERSION,protocol=protocol,
        corpus_root=str(corpus),output_root=str(PACKAGE/'matched-development-v02'),
        exact_input_order=[r['id'] for r in rows],orders=member(root/'ORDERS.json'),tests=member(root/'TEST-RECEIPT.json'),
        engine=member(ENGINE),typed_regression=member(PACKAGE/'typed-regression-v01/REGRESSION.json'),
        qualification_authorized=False,execution_authorized=False,preflight_model_inference=0,preflight_tokenizer_calls=0,
        limitations=['Frizz-authored controlled development, not independent language qualification',
                    '12 nodes per constituent, one evidence interval per node, evidence residual within 8 characters',
                    'Unresolved source identity refuses constituent; partial acquired-plus-identity-link output not modeled',
                    'No isolated causal supervision-only gain claim from changed historical ABI/data']))
    print('FROZEN_PREFIT',sha(root/'BINDING.json'),flush=True)


if __name__=='__main__': run()
