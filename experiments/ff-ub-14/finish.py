"""Seal the completeness-switch branch; the layer ledger is a separate artifact."""
from datetime import datetime,timezone
import shutil
from common import *
from extract import check_freeze


def main():
    verify_inputs(full=True);check_freeze()
    assert not (OUT/'RUN-MANIFEST.json').exists()
    r=read(OUT/'REPLAY.json');assert r['status']=='PASS' and r['fresh_process']
    m=read(OUT/'METRICS.json');panel=read(OUT/'PANEL-RECEIPT.json');collisions=read(OUT/'COLLISIONS.json')
    e=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-14A: matched public completeness switch', '',
        '## Frozen experiment', '',
        'This is the inference-only completeness-switch branch of FF-UB-14. The separate Luna information ledger studies layer/surface accessibility and controlled representation interventions. This branch fits no probes or production parameters.', '',
        'Sixty newly seeded public observation families (20 each at one/two/three regions) were generated from the sealed UB13/BANK machinery under a new UB14 namespace. No UB13 failure selection was used. Each family has a wrong-holder FALSE→UNKNOWN pair and an observed-holder TRUE→TRUE control, in direct and paraphrased styles: 240 paired comparisons / 480 rendered cases. The primary endpoints use the direct style, 60 root pairs per query kind; the second style is a dependent secondary check.', '',
        'Every pair preserves the entire factual block, queried participants, question, entity mapping and selected HOLDS fact. Only membership of the queried item in the public completeness inventory changes. The qualified English grammar shares a location/possession slot: the intervention changes that declared slot, not just a private holder flag. No assertion is made that the contracts specify identical hidden worlds.', '',
        'All labels are replayed from the public clause algebra. The normalizers and evidence selectors receive observation/question text only; labels, family identities and structural metadata do not enter model features. UB09, UB11 and UB12 retain their sealed weights, scalers, grammar/coordinates, encoder and deterministic logic. The panel, code and scoring plan were frozen before inference.', '',
        '## Paired correctness', '',
        '| Endpoint | UB09 | UB11 | UB12 |','|---|---:|---:|---:|']
    for style in ('direct','paraphrase'):
        for kind,label in [('unlisted_holder','correct FALSE→UNKNOWN'),('positive_fact_control','both TRUE controls')]:
            lines.append('| '+style+': '+label+' | '+' | '.join(str(int(m['conditions'][a]['by_style_kind'][style][kind]['both_correct']))+'/60' for a in ('UB09','UB11','UB12'))+' |')
    lines+=['','## Prediction transitions and probability response','','| Observer / style / kind | Any class change | Partial predicted UNKNOWN | Mean ΔP(UNKNOWN) | Joint 95% root-bootstrap interval |','|---|---:|---:|---:|---:|']
    for arm in ('UB09','UB11','UB12'):
        for style in ('direct','paraphrase'):
            for kind in ('unlisted_holder','positive_fact_control'):
                item=m['conditions'][arm]['by_style_kind'][style][kind]
                partial=item['partial_metrics']['predicted_support'][2]
                lo,hi=item['joint_accuracy_root_bootstrap_95CI']
                lines.append(f"| {arm} / {style} / {kind} | {item['arbitrary_prediction_changes']}/60 | {partial}/60 | {item['mean_delta_p_UNKNOWN']:+.4f} | [{100*lo:.1f}, {100*hi:.1f}]% |")
    lines+=['','The complete→partial prediction matrices (TRUE/FALSE/UNKNOWN), all probabilities, per-contract class metrics, confidence, per-family traces and region slices are retained in METRICS.json and PREDICTIONS.jsonl. Any class change is distinct from the correct FALSE→UNKNOWN transition. Positive controls separately reveal whether a partial inventory causes indiscriminate abstention. Probability movement is reported even when the argmax does not change.','',
        '## Bounded interpretation','',
        'This matched intervention isolates sensitivity of each complete frozen construction to the public closure declaration at fixed facts and question. Failure of the categorical transition does not prove that completeness is absent from hidden states or ignored numerically. Success does not prove robust open-world generalization beyond these declared structures. Encoding, pooling, scaling and readout localization belong to the independently frozen information-ledger branch; no production repair is performed here.','',
        f"UB12 direct FALSE→UNKNOWN paired correctness: {int(m['conditions']['UB12']['by_style_kind']['direct']['unlisted_holder']['both_correct'])}/60. UB12 direct TRUE→TRUE control preservation: {int(m['conditions']['UB12']['by_style_kind']['direct']['positive_fact_control']['both_correct'])}/60.",'',
        f"Canonical collisions with prior TRAIN, inspected DEV or UB13 inputs: {len(collisions['canonical_input_rows'])} arm/case/split entries; conflicting labels: {collisions['conflicting_labels']}. All 60 source family IDs are disjoint from prior experimental families. No row, threshold or checkpoint was selected after scoring.",'',
        '## Cost and replay','',
        f"Frozen extraction: {e['unique_texts']} unique texts, {e['seconds_excluding_model_load']:.2f}s excluding load, peak CUDA allocation {e['peak_cuda_allocated_bytes']/1024**2:.1f} MiB. Fresh-process replay regenerated all 60 contract families and 480 renderings, checked 1,440 arm inputs and {r['canonical_pair_checks']} canonical pair identities, and independently replayed {r['independent_pair_matrix_and_bootstrap_checks']} paired matrices/bootstrap intervals. Maximum probability deltas: {r['probability_max_deltas']}; sampled encoder feature delta: {max(r['sampled_feature_max_deltas'].values()):.3g}. Parent artifacts remain unchanged. Protected evaluation remains unopened.",'']
    (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
    src=OUT/'source';src.mkdir()
    for p in HERE.glob('*.py'):shutil.copyfile(p,src/p.name)
    manifest={'identity':'FF-UB-14A-COMPLETENESS-SWITCH','status':'COMPLETE_AND_REPLAYED',
        'created_utc':datetime.now(timezone.utc).isoformat(),'model_revision':REVISION,
        'parent_manifest_hashes':{str(p):sha(p/'RUN-MANIFEST.json') for p in (UB09,UB11,UB12,UB13)},
        'protected_evaluation_opened':False,'no_training_or_fitting':True,
        'files':{p.relative_to(OUT).as_posix():sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}}
    write(OUT/'RUN-MANIFEST.json',manifest)
    write(OUT/'COMPLETION-RECEIPT.json',{'identity':manifest['identity'],'status':manifest['status'],
        'run_manifest_sha256':sha(OUT/'RUN-MANIFEST.json'),'files':len(manifest['files'])})
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)


if __name__=='__main__':main()
