"""Prospective freeze, model-free tests, input identities and parent custody."""
import ast
import shutil
import subprocess
import sys
from common import *
from data import generate,catalogs,audit

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8'))
    assert not OUT.exists(); verify_parent()
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    public,truth,families=generate(); texts,ids=catalogs(public); result=audit(public,truth,families,texts,ids)
    assert all(texts[a]==list(rows(UB42/(a+'-TEXTS.jsonl'))) for a in FORMS)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n in COUNTS:
        jsonl(OUT/('PUBLIC-'+str(n)+'.jsonl'),public[n]); jsonl(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl'),truth[n])
        shutil.copy2(UB42/('PUBLIC-'+str(n)+'.jsonl'),OUT/('UB42-PUBLIC-'+str(n)+'.jsonl'))
        shutil.copy2(UB42/('EVAL-ORACLE-'+str(n)+'.jsonl'),OUT/('UB42-ORACLE-'+str(n)+'.jsonl'))
    jsonl(OUT/'FAMILIES.jsonl',families)
    for name in ('HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl'):
        shutil.copy2(UB43/name,OUT/name)
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    for name in ('UB40-head.pt','SELECTOR-SCALER.npz','MODEL-FREEZE.json','PARENT-COMPACT-FAILURE.json'):
        shutil.copy2(UB43/name,OUT/name)
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=3,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'CACHE-IDENTITY.json',dict(version='FF44-RSG-SHAPE-v01',model_revision=REVISION,
        model_files=read(BASE/'EXTRACTION.json')['model_files'],head=sha(OUT/'UB40-head.pt'),
        scaler=sha(OUT/'SELECTOR-SCALER.npz'),precision='FP32,TF32disabled,SDPA,use_kernelsFalse',
        implementation={p.name:sha(p) for p in HERE.glob('*.py')},
        audit_memo='512MiB LRU, complete ordered text plus padded length plus ABI;all four pooled rows retained;no reuse during timing'))
    selected=sorted(families,key=lambda r:stable([NAMESPACE,'timing-family',r['family_id']]))[:12]
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-44',status='FROZEN_BEFORE_MODEL_CONTACT',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB43=UB43_MANIFEST,UB42=UB42_MANIFEST,UB40=UB40_MANIFEST),population=result,
        lanes=dict(R='Original complete source batches;natural padding reproduced explicitly;64row head',
            S='Preserve source4,L,row positions and all attention masks;replace only unrequested companion texts by lexicographic-next distinct canonical source text of identical tokenizer length',
            G='Bucket requested packets by source(batch4,paddedL);queue by original row slot, stable premiseID;zip queues into4row batches;retain each target slot;empty slots duplicate lowest-premiseID target in that batch;explicit padL;64row head'),
        G_padding='Target token IDs, attention mask, special-mask, offset coordinates and row position remain original. Companion masks may differ;S controls all row masks. No search over packing variants.',
        numerical_threshold=1e-4,decision_gate='All1440 initial actions plus all uncorrected traces and certificates agreeR;reference correctness independently reported',
        efficiency_gate='G cold36 median speedup>=2 and p95G<=p95R',
        timing=dict(family_ids=[r['family_id'] for r in selected],conditions=['mixed'],siblings=2,
            counts=list(COUNTS),repeats=3,workloads=['cold','nested12then24then36','repeated_identical_and_reordered'],
            warmups_per_lane=1,lane_order='Input-only hash permutation for each family/state/workload/repeat/size/variant',
            CUDA_synchronized=True,model_load_excluded=True,audit_reuse_disabled=True,
            repeated='One preparation per family/state/size followed by3 identical and3 reordered calls;no result cache in any lane',
            executor='Bookkeeping timed separately with committed choices;not included in local selector latency'),
        audit_efficiency='Reencode each unique source batch once forR;S/G actual shaped complete batches memoized by exact full input,512MiB LRU. Audit pools all4 rows;timing pools only requested slots. No audit counts used as service latency.',
        regressions=['All UB42 sizes and4 views','All720 historical functional roots across4 views'],
        prediction_boundary='CommitR thenS thenG;commit all timing score vectors before oracle metric worker',
        replay='Fresh process reencodes R and all S/G complete batches with declared exact audit memo;regenerateinputs,outputs,certificates and timing aggregation;do not require repeated wall times',
        companion_diagnostic='S all-row token counts/masks fixed, target rows fixed;compare raw features then scaler then scores;G uses same original head shape',
        no_post_evaluation_redesign=True,training_updates=0,threshold_changes=False,protected_evaluation_opened=False))
    print('FF44_DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
