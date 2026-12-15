import shutil
from common import *

def pct(x):return f'{100*x:.2f}%'

def main():
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    c=read(OUT/'COMPARISON.json');r=read(OUT/'RESULT.json');ext=read(OUT/'EXTRACTION.json')
    old=c['sensitivity']['UB02'];new=c['sensitivity']['UB03']
    lines=['# FF-UB-03: Role-separated query pooling','',
        '**ROLE_CONCATENATION_DOES_NOT_REPAIR_PRIMARY_BINDING_RESIDUAL.** Retain FF-UB-02 as the stronger reference. Preserve UB-03 as a measured alternative with some shift tradeoffs; do not widen or rescue this construction.',
        '', '## Primary binding outcomes','',
        '| Endpoint | UB-02 | UB-03 |','|---|---:|---:|',
        f"| Entity-substitution both-correct | {old['entity_swap']['both_correct']}/204 | {new['entity_swap']['both_correct']}/204 |",
        f"| Changed-truth entity substitutions with unchanged prediction | {old['entity_swap']['unchanged_predictions']}/204 | {new['entity_swap']['unchanged_predictions']}/204 |",
        '| HOLDS entity-substitution accuracy | 53/102 (51.96%) | 54/102 (52.94%) |',
        '| HOLDS changed-truth substitution both-correct | 6/34 | 4/34 |',
        f"| Negation both-correct | {old['negated']['both_correct']}/204 | {new['negated']['both_correct']}/204 |",
        f"| Changed-truth negations with unchanged prediction | {old['negated']['unchanged_predictions']}/204 | {new['negated']['unchanged_predictions']}/204 |",
        '', 'The readout changes its answer more often after entity substitution, but both-correct binding does not improve. More movement is not better grounding. The primary HOLDS endpoint gains one candidate while its changed-truth pair correctness decreases. No operational binding repair is established.',
        '', '## Six-view comparison','',
        '| DEV view | UB-02 accuracy | UB-03 accuracy | Paired gain 95% interval | UB-03 balanced accuracy | UB-03 UNKNOWN recall / precision |',
        '|---|---:|---:|---:|---:|---:|']
    for view in VIEWS:
        d=c['views'][view];a=d['UB02'];b=d['UB03'];lo,hi=d['paired_accuracy_gain_95CI']
        lines.append(f"| {view} | {pct(a['accuracy'])} | {pct(b['accuracy'])} | {100*lo:+.1f} to {100*hi:+.1f} pp | {pct(b['balanced_accuracy'])} | {pct(b['recall'][2])} / {pct(b['precision'][2])} |")
    lines+=['', 'Intervals are 2,000 paired resamples of independent root/seed families within each view. There are 306 DEV families and six paired views, not 1,836 independent worlds. The entity-swap view has a 64.38% majority reference; its aggregate accuracy increase is small and its paired interval includes zero. Paraphrase and renamed-view gains likewise have intervals spanning zero.',
        '', 'On paraphrases, false UNKNOWN predictions on known statements decrease from 114/204 to 40/204. UNKNOWN precision improves from 47.22% to 67.74%, while UNKNOWN recall falls from 100% to 82.35%. Known TRUE/FALSE accuracy remains only 39.71%. The improvement shifts the uncertainty tradeoff without solving wording transfer.',
        '', 'The entity-substitution slice has different class mixtures by predicate: HOLDS is balanced (34/34/34), AT has 17 TRUE/24 FALSE/61 UNKNOWN, and STATE is entirely UNKNOWN (102 cases). Report these supports rather than treating every predicate-slice accuracy as equally informative about binding. Full per-predicate confusion and sensitivity tables are in COMPARISON.json.',
        '', '## Frozen contract and implementation','',
        'Input = concatenate contextual means in fixed order: SUBJECT (768d), WHOLE QUESTION (768d), OBJECT/VALUE (768d). For unary state questions the third slot is the explicitly stated value, such as active. Negation remains represented in the whole-question block. No extra role/type embeddings, candidate features or hidden labels enter the head.',
        '', 'Role spans are parsed from visible question text using the existing question grammar. They are not located using BANK IDs, teacher tuples or entity-name metadata. The parser handles the ordinary and paraphrased questions already in this fixed corpus. This is a supplied syntax interface for controlled English, not learned entity extraction or an unrestricted natural-language parser.',
        '', 'The same frozen UltraBERT-150M revision, complete joint observation/question encoding, FP32/TF32-off execution, input bytes, cases, labels and case ordering are preserved. Middle question vectors reproduce every UB-02 cached vector exactly. Subject/object means come from the same final normalized contextual layer, with tokenizer offsets excluding special tokens and padding.',
        '', 'Head changes from 768->64->3 (49,411 parameters) to 2304->64->3 (147,715 parameters): +98,304 parameters. GELU, dropout0.1, AdamW lr0.001/weight_decay0.01, batch128, seed20261014, 300 epochs and fixed-final selection are unchanged. TRAIN-only normalization follows the same recipe. The fixed trainer implementation is inherited, with only its Head constructor replaced. The lexical artifact is reused without training.',
        '', 'Role separation and increased first-layer capacity change together. There is no matched-capacity control, so neither a gain nor regression can be attributed uniquely to role geometry. No architecture, layer, threshold or seed sweep was conducted. No DEV-driven checkpoint replacement was allowed.',
        '', f"TRAIN accuracy is {pct(r['neural']['TRAIN']['accuracy'])}. This is not a clear TRAIN-underfit result, so no longer/wider rescue was attempted.",
        '', '## Confidence and error preservation','',
        'All calibration diagnostics include correct and incorrect predictions. No calibration model was fitted.']
    for name in ['UB02','UB03']:
        d=c['lexical_complement'][name];cal=d['calibration_all_paired_DEV_views']
        lines.append(f"- {name}: {d['neural_errors']} errors across paired DEV views; {cal['errors_with_confidence_over_99pct']} above 99% predicted confidence; lexical baseline correct on {d['lexical_correct_on_neural_errors']} neural errors.")
    lines+=['', 'Errors and representative examples retain full observation/question text, truth, predictions, probabilities and routing identities. Per-view ECE, NLL, Brier, confusion matrices, supports and paired response measurements remain available. Do not infer a confidence repair from a small aggregate accuracy gain on one shifted view.',
        '', '## Cost and verification','',
        f"Frozen backbone: 151,032,576 parameters. Trained head: {r['cost']['parameters']:,}. Feature extraction: {ext['extraction_seconds']:.2f}s for 2,844 texts; model loading {ext['load_seconds']:.2f}s; training {r['cost']['seconds']:.2f}s. Peak PyTorch CUDA allocation: {ext['CUDA_peak_allocated_bytes']/2**20:.1f} MiB. Feature cache has 2,304 float32 coordinates per case, three times UB-02's width.",
        '', f"All-case middle-block cache parity has maximum absolute difference {ext['maximum_query_cache_difference']}. Fresh-process replay reproduces all classifications and metrics, samples new role-feature extraction, and decodes all 2,844 role triples back to exactly their visible text spans. Seven unit tests pass. Both historical artifact packages are hash-verified unchanged. Data are the same 1,008 TRAIN cases and 306 independent DEV families. Protected evaluation stays unopened; all new work is on C: NVMe.",
        '', '## Engineering disposition','',
        'Keep UB-02. This simple role concatenation does not establish the desired possession/participant-binding improvement and sacrifices earned negation and familiar-wording performance. The result does not rule out other role-binding interfaces, but it does not earn a larger head or an architecture tournament. Wording/renaming diversity remains a separate unresolved teaching-distribution issue. No fourth strike was launched.']
    (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
    source=OUT/'source';source.mkdir()
    for p in HERE.glob('*.py'):shutil.copyfile(p,source/p.name)
    verify_parent(BASE);verify_parent(PARENT)
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*') if p.is_file() and p.suffix!='.log'}
    write(OUT/'RUN-MANIFEST.json',{'status':'COMPLETE_AND_REPLAYED','identity':'FF-UB-03',
        'disposition':'ROLE_CONCATENATION_DOES_NOT_REPAIR_PRIMARY_BINDING_RESIDUAL','carry_forward':'FF-UB-02',
        'files':files,'parent_manifest_sha256':sha(PARENT/'RUN-MANIFEST.json'),
        'model_revision':REVISION,'external_model':read(BASE/'EXTRACTION.json')['model_files'],
        'inherited_trainer_sha256':sha(BASE/'source/fit.py'),'protected_evaluation_opened':False})
    print('COMPLETE',str(OUT/'REPORT.md'),flush=True)

if __name__=='__main__':main()
