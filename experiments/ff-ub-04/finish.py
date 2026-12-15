import shutil
from common import *

def pct(x):return f'{100*x:.2f}%'

def main():
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    c=read(OUT/'COMPARISON.json');r=read(OUT/'RESULT.json');ext=read(OUT/'EXTRACTION.json')
    a=c['sensitivity']['UB02'];b=c['sensitivity']['UB04']
    lines=['# FF-UB-04: Training-language diversity','',
        '**MODEST_LANGUAGE_AUGMENTATION_DOES_NOT_ESTABLISH_TRANSFER_REPAIR.** Retain UB-02 as the stronger general reference. The new construction has some uncertainty/binding tradeoffs, but the primary held-out paraphrase gain is small and its paired interval spans zero.',
        '', '| DEV view | UB-02 accuracy | UB-04 accuracy | Paired gain 95% interval | UB-04 UNKNOWN recall / precision |',
        '|---|---:|---:|---:|---:|']
    for view in VIEWS:
        d=c['views'][view];o=d['UB02'];n=d['UB04'];lo,hi=d['paired_accuracy_gain_95CI']
        lines.append(f"| {view} | {pct(o['accuracy'])} | {pct(n['accuracy'])} | {100*lo:+.1f} to {100*hi:+.1f} pp | {pct(n['recall'][2])} / {pct(n['precision'][2])} |")
    lines += ['', 'Intervals are 2,000 paired independent-root/seed-family resamples per view. There are 306 independent DEV families, each with six paired views. The entity-substitution view is class-skewed: majority accuracy is 64.38%, versus UB-04 accuracy 64.05% and balanced accuracy 49.27%. Its small relative gain does not establish usable candidate binding.',
        '', '## Primary transfer result','',
        'Held-out paraphrase accuracy rises from 156/306 to 163/306 (+2.29 points; paired 95% interval -3.27 to +7.84 points). Original wording falls from 261/306 to 255/306; negated-view accuracy falls from 274/306 to 263/306. This one fixed-budget run does not establish the requested transfer gain while preserving earned behavior.',
        '', 'The new held-out paraphrase confusion matrix is [[0,82,20],[0,88,14],[0,27,75]], ordered TRUE/FALSE/UNKNOWN. It predicts TRUE zero times. Known TRUE/FALSE accuracy rises from 26.47% to 43.14%, but all correct known cases are FALSE (88/102); TRUE recall is 0/102. UNKNOWN recall falls from 100% to 73.53%, while precision rises from 47.22% to 68.81%. The old uncertainty bias changed into a FALSE/UNKNOWN decision policy on this unseen construction, not dependable three-valued grounding.',
        '', '## Preserved query-sensitivity recorder','',
        '| Changed-truth pair diagnostic | UB-02 | UB-04 |','|---|---:|---:|',
        f"| Negation both-correct | {a['negated']['both_correct']}/204 | {b['negated']['both_correct']}/204 |",
        f"| Negation unchanged prediction | {a['negated']['unchanged_predictions']}/204 | {b['negated']['unchanged_predictions']}/204 |",
        f"| Entity substitution both-correct | {a['entity_swap']['both_correct']}/204 | {b['entity_swap']['both_correct']}/204 |",
        f"| Entity substitution unchanged prediction | {a['entity_swap']['unchanged_predictions']}/204 | {b['entity_swap']['unchanged_predictions']}/204 |",
        '', 'Possession (HOLDS) entity-substitution accuracy is 55/102 (53.92%), compared with 53/102 (51.96%) in UB-02. The small binding improvements do not offset the absence of a clear held-out language-transfer repair.',
        '', '## What changed','',
        'Exactly the original 1,008 TRAIN cases and labels are retained. Each gets its original English plus three additional renderings, for 4,032 cached TRAIN texts. No new world, entity identity, truth label or TRAIN/DEV assignment is generated. The new observations independently vary fact phrasing, question forms, completeness rules and sentence order. The current observation channel and negative-query semantics are preserved.',
        '', 'Public TRAIN observations are joined by the existing root IDs. Only observed facts and declared completeness slots enter English. Fact wording uses location logs, possession registers, custody/holder forms, container descriptions and state entries. HOLDS remains holding/possession, not ownership. No canonical hidden value is inserted into an UNKNOWN case.',
        '', 'All 3,024 added renderings round-trip through the finite projection grammar to the exact public facts/completeness, original query and negation, and unchanged three-valued label. Five tests cover all styles, target-independence, negation, UNKNOWN and absent state assignments. This checks the controlled grammar, not unrestricted-English equivalence.',
        '', 'The exact DEV paraphrase constructor and its characteristic question/completeness forms are not called for TRAIN. Existing DEV JSONL bytes and frozen features are reused unchanged. Overlap in normal English vocabulary is expected; this is a held-construction engineering check, not an assertion of vocabulary independence or an untouched external test.',
        '', '## Matched optimization budget','',
        'The same frozen UltraBERT, UB-02 question-span mean, 768->64 GELU/dropout0.1->3 head (49,411 parameters), seed, optimizer, learning rate, weight decay, batch128 and 300 fixed epochs are used. One uniformly sampled rendering is selected independently for each case in each epoch. Each epoch still has 1,008 case exposures and eight updates. Total: 302,400 exposures and 2,400 optimizer updates, identical to UB-02. No fourfold training run and no consistency objective were added.',
        '', f"Actual rendering draw counts [original, new1, new2, new3]: {r['rendering_draw_counts']}. The independent NumPy rendering schedule leaves the existing seeded Torch case-order/dropout streams intact. The entire schedule is saved and replays exactly.",
        '', 'Standardization still fits on TRAIN only. Its reference population now comprises the four equally weighted TRAIN renderings per case; means/std therefore change as part of the language-diversity intervention. DEV does not fit scalers, thresholds, checkpoints or wording. The lexical artifact remains the frozen original reference and was not trained on the added language.',
        '', f"At the fixed final epoch, TRAIN base accuracy is {pct(r['cost']['curve'][-1]['TRAIN_base_accuracy'])}; accuracy across all four TRAIN renderings is {pct(r['cost']['curve'][-1]['TRAIN_all_renderings_accuracy'])}. The added language was fitted successfully. This result cannot be dismissed as failure to fit the new TRAIN forms, and it does not prove that all richer-language distributions would fail.",
        '', '## Confidence and costs','',
        'Calibration diagnostics include all correct and incorrect predictions; nothing is recalibrated.']
    for name in ['UB02','UB04']:
        d=c['lexical_complement'][name];cal=d['calibration_all_paired_DEV_views']
        lines.append(f"- {name}: {d['errors']} errors across paired DEV views; {cal['errors_with_confidence_over_99pct']} above 99% predicted confidence; aggregate descriptive ECE {cal['ECE_15_equal_width_bins']:.4f}, NLL {cal['NLL']:.4f}.")
    lines += ['', f"Cached new-text extraction: {ext['extraction_seconds']:.2f}s for 3,024 texts, {ext['new_text_token_min']}–{ext['new_text_token_max']} tokens; model loading {ext['load_seconds']:.2f}s. Head training: {r['cost']['seconds']:.2f}s. Peak PyTorch CUDA allocation during extraction: {ext['CUDA_peak_allocated_bytes']/2**20:.1f} MiB. Original TRAIN features and all 1,836 DEV-view features are reused byte-identically.",
        '', '## Replay and disposition','',
        'Fresh-process replay reproduces all classifications and metrics, re-extracts samples of new TRAIN and unchanged DEV features, checks TRAIN-only scaler statistics, and replays the rendering schedule and exact update/exposure budgets. Historical packages remain hash-identical; protected evaluation stays unopened. All new work lives on C: NVMe.',
        '', 'Raw TRAIN renderings, representations, sampling schedule, head/scaler, predictions, full error records, representative errors, confusion matrices, paired response counts, intervals and timings are retained. This is one run with one head recipe; intervals describe root sampling, not variability across training seeds.',
        '', 'Keep UB-02. This modest language augmentation does not resolve the held-out construction failure. A future localization can separate observation wording, question wording and completeness-rule wording instead of changing them jointly. No such extra evaluation, architecture change or fifth strike was run here.']
    (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
    source=OUT/'source';source.mkdir()
    for p in HERE.glob('*.py'):shutil.copyfile(p,source/p.name)
    verify_parent(BASE);verify_parent(PARENT)
    external=read(BASE/'EXTRACTION.json')['model_files']
    for name,h in external.items():assert sha(MODEL/name)==h
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*') if p.is_file() and p.suffix!='.log'}
    write(OUT/'RUN-MANIFEST.json',{'status':'COMPLETE_AND_REPLAYED','identity':'FF-UB-04',
        'disposition':'MODEST_LANGUAGE_AUGMENTATION_DOES_NOT_ESTABLISH_TRANSFER_REPAIR','carry_forward':'FF-UB-02',
        'files':files,'parent_manifest_sha256':sha(PARENT/'RUN-MANIFEST.json'),
        'model_revision':REVISION,'external_model_path':str(MODEL),'external_model_files':external,
        'protected_evaluation_opened':False})
    print('COMPLETE',str(OUT/'REPORT.md'),flush=True)

if __name__=='__main__':main()
