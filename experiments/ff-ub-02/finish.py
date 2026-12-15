import shutil
from common import *

def pct(v):return f'{100*v:.2f}%'

def main():
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    c=read(OUT/'COMPARISON.json');r=read(OUT/'RESULT.json');ext=read(OUT/'EXTRACTION.json')
    old=c['sensitivity']['FF_UB_01'];new=c['sensitivity']['FF_UB_02']
    lines=['# FF-UB-02: Query-focused readout','',
        '**QUERY_POOLING_REPAIRS_SENSITIVITY_WITH_REMAINING_TRANSFER_FAILURES**','',
        'Question-span mean substantially improves this frozen encoder/head composition. Known-truth discrimination, negation sensitivity and distractor robustness improve. New names, paraphrased known facts, and candidate-specific binding remain incomplete. This is not yet a reliable general English-to-state front end.',
        '', '| DEV view | FF-UB-01 accuracy | FF-UB-02 accuracy | Paired gain 95% interval | UB-02 UNKNOWN recall | UB-02 UNKNOWN precision |',
        '|---|---:|---:|---:|---:|---:|']
    for view in VIEWS:
        d=c['views'][view];a=d['baseline'];b=d['query_pool'];lo,hi=d['paired_accuracy_gain_95CI']
        lines.append(f"| {view} | {pct(a['accuracy'])} | {pct(b['accuracy'])} | {100*lo:+.1f} to {100*hi:+.1f} pp | {pct(b['recall'][2])} | {pct(b['precision'][2])} |")
    lines += ['', 'Intervals use 2,000 paired root/seed-family resamples within each view. There are 306 independent DEV families with six paired views, not 1,836 independent worlds. Entity-swap labels are skewed: its majority reference is 64.38%, versus UB-02 accuracy 62.42% and balanced accuracy 50.45%. That view remains weak despite improving relative to UB-01.',
        '', '## Intervention identity','',
        'One changed observation surface: pool only final-layer tokens overlapping the question character span after joint contextual encoding of the same complete observation/question input. The Question: marker, special tokens, and padding are excluded; punctuation inside the question remains included. Offset-based boundary tests and decoded span examples are saved.',
        '', 'All 1,008 TRAIN cases, all 306 DEV roots and six views, text bytes, labels, data ordering and frozen model weights are unchanged. The 768-to-64-GELU/dropout0.1-to-3 head architecture, seed 20261014, AdamW lr0.001/weight_decay0.01, batch128 and 300 fixed epochs are identical. No DEV checkpoint/threshold selection. TRAIN means/std are refitted on the new features by the same normalization procedure. The frozen UB-01 trainer/scorer implementation is reused directly; the lexical reference is not retrained.',
        '', f"The whole-sequence mean was recomputed solely as an identity control in the same backbone pass. It matches all 2,844 original cached vectors with maximum absolute difference {ext['maximum_whole_mean_difference']}. This verifies that the intervention changed pooling, not the underlying contextual encoder outputs. No additional surface search or head family was fitted.",
        '', '## Query sensitivity','',
        '| Truth-changing pairs | FF-UB-01 unchanged | FF-UB-02 unchanged | FF-UB-01 both correct | FF-UB-02 both correct |',
        '|---|---:|---:|---:|---:|']
    for view in ['negated','entity_swap']:
        a,b=old[view],new[view]
        lines.append(f"| {view} (n={b['truth_changing_pairs']}) | {a['unchanged_predictions']} | {b['unchanged_predictions']} | {a['both_correct']} | {b['both_correct']} |")
    lines += ['', f"On original wording, known TRUE/FALSE accuracy improves from {pct(c['views']['base']['baseline_known_truth_accuracy'])} to {pct(c['views']['base']['known_truth_accuracy'])}. This goes beyond recovering a missingness prior. TRAIN accuracy is {pct(r['neural']['TRAIN']['accuracy'])} under the unchanged recipe.",
        '', '## What remains broken','',
        'Paraphrased UNKNOWN recall rises from 0/102 to 102/102, but the new model predicts UNKNOWN on 216/306 paraphrases: 114 of 204 known statements are incorrectly abstained on. UNKNOWN precision is only 47.22%, and known TRUE/FALSE accuracy is 26.47%. Full recall is not a robustness qualification; the failure shifted from false certainty toward excessive uncertainty.',
        '', 'Renamed-entity accuracy improves to 61.11%, but 42 of 102 true UNKNOWNs are asserted TRUE and only 30 of 102 FALSEs are correctly rejected. Candidate-specific binding is still incomplete. The entity-substitution view also improves overall, but HOLDS accuracy there regresses from 64.71% to 51.96% (102 cases). Preserve that regression alongside the aggregate gains.',
        '', 'The sensor was a material bottleneck for this measured construction. The result does not establish that the frozen backbone alone performs grounding, that the head extracts a unique mechanism, or that all needed relationships are accessible under arbitrary language. Complete-record English rules and the original bank scope remain part of the task.',
        '', '## Confidence and lexical complement','',
        'Calibration diagnostics include correct predictions as well as errors; no confidence calibration was fitted. Equal-width 15-bin ECE, NLL, multiclass Brier, supports and bin tables are in COMPARISON.json for every view.']
    for identity in ['FF_UB_01','FF_UB_02']:
        d=c['lexical_complement'][identity];cal=d['calibration_all_paired_DEV_views']
        lines.append(f"- {identity}: {d['neural_errors']} errors across the paired DEV views, {cal['errors_with_confidence_over_99pct']} above 99% predicted confidence; lexical baseline correct on {d['lexical_correct_on_neural_error']} neural errors.")
    lines += ['', 'The user-supplied UB-01 counts (519/963 high-confidence errors and 296 lexical recoveries) were independently reproduced. UB-02 reduces but does not solve overconfidence. Calibration values pooled over views are descriptive, not intervals over 1,836 independent samples. No hybrid was trained.',
        '', '## Cost, replay and artifacts','',
        f"Frozen encoder: 151,032,576 parameters; head: {r['cost']['parameters']:,}. Extraction {ext['extraction_seconds']:.2f}s, model loading {ext['load_seconds']:.2f}s, head fitting {r['cost']['seconds']:.2f}s. Peak PyTorch CUDA allocation during extraction: {ext['CUDA_peak_allocated_bytes']/2**20:.1f} MiB. Question pooling covers {ext['question_token_min']}–{ext['question_token_max']} tokens per case. FP32, TF32 disabled, no input truncation.",
        '', 'Fresh-process replay reproduces every classification and metric from saved features/head, samples new question-feature extraction, and decodes each view\'s pooled span back to exactly its question. Parent file hashes and input bytes remain unchanged. Protected evaluation stays unopened. Everything new is on C: NVMe.',
        '', 'Retained: raw features and span index; checkpoint/scaler; complete predictions/probabilities; every error and representative cases; TRAIN curves; per-predicate/shift confusions; paired correctness and bootstrap intervals; calibration bins; costs; source and artifact hashes.',
        '', '## Next bounded direction','',
        'The sensitivity repair earns testing explicit query subject/relation/object representations as a future binding intervention. Renderer diversity is also a live residual because paraphrased known facts still fail. Neither follow-up was launched here. Preserve the current surface as the stronger measured reference; do not call the front end solved.']
    (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
    source=OUT/'source';source.mkdir()
    for p in HERE.glob('*.py'):shutil.copyfile(p,source/p.name)
    parent_model=read(BASE/'EXTRACTION.json')['model_files']
    for name,h in parent_model.items():assert sha(MODEL/name)==h
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*') if p.is_file() and p.suffix!='.log'}
    write(OUT/'RUN-MANIFEST.json',{'status':'COMPLETE_AND_REPLAYED','identity':'FF-UB-02',
        'disposition':'QUERY_POOLING_REPAIRS_SENSITIVITY_WITH_REMAINING_TRANSFER_FAILURES',
        'files':files,'parent_manifest_sha256':sha(BASE/'RUN-MANIFEST.json'),
        'model_revision':REVISION,'external_model_path':str(MODEL),'external_model_files':parent_model,
        'inherited_implementation_files':{name:sha(BASE/'source'/(name+'.py')) for name in ['fit','extract']},
        'protected_evaluation_opened':False})
    print('COMPLETE',str(OUT/'REPORT.md'),flush=True)

if __name__=='__main__':main()
