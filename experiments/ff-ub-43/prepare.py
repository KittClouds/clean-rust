"""Freeze all semantics and engineering choices before any new model contact."""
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
    history=list(rows(UB40/'HISTORICAL-PUBLIC.jsonl')); forms=list(rows(UB40/'HISTORICAL-SYNTAX.jsonl'))
    for r,f in zip(history,forms): r['public_statement_forms']=f
    jsonl(OUT/'HISTORICAL-PUBLIC.jsonl',history); shutil.copy2(UB40/'HISTORICAL-ORACLE.jsonl',OUT/'HISTORICAL-ORACLE.jsonl')
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    for source,target in (('TEACHING-head.pt','UB40-head.pt'),('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        shutil.copy2(UB40/source,OUT/target)
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'MODEL-FREEZE.json',dict(training_updates=0,head_parameters=98434,encoder_parameters=151032576,
        revision=REVISION,artifacts={n:sha(OUT/n) for n in ('UB40-head.pt','SELECTOR-SCALER.npz')},protected_evaluation_opened=False))
    tokenizer={n:h for n,h in read(BASE/'EXTRACTION.json')['model_files'].items() if not n.endswith('.safetensors')}
    write(OUT/'CACHE-IDENTITY.json',dict(version='FF43-STRICT-TWO-LEVEL-v01',model_revision=REVISION,
        model_files=read(BASE/'EXTRACTION.json')['model_files'],head=sha(OUT/'UB40-head.pt'),scaler=sha(OUT/'SELECTOR-SCALER.npz'),
        tokenizer_files=tokenizer,precision='FP32,TF32disabled,SDPA,use_kernelsFalse',
        implementation={p.name:sha(p) for p in HERE.glob('*.py')},
        feature_key_fields=['ABIhash','complete canonical premise+question text','full visible-name->coordinate mapping digest',
            'sealed source-batch identity','full source-text-list hash','source position','source padded length'],
        score_block_key='ABIhash plus entire64x1536 FP32 standardized input bytes;includes unused zero rows and row order',
        collision_check='Compare full key preimage bytes on every hit;forced-collision unit test must refuse',
        storage='Immutable copied raw1536D and standardized1536D features;32-entry LRU exact head-block result cache',
        cache_eligibility='Exact input/provenance equality only,no graph labels or applicability filtering',
        runtime_versions='Bound in ENVIRONMENT.json before execution;no cross-environment cache sharing'))
    selected=sorted(families,key=lambda r:stable([NAMESPACE,'timing-family',r['family_id']]))[:12]
    failed=UB42/'engineering/BENCHMARK-FAILURE-v01.json'; shutil.copy2(failed,OUT/'PARENT-COMPACT-FAILURE.json')
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=4,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-43',status='FROZEN_BEFORE_MODEL_CONTACT',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB42=UB42_MANIFEST,UB40=UB40_MANIFEST),population=result,
        lanes=dict(R='Original source encoder batches and64-row padded head',
            C='Exact feature result cache;misses useR,exact full-head-block cache;no miss counted as speedup',
            K='Only requested packets;stable sort(token length,premiseID);maxmicrobatch12;variableN head;no companions'),
        numerical_threshold=1e-4,exact_cache_hits_bitwise_required=True,decision_pass='All1440 fresh initial actions exactlyR;full uncorrected traces and certificates checked separately',
        compact_material_gain='Cold36-premise median speedup>=2andp95K<=p95R on prespecified timing panel',
        timing=dict(family_ids=[r['family_id'] for r in selected],conditions=['mixed'],siblings=2,counts=list(COUNTS),repeats=3,
            workloads=['cold','nested12then24then36','repeated_identical_and_reordered'],warmups_per_lane=1,
            repeat_preparation='Once per family/state/size before3 identical+reordered measured repetitions',
            cold='Empty C cache each request',nested='Empty C cache before each12->24->36trajectory',
            lane_order='Input-only rotating permutation by family,state,profile,repeat,stage',
            cache_preparation_recorded_separately=True,CUDA_synchronized=True,model_load_excluded=True,
            executor='Timing is local selector request;full executor duration is recorded in equivalence audit separately'),
        audit_efficiency='R replays each unique sealed source batch once;pure pointwise results reused for exhaustive outputs. C equivalence cache is seeded on misses from those previously committedRresults;cold C misses run real neuralR during timing. K audit may memoize only byte-identical complete ordered encoder batches,128MiB LRU. All audit reuse disabled in every timing request.',
        cache_sessions='Family-local equivalence sessions;timing cache scope follows workload definitions',
        regressions=['All UB42 sizes/views','All720 historical functional roots across4 views'],
        numerical_localization='One frozen diagnostic: compareKraw withRraw,standardized coordinates,and sameRraw passed throughKhead shape;no optimizer search',
        prediction_boundary='Commit R outputs before C/K audit;commit all three lanes before EVAL oracle scoring',
        replay='Regenerate populations,keys,raw and numerical outputs;recompute metrics/certificates;verify raw timing aggregation without matching wall times',
        training_updates=0,threshold_changes=False,protected_evaluation_opened=False))
    print('FF43_DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
