"""Post-contact saved-prediction analysis only; does not change frozen scoring."""
from collections import defaultdict
import sys
from common import *


def calculate():
    predictions = list(rows(OUT / 'PREDICTIONS.jsonl'))
    saved = read(OUT / 'METRICS.json')
    groups = defaultdict(dict)
    for row in predictions:
        groups[row['root_id']][row['variant']] = row
    result = {'status': 'POSTHOC_SAVED_OUTPUT_INTERPRETATION_NO_INFERENCE_OR_FITTING',
        'source_sha256': sha(HERE / 'interpret.py'), 'known_vs_unknown': {},
        'regime_view_accuracy': {}, 'truth_changing_pairs_by_regime': {},
        'self_base_by_completeness': {}, 'protected_evaluation_opened': False}
    for arm in ('UB09', 'UB11', 'UB12'):
        cm = saved['metrics'][arm]['all']['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']
        known_n = sum(sum(cm[i]) for i in (0,1))
        unknown_n = sum(cm[2])
        result['known_vs_unknown'][arm] = {'known_support_rows': known_n,
            'known_correct_rows': cm[0][0]+cm[1][1],
            'known_accuracy': (cm[0][0]+cm[1][1])/known_n,
            'UNKNOWN_support_rows': unknown_n, 'UNKNOWN_correct_rows': cm[2][2],
            'UNKNOWN_recall': cm[2][2]/unknown_n,
            'false_certainty_on_UNKNOWN': (unknown_n-cm[2][2])/unknown_n}
        result['regime_view_accuracy'][arm] = {}
        for regime in sorted({r['regime'] for r in predictions}):
            result['regime_view_accuracy'][arm][regime] = {}
            for view in VIEWS:
                rr = [r for r in predictions if r['regime']==regime and r['variant']==view]
                correct = sum(r['estimates'][arm]['prediction']==r['label'] for r in rr)
                result['regime_view_accuracy'][arm][regime][view] = {'support':len(rr), 'correct':correct, 'accuracy':correct/len(rr)}
        pair_groups = defaultdict(list)
        for views in groups.values():
            a,b=views['base'],views['entity_swap']
            if a['label'] != b['label']:
                pair_groups[a['regime']].append((a,b))
        result['truth_changing_pairs_by_regime'][arm] = {}
        for regime, rr in sorted(pair_groups.items()):
            both = sum(a['estimates'][arm]['prediction']==a['label'] and b['estimates'][arm]['prediction']==b['label'] for a,b in rr)
            result['truth_changing_pairs_by_regime'][arm][regime] = {'support':len(rr),'both_correct':both,'rate':both/len(rr)}
        result['self_base_by_completeness'][arm]={}
        for complete in (True,False):
            rr=[r for r in predictions if r['root_stratum']=='self_relation' and r['variant']=='base' and r['root_query_complete']==complete]
            result['self_base_by_completeness'][arm][str(complete)]={'support':len(rr),
                'correct':sum(r['estimates'][arm]['prediction']==r['label'] for r in rr)}
    return result


def main():
    result=calculate()
    if '--verify' in sys.argv:
        assert result==read(OUT/'INTERPRETATION.json')
        write(OUT/'INTERPRETATION-REPLAY.json',{'status':'PASS','fresh_process':True,'saved_output_only':True})
        print('INTERPRETATION_REPLAY_PASS')
        return
    write(OUT/'INTERPRETATION.json',result)
    lines=['# FF-UB-13: what transferred and what failed', '',
        'This is post-contact analysis of the frozen predictions. No new inference, fitting, threshold, checkpoint or population change occurred.', '',
        '| Endpoint | UB-09 | UB-11 | UB-12 |','|---|---:|---:|---:|']
    for key,label in [('known_accuracy','Known TRUE/FALSE accuracy'),('UNKNOWN_recall','UNKNOWN recall'),('false_certainty_on_UNKNOWN','False certainty on UNKNOWN')]:
        lines.append('| '+label+' | '+' | '.join(f"{100*result['known_vs_unknown'][a][key]:.1f}%" for a in ('UB09','UB11','UB12'))+' |')
    lines += ['', 'Rows are dependent six-view descendants. The support is 1,800 known rows and 1,080 UNKNOWN rows over 480 independent seed/world families, not 2,880 independent observations.', '',
        '## UB-12 by public generation regime', '',
        '| Regime | Base | Paraphrase | Entity swap |','|---|---:|---:|---:|']
    for regime, item in result['regime_view_accuracy']['UB12'].items():
        lines.append('| '+regime+' | '+' | '.join(f"{item[v]['correct']}/{item[v]['support']}" for v in ('base','paraphrase','entity_swap'))+' |')
    lines += ['', '## Truth-changing paired correctness', '',
        '| Base regime | UB-09 | UB-11 | UB-12 |','|---|---:|---:|---:|']
    for regime in result['truth_changing_pairs_by_regime']['UB12']:
        lines.append('| '+regime+' | '+' | '.join(str(result['truth_changing_pairs_by_regime'][a][regime]['both_correct'])+'/'+str(result['truth_changing_pairs_by_regime'][a][regime]['support']) for a in ('UB09','UB11','UB12'))+' |')
    lines += ['', '## Bounded disposition', '',
        'The assembled UB-12 component does not preserve its old 99.3% behavior across this fresh panel. Its known TRUE/FALSE discrimination transfers much better than its UNKNOWN judgments. On the base view, complete queried inventories score 235/240 (97.9%) while partial queried inventories score 100/240 (41.7%). The new partial-observation regimes expose a substantial open-world/completeness residual.', '',
        'Exact name invariance still holds mechanically. Binding remains better than UB-09/UB-11 in the paired fresh-world comparison, but only 120/240 pairs are both correct, so the old 34/34 result cannot be generalized to this distribution.', '',
        'Accuracy also decreases with the one/two/three-region configurations. Entity count, possession density, completeness-list length and observation length co-vary in those strata; this test does not isolate which causes the decline. Nor does it uniquely attribute failure to the encoder, pooling, coordinates, selector, readout or TRAIN distribution.', '',
        'The two self-relation completeness cells each contain 60 independent roots. Their counts are in INTERPRETATION.json; positive self-possession was not generated. These examples test absence and completeness handling for self-queries, not unrestricted self-relation reasoning.', '',
        '**Disposition: PARTIAL_TRANSFER_KNOWN_BINDING_SURVIVES_UNKNOWN_GENERALIZATION_FAILS.** Preserve the frozen component and this negative transfer evidence. No repair or new training was run.', '']
    (OUT/'INTERPRETATION.md').write_text('\n'.join(lines),encoding='utf-8')
    print('INTERPRETATION_COMPLETE',result['known_vs_unknown']['UB12'],flush=True)


if __name__=='__main__':main()
