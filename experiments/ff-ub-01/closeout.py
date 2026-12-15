import shutil
from collections import Counter
from common import *

def main():
    r=read(OUT/'RESULT.json');ext=read(OUT/'EXTRACTION.json');data=read(OUT/'DATA-RECEIPT.json')
    assert read(OUT/'REPLAY.json')['status']=='PASS'
    errors=list(rows(OUT/'errors.jsonl'));audit={}
    for field in ['variant','predicate','negative']:
        audit[field]=dict(Counter(str(e[field]) for e in errors))
    audit['confusion_categories']=dict(Counter(LABELS[e['label']]+'_as_'+LABELS[e['neural_prediction']] for e in errors))
    audit['by_variant_and_predicate']=dict(Counter(e['variant']+':'+e['predicate'] for e in errors))
    base=r['neural']['base'];cm=base['confusion']
    audit['base_known_truth']={'correct':cm[0][0]+cm[1][1],'support':sum(base['support'][:2]),
        'accuracy':(cm[0][0]+cm[1][1])/sum(base['support'][:2]),
        'TRUE_as_FALSE':cm[0][1],'FALSE_as_TRUE':cm[1][0],
        'FALSE_as_UNKNOWN':cm[1][2],'UNKNOWN_as_FALSE':cm[2][1]}
    audit['majority_reference_by_view']={v:max(r['neural'][v]['support'])/r['neural'][v]['cases']
        for v in ['base','paraphrase','renamed','negated','distractors','entity_swap']}
    predictions=list(rows(OUT/'predictions.jsonl'));groups={}
    for p in predictions:
        if p['split']=='DEV':groups.setdefault(p['root_id'],{})[p['variant']]=p
    for variant in ['entity_swap','negated']:
        pairs=[(v['base'],v[variant]) for v in groups.values()]
        changed=[(a,b) for a,b in pairs if a['label']!=b['label']]
        audit[variant]={'truth_changed_pairs':len(changed),
            'unchanged_prediction_despite_changed_truth':sum(a['neural_prediction']==b['neural_prediction'] for a,b in changed),
            'both_correct':sum(a['neural_prediction']==a['label'] and b['neural_prediction']==b['label'] for a,b in changed)}
    examples=[]
    for variant in ['base','paraphrase','renamed','negated','distractors','entity_swap']:
        for truth in range(3):
            candidates=[e for e in errors if e['variant']==variant and e['label']==truth]
            if candidates:examples.append(candidates[0])
    jsonl(OUT/'representative-errors.jsonl',examples)
    write(OUT/'ERROR-AUDIT.json',audit)
    lines=['# FF-UB-01: Can UltraBERT read the world?','',
        'Completed engineering shakeout: frozen UltraBERT-150M, final-layer full-sequence masked mean, one 64-wide trained classifier. Existing BANK-v3-expanded worlds; English projection only. No new world generation.',
        '', '| DEV view | Cases | UltraBERT + head accuracy | Lexical accuracy | Majority | Neural BA | UNKNOWN recall |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for v in ['base','paraphrase','renamed','negated','distractors','entity_swap']:
        a,b=r['neural'][v],r['lexical'][v]
        lines.append(f"| {v} | {a['cases']} | {a['accuracy']:.2%} | {b['accuracy']:.2%} | {max(a['support'])/a['cases']:.2%} | {a['balanced_accuracy']:.2%} | {a['recall'][2]:.2%} |")
    lines += ['',f"TRAIN: {data['population']['TRAIN']['cases']} cases from independent seed families; neural accuracy {r['neural']['TRAIN']['accuracy']:.2%}, lexical {r['lexical']['TRAIN']['accuracy']:.2%}. DEV has 306 independent roots/families with six paired views, not 1,836 independent worlds. Both question-negation signs and all three classes are balanced within each predicate in base TRAIN/DEV.",
        '', '## What this tests','',
        'Location (AT), possession (HOLDS), and state (STATE), including negated questions. English expresses observed facts and explicitly identifies complete versus incomplete records. FALSE is an excluded claim in a complete record; UNKNOWN is unestablished in an incomplete record. This is synthetic controlled English with stated completeness semantics, not unrestricted prose or external qualification.',
        '', 'The text projection includes AT/HOLDS/CONTAINS/STATE facts and their public completeness fields. It omits unrelated public action/planning/goal fields. Distractor shifts add actual public CONNECTED facts and neutral prose. Model inputs contain only observation and question text. Labels are recomputed from permitted observations with the pinned bank observable-clause algebra; hidden canonical facts are not features or supervision.',
        '', 'The mean representation pools the entire observation and question after bidirectional encoding. No layer/pooling search was conducted. Scaling and lexical IDF are fitted on TRAIN only. Head: 768 -> 64 GELU/dropout0.1 -> 3, AdamW 300 fixed epochs. Lexical reference: hashed word unigrams/bigrams and character 3/4/5-grams, TFIDF and one linear classifier. DEV was not used for checkpoint or threshold selection.',
        '', 'Renamed views consistently replace every entity name. Paraphrases use an unseen English template. Negated views reverse known truth and preserve UNKNOWN. Entity-swap views change the queried subject using the public observation, favoring a different truth where possible. They are query interventions, not new world generation. Exact confusion matrices, per-predicate metrics and paired correctness decompositions are in RESULT.json.',
        '', 'The old 93.87% Lexi result receives structured relations and identity coordinates. It is not a text-grounding comparator. This screen does not establish a causal advantage over LFM, a complete legal-set front end, evidence-span fidelity, general English comprehension, or decision authority.',
        '', '## Error inspection','',
        f"The base 64.38% result is driven chiefly by UNKNOWN (94/102 correct). Known TRUE/FALSE cases are only {audit['base_known_truth']['correct']}/{audit['base_known_truth']['support']} correct ({audit['base_known_truth']['accuracy']:.2%}). TRUE-to-FALSE errors: {cm[0][1]}; FALSE-to-TRUE: {cm[1][0]}. FALSE-to-UNKNOWN: {cm[1][2]}; UNKNOWN-to-FALSE: {cm[2][1]}. Polarity/binding, rather than FALSE/UNKNOWN separation, is the dominant base residual.",
        '', 'Entity-swap labels are skewed toward UNKNOWN; its raw accuracy must be read beside the majority reference and balanced accuracy. Both-correct rates on changed-label pairs are more informative than comparing aggregate percentages across shifted class mixtures.',
        f"Across paired DEV views, confusion categories: {json.dumps(audit['confusion_categories'],sort_keys=True)}.",
        f"Changed-entity diagnostic: {json.dumps(audit['entity_swap'],sort_keys=True)}.",
        f"Negation diagnostic: {json.dumps(audit['negated'],sort_keys=True)}.",
        '', 'All failures retain raw text, query, root/family identity, ground-truth label and both models\' probabilities in errors.jsonl. representative-errors.jsonl contains one example per available true-class/view failure category. Name-binding conclusions should use paired query-change behavior, rather than attributing every wrong label to a particular mechanism.',
        '', '## Cost and numerical repairs','',
        f"Pinned revision: {REVISION}. Resident encoder: {ext['encoder_parameters']:,} parameters. Neural head: {r['cost']['neural']['parameters']:,} parameters. Feature extraction: {ext['extract_seconds']:.2f}s for {ext['cases']} texts, {ext['min_tokens']}–{ext['max_tokens']} tokens, batch four; peak PyTorch allocation {ext['CUDA_peak_allocated_bytes']/2**20:.1f} MiB. Head fitting: {r['cost']['neural']['seconds']:.2f}s. Lexical feature construction: {r['cost']['lexical']['feature_seconds']:.2f}s; fitting: {r['cost']['lexical']['seconds']:.2f}s. Costs exclude initial Hub download and Python cold startup unless separately included in EXTRACTION.json.",
        '', 'The v01 attempt is preserved separately. Before DEV metrics were inspected, its English introduction was corrected to avoid imposing total/exclusive state assignments absent from BANK. This v02 reruns the same identities/labels with the corrected renderer and unchanged model/head. An initial FP16 extraction in v01 also failed a batch/padding numerical check (maximum absolute discrepancy 0.01856); final extraction uses original FP32 weights with TF32 disabled and passes tighter pooling parity checks. Failed logs and partial metadata remain retained in v01.',
        '', 'Fresh-process replay checks all readout predictions and metrics, samples fresh raw-feature extraction, and compares loaded encoder tensors with original safetensors. The backbone has no trainable parameters in the fitted computation. No generation, backbone adaptation, protected evaluation or other substrates were used.',
        '', '## Disposition','',
        '**IN_DOMAIN_SIGNAL_WITHOUT_ROBUST_TEXT_GROUNDING.** The tested mean-pool surface contributes over the lexical baseline on familiar wording, but generalization fails under harmless paraphrase, renaming and distractors. The head fits TRAIN perfectly, so this is not a simple TRAIN-underfit diagnosis. Its frequent failure to change when query polarity/entity changes is a particularly clear residual. These data do not establish that UltraBERT lacks the information at every surface.',
        '', 'A justified next bounded test is query-focused final-layer pooling with the same frozen backbone and tiny head. No such follow-up was run or selected here. Do not widen the head or start a surface census based on this screen.',
        '', 'runtime.TextGrounder emits MODEL_ESTIMATE truth probabilities and grants no authority. Its presence is a reproducible diagnostic interface, not a reliability promotion or a qualified Lexi language front end.']
    (OUT/'REPORT.md').write_text('\n'.join(lines),encoding='utf-8')
    source=OUT/'source';source.mkdir()
    for p in HERE.glob('*.py'):shutil.copyfile(p,source/p.name)
    # Completed artifacts only: explicitly exclude failed partial JSON and transient logs.
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in OUT.rglob('*')
        if p.is_file() and '.cache' not in p.parts and p.suffix!='.log' and p.name!='EXTRACTION-serialization-failed.json'}
    write(OUT/'RUN-MANIFEST.json',{'status':'COMPLETE_AND_REPLAYED','model_revision':REVISION,
        'bank_release':data['bank_release'],'files':files,'protected_evaluation_opened':False,
        'scope':'single frozen encoder, single trained head, synthetic English projection; no automatic deployment promotion'})
    print('RUN_COMPLETE',str(OUT/'REPORT.md'),flush=True)

if __name__=='__main__':main()
